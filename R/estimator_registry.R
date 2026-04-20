# =====================================================================
# R/estimator_registry.R
#
# Single source of truth for estimator names. The CCWTargetTrial package
# accepts several aliases ("tmle", "TMLE", "tlme" is a known typo in some
# validation Rmds, etc.); we normalise everything to canonical names here.
#
# Canonical names match .estimator_aliases in do_CCW_target_trial.R:
#   "ipcw", "tm_AIPW", "seq_AIPW_cp", "TMLE"
# =====================================================================

.CCW_ESTIMATOR_REGISTRY <- c(
  ipcw         = "ipcw",
  IPCW         = "ipcw",
  tm_AIPW      = "tm_AIPW",
  tm_aipw      = "tm_AIPW",
  tmAIPW       = "tm_AIPW",
  seq_AIPW_cp  = "seq_AIPW_cp",
  seq_aipw_cp  = "seq_AIPW_cp",
  TMLE         = "TMLE",
  tmle         = "TMLE",
  tlme         = "TMLE"       # accept the historical typo, warn
)

#' Normalise an estimator label to its canonical form.
#' Fails loudly for unknown strings — no silent coercion.
#' @param x Character vector of estimator names.
#' @return Character vector of canonical names.
ccw_canonical_estimator <- function(x) {
  if (!length(x)) return(character(0))
  bad <- setdiff(x, names(.CCW_ESTIMATOR_REGISTRY))
  if (length(bad)) {
    stop(sprintf(
      "Unknown estimator label(s): %s. Valid: %s",
      paste(sQuote(bad), collapse = ", "),
      paste(sQuote(unique(.CCW_ESTIMATOR_REGISTRY)), collapse = ", ")
    ), call. = FALSE)
  }
  if ("tlme" %in% x) {
    warning("Estimator label 'tlme' is a typo for 'tmle'; normalising to 'TMLE'.",
            call. = FALSE)
  }
  unname(.CCW_ESTIMATOR_REGISTRY[x])
}

#' The canonical set of estimator names.
ccw_all_estimators <- function() {
  unique(unname(.CCW_ESTIMATOR_REGISTRY))
}
