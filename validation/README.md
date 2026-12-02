# Reproduction and validation outputs

Run `make all` from the repository root. The reference environment in [runtime.lock](../runtime.lock) and the frozen aggregate data reproduce the figures, tables, and static explorer data. Run `make validation` to regenerate the tables and explorer data. Run `make figures` to render the PNGs from the validation output with the locked plotting environment. The tests can also run separately with `make test`. The proper Gaussian prior and all sensitivity inputs are defined explicitly in [the analysis](../analysis/).

| Output | Contents |
| --- | --- |
| [frontier.csv](frontier.csv) | Overlap grid for each target and covariance direction. Coverage is analytic under the stated prior-predictive Gaussian model. The variance floor minimizes the oracle gain over every feasible covariance within that radius. The lower and upper columns give the executable interval evaluated on the published Canadian margins. |
| [directions.csv](directions.csv) | Target-specific direction components in lower-Cholesky-whitened coordinates. |
| [witnesses.csv](witnesses.csv) | Covariances attaining the oracle floor and the budget-only worst variance at the simulation anchors, in squared people. The zero-gain witness is unrestricted by the displayed budget and can fall outside it. |
| [simulation.csv](simulation.csv) | Analytic and simulated coverage, full widths, pointwise binomial Monte Carlo SEs, and paired differences with Monte Carlo SEs. The pair compares each method with the budget-only interval on the same draws. Coverage and its errors are fractions. Widths are in people. |
| [conditional_stress.csv](conditional_stress.csv) | Analytic bias and coverage and a simulation comparison at fixed latent truths. The stress shifts are measured in percentage points of the reference denominator. |
| [sensitivity.csv](sensitivity.csv) and [sensitivity.png](sensitivity.png) | Sensitivity to the common sampling error correlation and the multiplier on the prior standard deviations. The width-based decision threshold is an illustrative rule. |
| [published_margins.csv](published_margins.csv) | Reconciliation of the Canadian release and its components under count rounding. The marginal SE conversion is an approximation. |
| [acs_design.csv](acs_design.csv) and [acs_covariance.csv](acs_covariance.csv) | Joint replicate covariance and feasibility diagnostics. Covariances are in squared people for counts and squared percentage points for rates. A tiny negative eigenvalue at the exact duplicate boundary reflects floating-point arithmetic. |
| [acs_intervals.csv](acs_intervals.csv) and [acs_design_sensitivity.csv](acs_design_sensitivity.csv) | Interval and precision comparisons for the released ACS data and known or hypothetical covariance budgets. The diagonal working model holds the replicate cross-covariance and benchmark SE fixed. |
| [checks.txt](checks.txt) and [demo_checks.txt](demo_checks.txt) | Actual block Gaussian and coverage verification, optimizer checks, and full-precision browser data parity. |
| [hero.png](hero.png) | Analytic prior-predictive interval coverage for the provincial total along the cancellation direction. Markers show simulated coverage at the default overlap. |
| [cover.png](cover.png) | Posterior variance reduction under independence and the sharp floor across known-covariance updates at the default budget, both relative to the regional-only posterior. |

At each simulated scenario the same latent draws and sampling-innovation draws are reused across methods. They are also reused between scenarios to make comparisons less noisy. The simulation results at separate radii are therefore dependent. Near the coverage endpoints, a zero binomial plug-in MCSE can arise from all simulated observations covering or all missing. Analytic coverage remains available for reference.

The budget-only bound is conditional on the specified covariance family and prior-predictive model. It addresses uncertainty about the cross-covariance at fixed marginal input parameters. The selected-area stress experiment shows how prior mismatch can affect fixed-truth coverage. [Method and assumptions](../paper/method.md) · [Source and attribution](../inst/extdata/README.md)
