# benchmarkaudit

This R package helps survey analysts decide whether a published total can make
regional estimates more precise when both may use some of the same sample.

[Open the overlap demo](https://byronli0207.github.io/benchmarkaudit/).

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

The overlap bound `radius` ranges from 0 to 1. It limits how much sampling
error the regional estimates can share with the published total. Its square is
the largest share of the total's sampling variance that the regional errors
could explain.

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

If you only have a standard error for each estimate, use `radius = 1` to allow
the full range of overlap. A smaller bound needs evidence from the survey design.

## More commands

Run these from the root of a clone after installing the package.

| Task | Command |
| --- | --- |
| [Compare overlap bounds](docs/results.md#compare-two-overlap-bounds) | `Rscript --vanilla -e 'library(benchmarkaudit); print(audit_table("examples/regional-estimates.csv", 2719800, 29566.87, radius = 1))'` |
| [Print CSV diagnostics](docs/results.md#prepare-a-csv-and-print-diagnostics) | `Rscript --vanilla -e 'library(benchmarkaudit); print(audit_table("examples/regional-estimates.csv", 2719800, 29566.87, radius = 0.6), details = TRUE)'` |
| [Review a monthly table](docs/results.md#review-a-monthly-health-table) | `Rscript --vanilla examples/review-month.R examples/health-counties.csv examples/health-states.csv review.csv` |
| [Prepare a release table](docs/results.md#prepare-a-monthly-table-for-publication) | `Rscript --vanilla examples/review-month.R examples/release-counties.csv examples/release-states.csv examples/release-sources.csv pub.csv` |
| [Export an ACS audit](docs/results.md#audit-published-acs-margins) | Run the R snippet in the linked section; it reads the ACS table shipped with the package. |
| [Check survey overlap](docs/results.md#check-overlap-with-survey-replicates) | `Rscript --vanilla -e 'example("replicate_covariance", "benchmarkaudit")'` |
| [Texas uninsured count case](docs/case-sahie-texas.md#prepare-the-input) | `Rscript --vanilla -e 'library(benchmarkaudit); x <- read.csv("examples/sahie-texas.csv", colClasses = c(area = "character")); s <- x$area == "48000"; print(audit_table(x[!s, ], x$estimate[s], moe_to_se(x$moe[s]), radius = 1))'` |

The [usage guide](docs/results.md) gives the full commands, outputs, and model assumptions.
See the [release export](docs/results.md#prepare-a-monthly-table-for-publication) for a Markdown handoff with [review steps and evidence](docs/results.md#hand-off-review-steps-and-evidence) and a [source choices sheet with signoff](docs/results.md#fill-in-source-choices-and-record-signoff), or [check a monthly release with ACS replicates](docs/results.md#check-a-monthly-release-with-acs-replicates).

## Tests

[Run the package tests, check the chart, or reproduce the study](validation/README.md#run-the-package-tests).

The package uses the [MIT license](LICENSE). The examples use Statistics Canada's
*Health characteristics, two-year period estimates*, table 13-10-0972-01, under the
Statistics Canada Open Licence, and public U.S. Census Bureau ACS B17001 variance
replicate estimates. [Survey sources and terms](inst/extdata/README.md)

Developed with AI coding assistants under the author's direction.
