# =====================================================================
# scenarios/S06_near_positivity.R
#
# NEW scenario — this is Paper 1's headline simulation.
#
# Uses dgp_params_weight_unstable (strong persistence a_b1 = 10 +
# strong informative censoring) to drive cumulative IPCW products
# toward O(20-100) at K = 15. Evaluates whether seq_AIPW_cp / TMLE
# maintain calibrated credible intervals where IPCW and tm_AIPW fail.
#
# This is the simulation Paper 1 is built around. Keep the reps count
# high (>= 500) for Paper 1 Table 3; dry_run mode collapses it.
# =====================================================================

scenario <- list(
  id          = "S06_near_positivity",
  description = "Paper 1 headline: weight-unstable DGP at K=15; coverage under near-positivity.",
  tags        = c("paper1", "headline", "osf_registered"),

  N           = 5000L,
  K           = 15L,
  n_reps      = 500L,         # REDUCE IN dry-run — the pipeline does this

  dgp_params_list = list(
    weight_unstable = CCWTargetTrial::dgp_params_weight_unstable
  ),

  treatment_paths = list(
    AlwaysTreat = rep(1L, 15L),
    NeverTreat  = rep(0L, 15L)
  ),
  ref_strategy = "NeverTreat",

  # Focus horizons on late steps where near-positivity bites.
  eval_horizons = c(5L, 10L, 12L, 14L, 15L),

  estimators = c("ipcw", "tm_AIPW", "seq_AIPW_cp", "TMLE"),

  truth_N          = 100000L,  # larger N_truth — tight MCSE needed at K=15 tail
  n_bootstrap_iter = 200L,     # more BB iterations for reliable CrI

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
    # sqrt_n trimming off — we want to see the raw behaviour of each estimator.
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
