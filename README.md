# CCWTargetTrial simulation pipeline

A `{targets}`-based pipeline that replaces the five independent `Validation*.Rmd`
files with a single, cached, reproducible workflow. Every scenario is an R
script in `scenarios/`; every result is persisted to `store/results.parquet`;
every paper/figure reads from the store.

## Layout

```
simulations/
├── _targets.R                  # pipeline definition (single entry point)
├── R/
│   ├── estimator_registry.R    # canonical estimator names (fixes "tlme"/"tmle")
│   ├── scoring.R               # all metrics — CRPS, interval score, bias, ESS, etc.
│   ├── truth_cache.R           # memoised compute_CIF_truth_fixedA
│   ├── run_one_replication.R   # (scenario, rep, dgp, estimator) -> tidy rows
│   └── load_scenarios.R        # source scenarios/*.R and normalise
├── scenarios/
│   ├── S01_baseline.R          # replaces Validation.Rmd
│   ├── S02_misspecification.R  # replaces Validation_misspecification.Rmd
│   ├── S03_censoring.R         # replaces Validation_under_censoring.Rmd
│   ├── S04_minimum_N.R         # replaces Validation_minimum_sample_size.Rmd
│   ├── S05_gfoRmula.R          # replaces comparison_gfoRmula.Rmd
│   └── S06_near_positivity.R   # NEW — Paper 1 headline simulation
├── reports/                     # qmd that READ from store (no compute)
│   ├── paper1_tables.qmd
│   └── parity_check_against_rmd.qmd
├── config/
│   └── compute.yml              # local vs cluster controller settings
└── store/                       # targets cache + parquet outputs (git-ignored)
```

## Quickstart

```r
# From the simulations/ directory, in a fresh R session:
install.packages(c("targets", "tarchetypes", "crew", "arrow",
                   "memoise", "cachem", "digest", "data.table"))
# Plus the package under test:
# devtools::install("..")    # if CCWTargetTrial is in the parent directory

# Inspect the pipeline
targets::tar_manifest()

# Dry run with one tiny scenario at 2 reps
Sys.setenv(CCW_SIM_DRY_RUN = "1")
targets::tar_make()

# Full run
Sys.unsetenv("CCW_SIM_DRY_RUN")
targets::tar_make()

# Inspect results
res <- targets::tar_read(results_all)
head(res)
```

## Adding a scenario

Create `scenarios/S0X_yourname.R` that defines an object `scenario` following the
spec in `R/load_scenarios.R`. The pipeline picks it up automatically on the next
`tar_make()` — no edits to `_targets.R` needed.

## Migration from Rmd

`reports/parity_check_against_rmd.qmd` runs the new pipeline and the old
Rmd on matched seeds and asserts numerical agreement. Run this once per
scenario conversion; delete the Rmd only after parity is green.

## Compute

`config/compute.yml` toggles between a local multisession controller and
a SLURM/AWS-Batch controller via `{crew.cluster}`. Default is local.

## Conventions

- **Estimator names**: always canonical (`"ipcw"`, `"tm_AIPW"`, `"seq_AIPW_cp"`,
  `"TMLE"`). `R/estimator_registry.R` is the single source of truth.
- **Seeds**: derived deterministically from `(scenario_id, dgp_name, rep_id,
  estimator)` via `digest::digest2int`. No global `seed_base` drift.
- **Result shape**: one row per `(scenario, dgp, rep, estimator, treatment,
  horizon, metric)`. Long format. Parquet on disk.
- **Dry-run mode**: `CCW_SIM_DRY_RUN=1` caps each scenario to 2 reps, one DGP,
  one estimator. CI-friendly (~1 min total).
