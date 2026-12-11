# Using benchmarkaudit

[Install the package](../README.md#install) before running the R examples.

Report package bugs through the [GitHub issue tracker](https://github.com/ByronLi0207/benchmarkaudit/issues).

## Download the example CSV

Run these commands in an empty folder. The second command shows the header and
first row.

```sh
curl -fL -o regional-example.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/regional-estimates.csv
head -n 2 regional-example.csv
```

```text
area,estimate,se
East Kootenay,"48,600",1989.83
```

## Compare two overlap bounds

The overlap bound `radius` limits how much sampling error the regional estimates
can share with the published total. The provincial and regional counts come
from the same Canadian Community Health Survey sample. Use `radius = 1` for
this release to allow the full range of overlap. The `radius = 0.6` run
illustrates a tighter bound that would require survey design evidence.
[Download the CSV](#download-the-example-csv)

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
print(audit_table("regional-example.csv", 2719800, 29566.87, radius = 1))
print(audit_table("regional-example.csv", 2719800, 29566.87, radius = 0.6))
'
```

The two reports start with these lines, respectively.

```text
At overlap radius 1, use the direct total.
The adopted interval has the same width as the direct interval.
```

```text
At overlap radius 0.6, use a weighted total.
The adopted interval is 10.54% narrower than the direct interval.
```

The printed report includes modeled interval widths at radii 0, 0.25, 0.5,
0.75, and 1 so you can compare them before choosing an overlap bound. If you
omit `radius`, the main audit uses 1. [Run the four-region example](#prepare-a-csv-and-print-diagnostics)

```sh
Rscript --vanilla -e '?benchmarkaudit::audit_table'
```

This opens the R help page titled “Audit a Benchmark for a Regional Sum.”

## Prepare a CSV and print diagnostics

Download `regional-example.csv` with the [curl command above](#download-the-example-csv)
and run the example in the same folder.

Use a data frame or a UTF-8 CSV with one row per region. Separate CSV fields
with commas and use a decimal point for fractions. Exact headers take priority
over aliases such as `Region`, `Standard error`, `CV %`, and paired `Low CI`
and `High CI` columns. A `CV %` value such as `2.5` or `2.5%` means 2.5% of the
absolute estimate, and a bare `CV` value is a fraction. For symmetric normal
limits, set `ci_level` to the input interval's confidence level if it differs
from 95%. Limits must bracket the estimate and be symmetric at the precision
shown in the CSV. For asymmetric limits, supply the published standard error.
The report names the columns it used and ignores extra columns.

Save this four-region export as `survey-export.csv`.

```csv
Region,Estimate,Standard error,Quality
North,900,10,TRUE
South,1100,20,pass
East,1200,20,FALSE
West,800,40,fail
```

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
print(audit_table("survey-export.csv", 4241, 30))
'
```

The report starts with a period and coverage warning, identifies the input
columns, and prints the widths in input units.

```text
The totals are far apart. Check the period and coverage before choosing a total.
The adopted interval is 40.00% narrower than the direct interval.
See ?replicate_covariance to assess overlap from matched survey replicates.
Input columns: 'Region', 'Estimate', 'Standard error'.
```

```text
Modeled interval width by overlap radius (input units)
 radius    width
   0.00 100.8393
   0.25 110.5941
   0.50 116.8216
   0.75 117.5978
   1.00 117.5978
```

Use the same units, population and period for the benchmark and regions. Check
that the regions form a partition of the total and supply a positive benchmark
standard error. To convert a 90% margin of error to a standard error, use
`moe_to_se(moe)`, which computes `moe / qnorm(0.95)` with a divisor of about
1.644854. The Census Bureau uses the rounded multiplier 1.645 to publish ACS
count margins. [ACS technical documentation](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=3)

Use `?audit_table` for CSV formatting and model assumptions. For diagnostics,
use `print(result, details = TRUE)`.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
result <- audit_table("regional-example.csv", 2719800, 29566.87, radius = 1)
print(result, details = TRUE)
'
```

The installed example also prints diagnostics. It uses counts in thousands of
people from the same survey.

```sh
Rscript --vanilla -e 'example("audit_table", "benchmarkaudit")'
```

Both runs include these lines.

```text
Zero gain is possible at this radius.
The zero_gain_feasible flag applies over the full 0-1 range.
```

### Read a semicolon-separated survey export

Set `csv2 = TRUE` for a semicolon-delimited UTF-8 file with decimal commas.
Omit thousands separators and quote fields containing a semicolon.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
writeLines(c("Region;Estimate;Standard error",
             "North;1700,50;52,50", "South;1425,25;44,25"), "service-zones.csv")
result <- audit_table("service-zones.csv", 3130, 60, level = 0.90, csv2 = TRUE)
print(round(result$comparison[c("Direct total", "Adopted"), "width", drop = FALSE], 2))
'
```

```text
              width
Direct total 225.87
Adopted      197.38
```

### Read a published total from a separate CSV

Pass a one-row benchmark CSV in place of the numeric benchmark and its
standard error. Both CSVs use the same delimiter and column conventions.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
writeLines(c("area,estimate,RSE (%)", "North Ridge,4050,3.2",
             "Lake District,2820,3.8", "West Range,3515,4.1"), "forest-districts.csv")
writeLines(c("estimate,RSE (%),period", "10420,1.6,2026-12-06"), "forest-total.csv")
result <- audit_table("forest-districts.csv", "forest-total.csv")
fields <- c("choice", "adopted_center", "adopted_lower", "adopted_upper", "units")
write.csv(audit_row(result, units = "hectares")[fields], stdout(), row.names = FALSE)
'
```

```text
"choice","adopted_center","adopted_lower","adopted_upper","units"
"benchmark",10420,10093.2348044975,10746.7651955025,"hectares"
```

When two CSVs supply margins of error at different confidence levels, set
`moe_level` for the regions and `benchmark_moe_level` for the benchmark.
The benchmark defaults to `moe_level`, and `level` sets the output confidence level.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
writeLines(c("area,estimate,moe", "Core,6480,470",
             "North,4730,390", "South,3675,365"), "commute-districts.csv")
writeLines(c("estimate,moe", "15020,650"), "commute-city.csv")
result <- audit_table("commute-districts.csv", "commute-city.csv",
                      moe_level = 0.95, benchmark_moe_level = 0.90)
fields <- c("choice", "direct_center", "benchmark_center", "adopted_center",
            "adopted_lower", "adopted_upper", "units")
write.csv(audit_row(result, units = "commuters", centers = TRUE)[fields],
          stdout(), row.names = FALSE)
'
```

```text
"choice","direct_center","benchmark_center","adopted_center","adopted_lower","adopted_upper","units"
"direct",14885,15020,14885,14173.5050948882,15596.4949051118,"commuters"
```

### Include both source estimates in an audit CSV

Use `centers = TRUE` to append `direct_center` and `benchmark_center` for
reconciliation. The columns give the source point estimates in input units.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
writeLines(c("Region,Estimate,Standard error", "North Coast,42180,680",
             "Central,33840,780", "Lake District,19875,555", "Southern,29410,745"), "member-regions.csv")
result <- audit_table("member-regions.csv", 124960, 960)
weekly <- audit_row(result, units = "members", centers = TRUE)
columns <- c("choice", "direct_center", "benchmark_center", "adopted_center",
             "adopted_lower", "adopted_upper")
write.csv(weekly[columns], stdout(), row.names = FALSE)
'
```

```text
"choice","direct_center","benchmark_center","adopted_center","adopted_lower","adopted_upper"
"benchmark",125305,124960,124960,123078.434574842,126841.565425158
```

## Audit published ACS margins

For Delaware poverty counts from 2020–2024 ACS B17001, the state count equals
the county sum in the release and in all 80 matched replicates. Both have a
design standard error of 2,561.45 people and a 95% interval 10,040.71 people
wide. The state count adds zero precision under the matched design.

The CSV export below demonstrates `audit_row()` with published 90% margins. Its
3.71% width reduction comes from assuming zero covariance between counties.
The example uses data bundled with the installed package.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
acs <- read.csv(system.file("extdata", "acs_b17001.csv", package = "benchmarkaudit"))
poverty <- subset(acs, measure == "below_poverty")
state <- subset(poverty, level == "state")
counties <- subset(poverty, level == "county", select = c(area, estimate, moe))
x <- audit_table(counties, state$estimate, moe_to_se(state$moe), radius = 1)
write.csv(audit_row(x, units = "people"), stdout(), row.names = FALSE)
'
```

```text
"choice","radius","level","units","direct_lower","direct_upper","direct_width","benchmark_lower","benchmark_upper","benchmark_width","adopted_lower","adopted_upper","adopted_width","width_reduction","variance_reduction_lower_bound","adopted_center","benchmark_weight"
"benchmark",1,0.95,"people",98604.1706612939,109033.829338706,10429.6586774122,98797.7092933252,108840.290706675,10042.5814133496,98797.7092933252,108840.290706675,10042.5814133496,0.0371131286300749,0.0728488729434373,103819,1
```

To see the arguments for exporting an audit row, run this command.

```sh
Rscript --vanilla -e 'args(benchmarkaudit::audit_row)'
```

```text
function (x, units = NA_character_, design = NULL, centers = FALSE)
NULL
```

### Check overlap with survey replicates

Use the matched replicate estimates bundled in the installed package to
recompute the design result. The ACS variance factor is `4 / 80`.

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

```text
        point_difference max_replicate_difference
                       0                        0
           direct benchmark
SE        2561.45   2561.45
width_95 10040.71  10040.71
overlap
      1
```

[ACS design results](../validation/acs_design.csv)

`replicate_covariance()` estimates the joint sampling covariance. When the
regional block `D` is positive definite, solve `D` against the benchmark
cross-covariance `cross`. Divide the inner product with `cross` by the
benchmark variance and take the square root. The example gives overlap 1
because the benchmark repeats the regional sum. Use `?replicate_covariance`
for the required inputs and [the method](../paper/method.md) for the formula.

The installed example shows how to build a covariance matrix from sample
replicates with shrinkage.

```sh
Rscript --vanilla -e 'example("replicate_covariance", "benchmarkaudit")'
```

```text
     [,1] [,2] [,3]
[1,]  1.0  0.9  1.8
[2,]  0.9  1.0  1.8
[3,]  1.8  1.8  4.0
```

## Review a monthly health table

Download the synthetic county and state inputs to an empty folder and run
the review with the installed package.

```sh
curl -fL -o health-counties.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/health-counties.csv
curl -fL -o health-states.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/health-states.csv
Rscript --vanilla -e 'benchmarkaudit::audit_month("health-counties.csv", "health-states.csv", "review.csv")'
```

From `examples/` in a [local checkout](#get-the-source), run this equivalent
command.

```sh
Rscript --vanilla review-month.R health-counties.csv health-states.csv review.csv
```

The console gives the review count and output path. The report lists the groups
and their open checks.

```text
2 of 4 groups need review.
Wrote review.csv
```

The first CSV row keeps state `00` and GEOID `00000`. Its modeled estimate
is 3,950 people, with a 95% interval of 3,532.95 to 4,367.05 people.
The CSV includes the design notes and omits columns with no values. Its
`Modeled county sum standard error` uses zero covariance between county errors.
Use `review.md` as the output path for a short table of keys, model results
and open checks, with units and levels above the table. When importing the
CSV into Excel, set `STATEFP` and `GEOID` to Text to keep the leading zeros.

For a recurring import of a review CSV based on input margins, set
`keep_empty_columns = TRUE` to retain every column in its usual position.
This example keeps the empty `Checks to complete` column for state `00`.

```r
for (area in c("counties", "states")) {
  table <- read.csv(paste0("health-", area, ".csv"), colClasses = "character")
  write.csv(subset(table, STATEFP == "00"), paste0("state-00-", area, ".csv"), row.names = FALSE)
}
benchmarkaudit::audit_month("state-00-counties.csv", "state-00-states.csv", "dashboard-review.csv",
                            keep_empty_columns = TRUE)
dashboard <- read.csv("dashboard-review.csv", colClasses = "character", check.names = FALSE,
                      fileEncoding = "UTF-8-BOM")
cat("Checks to complete:", sum(nzchar(dashboard[["Checks to complete"]])), "nonempty cells\n")
```

```text
0 of 2 groups need review.
Wrote dashboard-review.csv
Checks to complete: 0 nonempty cells
```

Use `title` and `state_names` to label a Markdown review for its readers.
Supply a CSV with `STATEFP` and `STATE_NAME`. Unmapped codes display on their own.

```r
writeLines(c("STATEFP,STATE_NAME", "00,Example Central"), "state-names.csv")
benchmarkaudit::audit_month("health-counties.csv", "health-states.csv", "reviewer.md",
                            title = "Survey review for QA", state_names = "state-names.csv")
lines <- readLines("reviewer.md")
cat(lines[1L], grep("Example Central (00) | 00000 | Uninsured", lines,
                    value = TRUE, fixed = TRUE), sep = "\n")
```

```text
2 of 4 groups need review.
Wrote reviewer.md
# Survey review for QA
| 2026-11 | Example Central (00) | 00000 | Uninsured | People under 65 | State estimate | No open assumption checks | 3950.0000 | 3532.9493 to 4367.0507 |  |
```

For your own data, supply the paths to your county and state CSVs in the same call.
Both input tables use `PERIOD`, `STATEFP`, `GEOID`, `INDICATOR`,
`UNIVERSE`, `ESTIMATE_N` and `MOE90_N`. Use one row per county or state
for each period, state, indicator and universe. Write periods as `YYYY-MM`
or dates as `YYYY-MM-DD`, `YYYY/MM/DD` or US `MM/DD/YYYY`. Equivalent dates
match and the output keeps the state's original keys. Quote numbers with
thousands separators, such as `"1,250"`.
Standard headers take precedence over their aliases. When a standard header
is absent, keep only one of its aliases.

In the state table, set `COUNTY_CALIBRATED` to `yes`, `no` or `unknown`
for calibration to the same state estimate. Set `COUNTY_ERROR_ASSUMPTION`
to `uncorrelated`, `correlated` or `unknown`. Record the source in
`COUNTY_ERROR_BASIS` and give the `RADIUS` and its `RADIUS_BASIS`.
Radius 1 covers the full correlation range. For a smaller radius, document
what supports the bound. The report lists checks for missing support,
calibrated counties, county error dependence and large gaps between totals.
The design notes describe the available evidence. The model uses zero
county error covariance and converts the 90% margins to standard errors.

## Prepare a monthly table for publication

Download the synthetic county counts, state counts and source choices to an
empty folder and run the release export with the installed package. The example
has 1,324 county rows and eight state rows across two months and two measures.

```sh
curl -fL -o release-counties.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/release-counties.csv
curl -fL -o release-states.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/release-states.csv
curl -fL -o release-sources.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/release-sources.csv
Rscript --vanilla -e 'benchmarkaudit::audit_month("release-counties.csv", "release-states.csv", "release.csv", sources = "release-sources.csv")'
```

```text
6 of 8 groups ready to publish. 2 need review.
Wrote release.csv
```

From `examples/` in a [local checkout](#get-the-source), run this command to
write the same table to `pub.csv`.

```sh
Rscript review-month.R release-counties.csv release-states.csv release-sources.csv pub.csv
```

```text
6 of 8 groups ready to publish. 2 need review.
Wrote pub.csv
```

Change the output path to `release.md` for a table to paste into a brief.
Three rows from that output are shown below. Counts and uncertainty are in people.

| Release period | State FIPS | Measure | Population | Release status | Source | People | Uncertainty | Next step |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-10 | 40 | Uninsured | People under 65 | Ready to publish | Model: weighted total | 305,688 | 95% interval 297,649 to 313,727 |  |
| 2026-10 | 48 | Uninsured | People under 65 | Ready to publish | Published state | 3,530,833 | 90% margin +/- 65,000 |  |
| 2026-10 | 48 | Medicaid | People under 65 | Needs review |  |  |  | Use the published design variance for calibrated county estimates. Check the county error covariance. |

Use the monthly input columns [above](#review-a-monthly-health-table) or
the export names in the example. In order, `release_month`, `state_fips`,
`county_fips` (or `state_geoid` in the state file), `measure`, `population`,
`count_people` and `margin90_people` map to the seven common monthly columns.
Keep the same state design fields. Match the source choices by period, state,
measure and population. Use those same headers and add a `source` column.

Enter `published state` to keep the state count and its original 90% margin
of error. Enter `model` after the monthly review clears the open checks for
that group. Model counts are rounded to people and 95% interval bounds are
rounded outward. If a model interval extends below zero, the release table
shows 0 as the lower bound. A blank source or a missing source row leaves the
group in the table with empty figures. Use separate rows for separate populations.

The release CSV uses a UTF-8 header, keeps the original state keys and has the
same columns each month. Fields such as model bounds and radius stay blank
when they do not apply. Import the key columns as Text in Excel to keep leading
zeros and the original date spelling. The confidence column gives percentages.
The Markdown report uses state FIPS as the state key and puts shared settings
and input names above the table. When all reported figures use the same
confidence level, the notes give that level.
If the table includes model results, the notes also give the zero county error
covariance assumption.

## Hand off review steps and evidence

Add an optional `Evidence` column to the source choices CSV. Use a short
reference, such as a release table and row, a design note or a URL. Keep each
reference on one line and quote references with commas. The reference follows
the group keys in the output, even when the source choice is blank. Omit the
column or leave a cell blank when you have no reference.

`Next step` lists the open model checks for a pending group. If those checks
are clear, it says `Choose a source.` Ready groups show the selected source,
uncertainty and any evidence reference. A ready group's `Next step` explains
when the lower bound was set to zero and is blank otherwise.

Run this from the root of a [local checkout](#get-the-source). The example
counts and references are synthetic. It uses 72 county rows and 12 state rows
for two years and two populations under age 65.

```sh
Rscript --vanilla examples/review-month.R examples/synthetic-uninsured-counties.csv examples/synthetic-uninsured-states.csv examples/synthetic-uninsured-sources.csv brief.md
```

```text
10 of 12 groups ready to publish. 2 need review.
Wrote brief.md
```

The Markdown notes give the units, confidence level, file names and package
version. Three rows from the table follow.

| Release period | State FIPS | Measure | Population | Release status | Source | People | Uncertainty | Next step | Evidence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2023-12 | 04 | Uninsured | People under 65 | Ready to publish | Published state | 637,645 | Margin +/- 13,450 |  | Simulated 2023 release, table A1 |
| 2024-12 | 35 | Uninsured | People under 65 at or below 138% of poverty | Needs review |  |  |  | Choose a source. |  |
| 2024-12 | 48 | Uninsured | People under 65 at or below 138% of poverty | Needs review |  |  |  | Check the county error covariance. | Simulated design note D3 |

Use `brief.csv` as the last argument for a fixed header that includes `Next
step`, `Evidence` and the original state GEOID. The column names and order
stay the same even when all groups are pending.

## Fill in source choices and record signoff

This example uses synthetic uninsured counts for two years, four states and
two populations under age 65. The 128 county rows and 16 state rows use people
for counts and 90% margins of error. Run from the root of the checkout.

```sh
Rscript --vanilla examples/review-month.R examples/selection-counties.csv examples/selection-states.csv review.csv
Rscript --vanilla examples/review-month.R --selection examples/selection-counties.csv examples/selection-states.csv review.csv choices.csv
```

```text
15 of 16 groups need review.
Wrote review.csv
16 groups need a source choice. 15 have open model checks.
Wrote choices.csv
```

Use a monthly review CSV from the same county and state inputs. The command
checks the review against the current inputs by group key. Each choice row
shows the published state count and margin, the model count and 95% bounds
when the model checks are clear, and the next step. Model figures use the same
rounding as the release. Use `choices.md` as the output path for a short table
to read. The fillable sheet uses `choices.csv`.

| Release period | State FIPS | Measure | Population | Published people | 90% margin | Model people | 95% interval | Next step |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2024-12 | 04 | Uninsured | People under 65 | 12,660 | 1,000 | 12,580 | 11,737 to 13,423 | Choose a source. |
| 2024-12 | 48 | Uninsured | People under 65 | 22,500 | 1,500 |  |  | Use the published design variance for calibrated county estimates. Check the county error covariance. |

Import `Release period` and `State FIPS` as Text in Excel to keep month keys
and leading zeros. Save as CSV UTF-8. Keep the keys and the one filled cell in
`Reviewed inputs (MD5)`. It identifies the county and state files in that
order. If either file changes, run the review and create a new choices sheet.

Fill in `source` and `Evidence` for the two rows shown. Use `model` and
`Synthetic sample split note` for state `04`. Use `published state` and
`Synthetic release table B2` for state `48`. For both rows, enter
`Release reviewer 01` in `Reviewer`, `12/10/2026` in `Confirmed on`, and
`Example release 2024 r2` in `Input version`. Keep other source cells blank.
Pass the saved sheet to the release command with `--signed`.

```sh
Rscript --vanilla examples/review-month.R --signed examples/selection-counties.csv examples/selection-states.csv choices.csv release.md
```

```text
2 of 16 groups ready to publish. 14 need review.
Wrote release.md
```

The release has these notes above the table. It also lists the two input file
names and their MD5 checksums.

```text
Reviewer for ready rows is Release reviewer 01.
Confirmation date for ready rows is 2026-12-10.
Input version for ready rows is Example release 2024 r2.
```

| Release period | State FIPS | Measure | Population | Release status | Source | People | Uncertainty | Next step | Evidence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2024-12 | 04 | Uninsured | People under 65 | Ready to publish | Model: weighted total | 12,580 | 95% interval 11,737 to 13,423 |  | Synthetic sample split note |
| 2024-12 | 48 | Uninsured | People under 65 | Ready to publish | Published state | 22,500 | 90% margin +/- 1,500 |  | Synthetic release table B2 |

Use `release.csv` for a UTF-8 table with signoff fields on the selected rows.
The release leaves groups with blank sources pending. You can also add the
four signoff fields to an existing source choices CSV. Give a full date for
each selected row and a version label covering both input files. For an
ordinary release, pass the filled choices sheet to the regular release command.

## Check a monthly release with ACS replicates

Use the local county and state CSVs from the same ACS release. Keep every
county in the state for each measure and use the same measure and population
on both sides. Use the monthly keys `PERIOD`, `STATEFP`, `GEOID`, `INDICATOR`
and `UNIVERSE`. Keep the original GEOIDs, `ESTIMATE`, `MOE` and
`Var_Rep1` through `Var_Rep80`. `ESTIMATE_N` and `MOE90_N` also work.
When preparing ACS exports, map each selected `ORDER` to the same
`INDICATOR` in both files. Enter the release period and universe and carry
the original two-digit state FIPS into `STATEFP`. The five state model
design fields are optional in replicate mode. For county GEOIDs in ACS or
five-digit county FIPS form, the state digits must match `STATEFP`.

If you need the original files, download and extract the county and state
tables from the [Census variance replicate estimates page](https://www.census.gov/programs-surveys/acs/data/variance-tables.html).

Run from a local checkout with the package installed. This example uses
synthetic poverty counts and margins in people. It has 96 county rows and
eight state rows across four state codes and two B17001-style measures.

```sh
Rscript --vanilla examples/review-month.R --replicates examples/replicate-poverty-counties.csv examples/replicate-poverty-states.csv design.csv
```

```text
7 of 8 groups can use the published state estimate with no precision gain. 1 needs design review.
Wrote design.csv
```

Use `design.md` for the same check as a compact table to send to a colleague.
Here are the below-poverty rows for two of the states.

| PERIOD | STATEFP | GEOID | INDICATOR | UNIVERSE | Design finding | County count and design margin | State count and design margin | Published state margin | Largest replicate gap |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-01 | 35 | 0400000US35 | Below poverty threshold | People with poverty status determined | Check differences before choosing a source. | 26,610 +/- 532.98 | 26,610 +/- 533.67 | 534 | 16 |
| 2026-01 | 48 | 0400000US48 | Below poverty threshold | People with poverty status determined | Use published state estimate. Combining adds no precision. | 29,490 +/- 572.46 | 29,490 +/- 572.46 | 572 | 0 |

The county calculation sums counts and then sums each of the 80 replicate
columns. The 90% design margin is
`1.645 * sqrt((4 / 80) * sum((replicate - count)^2))`.
Counts, gaps, and margins are in people.
The review CSV reports gaps to ten significant digits. The design finding
uses the full calculated values.
The no-gain finding requires exact agreement in the full count and all
80 replicates, positive counts and margins, and a published state margin
within half a person of the state design margin. For a zero count, follow
the survey's special-case margin guidance. For a difference, check the
geographic coverage, measure, and release before choosing a source.
[Census calculation and zero-count guidance](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=4)

Use the design CSV as the review input for the existing source choices command.

```sh
Rscript --vanilla examples/review-month.R --replicates --selection examples/replicate-poverty-counties.csv examples/replicate-poverty-states.csv design.csv choices.csv
```

```text
8 groups need a source choice. 1 has an open design check.
Wrote choices.csv
```

Keep the group keys and reviewed input stamp. When using Excel, import the
period and FIPS columns as Text and save as CSV UTF-8. Fill in the columns
`source`, `Reviewer`, `Confirmed on` and `Input version`. For the seven rows
that say `Confirm the published state source.`, enter `published state`,
`Example reviewer`, `2026-01-31` and `Synthetic poverty v1` in those columns.
Keep the supplied evidence and append any reviewer notes in the same cell.
Leave the source blank for the row with an open check. Add your own evidence
if you later sign off that row.

```sh
Rscript --vanilla examples/review-month.R --replicates --signed --state-names examples/replicate-state-names.csv --title "Monthly poverty brief" examples/replicate-poverty-counties.csv examples/replicate-poverty-states.csv choices.csv release.md
```

```text
7 of 8 groups ready to publish. 1 need review.
Wrote release.md
```

The signed brief keeps the published 90% margin and the replicate evidence.
It lists open checks for pending groups. Use `release.csv` for an archive
with the input stamp.

| Release period | State FIPS | State GEOID | Measure | Population | Release status | Source | People | Uncertainty | Next step | Evidence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-01 | Texas (48) | 0400000US48 | Below poverty threshold | People with poverty status determined | Ready to publish | Published state | 29,490 | Margin +/- 572 |  | The county sum matches the state estimate and all 80 replicates. Combining adds no precision. |

For a Markdown review or release, `--title` sets the heading and
`--state-names` reads a CSV with `STATEFP` and `STATE_NAME`. A mapped state
shows its name with its original FIPS, such as `Texas (48)`. A state missing
from the map displays its original FIPS.

### Keep the original ACS headers in a review export

To audit the bundled Delaware B17001 poverty counts, run this in an empty
folder with the package installed. The export keeps `ESTIMATE` and `MOE`
alongside the standard count and margin columns.

```r
library(benchmarkaudit)
acs <- read.csv(system.file("extdata", "acs_b17001.csv", package = "benchmarkaudit"))
poverty <- subset(acs, measure == "below_poverty")
reps <- poverty[sprintf("rep%02d", 1:80)]
names(reps) <- paste0("Var_Rep", 1:80)
export <- cbind(data.frame(
  PERIOD = "2024-12", STATEFP = "10", GEOID = poverty$geoid,
  INDICATOR = "Below poverty threshold", UNIVERSE = "People with poverty status determined",
  ESTIMATE = poverty$estimate, MOE = poverty$moe,
  ESTIMATE_N = poverty$estimate, MOE90_N = poverty$moe
), reps)
write.csv(export[poverty$level == "county", ], "counties.csv", row.names = FALSE)
write.csv(export[poverty$level == "state", ], "states.csv", row.names = FALSE)
audit_month("counties.csv", "states.csv", "design.csv", replicates = TRUE)
audit_month("counties.csv", "states.csv", "choices.csv", review = "design.csv", replicates = TRUE)
cat(readLines("choices.csv", n = 1), "\n", sep = "")
```

```text
1 of 1 groups can use the published state estimate with no precision gain. 0 need design review.
Wrote design.csv
1 group needs a source choice. 0 have open design checks.
Wrote choices.csv
"Release period","State FIPS","State GEOID","Measure","Population","Published people","State 90% margin (people)","Next step","Evidence","source","Reviewer","Confirmed on","Input version","Reviewed inputs (MD5)"
```

## Use a regional model with a prior

Use `cchs_example()` to load a regional model with a Gaussian prior and a full
regional sampling covariance matrix from the installed package. Here the 95%
coverage averages over the stated prior and sampling errors with fixed prior
parameters and error scales. Coverage can vary at particular true totals.
The numbers below are in thousands of people.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
x <- cchs_example()
fit <- fit_local(x$y, x$prior_mean, x$prior_cov, x$D)
interval <- robust_interval(fit, x$z, x$w, x$s, x$targets$total$vector, radius = 0.95)
print(round(unlist(interval[c("lower", "upper", "benchmark_weight")]), 2))
'
```

```text
           lower            upper benchmark_weight 
         2668.18          2779.29             0.28 
```

## Choosing an overlap bound

The bound `radius` ranges from 0 to 1. Its square is the largest share of the
benchmark's sampling variance that the regional sampling errors could explain.
With marginal standard errors alone, use 1 as the full-range comparison.
A smaller bound needs evidence about how the estimates were produced.

Match the regional estimates and the published total by survey replicate. Use
`replicate_covariance()` to estimate how their sampling errors vary together.
Then calculate the overlap as shown in the [replicate example](#check-overlap-with-survey-replicates).
Use that estimate as a starting point for comparing bounds. Sampling error can
make the estimated overlap smaller than the true overlap.

If the regional covariance is rank deficient and you use regularization, use the
regional block, benchmark cross-covariance and benchmark variance from the same
joint matrix. Shrinkage changes the assumed overlap and can change an exact
additivity relationship. See the [replicate covariance help](../man/replicate_covariance.Rd)
and the [rank-deficiency experiment](../validation/review_rank_deficiency.csv).

## How much narrower is the interval?

For this release, `radius = 1` gives the benchmark zero weight and keeps the
direct interval's width. The reported lower bound on variance reduction
applies when you combine the estimates using their true sampling covariance.
[CSV comparison](#compare-two-overlap-bounds)

The published provincial count and the sum of the regional counts differ by
200 people, which is within rounding tolerance. If the regions cover the
province exactly once and use the same replicate weights, the unrounded regional
counts add up to the unrounded provincial count in every replicate, giving
overlap 1. The public table supports approximate marginal standard errors and
provides no matched replicate counts to check the covariance.
[Published counts](../validation/published_margins.csv) and [Statistics Canada table](https://doi.org/10.25318/1310097201-eng)

The nominal 95% adopted interval from the hypothetical `radius = 0.6` run
has about 92% analytic coverage if the two total errors are perfectly positively
correlated. The calculation uses the example's approximate standard errors
and the Gaussian sampling model with uncorrelated regional errors.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
benchmark_se <- 29566.87
x <- audit_table("regional-example.csv", 2719800, benchmark_se, radius = 0.6)
weight <- x$interval$benchmark_weight
direct_se <- sqrt(x$audit$local_variance)
combined_se <- (1 - weight) * direct_se + weight * benchmark_se
print(round(2 * pnorm(x$interval$half_width / combined_se) - 1, 3))
'
```

```text
[1] 0.92
```

The prior-based sensitivity study uses synthetic sampling overlap at the same
survey scales. The demo's “budget-only” interval allows any overlap up to the
chosen radius. At `radius = 0.20`, this interval for the total is 21.40% narrower
than the regional model interval. At `radius = 0.95` it is 0.68% narrower. These
width changes depend on the prior and sampling model.
[Width sensitivity table](../validation/sensitivity.csv) and [Sensitivity figure](../validation/sensitivity.png)

## When the calculation can fail

- A benchmark can repeat the regional sum. Check for exact additivity in
  [matched replicates](#audit-published-acs-margins) when available.
  The [Texas uninsured count case](case-sahie-texas.md) shows how calibration
  can produce the same total. Another worked case, the
  [UK self-employment count](case-aps-self-employed.md), keeps the national count.
  A third, the [U.S. smart thermostat count](case-recs-smart-thermostats.md),
  finds the national count equal to the division sum with a narrower interval.
- A large overlap bound cannot correct a misspecified regional covariance. In
  one split-replicate fit the nominal 95% interval covered about 84.35% under
  the evaluation covariance even at `radius = 1`. [Metro split-replicate checks](../validation/review_acs_metro_calibration.csv)
- With a prior, coverage averages over the stated distribution of the true
  area values. A fixed-truth stress case with a large shift in one area gives
  that area's interval 81.56% analytic coverage. [Fixed-truth results](../validation/conditional_stress.csv)

The CSV audit uses a Gaussian sampling model with zero covariance between
regions. Its intervals cover a fixed true total without a prior. The package
handles one noisy linear benchmark and treats the supplied error scales as
known.

Rates with varying denominator shares may require a model for the weights.
[Derivations and study details](../paper/method.md) and [Validation files](../validation/README.md)

## Get the source

Use Git to make a local checkout.

```sh
git clone https://github.com/ByronLi0207/benchmarkaudit.git
cd benchmarkaudit
```

## Explore the precomputed scenarios

Open `docs/index.html` in a browser from the [local checkout](#get-the-source).
On macOS, run this command from the repository root.

```sh
open docs/index.html
```

The page opens with the title “benchmarkaudit” and an “Interval
coverage” chart. The default chart reports the following.

```text
For nominal 95% intervals, coverage is 84.30% under independence, 95.00% with known covariance, and 95.00% for the budget-only interval.
```

Below the chart, use **Check your own total** to enter a regional total, a
published total, their standard errors and the overlap radius. Use consistent
units. The result gives the same model choice and 95% interval as the regional
CSV command for those inputs.

## Run the package tests

<a name="check-the-chart"></a>
<a name="recompute-the-study"></a>

Run `make test` from a [local checkout](#get-the-source). For chart checks and study reproduction, see the [maintainer instructions](../validation/README.md#check-the-chart).
