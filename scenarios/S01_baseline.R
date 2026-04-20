# =====================================================================
# scenarios/S01_baseline.R
#
# Replaces Validation.Rmd. Single-DGP, N sweep, four estimators.
# Primary output: bias/coverage curves and final-horizon RMSE table.
# =====================================================================

scenario <- list(
  id          = "S01_baseline",
  description = "Baseline validation: package-default DGP, 3 N levels, 4 estimators.",
  tags        = c("paper1", "paper3"),

  # Per-dataset parameters. N is swept via separate scenarios if you want
  # multiple N's treated as one tar_target (S04 covers the full sweep);
  # keeping a single N here keeps the grid flat.
  N           = 5000L,
  K           = 30L,
  n_reps      = 200L,

  # DGP variants keyed by name. Truth is computed (and cached) for each.
  dgp_params_list = list(
    default = CCWTargetTrial::dgp_params_default
  ),

  treatment_paths = list(
    AlwaysTreat = rep(1L, 30L),
    NeverTreat  = rep(0L, 30L)
  ),
  ref_strategy = "NeverTreat",

  # Horizons at which scoring happens. Mid- and late-horizon matter most
  # because near-positivity bites at large t.
  eval_horizons = c(5L, 10L, 15L, 20L, 25L, 30L),

  estimators = c("ipcw", "tm_AIPW", "seq_AIPW_cp", "TMLE"),

  truth_N          = 50000L,
  n_bootstrap_iter = 100L,

  # Invariant arguments to do_CCW_target_trial (overridden per-rep with
  # DT, estimator, n.iterations, seedVal in run_one_replication()).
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
