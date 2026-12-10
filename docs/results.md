# Using benchmarkaudit

[Install the package](../README.md#install) before running the R examples.

## Compare two overlap bounds

The example uses British Columbia survey counts and approximate standard errors
in people. The 95% intervals cover a fixed true total under the Gaussian
sampling model. The calculation assumes zero sampling covariance between
regions. No prior is used.

The overlap bound `radius = 0.6` is a sensitivity scenario. It allows the
regional errors to explain up to 36% of the benchmark's sampling variance.
Marginal standard errors alone allow the full range up to `radius = 1`.
Run both settings to see how much the conclusion depends on the bound.

```sh
curl -fL -o regional-estimates.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/regional-estimates.csv
Rscript --vanilla -e '
library(benchmarkaudit)
path <- commandArgs(TRUE)[1]
print(audit_table(path, 2719800, 29566.87, radius = 0.6))
print(audit_table(path, 2719800, 29566.87, radius = 1))
' regional-estimates.csv
```

```text
At overlap radius 0.6, use a weighted total.
The adopted interval is 10.54% narrower than the direct interval.
Check the survey design for evidence supporting this bound (see ?replicate_covariance).

95% confidence intervals in input units
                  lower   upper    width
Direct total    2661676 2777524 115848.9
Benchmark alone 2661850 2777750 115900.0
Adopted         2667879 2771521 103641.2

With known covariance, the lower bound on variance reduction is 19.96% of the direct variance.
At overlap radius 1, use the direct total.
The adopted interval has the same width as the direct interval.
See ?replicate_covariance to assess overlap from matched survey replicates.

95% confidence intervals in input units
                  lower   upper    width
Direct total    2661676 2777524 115848.9
Benchmark alone 2661850 2777750 115900.0
Adopted         2661676 2777524 115848.9

With known covariance, the lower bound on variance reduction is 0% of the direct variance.
```

The width change compares the adopted interval with the direct sum. The
variance reduction bound applies to updates that know the covariance.

## Prepare a CSV and print diagnostics

Use a data frame or a UTF-8 CSV with `estimate` and `se` or `moe`. Use the same
units, population and period for the benchmark and regions, and check that the
regions form a partition of the total. For ordinary
ACS counts with a 90% margin of error, divide that margin by 1.645 to get the
standard error. [ACS technical documentation](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=3)

Use `?audit_table` for CSV formatting and model assumptions. For diagnostics,
use `print(result, details = TRUE)`.

Run this in the directory where you [downloaded the example CSV](#compare-two-overlap-bounds).

```r
library(benchmarkaudit)
result <- audit_table("regional-estimates.csv", 2719800, 29566.87, radius = 0.6)
print(result, details = TRUE)
```

## Audit published ACS margins

For Delaware poverty counts from 2020–2024 ACS B17001, the state count equals
the county sum in the release and in all 80 matched replicates. Both have a
design standard error of 2,561.45 people and a 95% interval 10,040.71 people
wide. The state count adds zero precision under the matched design.

The CSV below demonstrates `audit_row()` with published 90% margins. Its
3.71% width reduction comes from assuming zero covariance between counties.
Run this export from the [source checkout](#run-the-package-tests).

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
acs <- read.csv(system.file("extdata", "acs_b17001.csv", package = "benchmarkaudit"))
state <- subset(acs, level == "state" & measure == "below_poverty")
x <- audit_table("examples/acs-delaware-counties.csv", state$estimate, moe_to_se(state$moe), radius = 1)
write.csv(audit_row(x, units = "people"), stdout(), row.names = FALSE)
'
```

```text
"choice","radius","level","units","direct_lower","direct_upper","direct_width","benchmark_lower","benchmark_upper","benchmark_width","adopted_lower","adopted_upper","adopted_width","width_reduction","variance_reduction_lower_bound"
"benchmark",1,0.95,"people",98604.1706612939,109033.829338706,10429.6586774122,98797.7092933252,108840.290706675,10042.5814133496,98797.7092933252,108840.290706675,10042.5814133496,0.0371131286300749,0.0728488729434373
```

Recompute the matched-design result with the replicate estimates bundled in
the installed package. The ACS variance factor is `4 / 80`.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
a <- subset(read.csv(system.file("extdata", "acs_b17001.csv", package = "benchmarkaudit")),
            measure == "below_poverty")
state <- a$level == "state"
p <- as.matrix(a[sprintf("rep%02d", 1:80)])
point_difference <- a$estimate[state] - sum(a$estimate[!state])
max_replicate_difference <- max(abs(p[state, ] - colSums(p[!state, ])))
V <- replicate_covariance(p - a$estimate, 4 / 80)
D <- V[!state, !state]
cross <- V[!state, state]
benchmark_var <- V[state, state]
se <- sqrt(c(direct = sum(D), benchmark = benchmark_var))
overlap <- sqrt(sum(cross * solve(D, cross)) / benchmark_var)
print(c(point_difference = point_difference, max_replicate_difference = max_replicate_difference))
print(round(rbind(SE = se, width_95 = 2 * qnorm(0.975) * se), 2))
print(c(overlap = overlap))
'
```

[ACS design results](../validation/acs_design.csv)

## Use a regional model with a prior

Use `fit_local()` if you have a regional model with a Gaussian prior and a full
regional sampling covariance matrix. Here the 95% coverage averages over the
stated prior and sampling errors, holding the prior parameters and error
scales fixed. Coverage can vary at particular true totals. The numbers below
are in thousands of people.

```r
library(benchmarkaudit)
x <- cchs_example()
fit <- fit_local(x$y, x$prior_mean, x$prior_cov, x$D)
interval <- robust_interval(fit, x$z, x$w, x$s, x$targets$total$vector, radius = 0.95)
round(unlist(interval[c("lower", "upper", "benchmark_weight")]), 2)
```

```text
           lower            upper benchmark_weight 
         2668.18          2779.29             0.28 
```

## Check overlap with survey replicates

The [matched-replicate example](#audit-published-acs-margins) uses
`replicate_covariance()` to estimate the joint sampling covariance. When the
regional block `D` is positive definite, compute overlap by solving `D` against
the benchmark cross-covariance `cross`. Divide the inner product with `cross`
by the benchmark variance and take the square root. The example gives overlap
1 because the benchmark repeats the regional sum. Use `?replicate_covariance`
for the required inputs and [the method](../paper/method.md) for the formula.

## Choosing an overlap bound

The bound `radius` ranges from 0 to 1. Its square is the largest share of the
benchmark's sampling variance that the regional sampling errors could explain.
With marginal standard errors alone, use 1 as the full-range comparison.
A smaller bound needs evidence about how the estimates were produced.

With aligned survey replicates, estimate the joint sampling covariance and use
the estimated overlap as a reference point for sensitivity analysis. Sampling
uncertainty means the estimate itself is insufficient as an upper bound. If
the regional covariance is rank deficient and you use regularization, use the
regional block, benchmark cross-covariance and benchmark variance from the same
joint matrix. Shrinkage changes the assumed overlap and can change an exact
additivity relationship. [Replicate covariance help](../man/replicate_covariance.Rd) · [Rank-deficiency experiment](../validation/review_rank_deficiency.csv)

## How much narrower is the interval?

In the [CSV example](#compare-two-overlap-bounds), setting
`radius = 0.6` gives an interval about 103,641 people wide, 10.54% narrower
than the direct sum. At `radius = 1` the benchmark gets zero weight and the
width returns to about 115,849 people. These are fixed-total intervals under a
model with uncorrelated regional sampling errors. The published provincial count
and the sum of the regional counts differ by only 200 people, within rounding
tolerance. For an exhaustive partition with common replicate weights, the
unrounded counts would add in every replicate. The public Canadian margins
supply approximate standard errors and leave this relationship unobserved.
[Published counts](../validation/published_margins.csv) · [Statistics Canada table](https://doi.org/10.25318/1310097201-eng)

The prior-based sensitivity study uses synthetic sampling overlap at the same
survey scales. At `radius = 0.20` the budget-only interval for the total is
21.40% narrower than the regional model interval. At `radius = 0.95` it is
0.68% narrower. These width changes depend on the prior and sampling model.
[Width sensitivity table](../validation/sensitivity.csv) · [Sensitivity figure](../validation/sensitivity.png)

## When the calculation can fail

- A benchmark can repeat the regional sum. Check for exact additivity in
  [matched replicates](#audit-published-acs-margins) when available.
- A large overlap bound cannot correct a misspecified regional covariance. In
  one split-replicate fit the nominal 95% interval covered about 84.35% under
  the evaluation covariance even at `radius = 1`. [Metro split-replicate checks](../validation/review_acs_metro_calibration.csv)
- With a prior, coverage averages over the stated distribution of the true
  area values. A fixed-truth stress case with a large shift in one area gives
  that area's interval 81.56% analytic coverage. [Fixed-truth results](../validation/conditional_stress.csv)

The package handles one noisy linear benchmark and treats the supplied error
scales as known. Rates with varying denominator shares may require a model for
the weights. [Derivations and study details](../paper/method.md) · [Validation files](../validation/README.md)

## Explore the precomputed scenarios

Open [`docs/index.html`](index.html) in a browser from a source checkout to explore the precomputed scenarios.

## Run the package tests

Use Git to get the source. Run the tests with `make`, `uv` and R 4.5.2.
The test target uses the Python version in `runtime.lock`.

```sh
git clone https://github.com/ByronLi0207/benchmarkaudit.git
cd benchmarkaudit
make test check
```

Run `make check` for the standard R package checks.

### Check the chart

From the checkout, run `make verify-demo` with Node.js 22 or later to compare
the chart data with the validation tables. With Chrome also installed, run
`make browser-check` to check the layout.

### Recompute the study

From the checkout, run `make validation` with R 4.5.2 to regenerate the
tables and chart data. Run `make figures` with `uv` to redraw the sensitivity
figure from those tables. Run `make all` to test, rebuild and verify the study.
[Validation outputs](../validation/README.md)
