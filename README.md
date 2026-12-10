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

This example checks a published count for British Columbia. The CSV contains
regional estimates and approximate standard errors in people.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
path <- tempfile(fileext = ".csv")
download.file("https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/regional-estimates.csv",
              path, quiet = TRUE)
print(audit_table(path, 2719800, 29566.87, radius = 0.6))
'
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
```

At `radius = 0.6`, regional errors can explain up to 36% of the benchmark's sampling variance.
The adopted interval is 10.54% narrower than the direct sum.
The variance reduction bound applies to updates that know the covariance.

## More commands

| Task | Command | Guide |
| --- | --- | --- |
| Download the example CSV | `curl -fL -o regional-estimates.csv` | [Get the CSV](docs/results.md#compare-two-overlap-bounds) |
| Compare two overlap bounds | `Rscript --vanilla -e` with `audit_table()` at `radius = 0.6` and `radius = 1` | [Compare the intervals](docs/results.md#compare-two-overlap-bounds) |
| Look up the CSV format | `?audit_table` | [Prepare the input](docs/results.md#prepare-a-csv-and-print-diagnostics) |
| Print the calculation details | `print(result, details = TRUE)` | [Print diagnostics](docs/results.md#prepare-a-csv-and-print-diagnostics) |
| Export a row from published ACS margins | `moe_to_se()`, `audit_row(x, units = "people")`, `write.csv(..., row.names = FALSE)` | [Export the ACS audit](docs/results.md#audit-published-acs-margins) |
| Use a regional model with a prior | `cchs_example()`, `fit_local()`, `robust_interval(..., radius = 0.95)` | [Fit the model](docs/results.md#use-a-regional-model-with-a-prior) |
| Estimate overlap from matched survey replicates | `?replicate_covariance` | [Use survey replicates](docs/results.md#check-overlap-with-survey-replicates) |
| Explore the precomputed scenarios | Open `docs/index.html` | [Open the chart](docs/results.md#explore-the-precomputed-scenarios) |
| Get a source checkout | `git clone https://github.com/ByronLi0207/benchmarkaudit.git`, then `cd benchmarkaudit` | [Get the source](docs/results.md#run-the-package-tests) |
| Run source and package checks | `make test check` or `make check` | [Run the tests](docs/results.md#run-the-package-tests) |
| Check the chart data | `make verify-demo` or `node tools/verify-demo.cjs` | [Check the chart](docs/results.md#check-the-chart) |
| Check the chart layout in Chrome | `make browser-check` or `node tools/test-chart.cjs` | [Check the chart](docs/results.md#check-the-chart) |
| Run both chart checks | `make verify-demo browser-check` | [Check the chart](docs/results.md#check-the-chart) |
| Recompute the study | `make validation` | [Recompute the results](docs/results.md#recompute-the-study) |

## Input format

- Use a data frame or a UTF-8 CSV with one row per region.
- Supply `estimate` and either `se` or `moe`. If you supply both, the package uses `se`.
- Use the same units, population and period for the benchmark and regions.
- Check that the regions form a partition of the total. Supply a positive benchmark standard error.
- For ordinary 90% ACS count margins, divide by 1.645 to get the standard error. [ACS technical documentation](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=3)

## Assumptions and limits

- The CSV calculation uses a Gaussian sampling model with zero covariance between regions.
- The CSV intervals cover a fixed true total. The calculation uses no prior.
- The calculation handles one benchmark at a time and treats the error scales as known.
- With marginal standard errors alone, use `radius = 1` for the full-range comparison.
- With a prior, coverage averages over the stated prior and sampling errors. It can vary at particular true totals.

[Choosing a bound and interpreting the results](docs/results.md) · [Method](paper/method.md)

## Tests

Run `make test check` from a source checkout with `make`, `uv` and R 4.5.2.

The package uses the [MIT license](LICENSE). The examples use Statistics Canada's
*Health characteristics, two-year period estimates*, table 13-10-0972-01, under the
Statistics Canada Open Licence, and public U.S. Census Bureau ACS B17001 variance
replicate estimates. [Survey sources and terms](inst/extdata/README.md)

Developed with AI coding assistants under the author's direction.
