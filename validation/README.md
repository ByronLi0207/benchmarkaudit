# Reproduction and validation outputs

See the [commands below](#run-the-package-tests) to run tests, check the chart, and reproduce the study. The reference environment is recorded in [runtime.lock](../runtime.lock), and the proper Gaussian prior and sensitivity inputs are defined in [the analysis](../analysis/).

| Output | Contents |
| --- | --- |
| [frontier.csv](frontier.csv) | Overlap grid for each target and covariance direction. Coverage is analytic under the stated prior-predictive Gaussian model. The variance floor minimizes the oracle gain over every feasible covariance within that radius. The lower and upper columns give the executable interval evaluated on the published Canadian margins. |
| [simulation.csv](simulation.csv) | Analytic and simulated coverage, full widths, pointwise binomial Monte Carlo SEs, and paired differences with Monte Carlo SEs. The pair compares each method with the budget-only interval on the same draws. Coverage and its errors are fractions. Widths are in people. |
| [conditional_stress.csv](conditional_stress.csv) | Analytic bias and coverage and a simulation comparison at fixed latent truths. The stress shifts are measured in percentage points of the reference denominator. |
| [sensitivity.csv](sensitivity.csv) and [sensitivity.png](sensitivity.png) | Sensitivity to the common sampling error correlation and the multiplier on the prior standard deviations. The width-based decision threshold is an illustrative rule. |
| [published_margins.csv](published_margins.csv) | Reconciliation of the Canadian release and its components under count rounding. The marginal SE conversion is an approximation. |
| [acs_design.csv](acs_design.csv) | Replicate covariance feasibility and exact additivity diagnostics. A tiny negative eigenvalue at the exact duplicate boundary reflects floating-point arithmetic. |
| [acs_design_sensitivity.csv](acs_design_sensitivity.csv) | Precision comparisons for the released ACS data and hypothetical covariance budgets. The diagonal working model holds the replicate cross-covariance and benchmark SE fixed. The aggregation residual SE is in people for counts and percentage points for rates. The table flags whether each budget includes its reference overlap. |
| [review_acs_partial.csv](review_acs_partial.csv) | ACS partial-partition experiment with one withheld county. The state benchmark is informative relative to the retained data. The two retained-target rows compare the marginalized update with direct full-dimensional conditioning, and the withheld-target row compares full conditioning against the complete county inputs. |
| [review_acs_metro.csv](review_acs_metro.csv) | Published metro benchmark for the three Delaware counties. Includes design overlap, effective overlap after marginalizing the outside count, known-covariance gains and independent full-conditioning errors. |
| [review_acs_metro_calibration.csv](review_acs_metro_calibration.csv) | Measured, outside-residual and unit budgets fitted with the full covariance, alternating replicate columns and contiguous halves. Evaluates prior-predictive Gaussian coverage under the evaluation covariance, using fixed seeds and pointwise Monte Carlo standard errors. |
| [review_acs_metro_prior.csv](review_acs_metro_prior.csv) | Known-covariance gains with one pooled outside count or independent county-specific prior effects. The sampling covariance is shared between these calculations. |
| [review_acs_metro_components.csv](review_acs_metro_components.csv) | Delaware-only, metro-total and outside-county component inputs under the same county prior. Gains and interval widths use the matched sampling covariance. |
| [review_acs_metro_vintage.csv](review_acs_metro_vintage.csv) | Earlier ACS overlap used as a budget for the newer release, with the newer marginal scales and a prior-predictive check under its replicate-based joint covariance. The two ACS collection windows are nonoverlapping. |
| [review_refit_budgets.csv](review_refit_budgets.csv) | Fractions of simulated evaluation fits whose raw or effective budget includes the corresponding generating overlap, with binomial Monte Carlo SEs. The effective radius reflects the fitted prior residual variance of the outside count. |
| [review_refit_coverage.csv](review_refit_coverage.csv) | Regional-only, benchmark-only, restricted and full-affine rules in independently calibrated and evaluated Gaussian models. Widths and coverage are reported before and after targeting common calibration coverage. The threshold applies to fractional width savings against regional-only on the calibration cohort, and evaluation savings are also reported. The CCHS stress holds the fitted procedures fixed and changes the true sampling covariance. |
| [review_refit_calibration_repeats.csv](review_refit_calibration_repeats.csv) | Four independent CCHS calibration cohorts and four from the earlier ACS reference law. Each group uses common held-out fits. Paired width standard errors and budget inclusion rates condition on each calibration cohort. |
| [review_rank_deficiency.csv](review_rank_deficiency.csv) | Synthetic rank-deficient joint design with 81 areas, 80 replicates and an exactly additive benchmark. Compares the modeled overlap, full interval widths and model-based coverage under the raw design across three joint diagonal shrinkage levels. Widths are in synthetic count units. |
| [review_comparisons.csv](review_comparisons.csv) and [review_affine_certificates.csv](review_affine_certificates.csv) | Benchmark-only, restricted and full-affine intervals on matched draws. Certificates compare the fitted worst variance with the error variance of the optimal predictor at a feasible covariance. |
| [review_covariance_stress.csv](review_covariance_stress.csv) and [review_checks.txt](review_checks.txt) | Fixed generating covariance and alternative fits. The checks reproduce the reviewer scenarios with analytic coverage and simulation, and document affine optimizer agreement. |
| [checks.txt](checks.txt) | Direct block Gaussian calculations, analytic coverage and simulations, and checks of the covariance witnesses. |

`make validation` also writes the detailed ACS covariance and interval tables,
whitened direction components, and covariance witnesses in `validation/`.

At each simulated scenario the same latent draws and sampling-innovation draws are reused across methods. They are also reused between scenarios to make comparisons less noisy. The simulation results at separate radii are therefore dependent. Near the coverage endpoints, a zero binomial plug-in MCSE can arise from all simulated observations covering or all missing. Analytic coverage remains available for reference.

The budget-only bound is conditional on the specified covariance family and prior-predictive model. It addresses uncertainty about the cross-covariance at fixed marginal input parameters. The selected-area stress experiment shows how prior mismatch can affect fixed-truth coverage. [Method and assumptions](../paper/method.md) and [Source and attribution](../inst/extdata/README.md)

## Run the package tests

From the [local checkout](../docs/results.md#get-the-source), run the tests and R package checks
with `make`, `uv` and R 4.5.2. The tests use the Python version in `runtime.lock`.
Install `stringi` first if it is missing.

```sh
Rscript --vanilla -e 'if (!requireNamespace("stringi", quietly = TRUE)) install.packages("stringi", repos = "https://cloud.r-project.org")'
make test check
```

### Check the chart

From the checkout, run `make verify-demo` with Node.js 22 or later to compare
the chart data with the validation tables. With Chrome also installed, run
`make browser-check` to check the layout.

### Recompute the study

From the checkout, run `make validation` with R 4.5.2 to regenerate the
tables and chart data. Run `make figures` with `uv` to redraw the sensitivity
figure from those tables. Run `make all` to test, rebuild and verify the study.
[Validation outputs](#reproduction-and-validation-outputs)
