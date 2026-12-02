# Benchmark Overlap Audit: Precision from a noisy survey benchmark

![Analytic coverage for the regional direct, independence, and budget-only intervals by sampling-error overlap.](validation/hero.png)

<sub>Figure 1. Analytic prior-predictive coverage of nominal 95% intervals for the provincial total along the cancellation direction. The budget-only and regional direct intervals share the 95% analytic line. Markers at overlap 0.95 show simulated coverage.</sub>

Benchmark Overlap Audit is an R package that measures how much precision a noisy survey benchmark adds when it shares sampling errors with regional estimates. In the synthetic overlap scenario (*r* = 0.95) scaled to British Columbia survey margins, the independence model gives a **48.23%** reduction in posterior variance relative to the regional-only model, and the smallest reduction across updates with the true covariance supplied is **2.07%**. Run the example to compare coverage, interval width, and the coefficient on the benchmark when only the overlap budget is known.

## Installation

From a checkout or an extracted archive, install into the project-local R library with R 4.5.2 or later.

~~~sh
make install
~~~

The package uses base R. `make install` builds a source tarball from the standard package metadata. To install directly from a checkout or repository archive, run the following commands.

~~~sh
mkdir -p .build/library
R CMD INSTALL --library=.build/library .
~~~

Load the installed package with `library(benchmarkaudit, lib.loc = ".build/library")`. The package includes the public margins and all functions used in the example below.

## Usage

1. Run `make all` from the repository root to test and reproduce the published tables, figures and explorer data. Use the analysis R version in the runtime lock and have Node.js and `uv` available. On first use, `uv` can provision the pinned interpreter and locked plotting packages. The analysis reads frozen public data. [Runtime lock](runtime.lock) · [Validation index](validation/README.md) · [Data extraction](data-raw/README.md)
2. Open the interactive analysis from a local file or a static host. Select the provincial total or the largest region, compare covariance directions, and move the overlap slider. The display gives the explained share bound $r^2$ and nominal coverage separately. The coverage curve uses the selected direction. The variance floor ranges over the entire budget. [Interactive analysis](docs/index.html)
3. Run this example in R from the repository root.

   ~~~r
   library(benchmarkaudit, lib.loc = ".build/library")

   example <- cchs_example()
   fit <- fit_local(example$y, example$prior_mean, example$prior_cov, example$D)
   target <- example$targets$total$vector

   audit <- benchmark_audit(fit, example$w, example$s, target, radius = 0.95)
   interval <- robust_interval(fit, example$z, example$w, example$s, target, radius = 0.95)
   affine <- full_affine_interval(fit, example$z, example$w, example$s, target, radius = 0.95)

   audit[c("independent_gain", "guaranteed_gain", "zero_gain_radius")]
   interval[c("lower", "upper", "benchmark_weight")]
   affine[c("lower", "upper", "benchmark_weight")]
   ~~~

The input and returned count scales are thousands of people. For other inputs, use `fit_local(y, prior_mean, prior_cov, design_cov)` with symmetric positive-definite covariance matrices in consistent units. Supply the aggregate weights, its sampling standard error, and any nonzero linear target. If the cross-covariance is known, use `update_benchmark()` to obtain the joint posterior. Pass `target` to this update to compute `target_variance` directly when a nearly noiseless benchmark makes the contrast variance smaller than the rounding resolution of the dense covariance matrix. `full_affine_interval()` lets each area coefficient vary and returns the coefficients and a least favorable covariance. [Function reference](man/benchmarkaudit.Rd) · [Full-affine reference](man/full_affine_interval.Rd)

### Choosing the overlap budget

With aligned survey replicates, estimate the joint design covariance and compute the multiple correlation of the benchmark error with the regional errors. Use that estimate as a reference point and compare the interval across a range of budgets, including the physical maximum $r=1$. Sampling uncertainty in the covariance or a latent outside count can change the effective overlap. If an independently modeled residual contributes to the effective benchmark variance, the ratio of the raw sampling SE to the effective SE bounds the effective overlap under that model. The metro example compares these budgets. With marginal standard errors alone, the full range $0\le r\le1$ is feasible without further design assumptions. Any tighter bound needs separate evidence. The coverage calculation conditions on the stated prior, regional design covariance, and benchmark error scale as well as the budget.

With more areas than aligned replicates, the empirical regional covariance is rank deficient. If a regularized working model is appropriate, `replicate_covariance()` can shrink the full joint covariance toward its diagonal. Use the regional block, benchmark cross-covariance and benchmark variance from the same matrix. Shrinkage preserves marginal variances and changes the assumed overlap, including any exact additivity in the raw design. [Replicate covariance help](man/replicate_covariance.Rd) · [Rank-deficiency experiment](validation/review_rank_deficiency.csv)

