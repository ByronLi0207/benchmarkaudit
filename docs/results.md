# Using benchmarkaudit

[Install the package](../README.md#install) before running the R examples.

## Compare two overlap bounds

Download the British Columbia example and compare two
[overlap bounds](#choosing-an-overlap-bound).

```sh
curl -fL -o regional-example.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/regional-estimates.csv
Rscript --vanilla -e '
library(benchmarkaudit)
print(audit_table("regional-example.csv", 2719800, 29566.87, radius = 0.6))
print(audit_table("regional-example.csv", 2719800, 29566.87, radius = 1))
'
```

See the [width comparison](#how-much-narrower-is-the-interval) for the results.

## Prepare a CSV and print diagnostics

Download `regional-example.csv` with the [curl command above](#compare-two-overlap-bounds)
and run the example in the same folder.

Use a data frame or a UTF-8 CSV with `estimate` and `se` or `moe`. Use the same
units, population and period for the benchmark and regions, and check that the
regions form a partition of the total. For ordinary
ACS counts with a 90% margin of error, divide that margin by 1.645 to get the
standard error. [ACS technical documentation](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=3)

Use `?audit_table` for CSV formatting and model assumptions. For diagnostics,
use `print(result, details = TRUE)`.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
result <- audit_table("regional-example.csv", 2719800, 29566.87, radius = 0.6)
print(result, details = TRUE)
'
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

[ACS design results](../validation/acs_design.csv)

`replicate_covariance()` estimates the joint sampling covariance. When the
regional block `D` is positive definite, solve `D` against the benchmark
cross-covariance `cross`. Divide the inner product with `cross` by the
benchmark variance and take the square root. The example gives overlap 1
because the benchmark repeats the regional sum. Use `?replicate_covariance`
for the required inputs and [the method](../paper/method.md) for the formula.

## Review a monthly health table

Download the synthetic county and state inputs to an empty folder and run
the review with the installed package.

```sh
curl -fL -o health-counties.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/health-counties.csv
curl -fL -o health-states.csv https://raw.githubusercontent.com/ByronLi0207/benchmarkaudit/main/examples/health-states.csv
Rscript --vanilla -e 'benchmarkaudit::audit_month("health-counties.csv", "health-states.csv", "review.csv")'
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

For your own data, supply the paths to your county and state CSVs in the same call.
Both input tables use `PERIOD`, `STATEFP`, `GEOID`, `INDICATOR`,
`UNIVERSE`, `ESTIMATE_N` and `MOE90_N`. Use one row per county or state
for each period, state, indicator and universe. Write periods as `YYYY-MM`
or dates as `YYYY-MM-DD`, `YYYY/MM/DD` or US `MM/DD/YYYY`. Equivalent dates
match and the output keeps the state's original keys. Quote numbers with
thousands separators, such as `"1,250"`.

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

Change the output path to `release.md` for a table to paste into a brief.
Three rows from that output are shown below. Counts and uncertainty are in people.

| Release period | State FIPS | Measure | Population | Release status | Source | People | Uncertainty |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-10 | 40 | Uninsured | People under 65 | Ready to publish | Model: weighted total | 305,688 | 95% interval 297,649 to 313,727 |
| 2026-10 | 48 | Uninsured | People under 65 | Ready to publish | Published state | 3,530,833 | 90% margin +/- 65,000 |
| 2026-10 | 48 | Medicaid | People under 65 | Needs review |  |  |  |

Use the monthly input columns [above](#review-a-monthly-health-table) or
the export names in the example. In order, `release_month`, `state_fips`,
`county_fips` (or `state_geoid` in the state file), `measure`, `population`,
`count_people` and `margin90_people` map to the seven common monthly columns.
Keep the same state design fields. To see the open checks for a group marked
`Needs review`, run the monthly review on the same two count files without
`sources`. Match the source choices by period, state, measure and population.
Use those same headers and add a `source` column.

Enter `published state` to keep the state count and its original 90% margin
of error. Enter `model` after the monthly review clears the open checks for
that group. Model counts are rounded to people and 95% interval bounds are
rounded outward. A blank source or a missing source row leaves the group
in the table with empty figures. Use separate rows for separate populations.

The CSV uses a UTF-8 header and keeps the original state keys. Import its key
columns as Text in Excel to keep leading zeros and the original date spelling.
The confidence column gives percentages. The CSV omits columns that are empty
for every group, including the interval bounds and overlap radius when every
group uses the published state count. The Markdown report uses state FIPS as
the state key and puts shared settings and input names above the table. When
all reported figures use the same confidence level, it appears in the notes.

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

## Get the source

Use Git to make a local checkout.

```sh
git clone https://github.com/ByronLi0207/benchmarkaudit.git
cd benchmarkaudit
```

## Explore the precomputed scenarios

Open `docs/index.html` in a browser from the [local checkout](#get-the-source).

## Run the package tests

From the [local checkout](#get-the-source), run the tests and R package checks
with `make`, `uv` and R 4.5.2. The tests use the Python version in `runtime.lock`.
Install `stringi` first if it is missing.

```sh
Rscript --vanilla -e 'if (!requireNamespace("stringi", quietly = TRUE)) install.packages("stringi", repos = "https://cloud.r-project.org")'
make test check
```

### Check the chart

From the checkout, run `make verify-demo` with Node.js 22 or later to compare
the chart data with the validation tables. With Chrome also installed, run
`make browser-check` to check the layout.

### Recompute the study

From the checkout, run `make validation` with R 4.5.2 to regenerate the
tables and chart data. Run `make figures` with `uv` to redraw the sensitivity
figure from those tables. Run `make all` to test, rebuild and verify the study.
[Validation outputs](../validation/README.md)
