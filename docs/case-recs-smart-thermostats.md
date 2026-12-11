# How many U.S. homes have a smart thermostat?

An energy-program analyst needs the number of U.S. homes with a smart or internet-connected thermostat.
The survey gives a U.S. count and a count for each of the nine census divisions. Which total should a report use? The data are the U.S. Energy Information Administration (EIA) 2020 Residential Energy Consumption Survey (RECS), tables HC6.7 and HC6.8, final release March 2023.
Counts are in millions of homes. Each count has a relative standard error (RSE) in percent. Downloaded 2026-12-11. EIA data are in the public domain; EIA asks for a source credit. [RECS 2020 tables](https://www.eia.gov/consumption/residential/data/2020/) and [EIA reuse terms](https://www.eia.gov/about/copyrights_reuse.php)

## Prepare the input

Download the two space heating tables. Take the smart thermostat row and keep the reported RSE percentages.
The script picks the U.S. column and the nine division columns by position. The first data row is the United States. The nine divisions sum to 12.78 million, the same as the U.S. count. The prepared CSV has the equivalent standard errors in `se`. [Prepared standard-error CSV](../examples/recs-smart-thermostats.csv)

```sh
curl -fsL -A "Mozilla/5.0" -o hc6.7.xlsx "https://www.eia.gov/consumption/residential/data/2020/hc/xls/HC%206.7.xlsx"
curl -fsL -A "Mozilla/5.0" -o hc6.8.xlsx "https://www.eia.gov/consumption/residential/data/2020/hc/xls/HC%206.8.xlsx"
uv run --with openpyxl python - > recs-smart-thermostats.csv <<'PY'
import openpyxl
cols = {"hc6.7.xlsx": {2: "United States", 4: "New England", 5: "Middle Atlantic", 7: "East North Central", 8: "West North Central"},
        "hc6.8.xlsx": {4: "South Atlantic", 5: "East South Central", 6: "West South Central", 8: "Mountain", 11: "Pacific"}}
print("area,estimate,RSE (%)")
for f, keep in cols.items():
    book = openpyxl.load_workbook(f, data_only=True)
    row = next(r for r in range(1, 200) if str(book["data"].cell(r, 1).value).startswith("Smart"))
    for c, name in keep.items():
        n = book["data"].cell(row, c).value
        print(f"{name},{n},{book['rse'].cell(row, c).value}")
PY
```

## Run the comparison

[Install the package](../README.md#install). The U.S. and division counts come from one sample, so use the full overlap range.
The regional reader accepts `RSE (%)` or `Relative standard error (%)` and treats
`2.22` as 2.22%. Omit thousands separators in RSE values. Convert the national
RSE when supplying the benchmark standard error separately.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
x <- read.csv("recs-smart-thermostats.csv", check.names = FALSE)
us <- x$area == "United States"
us_se <- if ("se" %in% names(x)) x$se[us] else x$estimate[us] * x[["RSE (%)"]][us] / 100
print(audit_table(x[!us, ], x$estimate[us], us_se, radius = 1))
'
```
```text
The regional sum equals the benchmark estimate. Check for prior benchmarking.
At overlap radius 1, the model selects the benchmark alone.
The adopted interval is 2.975% narrower than the direct interval.
See ?replicate_covariance to assess overlap from matched survey replicates.
Input columns: 'area', 'estimate', 'RSE (%)'.

95% confidence intervals in input units
                   lower    upper    width
Direct total    12.20688 13.35312 1.146244
Benchmark alone 12.22393 13.33607 1.112146
Adopted         12.22393 13.33607 1.112146

With known covariance, the lower bound on variance reduction is 5.861% of the direct variance.
```

## How to read it

The direct interval treats the division errors as independent. Its standard error is 0.2924 million. The U.S. standard error is 0.2837 million.
Both totals are the same weighted count, so the prior benchmarking note is expected. Quote 12.78 million homes with the U.S. RSE of 2.22%. Use the division counts only for the regional split.
The tool cannot say why the U.S. standard error is smaller. That needs the RECS replicate weights in the microdata, a file over 50 MB. The tool also treats the rounded counts and RSEs as exact.