## Method

Write the local estimates as $y=\theta+e$ and the benchmark as $b=w^\top\theta+e_b$, with $D=\operatorname{Var}(e)=LL^\top$, $s^2=\operatorname{Var}(e_b)$, and $c=\operatorname{Cov}(e,e_b)$. Let $x=L^{-1}c/s$. A bound $r$ on $\lVert x\rVert$ defines the allowed sampling cross-covariances. The default $r=0.95$ permits an explained fraction up to **90.25%**. It is a sensitivity setting for this release. [Frontier inputs and results](validation/frontier.csv)

Given a particular $c$, remove $c^\top D^{-1}y$ from the benchmark and let $h=w-D^{-1}c$. If $V$ is the regional posterior covariance, the absolute variance reduction for $t^\top\theta$ is

$$
\Delta_t(c)=\frac{(t^\top Vh)^2}{h^\top Vh+s^2(1-\lVert x\rVert^2)}.
$$

Dividing by $t^\top Vt$ expresses the gain relative to the regional-only posterior. Projecting onto $t^\top Vh=0$ gives the first possible zero-gain radius $r_*=\lvert t^\top Vw\rvert/(s\lVert L^{-1}Vt\rVert)$ and its attaining covariance. The package solves a small convex trust-region problem within a scalar search to find the full sharp floor. An exact duplicate leaves the estimate and posterior covariance unchanged. A unit-radius benchmark can instead supply a noiseless linear observation when $h\neq 0$. [Derivation and boundary cases](paper/method.md) · [Attaining covariances](validation/witnesses.csv)

