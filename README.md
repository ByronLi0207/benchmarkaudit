# Benchmark Overlap Audit

Benchmark Overlap Audit measures what a noisy aggregate adds when its sampling errors overlap with regional estimates. In the default survey-scale example, assuming independence claims **48.23%** less posterior variance, while the smallest gain with known covariance is **2.07%** over the stated budget. Reproduce the results and open the explorer to compare coverage, interval width, and the benchmark weight you can use when only an overlap budget is known.

![Analytic coverage for the provincial total drops under independence as overlap rises. At the selected budget, the claimed variance gain is 48.23% and the minimum with known covariance is 2.07%.](validation/hero.svg)

## Run the example

From the repository root with the versions in [runtime.lock](runtime.lock), run:

~~~sh
make all
~~~

Then open [docs/index.html](docs/index.html) in a browser. The explorer runs from local files or any static host. Select the provincial total or the largest region, compare covariance directions, and move the overlap slider. The upper bound on the explained fraction of benchmark sampling-error variance is r², displayed separately from the nominal interval coverage. The first comparison is conditional on a direction, and the variance floor ranges over the entire budget.

The R implementation has no third-party packages. The reproduction command runs the tests, regenerates the figures and validation tables, and checks the browser data against the R analysis. It uses the frozen public extracts offline. [Validation output](validation/) · [Data extraction](data-raw/README.md)

### Call the R functions

~~~r
source("R/benchmarkaudit.R")
source("analysis/designs.R")

example <- read_cchs()
fit <- local_fit(example)
target <- example$targets$total$vector

audit <- benchmark_audit(fit, example$w, example$s, target, radius = 0.95)
interval <- robust_interval(fit, example$z, example$w, example$s, target, radius = 0.95)

audit[c("independent_gain", "guaranteed_gain", "zero_gain_radius")]
interval[c("lower", "upper", "benchmark_weight")]
~~~

The example's input and returned count scales are thousands of people. For other inputs, use `fit_local(y, prior_mean, prior_cov, design_cov)` with symmetric positive-definite covariance matrices in consistent units. Supply the aggregate weights, its sampling standard error, and any nonzero linear target. If the cross-covariance is known, use `update_benchmark()` to obtain the joint posterior. [Function reference](man/benchmarkaudit.Rd)

To check or install the source package from a Git checkout, run `make check` or `make install`. The build stages the standard package metadata using the maintainer contact from the project's Git authorship record. A source archive without Git metadata can supply a contact through `PACKAGE_MAINTAINER` for that optional build. Package files are staged under the ignored build directory, and installation uses its local library. The offline example and check-free source calls require no maintainer metadata.

## What overlap changes

Write the local estimates as $y=\theta+e$ and the benchmark as $b=w^\top\theta+e_b$, with $D=\operatorname{Var}(e)=LL^\top$, $s^2=\operatorname{Var}(e_b)$, and $c=\operatorname{Cov}(e,e_b)$. Let $x=L^{-1}c/s$. A bound $r$ on $\lVert x\rVert$ defines the allowed sampling cross-covariances. The default $r=0.95$ permits an explained fraction up to **90.25%**. It is a sensitivity setting for this release. [Frontier inputs and results](validation/frontier.csv)

Given a particular $c$, remove $c^\top D^{-1}y$ from the benchmark and let $h=w-D^{-1}c$. If $V$ is the regional posterior covariance, the absolute variance reduction for $t^\top\theta$ is

$$
\Delta_t(c)=\frac{(t^\top Vh)^2}{h^\top Vh+s^2(1-\lVert x\rVert^2)}.
$$

Dividing by $t^\top Vt$ expresses the gain relative to the regional-only posterior. Projecting onto $t^\top Vh=0$ gives the first possible zero-gain radius $r_*=\lvert t^\top Vw\rvert/(s\lVert L^{-1}Vt\rVert)$ and its attaining covariance. The package solves a small convex trust-region problem within a scalar search to find the full sharp floor. An exact duplicate leaves the estimate and posterior covariance unchanged. A unit-radius benchmark can instead supply a noiseless linear observation when $h\neq 0$. [Derivation and boundary cases](paper/method.md) · [Attaining covariances](validation/witnesses.csv)

