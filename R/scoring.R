# =====================================================================
# R/scoring.R
#
# Single home for every metric consumed by reports and papers. Replaces
# the copy-pasted calc_crps / calc_int_score definitions scattered
# across Validation.Rmd, Validation_misspecification.Rmd, etc.
#
# Core contract:
#   ccw_score_replication(fit, truth_dt, horizons, scoring_rules, ...)
#     returns a long data.table:
#       scenario_id | dgp_name | rep_id | estimator |
#       treatment | horizon | metric | value
#
# All metrics are defined once, per-treatment, per-horizon. Aggregation
# across reps happens downstream in the reporting layer.
# =====================================================================

suppressPackageStartupMessages({
  library(data.table)
})

# ---------------------------------------------------------------------
# Primitive scoring rules — each takes a scalar estimate, a scalar
# truth, and returns a scalar. They are combined in ccw_score_replication().
# ---------------------------------------------------------------------

#' Continuous Ranked Probability Score.
#' @param draws Numeric vector — posterior / bootstrap draws.
#' @param truth Scalar truth.
calc_crps <- function(draws, truth) {
  draws <- sort(draws)
  m <- length(draws)
  if (m == 0L || !is.finite(truth)) return(NA_real_)
  mean(abs(draws - truth)) -
    mean(draws * (2 * seq_len(m) - m - 1)) / m
}

#' Gneiting–Raftery interval score (smaller is better).
#' @param low,upp Interval bounds.
#' @param truth Scalar truth.
#' @param alpha Miscoverage (0.05 for 95% interval).
calc_int_score <- function(low, upp, truth, alpha = 0.05) {
  if (any(!is.finite(c(low, upp, truth)))) return(NA_real_)
  (upp - low) +
    (2 / alpha) * (low - truth) * (truth < low) +
    (2 / alpha) * (truth - upp) * (truth > upp)
}

#' Coverage indicator for a single interval.
calc_coverage <- function(low, upp, truth) {
  if (any(!is.finite(c(low, upp, truth)))) return(NA_real_)
  as.integer(low <= truth & truth <= upp)
}

#' Bias and squared error (point-estimate metrics).
calc_bias <- function(estimate, truth) {
  if (!is.finite(estimate) || !is.finite(truth)) return(NA_real_)
  estimate - truth
}
calc_sq_error <- function(estimate, truth) {
  if (!is.finite(estimate) || !is.finite(truth)) return(NA_real_)
  (estimate - truth)^2
}

# ---------------------------------------------------------------------
# Effective sample size from weight quantile output.
# ---------------------------------------------------------------------

#' Effective sample size per (strategy, time) stratum.
#' Note: requires the full weight vector, not quantile summaries. The
#' package currently only returns quantiles; when CCW-015 is done this
#' becomes a straight read. Until then we approximate ESS from the 50%
#' (median) weight and upper-tail weight and emit an NA if unavailable.
#'
#' @param wtrunc_quantiles_stratified A data.table from the fit object.
#' @return data.table with columns: treatment, time, ess_approx.
ccw_ess_from_quantiles <- function(wtrunc_quantiles_stratified, time_name = "time") {
  if (is.null(wtrunc_quantiles_stratified) || !nrow(wtrunc_quantiles_stratified)) {
    return(data.table())
  }
  dt <- as.data.table(wtrunc_quantiles_stratified)
  # Guard: the quantile columns are named 0%, 25%, 50%, ... — make this robust.
  qcols <- grep("%", names(dt), value = TRUE)
  if (!length(qcols)) return(data.table())

  # The harmonic-mean-style approximation ESS ~ N * (mean w)^2 / mean(w^2)
  # cannot be computed exactly from quantiles. As a diagnostic proxy we
  # use median^2 / (median^2 + (upper_quartile - median)^2 / 2), i.e.
  # a Taylor expansion around the median. This is deliberately coarse —
  # CCW-015 upgrades it to the exact value.
  med_col <- qcols[which.min(abs(as.numeric(sub("%$", "", qcols)) - 50))]
  upp_col <- qcols[which.min(abs(as.numeric(sub("%$", "", qcols)) - 75))]
  dt[, ess_approx := (get(med_col))^2 /
       pmax(get(med_col)^2 + ((get(upp_col) - get(med_col))^2) / 2, 1e-12)]
  dt[, .SD, .SDcols = c("strategy.name", time_name, "ess_approx")]
}

# ---------------------------------------------------------------------
# Main entry: score one replication's fit against one truth table.
# ---------------------------------------------------------------------

