# benchmarkaudit

This R package helps survey analysts decide whether a published total can make
regional estimates more precise when both may use some of the same sample.

## Install

Use R 4.1 or later. The installer also installs `stringi` if needed.

```r
install.packages("remotes", repos = "https://cloud.r-project.org")
remotes::install_github("ByronLi0207/benchmarkaudit")
```

If the GitHub API is rate limited, install from the source archive.

```r
remotes::install_url("https://github.com/ByronLi0207/benchmarkaudit/archive/refs/heads/main.tar.gz")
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
At `radius = 1`, the adopted interval is the direct interval, about 115,849 people wide.
The variance reduction bound applies to updates that know the covariance.

## More commands

Install the package for the R examples. The chart uses a local checkout.

| Task | Command or guide |
| --- | --- |
| Download the example CSV | `curl -fL -o regional-example.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/regional-estimates.csv` |
| Compare two overlap bounds | [Compare the intervals](docs/results.md#compare-two-overlap-bounds) |
| Look up the CSV format or print details | Download `regional-example.csv` with the first command, then [print diagnostics](docs/results.md#prepare-a-csv-and-print-diagnostics). |
| Export a row from published ACS margins | [Export the ACS example](docs/results.md#audit-published-acs-margins) using the installed package data. |
| Review a monthly health release | [Export a grouped review with design notes](docs/results.md#review-a-monthly-health-table) |
| Prepare a monthly table for publication | [Download the inputs and export a release table](docs/results.md#prepare-a-monthly-table-for-publication) |
| Compare county and state health insurance counts | Download the release and prepare `sahie-texas.csv` in the [Texas uninsured count case](docs/case-sahie-texas.md). |
| Use a regional model with a prior | [Fit the model](docs/results.md#use-a-regional-model-with-a-prior) using the installed package data. |
| Estimate overlap from matched survey replicates | [Compute overlap from the covariance](docs/results.md#check-overlap-with-survey-replicates) using the installed package data. |
| Explore the precomputed scenarios | [Open the chart from a local checkout](docs/results.md#explore-the-precomputed-scenarios) |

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

[Run the package tests, check the chart, or reproduce the study](docs/results.md#run-the-package-tests).

The package uses the [MIT license](LICENSE). The examples use Statistics Canada's
*Health characteristics, two-year period estimates*, table 13-10-0972-01, under the
Statistics Canada Open Licence, and public U.S. Census Bureau ACS B17001 variance
replicate estimates. [Survey sources and terms](inst/extdata/README.md)

Developed with AI coding assistants under the author's direction.
