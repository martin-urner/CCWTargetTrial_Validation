# =====================================================================
# R/load_scenarios.R
#
# Discover scenarios/*.R and normalise each into the canonical spec.
#
# A scenario spec is an R list (the scripts in scenarios/ each end with
# `scenario <- list(...)`) with these fields:
#
#   REQUIRED
#     id                 (character scalar) Unique id, matches filename stem.
#     description        (character scalar) Human-readable.
#     N                  (integer)          Subjects per simulated dataset.
#     K                  (integer)          Number of time steps.
#     n_reps             (integer)          Replications per (dgp, estimator).
#     dgp_params_list    (named list)       One entry per DGP variant.
#     treatment_paths    (named list)       strategy name -> integer vector.
#     eval_horizons      (integer vector)   Time points at which to score.
#     estimators         (character vector) Canonical estimator names.
#     ccw_inputs         (list)             Invariant args for do_CCW_target_trial.
#     ref_strategy       (character)        Reference for RD/RR.
#
#   OPTIONAL
#     censoring_type     (character)        "none" (default), "non-informative",
#                                           "informative".
#     truth_N            (integer)          Subjects for ground truth (default 50000).
#     n_bootstrap_iter   (integer)          BB iterations (default 50).
#     seed_base          (integer)          Ignored — seeds are per-rep.
#     tags               (character)        For report filtering (e.g. "paper1").
# =====================================================================

suppressPackageStartupMessages({
  library(data.table)
})

#' Source all scenario files and return a named list of specs.
#'
#' @param scenario_dir Directory containing scenarios/*.R.
#' @param dry_run Logical. If TRUE, reduce every scenario to 2 reps and
#'   one DGP / one estimator for a CI-friendly run.
#' @return Named list of validated scenario specs.
ccw_load_scenarios <- function(scenario_dir = "scenarios",
                               dry_run = FALSE) {
  files <- list.files(scenario_dir, pattern = "^S\\d+_.*\\.R$",
                      full.names = TRUE)
  if (!length(files))
    stop(sprintf("No scenarios found in %s/.", scenario_dir))

  specs <- lapply(files, function(f) {
    env <- new.env(parent = globalenv())
    source(f, local = env)
    if (!exists("scenario", envir = env, inherits = FALSE))
      stop(sprintf("Scenario file %s must define a `scenario` object.", f))
    sp <- env$scenario
    sp <- .validate_scenario(sp, filename = f)
    if (dry_run) sp <- .reduce_for_dry_run(sp)
    sp
  })
  names(specs) <- vapply(specs, `[[`, character(1), "id")

  dups <- names(specs)[duplicated(names(specs))]
  if (length(dups))
    stop("Duplicate scenario ids: ", paste(dups, collapse = ", "))

  specs
}

#' Expand all scenarios into a flat grid of atomic jobs.
#'
#' @param scenarios Result of ccw_load_scenarios().
#' @return A data.table with one row per (scenario_id, dgp_name, rep_id,
#'   estimator). The atomic unit consumed by `targets` dynamic branching.
ccw_expand_job_grid <- function(scenarios) {
  jobs <- lapply(scenarios, function(sp) {
    CJ(
      scenario_id = sp$id,
      dgp_name    = names(sp$dgp_params_list),
      rep_id      = seq_len(sp$n_reps),
      estimator   = sp$estimators,
      sorted = FALSE
    )
  })
  rbindlist(jobs, use.names = TRUE)
}

# ---------------------------------------------------------------------
# Internal: schema validation
# ---------------------------------------------------------------------

.validate_scenario <- function(sp, filename) {
  required <- c("id", "description", "N", "K", "n_reps",
                "dgp_params_list", "treatment_paths",
                "eval_horizons", "estimators",
                "ccw_inputs", "ref_strategy")
  missing <- setdiff(required, names(sp))
  if (length(missing))
    stop(sprintf("Scenario %s missing fields: %s",
                 filename, paste(missing, collapse = ", ")))

  if (!is.list(sp$dgp_params_list) || is.null(names(sp$dgp_params_list)))
    stop(sprintf("%s: dgp_params_list must be a named list.", sp$id))
  if (!is.list(sp$treatment_paths) || is.null(names(sp$treatment_paths)))
    stop(sprintf("%s: treatment_paths must be a named list.", sp$id))
  if (!(sp$ref_strategy %in% names(sp$treatment_paths)))
    stop(sprintf("%s: ref_strategy '%s' is not one of treatment_paths.",
                 sp$id, sp$ref_strategy))

  sp$estimators <- ccw_canonical_estimator(sp$estimators)

  # Treatment path length == K
  bad_paths <- names(sp$treatment_paths)[
    vapply(sp$treatment_paths, length, integer(1)) != sp$K
  ]
  if (length(bad_paths))
    stop(sprintf("%s: treatment_paths with length != K (%d): %s",
                 sp$id, sp$K, paste(bad_paths, collapse = ", ")))

  # Sanity on eval_horizons
  if (any(sp$eval_horizons < 1L | sp$eval_horizons > sp$K))
    stop(sprintf("%s: eval_horizons must be in 1..K.", sp$id))

  sp$censoring_type   <- sp$censoring_type   %||% "none"
  sp$truth_N          <- sp$truth_N          %||% 50000L
  sp$n_bootstrap_iter <- sp$n_bootstrap_iter %||% 50L
  sp$tags             <- sp$tags             %||% character(0)

  sp
}

.reduce_for_dry_run <- function(sp) {
  sp$n_reps          <- 2L
  sp$n_bootstrap_iter <- 10L
  sp$dgp_params_list <- sp$dgp_params_list[1L]
  sp$estimators      <- sp$estimators[1L]
  sp$truth_N         <- 2000L
  sp
}

`%||%` <- function(x, y) if (is.null(x)) y else x