#' Score a single CCW replication.
#'
#' @param fit A fitted CCWTargetTrial object (as returned by do_CCW_target_trial).
#' @param truth_by_strategy A named list of truth data.tables, one per
#'   treatment strategy. Each must have columns `time`, `CIF_Y`, `CIF_D`,
#'   `mcse_Y`, `mcse_D`.
#' @param horizons Integer vector of calendar-time horizons at which to score.
#' @param scenario_meta Named list of scenario metadata (id, dgp_name,
#'   rep_id, estimator) — copied into each output row.
#' @param ref_strategy Name of the reference strategy for RD/RR metrics.
#' @return A long data.table of scores.
ccw_score_replication <- function(fit,
                                  truth_by_strategy,
                                  horizons,
                                  scenario_meta,
                                  ref_strategy = NULL) {
  stopifnot(inherits(fit, "CCWTargetTrial"))
  stopifnot(is.list(truth_by_strategy))
  stopifnot(all(vapply(truth_by_strategy, data.table::is.data.table, logical(1))))

  time_name <- fit$time_name %||% "time"
  strategies <- names(truth_by_strategy)
  if (is.null(ref_strategy)) ref_strategy <- fit$RefIntervention_name

  res <- as.data.table(fit$result)

  # +-- Identify the marginal rows (modifier == "Total" sentinel) ----------+
  mod_vars <- all.vars(fit$modifiers %||% ~ 1)
  if (length(mod_vars)) {
    res_marg <- res[get(mod_vars[1]) == "Total"]
    if (!nrow(res_marg)) {
      # Some estimators may not populate the Total row under ~1; fall back.
      res_marg <- res
    }
  } else {
    res_marg <- res
  }

  # +-- Long-format score list, one row per output metric -----------------+
  out <- vector("list", length(strategies) * length(horizons) * 8L)
  k <- 0L

  for (strat in strategies) {
    truth_dt <- truth_by_strategy[[strat]]
    if (!nrow(truth_dt)) next
    strat_rows <- res_marg[treatment == strat]
    if (!nrow(strat_rows)) next

    for (h in horizons) {
      # Row-set for this horizon: bootstrap draws at time == h
      draws_po <- strat_rows[get(time_name) == h, mean_risk_PrimaryOutcome]
      draws_ce <- strat_rows[get(time_name) == h, mean_risk_CompetingEvent]
      if (!length(draws_po)) next

      truth_row <- truth_dt[time == h]
      if (!nrow(truth_row)) next
      t_po <- truth_row$CIF_Y
      t_ce <- truth_row$CIF_D

      median_po <- stats::median(draws_po, na.rm = TRUE)
      median_ce <- stats::median(draws_ce, na.rm = TRUE)
      low_po    <- stats::quantile(draws_po, 0.025, na.rm = TRUE)[[1]]
      upp_po    <- stats::quantile(draws_po, 0.975, na.rm = TRUE)[[1]]
      low_ce    <- stats::quantile(draws_ce, 0.025, na.rm = TRUE)[[1]]
      upp_ce    <- stats::quantile(draws_ce, 0.975, na.rm = TRUE)[[1]]

      vals <- list(
        bias_Y       = calc_bias(median_po, t_po),
        sq_error_Y   = calc_sq_error(median_po, t_po),
        crps_Y       = calc_crps(draws_po, t_po),
        int_score_Y  = calc_int_score(low_po, upp_po, t_po),
        coverage_Y   = calc_coverage(low_po, upp_po, t_po),
        width_Y      = upp_po - low_po,
        bias_D       = calc_bias(median_ce, t_ce),
        coverage_D   = calc_coverage(low_ce, upp_ce, t_ce)
      )

      for (mname in names(vals)) {
        k <- k + 1L
        out[[k]] <- data.table(
          scenario_id = scenario_meta$scenario_id,
          dgp_name    = scenario_meta$dgp_name,
          rep_id      = scenario_meta$rep_id,
          estimator   = scenario_meta$estimator,
          treatment   = strat,
          horizon     = h,
          metric      = mname,
          value       = vals[[mname]]
        )
      }
    }
  }

  # +-- Contrast metrics: RD and log-RR at each horizon, vs ref_strategy --+
  if (!is.null(ref_strategy) && ref_strategy %in% strategies) {
    truth_ref <- truth_by_strategy[[ref_strategy]]
    for (strat in setdiff(strategies, ref_strategy)) {
      truth_strat <- truth_by_strategy[[strat]]
      for (h in horizons) {
        d_ref   <- res_marg[treatment == ref_strategy & get(time_name) == h,
                            mean_risk_PrimaryOutcome]
        d_strat <- res_marg[treatment == strat       & get(time_name) == h,
                            mean_risk_PrimaryOutcome]
        if (!length(d_ref) || !length(d_strat)) next
        n_min <- min(length(d_ref), length(d_strat))
        # Pair by bootstrap index — draws are ordered identically by construction
        rd_draws <- d_strat[seq_len(n_min)] - d_ref[seq_len(n_min)]
        rr_draws <- log(pmax(d_strat[seq_len(n_min)], 1e-8) /
                        pmax(d_ref[seq_len(n_min)],   1e-8))

        t_rd <- truth_strat[time == h]$CIF_Y - truth_ref[time == h]$CIF_Y
        t_lrr <- log(pmax(truth_strat[time == h]$CIF_Y, 1e-8) /
                     pmax(truth_ref[time == h]$CIF_Y,   1e-8))
        if (!length(t_rd) || !is.finite(t_rd)) next

        low_rd <- stats::quantile(rd_draws, 0.025, na.rm = TRUE)[[1]]
        upp_rd <- stats::quantile(rd_draws, 0.975, na.rm = TRUE)[[1]]

        contrast_vals <- list(
          rd_bias        = calc_bias(stats::median(rd_draws, na.rm = TRUE), t_rd),
          rd_coverage    = calc_coverage(low_rd, upp_rd, t_rd),
          rd_width       = upp_rd - low_rd,
          log_rr_bias    = calc_bias(stats::median(rr_draws, na.rm = TRUE), t_lrr)
        )
        for (mname in names(contrast_vals)) {
          k <- k + 1L
          out[[k]] <- data.table(
            scenario_id = scenario_meta$scenario_id,
            dgp_name    = scenario_meta$dgp_name,
            rep_id      = scenario_meta$rep_id,
            estimator   = scenario_meta$estimator,
            treatment   = paste0(strat, "_vs_", ref_strategy),
            horizon     = h,
            metric      = mname,
            value       = contrast_vals[[mname]]
          )
        }
      }
    }
  }

  rbindlist(out[seq_len(k)], use.names = TRUE)
}

# Null-coalesce operator for fit$time_name and friends.
`%||%` <- function(x, y) if (is.null(x)) y else x
