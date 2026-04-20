# =====================================================================
# scenarios/S04_minimum_N.R
#
# Replaces Validation_minimum_sample_size.Rmd. Small-N sweep to identify
# the practical sample-size floor for each estimator.
#
# Note: the pipeline treats N as scenario-level (one N per scenario) for
# grid simplicity. A full sweep is expressed as a set of scenarios
# S04a, S04b, ... — this file is the template for N=500.
# =====================================================================

scenario <- list(
  id          = "S04_minimum_N_500",
  description = "Minimum-N sweep template at N=500. Copy for other N values.",
  tags        = c("paper3", "small_n"),

  N           = 500L,
  K           = 15L,          # reduced from 30 — K=30 at N=50 is degenerate
  n_reps      = 500L,         # more reps at small N because variance is high

  dgp_params_list = list(
    default = CCWTargetTrial::dgp_params_default
  ),

  treatment_paths = list(
    AlwaysTreat = rep(1L, 15L),
    NeverTreat  = rep(0L, 15L)
  ),
  ref_strategy = "NeverTreat",

  eval_horizons = c(5L, 10L, 15L),
  estimators    = c("ipcw", "tm_AIPW", "seq_AIPW_cp", "TMLE"),

  truth_N          = 100000L,   # tighter MCSE for the bias-floor claim
  n_bootstrap_iter = 200L,      # more BB iterations at small N for coverage

  ccw_inputs = list(
    id_name                 = "id",
    time_name               = "time",
    outcome_name            = "Y",
    compevent_name          = "D",
    CriteriaForNonAdherence = list(
      NaturalCourse ~ "",
      NeverTreat    ~ "(A == 1)",
      AlwaysTreat   ~ "(A == 0)"
    ),
    NonAdherenceModel       = formula(~ L + L0 + splines::ns(time, df = 3)),
    CriteriaForEligibility  = "",
    RefIntervention_name    = "NeverTreat",
    outcome_model_structure = ~ L + L0 + splines::ns(time, df = 3),
    trimWeights             = c(lower = NA, upper = 0.99),
    modifiers               = formula(~ L),
    stabilize               = TRUE,
    stabilize_by            = formula(~ L0 + splines::ns(time, df = 3)),
    standardize_weights     = TRUE,
    use_bayesian_bootstrap  = TRUE,
    bComputeModelDiagnostics = FALSE,
    bComputeITE             = FALSE
  )
)
