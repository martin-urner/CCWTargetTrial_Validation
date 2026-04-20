# =====================================================================
# R/run_one_replication.R
#
# The atomic unit of the simulation pipeline. Given a scenario, a DGP
# within that scenario, a replication id, and an estimator, produce a
# tidy data.table of scores.
#
# This function is what `targets` expands over its dynamic grid. It
# must be pure: every nondeterministic input is derived from the
# tuple (scenario_id, dgp_name, rep_id, estimator) via a deterministic
# seed derivation, so a pipeline rerun with the same store gives
# bit-identical results.
# =====================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(CCWTargetTrial)
})

#' Derive a deterministic seed from a tuple of string keys.
#' digest2int gives a reproducible 32-bit integer fingerprint.
ccw_derive_seed <- function(...) {
  key <- paste(..., sep = "|")
  # digest::digest2int can return negative values; abs() and %% to stay
  # inside positive int range.
  abs(digest::digest2int(key)) %% .Machine$integer.max
}

#' Run exactly one simulation replication and score it.
#'
#' @param scenario A scenario spec (list).
#' @param dgp_name Character — a DGP key in scenario$dgp_params_list.
#' @param rep_id Integer — replication index within (scenario, dgp).
#' @param estimator Character — canonical estimator name.
#' @param truth_by_strategy List — pre-computed truth (from truth_cache.R).
#' @return A long data.table of score rows, plus a `status` metadata
#'   column equal to "ok", "sim_error", "fit_error", or "score_error".
run_one_replication <- function(scenario,
                                dgp_name,
                                rep_id,
                                estimator,
                                truth_by_strategy) {

  scenario_meta <- list(
    scenario_id = scenario$id,
    dgp_name    = dgp_name,
    rep_id      = rep_id,
    estimator   = estimator
  )
  t0 <- proc.time()[["elapsed"]]

  # +-- Deterministic seeds for this replication -------------------------+
  sim_seed   <- ccw_derive_seed(scenario$id, dgp_name, rep_id, "sim")
  fit_seed   <- ccw_derive_seed(scenario$id, dgp_name, rep_id, estimator, "fit")

  # +-- Simulate observed data --------------------------------------------+
  sim_dt <- tryCatch({
    dt <- CCWTargetTrial::simulate_data_competing_risk(
      N              = scenario$N,
      K              = scenario$K,
      censoring_type = scenario$censoring_type %||% "none",
      params         = scenario$dgp_params_list[[dgp_name]],
      seedVal        = sim_seed
    )
    dt[, lag1_L := data.table::shift(L, 1L, type = "lag", fill = 0L), by = id]
    dt[, lag1_A := data.table::shift(A, 1L, type = "lag", fill = 0L), by = id]
    dt
  }, error = function(e) e)

  if (inherits(sim_dt, "error")) {
    return(.failure_row(scenario_meta, "sim_error",
                        conditionMessage(sim_dt), t0))
  }

  # +-- Run CCWTargetTrial fit --------------------------------------------+
  inputs <- utils::modifyList(scenario$ccw_inputs, list(
    DT                 = sim_dt,
    estimator          = estimator,
    n.iterations       = scenario$n_bootstrap_iter %||% 50L,
    seedVal            = fit_seed,
    timepoints         = scenario$K,
    int_times          = scenario$K
  ))

  # Default: avoid message spew from inside workers.
  old_opts <- options(
    CCWTargetTrial.dtthreads_warned = TRUE,
    warn = 1
  )
  on.exit(options(old_opts), add = TRUE)

  fit <- tryCatch(
    suppressMessages(do.call(CCWTargetTrial::do_CCW_target_trial, inputs)),
    error = function(e) e
  )
  if (inherits(fit, "error")) {
    return(.failure_row(scenario_meta, "fit_error",
                        conditionMessage(fit), t0))
  }

  # +-- Score against truth ------------------------------------------------+
  scored <- tryCatch(
    ccw_score_replication(
      fit               = fit,
      truth_by_strategy = truth_by_strategy,
      horizons          = scenario$eval_horizons,
      scenario_meta     = scenario_meta,
      ref_strategy      = scenario$ref_strategy
    ),
    error = function(e) e
  )
  if (inherits(scored, "error")) {
    return(.failure_row(scenario_meta, "score_error",
                        conditionMessage(scored), t0))
  }

  elapsed_s <- proc.time()[["elapsed"]] - t0
  scored[, `:=`(status = "ok", elapsed_s = elapsed_s, message = NA_character_)]
  scored[]
}

# ---------------------------------------------------------------------
# Internal: tidy single-row error record matching the output schema.
# ---------------------------------------------------------------------
.failure_row <- function(scenario_meta, status, msg, t0) {
  elapsed_s <- proc.time()[["elapsed"]] - t0
  data.table(
    scenario_id = scenario_meta$scenario_id,
    dgp_name    = scenario_meta$dgp_name,
    rep_id      = scenario_meta$rep_id,
    estimator   = scenario_meta$estimator,
    treatment   = NA_character_,
    horizon     = NA_integer_,
    metric      = NA_character_,
    value       = NA_real_,
    status      = status,
    elapsed_s   = elapsed_s,
    message     = msg
  )
}

`%||%` <- function(x, y) if (is.null(x)) y else x