The operational interval uses a fixed affine correction $t^\top m+\lambda(b-w^\top m)$, where $m$ is the regional posterior mean. It chooses $\lambda$ to minimize the worst prediction-error variance over the budget within this family. Its Gaussian half-width follows from that variance. The minimax weight can be zero, and the threshold for zero weight equals the first radius where the known-covariance gain can vanish. Its coverage guarantee averages over the fixed Gaussian distribution of $\theta$ as well as sampling errors. [Minimax proof and fixed-truth coverage formula](paper/method.md#an-interval-using-the-overlap-budget)

### Related methods

Correlated state-space benchmarking and Bayesian methods for uncertain external benchmarks estimate jointly specified models. Survey benchmarking software can propagate same-source benchmark variation using a specified aggregation structure. This audit reports a target-specific cancellation radius, a sharp incremental variance floor, and a budget-only interval for a single area-level Gaussian benchmark. Bounded covariance fusion uses a related uncertainty set and minimax reasoning. The technical note distinguishes its fixed estimator objective from the known-covariance gain floor computed here. [State-space benchmarking](https://doi.org/10.1198/016214506000000591) · [Bayesian benchmarking](https://arxiv.org/abs/2203.12195) · [Survey benchmarking example](https://svylab.com/docs/svy-sae/tutorials/area/benchmarking.html) · [Bounded covariance fusion](https://ieeexplore.ieee.org/document/7302577/)

## Validation

### British Columbia survey margins

The published community-belonging count for adults in British Columbia and the sum of its published health service delivery area counts differ by **200 people**, within the count-rounding tolerance. If the areas form a complete partition and each estimate uses the same weights in every replicate, the unrounded provincial count equals the sum and its sampling-error overlap is exactly one. The public margins give approximate marginal standard errors from bootstrap interval widths and leave the joint replicate calculation unobserved. The overlap scenarios use those marginal scales with synthetic dependence. [Published margin reconciliation](validation/published_margins.csv) · [Statistics Canada table](https://doi.org/10.25318/1310097201-eng)

At the default radius and cancellation direction, the aggregate comparison uses **50,000** matched draws. Full interval widths are in people. Monte Carlo standard errors are in percentage points.

| Method | Analytic coverage | Simulated coverage | MCSE | Full width |
| --- | ---: | ---: | ---: | ---: |
| Regional direct estimates | 95.00% | 94.85% | 0.10 | 115,849 |
| Regional model | 95.00% | 94.95% | 0.10 | 111,870 |
| Assume independence | 84.30% | 84.15% | 0.16 | 80,491 |
| Known covariance | 95.00% | 94.92% | 0.10 | 110,690 |
| Budget-only interval | 95.00% | 94.93% | 0.10 | 111,107 |

The budget-only interval exceeds the independence interval's simulated coverage by **10.78 percentage points**, with paired Monte Carlo SE **0.14 points**. Holding the radius fixed and reversing the covariance direction pushes the independence interval above **99.99%** analytic coverage. For an illustrative requirement of at least **5%** narrower budget-only intervals, the base aggregate case with $r=0.20$ qualifies with **21.40%** width saved, and the case with $r=0.95$ saves **0.68%**. The sensitivity study also changes the regional sampling correlation and the prior scales. [Simulations and paired error](validation/simulation.csv) · [Decision and sensitivity table](validation/sensitivity.csv) · [Sensitivity figure](validation/sensitivity.png)

### Matched survey variance replicates

The ACS Delaware count and **all 80** matched state replicates equal the county sums. The estimated overlap is **1**. The joint count update returns the regional posterior exactly. Treating the state estimate as independent gives **49.83%** less aggregate posterior variance. Keeping the cross-covariance fixed while diagonalizing the county covariance makes the implied overlap **0.97154** and raises the modeled standard error of the state-minus-counties sampling error from **0 to 720 people**. The illustrative budget $r=0.95$ excludes both reference overlaps. At this common hypothetical budget the variance floors are **2.48%** and **7.42%** under the replicate and diagonal models. The state rate is exactly recoverable from the county numerators and denominators in each replicate. The near-duplicate rate example with overlap **0.999999879** results from freezing the shares at their published point values. [Design covariance and additivity](validation/acs_design.csv) · [Covariance comparison](validation/acs_design_sensitivity.csv) · [Observed intervals](validation/acs_intervals.csv)

A partial-partition experiment removes Kent County, selected by the smallest published denominator. The state count then adds information relative to the available county inputs, with design overlap **0.912**. The known-covariance update reduces Kent's prior-predictive posterior variance by **98.23%** relative to using the other counties alone. State minus retained counts algebraically recovers the withheld direct count. For the retained counties' combined target, the variance reduction is only **0.022%**. The output records the independently checked full-conditioning results. [Partial-partition check](validation/review_acs_partial.csv)

The separately published Philadelphia metro poverty count provides a nonnested benchmark for all three Delaware counties. The metro shares New Castle County with Delaware and also includes counties outside the state. Across **80** matched replicates, the design overlap is **0.359**. After integrating the outside count under the stated prior, the effective overlap is **0.0146** and the known-covariance gain for Delaware's total is **0.038%**. For the measured-radius interval, reciprocal odd/even splits give analytic coverage of **94.90–95.09%**, and reciprocal first/last halves give **84.35–99.31%**. Training on the first half and evaluating on the last gives about **84.35%** coverage even at $r=1$. These split results probe the effect of the working covariance within one release. [Metro design and gains](validation/review_acs_metro.csv) · [Split-replicate checks](validation/review_acs_metro_calibration.csv)

Allowing independent county-specific effects for the ten outside counties raises the modeled variance gain from the metro total from **0.038% to 0.146%**. With that same county prior, supplying the ten released outside county counts instead of their aggregate gives a **0.434%** gain. The fits use either the metro total or the county components as additional observations. [Outside-prior sensitivity](validation/review_acs_metro_prior.csv) · [County-component comparison](validation/review_acs_metro_components.csv)

In the nonoverlapping **2015–2019** ACS release the same county and metro definitions give measured design overlap **0.414**, compared with **0.359** for **2020–2024**. Transporting only the older overlap budget gives an effective cap of **0.01686** with the newer marginal scales, which contains the newer estimate of **0.01462**. The Delaware-total interval has about **95.00%** analytic prior-predictive coverage under the newer reference covariance and fixed prior. This is one cross-period check of budget transfer. Coverage comes from the model fitted to the newer release. [Transfer results](validation/review_acs_metro_vintage.csv) · [Earlier ACS release](https://www.census.gov/programs-surveys/acs/data/variance-tables.2019.html)

### Estimator comparisons and covariance misspecification

The full-affine comparison can also change the regional coefficients. In the default aggregate scenario it reduces the budget-only interval width from **111,107** to **110,708 people**. With common area-error correlation **0.20**, half the default prior SD, and the default overlap budget, the benchmark-only Bayesian interval saves **31.27%** of regional-model width. The one-coefficient interval saves **24.66%**. The comparison evaluates all methods on matched draws and checks the affine optimizer against a feasible covariance lower bound. [Method comparisons](validation/review_comparisons.csv) · [Optimizer certificates](validation/review_affine_certificates.csv)

With the default aggregate prior and true area-error correlation **0.20**, evaluating the restricted interval fit with diagonal error covariance gives **81.32%** analytic coverage along the specified direction. The coverage guarantee is tied to the covariance family used in the fit. [Covariance stress results](validation/review_covariance_stress.csv)

### Independent refits and comparison at a common coverage target

Independent Gaussian repetitions use the ACS joint covariance or the CCHS synthetic cancellation scenario. Each fit re-estimates the sampling covariance and the prior from separate training draws. Across **800** evaluation fits per scenario, a cushion learned on **400** calibration fits raises CCHS overlap inclusion from **84.1% to 96.0%**. In the ACS same-release experiment, calibrated inclusion is **95.0%** for the raw overlap and **92.1%** for the effective overlap after integrating the outside count. The evaluation uses the generating overlap on each scale. [Radius calibration](validation/review_refit_budgets.csv)

After calibrating widths to a common **95%** target, the CCHS benchmark-only, restricted and regional-only intervals average **113,958**, **115,076** and **116,435 people** in width, respectively. Their analytic evaluation coverage is **94.88–94.93%**. The full-affine minus restricted paired width difference is **16 people** with Monte Carlo SE **18 people**. Its sign varies across calibration cohorts. Holding the fitted procedures fixed and raising the true common area-error correlation to **0.05** lowers analytic coverage to **90.53%** for the restricted rule and **91.24%** for the full-affine rule. The benchmark-only rule retains **94.88%** in this stress, which changes only the covariance of regional sampling errors and their dependence on the benchmark. [Coverage and widths](validation/review_refit_coverage.csv) · [Calibration repetitions](validation/review_refit_calibration_repeats.csv)

In the transfer experiment, the **2015–2019** ACS reference law supplies calibration fits and the **2020–2024** law supplies independent evaluation fits. Calibrated inclusion is **94.4%** for the raw overlap and **93.0%** for the effective overlap. Both calibrated budget-only rules give **94.95%** analytic coverage for Delaware's total with mean widths near **10,121 people**. Comparing methods at common calibration coverage, none of the benchmark methods clears the illustrative **5%** width-saving threshold relative to regional-only in any of four earlier-release cohorts. The survey windows supply the design inputs, and coverage is computed for simulated latent targets and errors. [Transfer budgets](validation/review_refit_budgets.csv) · [Transfer widths and coverage](validation/review_refit_coverage.csv) · [Calibration repetitions](validation/review_refit_calibration_repeats.csv)

### Numerical and coverage checks

The unit tests cover independent block conditioning, the trust-region solution against a two-dimensional search, invalid covariance inputs, exact repeats, near-repeats, and noiseless observations. The study checks the analytic coverage formula against matched simulations and verifies that the reported witness attains the variance floor. A fixed-truth stress case with a large shift in one area gives that area's budget-only interval **81.56%** analytic coverage. The prior-predictive guarantee averages over latent targets and can differ from this fixed-truth coverage. [Numerical checks](validation/checks.txt) · [Fixed-truth results](validation/conditional_stress.csv) · [Explorer parity checks](validation/demo_checks.txt)

Run `make check` for standard R package checks, `make archive-check` for the archive install and check regression, and `make browser-check` for the rendered chart at both viewport sizes. `make verify-demo` checks the published tables and explorer without updating them. `make release-check` rebuilds the tables, explorer data and figures in an isolated directory and compares them byte for byte to the published files. The reference figures use Arial and Georgia. Systems without these faces can render with the fallbacks recorded in the plotting code. For exact image comparisons, use the reference fonts and the locked plotting environment. The [companion figure](validation/cover.png) compares the claimed variance reduction and the known-covariance floor at the default budget.

## Limitations

The calculation uses one linear noisy benchmark, a fixed proper Gaussian prior, and supplied sampling error scales. The Canadian data anchor the marginal scale and the sensitivity analysis varies the dependence. The ACS design covariances are estimated from released replicates and are treated as plug-in inputs. An aggregate rate with changing denominator shares needs a model for the weights. Plug-in variance estimates, biased direct estimates, several benchmarks, and hyperparameter uncertainty can change the conclusions.

## Citation

The citation record gives the package metadata. [CITATION.cff](CITATION.cff)

### Data sources and license

Adapted from Statistics Canada, *Health characteristics, two-year period estimates*, Table 13-10-0972-01, 2023/2024. This does not constitute an endorsement by Statistics Canada of this product.

The ACS source is the U.S. Census Bureau's public Variance Replicate Estimate Tables. Data terms and extraction checksums are recorded with the frozen inputs. The software is distributed under the MIT License. [Data provenance](inst/extdata/README.md) · [License](LICENSE)
