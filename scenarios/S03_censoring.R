# =====================================================================
# scenarios/S03_censoring.R
#
# Replaces Validation_under_censoring.Rmd. Three censoring regimes.
# Requires special handling: truth must be computed censoring-free
# (counterfactual CIF) even though observed data has censoring. The
# pipeline handles this via censoring_type in scenario config.
# =====================================================================

# We emit THREE separate sub-scenarios rather than one with a list,
# because censoring_type is scalar in simulate_data_competing_risk().
# Each sub-scenario is a single tar_target.

scenario <- list(
  id          = "S03_censoring_none",
  description = "Censoring-free baseline (benchmark against S03a/S03b).",
  tags        = c("paper1", "censoring"),

  N           = 5000L,
  K           = 30L,
  n_reps      = 200L,

  censoring_type = "none",   # << key field

  dgp_params_list = list(
    default = CCWTargetTrial::dgp_params_default
  ),

  treatment_paths = list(
    AlwaysTreat = rep(1L, 30L),
    NeverTreat  = rep(0L, 30L)
  ),
  ref_strategy = "NeverTreat",

  eval_horizons = c(10L, 20L, 30L),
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

# NOTE: Create parallel files scenarios/S03b_censoring_noninformative.R
# and scenarios/S03c_censoring_informative.R by copying this one and
# changing id + censoring_type. Kept separate to keep the grid flat.