The operational interval uses a fixed affine correction $t^\top m+\lambda(b-w^\top m)$, where $m$ is the regional posterior mean. It chooses $\lambda$ to minimize the worst prediction-error variance over the budget within this family. Its Gaussian half-width follows from that variance. The minimax weight can be zero, and the threshold for zero weight equals the first radius where the known-covariance gain can vanish. Its coverage guarantee averages over the fixed Gaussian distribution of $\theta$ as well as sampling errors. [Minimax proof and fixed-truth coverage formula](paper/method.md#an-interval-using-the-overlap-budget)

## What reproduced

### Canadian release scales

The published community-belonging count for adults in British Columbia and the sum of its published health service delivery area counts differ by **200 people**, within the count-rounding tolerance. Bootstrap interval widths supply approximate marginal sampling standard errors. The scenario sweeps overlap and covariance direction so the provincial margin does not have to identify either one. [Published margin reconciliation](validation/published_margins.csv) · [Statistics Canada table](https://doi.org/10.25318/1310097201-eng)

At the default radius and cancellation direction, the aggregate comparison uses **50,000** matched draws. Full interval widths are in people. Monte Carlo standard errors are in percentage points.

| Method | Analytic coverage | Simulated coverage | MCSE | Full width |
| --- | ---: | ---: | ---: | ---: |
| Regional direct estimates | 95.00% | 94.85% | 0.10 | 115,849 |
| Regional model | 95.00% | 94.95% | 0.10 | 111,870 |
| Assume independence | 84.30% | 84.15% | 0.16 | 80,491 |
| Known covariance | 95.00% | 94.92% | 0.10 | 110,690 |
| Budget-only interval | 95.00% | 94.93% | 0.10 | 111,107 |

The budget-only interval exceeds the independence interval's simulated coverage by **10.78 percentage points**, with paired Monte Carlo SE **0.14 points**. Holding the radius fixed and reversing the covariance direction pushes the independence interval above **99.99%** analytic coverage. For an illustrative requirement of at least **5%** narrower robust intervals, the base aggregate case with $r=0.20$ qualifies with **21.40%** width saved, and the case with $r=0.95$ saves **0.68%**. The sensitivity study also changes the regional sampling correlation and the prior scales. [Simulations and paired error](validation/simulation.csv) · [Decision and sensitivity table](validation/sensitivity.csv) · [Sensitivity figure](validation/sensitivity.svg)

### Matched survey design replicates

The ACS Delaware count and **all 80** matched state replicates equal the county sums. The estimated overlap is **1**. The joint count update returns the regional posterior exactly, even though treating the state estimate as independent claims **49.83%** less aggregate posterior variance. Keeping the cross-covariance fixed while diagonalizing the county covariance makes the implied overlap **0.97154**. At the common budget $r=0.95$, it moves the aggregate variance floor from **2.48%** to **7.42%** and the cancellation radius from **0.999995** to **1.038753**. These changes are consequences of changing the working design covariance. The release also gives a near-duplicate rate example with fixed reference weights and a measured replicate overlap of **0.999999879**. [Design covariance and additivity](validation/acs_design.csv) · [Covariance comparison](validation/acs_design_sensitivity.csv) · [Observed intervals](validation/acs_intervals.csv)

## Validation and scope

The unit tests cover independent block conditioning, the trust-region solution against a two-dimensional search, invalid covariance inputs, exact repeats, near-repeats, and noiseless observations. The study checks the analytic coverage formula against matched simulations and verifies that the reported witness attains the variance floor. A fixed-truth stress case with a large shift in one area gives that area's budget-only interval **81.56%** analytic coverage. This exposes the consequence of applying a prior-predictive guarantee to a fixed atypical target. [Numerical checks](validation/checks.txt) · [Fixed-truth results](validation/conditional_stress.csv) · [Explorer parity checks](validation/demo_checks.txt)

The calculation uses one linear noisy benchmark, a fixed proper Gaussian prior, and supplied sampling error scales. The Canadian data anchor the marginal scale and the sensitivity analysis varies the dependence. The ACS design covariances are estimated from released replicates and are treated as plug-in inputs. An aggregate rate with changing denominator shares needs a model for the weights. Plug-in variance estimates, biased direct estimates, several benchmarks, and hyperparameter uncertainty can change the conclusions.

## Related methods

Correlated state-space benchmarking and Bayesian methods for uncertain external benchmarks estimate jointly specified models. Survey benchmarking software can propagate same-source benchmark variation using a specified aggregation structure. This audit reports a target-specific cancellation radius, a sharp incremental variance floor, and a budget-only interval for a single area-level Gaussian benchmark. Bounded covariance fusion uses a related uncertainty set and minimax reasoning. The technical note distinguishes its fixed estimator objective from the known-covariance gain floor computed here. [State-space benchmarking](https://doi.org/10.1198/016214506000000591) · [Bayesian benchmarking](https://arxiv.org/abs/2203.12195) · [Survey benchmarking example](https://svylab.com/docs/svy-sae/tutorials/area/benchmarking.html) · [Bounded covariance fusion](https://ieeexplore.ieee.org/document/7302577/)

## Data and licence

Adapted from Statistics Canada, *Health characteristics, two-year period estimates*, Table 13-10-0972-01, 2023/2024. This does not constitute an endorsement by Statistics Canada of this product.

The ACS source is the U.S. Census Bureau's public Variance Replicate Estimate Tables. Data terms and extraction checksums are recorded with the frozen inputs. The software is distributed under the MIT License. [Data provenance](inst/extdata/README.md) · [License](LICENSE) · [Citation](CITATION.cff)
