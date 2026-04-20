# =====================================================================
# scenarios/S02_misspecification.R
#
# Replaces Validation_misspecification.Rmd. Four misspecification levels
# applied while all estimators use a linear outcome model.
# =====================================================================

scenario <- list(
  id          = "S02_misspecification",
  description = "Outcome model misspecification: 4 DGPs × 4 estimators.",
  tags        = c("paper1", "paper2"),

  N           = 5000L,
  K           = 30L,
  n_reps      = 200L,

  dgp_params_list = list(
    None     = CCWTargetTrial::dgp_params_default,
    Moderate = CCWTargetTrial::dgp_params_misspecified_moderate,
    Strong   = CCWTargetTrial::dgp_params_misspecified_strong,
    HTE      = CCWTargetTrial::dgp_params_hte
  ),

  treatment_paths = list(
    AlwaysTreat = rep(1L, 30L),
    NeverTreat  = rep(0L, 30L)
  ),
  ref_strategy = "NeverTreat",

  eval_horizons = c(5L, 15L, 30L),
  estimators    = c("ipcw", "tm_AIPW", "seq_AIPW_cp", "TMLE"),

  truth_N          = 50000L,
  n_bootstrap_iter = 100L,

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
    # Deliberately LINEAR outcome model while DGP has interactions / HTE:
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
