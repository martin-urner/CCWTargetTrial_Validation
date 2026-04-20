# =====================================================================
# scenarios/S05_gfoRmula.R
#
# Replaces comparison_gfoRmula.Rmd. gfoRmula has a different API from
# our estimators and cannot be dropped into run_one_replication() as-is.
#
# DESIGN: this scenario defines only CCWTargetTrial estimators. The
# gfoRmula comparator runs in a separate, small dedicated pipeline step
# (see _targets.R target `gform_comparator_results`) that uses the same
# simulated data via a shared seed but a different runner.
#
# Advantage: the main pipeline stays homogeneous; gfoRmula comparison
# is a targeted extension, not a polymorphism in the atomic job runner.
# =====================================================================

scenario <- list(
  id          = "S05_gfoRmula_baseline",
  description = "CCW side of the gfoRmula comparison. See gform_comparator_results target.",
  tags        = c("paper1", "comparator"),

  N           = 5000L,
  K           = 10L,           # shorter horizon — gfoRmula is slow at K=30
  n_reps      = 100L,

  dgp_params_list = list(
    default = CCWTargetTrial::dgp_params_default
  ),

  treatment_paths = list(
    AlwaysTreat = rep(1L, 10L),
    NeverTreat  = rep(0L, 10L)
  ),
  ref_strategy = "NeverTreat",

  eval_horizons = c(5L, 10L),
  estimators    = c("seq_AIPW_cp", "TMLE"),   # head-to-head with gfoRmula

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
    modifiers               = ~ 1,             # marginal only for comparator
    stabilize               = TRUE,
    stabilize_by            = formula(~ L0 + splines::ns(time, df = 3)),
    standardize_weights     = TRUE,
    use_bayesian_bootstrap  = TRUE,
    bComputeModelDiagnostics = FALSE,
    bComputeITE             = FALSE
  )
)
