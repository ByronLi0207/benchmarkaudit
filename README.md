# benchmarkaudit

An R package for one question in small-area estimation: when regional survey estimates are adjusted toward a benchmark total that is itself a noisy estimate, how much precision does the benchmark really add?

The usual calculation treats the benchmark's sampling error as independent of the regional estimates. Often they come from overlapping samples, so the errors are correlated and the gain is smaller. benchmarkaudit computes the gain under independence, the smallest gain over all cross-covariances up to a stated overlap, and an interval for the target that stays valid across that whole range.

## Install

```r
# install.packages("remotes")
remotes::install_github("ByronLi0207/benchmarkaudit")
```

Base R only.

## Use

The built-in example has the 16 health service delivery areas of British Columbia and a provincial benchmark. Counts are in thousands of people.

```r
library(benchmarkaudit)

example <- cchs_example()
fit <- fit_local(example$y, example$prior_mean, example$prior_cov, example$D)
target <- example$targets$total$vector          # the provincial total

audit <- benchmark_audit(fit, example$w, example$s, target, radius = 0.95)
round(unlist(audit[c("independent_gain", "guaranteed_gain", "zero_gain_radius")]), 4)
#> independent_gain  guaranteed_gain zero_gain_radius
#>           0.4823           0.0207           0.9979

interval <- robust_interval(fit, example$z, example$w, example$s, target, radius = 0.95)
round(unlist(interval[c("lower", "upper", "benchmark_weight")]), 2)
#>            lower            upper benchmark_weight
#>          2668.18          2779.29             0.28
```

If the errors were independent, the benchmark would cut the posterior variance of the total by 48%. With an overlap bound of 0.95, only a 2% cut is guaranteed. The interval is the one that holds over that whole range.

For your own data:

| Function | Input | Output |
| --- | --- | --- |
| `fit_local(y, prior_mean, prior_cov, design_cov)` | regional estimates, a prior for the regional values, the sampling covariance of the estimates | the fit before benchmarking |
| `benchmark_audit(fit, w, s, target, radius)` | benchmark weights `w`, its standard error `s`, the linear target, the overlap bound | the gain under independence and the guaranteed gain |
| `robust_interval(fit, z, w, s, target, radius)` | the same plus the benchmark value `z` | an interval valid for every cross-covariance within the bound |
| `update_benchmark(...)` | a known cross-covariance | the ordinary posterior |
| `replicate_covariance(...)` | replicate estimates | an estimated cross-covariance |

`radius` is between 0 and 1. It bounds the multiple correlation between the benchmark's sampling error and the regional sampling errors, so its square is the largest share of the benchmark's sampling variance that the regional errors could explain. Each function has a help page.

## Audit a regional table

`audit_table()` accepts a data frame or a UTF-8 CSV with `estimate` and `se` columns.
It sums the direct estimates, assumes uncorrelated regional sampling errors, and
uses one benchmark for the same total.

Save [regional-estimates.csv](examples/regional-estimates.csv) in your working directory.
The bundled survey counts and standard errors are in people. Run this with the package installed.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
x <- audit_table(commandArgs(TRUE)[1], 2719800, 29566.87, radius = 0.6)
cat(sprintf("Independent gain: %.2f%%\nGuaranteed gain: %.2f%%\n95%% interval: %.0f to %.0f people\n",
            100 * x$audit$independent_gain, 100 * x$audit$guaranteed_gain,
            floor(x$interval$lower), ceiling(x$interval$upper)))
' regional-estimates.csv
```

```text
Independent gain: 49.98%
Guaranteed gain: 19.96%
95% interval: 2667879 to 2771521 people
```

## Limits

- The model is Gaussian and linear, with known covariance matrices.
- One benchmark at a time.
- The overlap bound is an assumption you supply. The package shows how the answer changes with it; it does not estimate it unless you have replicate weights.

The method, the comparisons with other estimators and the validation runs are in [docs/results.md](docs/results.md) and [paper/method.md](paper/method.md). [docs/index.html](docs/index.html) is a page with an overlap slider that runs from a local copy.

## Tests

```sh
make test check
```

MIT license. The example uses published aggregate estimates from Statistics Canada and the US Census Bureau; see [inst/extdata/README.md](inst/extdata/README.md).

Developed with AI coding assistants under the author's direction.
