# =====================================================================
# R/truth_cache.R
#
# Disk-memoised ground truth. compute_CIF_truth_fixedA at N=50000 takes
# ~10 s; recomputing it across the 5+ scenarios that share a DGP is
# wasteful. This module caches results under
#   store/truth_cache/<sha1-of-args>
# keyed on (params, N, K, treatment_path, stratum_L0, censoring_type).
#
# Rebuilds are triggered automatically if any argument (including the
# DGP parameter list content) changes.
# =====================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(memoise)
  library(cachem)
  library(CCWTargetTrial)
})

ccw_truth_cache_init <- function(cache_dir = "store/truth_cache",
                                 max_size_gb = 2) {
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)
  cache <- cachem::cache_disk(
    dir      = cache_dir,
    max_size = max_size_gb * 1024^3
  )
  memoise::memoise(
    f     = .compute_truth_raw,
    cache = cache
  )
}

# Internal worker — thin wrapper around the package's function. Kept
# separate so the memoise key is a pure function of its arguments.
.compute_truth_raw <- function(params,
                               N,
                               K,
                               treatment_path,
                               stratum_L0,
                               censoring_type,
                               seedVal) {
  res <- CCWTargetTrial::compute_CIF_truth_fixedA(
    N              = N,
    K              = K,
    treatment_path = treatment_path,
    stratum_L0     = stratum_L0,
    censoring_type = censoring_type,
    params         = params,
    seedVal        = seedVal
  )
  # Strip the `benchmarks` attribute for cache hygiene — data.table
  # attributes are preserved by arrow but cause hash drift across sessions.
  data.table::setattr(res, "benchmarks", NULL)
  res[]
}

#' Compute or fetch truth for every strategy in a scenario.
#'
#' @param scenario A scenario spec (see R/load_scenarios.R).
#' @param dgp_name The named DGP within the scenario.
#' @param cache The memoised function from ccw_truth_cache_init().
#' @return Named list of data.tables, one per strategy. Each table has
#'   columns time, CIF_Y, CIF_D, mcse_Y, mcse_D, prop_at_risk.
ccw_truth_for_scenario <- function(scenario, dgp_name, cache) {
  params <- scenario$dgp_params_list[[dgp_name]]
  if (is.null(params))
    stop(sprintf("DGP '%s' not found in scenario '%s'.",
                 dgp_name, scenario$id))

  N_TRUTH <- scenario$truth_N %||% 50000L
  K       <- scenario$K

  # Seed discipline: one per strategy (avoid shared-draw correlation).
  seed_tbl <- 100L + seq_along(scenario$treatment_paths)

  out <- Map(function(path, seed) {
    cache(
      params         = params,
      N              = N_TRUTH,
      K              = K,
      treatment_path = path,
      stratum_L0     = NULL,
      censoring_type = "none",   # counterfactual CIF always
      seedVal        = seed
    )
  }, scenario$treatment_paths, seed_tbl)

  names(out) <- names(scenario$treatment_paths)
  out
}

`%||%` <- function(x, y) if (is.null(x)) y else x
