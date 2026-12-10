# benchmarkaudit

This R package helps survey analysts decide whether a published total can make
regional estimates more precise when both may use some of the same sample.

## Install

Use R 4.1 or later. The installed package needs no additional R packages.

```r
install.packages("remotes", repos = "https://cloud.r-project.org")
remotes::install_github("ByronLi0207/benchmarkaudit")
```

## Check a regional total from a CSV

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

Use a data frame or a UTF-8 CSV with `estimate` and `se` or `moe`. Use the same
units, population and period for the benchmark and regions, and check that the
regions form a partition of the total. For ordinary
ACS counts with a 90% margin of error, divide that margin by 1.645 to get the
standard error. [ACS technical documentation](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=3)

Use `?audit_table` for CSV formatting and model assumptions. For diagnostics,
use `print(result, details = TRUE)`.

## Audit published ACS margins

Run from the cloned repository root. This example uses 90% margins for
Delaware poverty counts from 2020–2024 ACS B17001 and assumes zero county
covariance. The state count equals the county sum in all 80 matched replicates.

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

For matched survey replicates, use `?replicate_covariance` to estimate the
joint sampling covariance. The calculation handles one benchmark at a time.
[Choosing a bound and interpreting the results](docs/results.md) · [Method](paper/method.md)

Open `docs/index.html` in a browser from a source checkout to explore the precomputed scenarios.

## Tests

Run from a source checkout with `make`, `uv` and R 4.5.2. The test target uses
`uv` to run the Python version in `runtime.lock`.

```sh
git clone https://github.com/ByronLi0207/benchmarkaudit.git
cd benchmarkaudit
make test check
```

With Node.js 22 or later and Chrome, run `make verify-demo browser-check`.
`make verify-demo` exits nonzero on a version or data mismatch.

```text
node tools/verify-demo.cjs
Chart data matches the validation tables. See validation/README.md for sources.
node tools/test-chart.cjs
1280px: chart, slider endpoints, and labels are usable in both views.
390px: chart, slider endpoints, and labels are usable in both views.
320px: chart, slider endpoints, and labels are usable in both views.
```

The package uses the [MIT license](LICENSE). The examples use Statistics Canada's
*Health characteristics, two-year period estimates*, table 13-10-0972-01, under the
Statistics Canada Open Licence, and public U.S. Census Bureau ACS B17001 variance
replicate estimates. [Survey sources and terms](inst/extdata/README.md)

Developed with AI coding assistants under the author's direction.
