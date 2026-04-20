# =====================================================================
# _targets.R
#
# Single entry point for the CCWTargetTrial simulation pipeline.
#
# What this file does:
#   1. Discovers every scenario in scenarios/*.R via ccw_load_scenarios().
#   2. Computes (and disk-caches) ground truth for each (scenario, dgp).
#   3. Dynamically branches over every (scenario, dgp, rep, estimator)
#      tuple and runs it through run_one_replication().
#   4. Assembles all per-rep scores into a single parquet table at
#      store/results.parquet.
#
# What this file DOES NOT do:
#   - Produce figures or paper tables. Those live in reports/*.qmd and
#     read from store/. Keeping compute and reporting separate keeps
#     iteration cycles short.
#
# Run:
#   targets::tar_manifest()         # preview
#   targets::tar_make()             # execute
#   targets::tar_visnetwork()       # dependency graph
#   targets::tar_prune()            # drop stale targets
# =====================================================================

suppressPackageStartupMessages({
  library(targets)
  library(tarchetypes)
  library(data.table)
})

# ---------------------------------------------------------------------
# Session globals — packages every target needs. Kept minimal on purpose:
# adding a package here invalidates all downstream targets.
# ---------------------------------------------------------------------
tar_option_set(
  packages = c("data.table", "digest", "memoise", "cachem",
               "CCWTargetTrial", "arrow"),
  format   = "qs",                # fast binary, smaller than rds
  memory   = "transient",         # release worker memory between targets
  garbage_collection = TRUE,
  storage  = "worker",
  retrieval = "worker",
  error    = "continue",          # one failed rep shouldn't kill the run
  workspace_on_error = TRUE       # saves a workspace for post-mortem
)

# ---------------------------------------------------------------------
# Compute controller — local multisession by default. Override by
# setting CCW_SIM_CONTROLLER=cluster to launch the SLURM plan.
# ---------------------------------------------------------------------
.controller <- {
  which_ctrl <- Sys.getenv("CCW_SIM_CONTROLLER", "local")
  if (which_ctrl == "cluster") {
    # Requires crew.cluster + SLURM on PATH; edit config/compute.yml.
    if (!requireNamespace("crew.cluster", quietly = TRUE))
      stop("CCW_SIM_CONTROLLER=cluster requires the crew.cluster package.")
    yaml::read_yaml("config/compute.yml")$cluster_controller_fn()
  } else {
    crew::crew_controller_local(
      name    = "ccw_local",
      workers = max(1L, parallelly::availableCores() - 1L),
      seconds_idle = 30
    )
  }
}
tar_option_set(controller = .controller)

# ---------------------------------------------------------------------
# Source helper functions. Any edit here invalidates downstream targets.
# ---------------------------------------------------------------------
source("R/estimator_registry.R")
source("R/scoring.R")
source("R/truth_cache.R")
source("R/run_one_replication.R")
source("R/load_scenarios.R")

# Dry-run mode: set CCW_SIM_DRY_RUN=1 to reduce every scenario to 2 reps.
.DRY_RUN <- isTRUE(nzchar(Sys.getenv("CCW_SIM_DRY_RUN")))

# ---------------------------------------------------------------------
# Pipeline
# ---------------------------------------------------------------------
list(

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Scenario discovery and job grid expansion
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  tar_target(
    scenario_files,
    list.files("scenarios", pattern = "^S\\d+_.*\\.R$", full.names = TRUE),
    format = "file"
  ),

  tar_target(
    scenarios,
    {
      # Force re-evaluation when any scenario file changes.
      invisible(scenario_files)
      ccw_load_scenarios("scenarios", dry_run = .DRY_RUN)
    }
  ),

  tar_target(
    job_grid,
    ccw_expand_job_grid(scenarios)
  ),

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Truth cache — one target per (scenario, dgp) tuple.
  # Using dynamic branching so each truth is its own on-disk artefact.
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  tar_target(
    truth_grid,
    unique(job_grid[, .(scenario_id, dgp_name)])
  ),

  tar_target(
    truth_one,
    {
      sp <- scenarios[[truth_grid$scenario_id]]
      cache <- ccw_truth_cache_init()
      ccw_truth_for_scenario(
        scenario  = sp,
        dgp_name  = truth_grid$dgp_name,
        cache     = cache
      )
    },
    pattern = map(truth_grid),
    iteration = "list"
  ),

  # Keyed lookup so run_one_replication() can retrieve the right truth.
  tar_target(
    truth_lookup,
    {
      keys <- paste(truth_grid$scenario_id, truth_grid$dgp_name, sep = "|")
      setNames(truth_one, keys)
    }
  ),

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Atomic job: one (scenario, dgp, rep, estimator) tuple.
  # This is the fan-out point of the pipeline.
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  tar_target(
    one_result,
    {
      sp <- scenarios[[job_grid$scenario_id]]
      key <- paste(job_grid$scenario_id, job_grid$dgp_name, sep = "|")
      truth <- truth_lookup[[key]]
      if (is.null(truth)) {
        data.table(
          scenario_id = job_grid$scenario_id,
          dgp_name    = job_grid$dgp_name,
          rep_id      = job_grid$rep_id,
          estimator   = job_grid$estimator,
          treatment   = NA_character_, horizon = NA_integer_,
          metric = NA_character_, value = NA_real_,
          status = "missing_truth", elapsed_s = 0,
          message = sprintf("No truth for key %s", key)
        )
      } else {
        run_one_replication(
          scenario          = sp,
          dgp_name          = job_grid$dgp_name,
          rep_id            = job_grid$rep_id,
          estimator         = job_grid$estimator,
          truth_by_strategy = truth
        )
      }
    },
    pattern   = map(job_grid),
    iteration = "list"
  ),

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Assembly: all rep-level scores into one tidy parquet artefact.
  # Reports read from this target (via tar_read) or from the parquet
  # directly (for external tools like Python/Julia).
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  tar_target(
    results_all,
    data.table::rbindlist(one_result, use.names = TRUE, fill = TRUE)
  ),

  tar_target(
    results_parquet,
    {
      dir.create("store", showWarnings = FALSE, recursive = TRUE)
      path <- "store/results.parquet"
      arrow::write_parquet(results_all, path)
      path
    },
    format = "file"
  ),

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Pipeline-level diagnostics. Small, always written, cheap to compute.
  # Useful for a pre-paper sanity check: "did the run actually finish?"
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  tar_target(
    pipeline_health,
    {
      status_counts <- results_all[
        !duplicated(results_all, by = c("scenario_id", "dgp_name",
                                        "rep_id", "estimator")),
        .N, by = .(scenario_id, estimator, status)
      ]
      setorder(status_counts, scenario_id, estimator, status)
      status_counts[]
    }
  )

)
