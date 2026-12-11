# Does the Texas uninsured count add information to the county sum?

A state health analyst needs a count of Texans under 65 without health insurance.
Can the published state count improve on the sum of the county counts?

The U.S. Census Bureau's 2024 Small Area Health Insurance Estimates (SAHIE)
release gives model-based counts and 90% margins of error. Downloaded 2026-12-10.
The data are released under CC0 1.0. [Release](https://www.census.gov/data/datasets/time-series/demo/sahie/estimates-acs.html) · [License metadata](https://api.census.gov/data/timeseries/healthins/sahie.json)

## Prepare the input

From the root of a local checkout, compare the state count in the first data
row with the sum of the county counts in the prepared CSV.

```sh
awk -F, 'NR==2{print $2} NR>2{s+=$2} END{print s}' examples/sahie-texas.csv
```

```text
5024269
5024269
```

Start in an empty folder. Keep the Texas state row and all 254 county rows for
the under-65 group, across all incomes, races, and both sexes. The `NUI` and
`nui_moe` fields are in people. The archive says a zero margin means less than
one person. The CSV keeps the published values. [Prepared CSV](../examples/sahie-texas.csv)

```sh
curl -fL -o sahie-2024-csv.zip https://www2.census.gov/programs-surveys/sahie/datasets/time-series/estimates-acs/sahie-2024-csv.zip
unzip -p sahie-2024-csv.zip | awk -F, 'BEGIN {print "area,estimate,moe"}
$1 == 2024 && $3 == 48 && ($5 == 40 || $5 == 50) &&
  $6 == 0 && $7 == 0 && $8 == 0 && $9 == 0 {
  printf "%s,%d,%d\n", $3 $4, $12, $13
}' > sahie-texas.csv
```

## Run the comparison

[Install the package](../README.md#install). Use the full overlap range because
the release gives separate margins, with no joint covariance in the CSV.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
x <- read.csv("sahie-texas.csv", colClasses = c(area = "character"))
state <- x$area == "48000"
cat("Published state estimate", x$estimate[state], "people\n")
print(audit_table(x[!state, ], x$estimate[state], moe_to_se(x$moe[state]), radius = 1))
'
```

```text
Published state estimate 5024269 people
The regional sum equals the benchmark estimate. Check for prior benchmarking.
At overlap radius 1, the model selects the direct total.
The adopted interval has the same width as the direct interval.
See ?replicate_covariance to assess overlap from matched survey replicates.

95% confidence intervals in input units
                  lower   upper    width
Direct total    4970814 5077724 106909.2
Benchmark alone 4944766 5103772 159006.0
Adopted         4970814 5077724 106909.2

With known covariance, the lower bound on variance reduction is 0% of the direct variance.
```

Here, the direct total is the sum of the county estimates. It equals the
published state count, so the report describes the model's choice and asks
you to check whether the county estimates were adjusted to match that count.
The narrower county interval assumes zero county-to-county error covariance.
Census scales county counts to the simulated state count in each model draw.
The CSV cannot recover that joint uncertainty. Use the published state margin
for the statewide count. [SAHIE methodology, section 7.2](https://www2.census.gov/programs-surveys/sahie/technical-documentation/methodology/2008-2024-methods/sahie-tech-2010-to-2024.pdf#page=20)

## Record the design checks

Pass the design notes to `print()` and `audit_row()` to carry the review
status with the model's choice.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
x <- read.csv("sahie-texas.csv", colClasses = c(area = "character"))
state <- x$area == "48000"
result <- audit_table(x[!state, ], x$estimate[state], moe_to_se(x$moe[state]), radius = 1)
design <- list(county_calibrated = "yes",
               county_error_assumption = "unknown",
               county_error_basis = "The release gives marginal errors. See SAHIE methodology section 7.2.")
print(result, design = design)
'
```

The first line now reads as follows.

```text
At overlap radius 1, the model selects the direct total. Review needed. Use the published design variance for calibrated county estimates. Check the county error covariance.
```
