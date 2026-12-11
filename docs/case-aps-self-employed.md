# Does the UK self-employment count beat the sum of its regions?

A labour-market analyst adds up the self-employed in the twelve UK regions and
nations. The same survey also publishes a UK count. Which total should a report
use? The data are the Office for National Statistics Annual Population Survey,
January to December 2024: people aged 16 and over who are self-employed. Nomis
gives each count a "Confidence" value, an approximate 95% margin. Downloaded
2026-12-11. Crown Copyright, Open Government Licence v3.0. [APS on Nomis](https://www.nomisweb.co.uk/sources/aps) and [Nomis copyright terms](https://www.nomisweb.co.uk/home/copyright.asp)

## Prepare the input

Download the UK row and the twelve regions, then put each count and its margin
on one line. The first data row is the UK. [Prepared CSV](../examples/aps-self-employed.csv)

```sh
curl -fsL -o aps-raw.csv "https://www.nomisweb.co.uk/api/v01/dataset/NM_17_1.data.csv?geography=2092957697,TYPE480&date=2024-12&cell=402720001&measures=20100,20701&select=geography_code,measures_name,obs_value"
awk -F, 'BEGIN{print "area,estimate,moe"} NR>1{gsub(/"/,""); if($2=="Value") v=$3; else printf "%s,%s,%s\n",$1,v,$3}' aps-raw.csv > aps-self-employed.csv
```

The regional counts sum to 4,370,500, 100 below the UK count of 4,370,600,
because every count is rounded to the nearest 100.

## Run the comparison

[Install the package](../README.md#install). All counts come from one sample,
so use the full overlap range. The margins are 95% margins.

```sh
Rscript --vanilla -e '
library(benchmarkaudit)
x <- read.csv("aps-self-employed.csv")
uk <- x$area == "K02000001"
se <- moe_to_se(x$moe[uk], level = 0.95)
print(audit_table(x[!uk, ], x$estimate[uk], se, radius = 1, moe_level = 0.95))
'
```

```text
At overlap radius 1, use the benchmark alone.
The adopted interval is 9.264% narrower than the direct interval.
See ?replicate_covariance to assess overlap from matched survey replicates.

95% confidence intervals in input units
                  lower   upper    width
Direct total    4279467 4461533 182066.1
Benchmark alone 4288000 4453200 165200.0
Adopted         4288000 4453200 165200.0

With known covariance, the lower bound on variance reduction is 17.67% of the direct variance.
```

The direct interval treats the regional errors as independent. Its half-width
is the square root of the summed squared margins, 91,033 people. The UK margin
is 82,600. When the two totals may share all their error, no mix is sure to beat
the UK interval, so the tool keeps the UK count. Quote 4,370,600 with the UK
margin. Use the regional counts only for the regional split.

The tool cannot say why the UK margin is smaller. That depends on the survey
weighting. Nomis gives no replicate weights, so `replicate_covariance()` cannot
check the overlap. The tool also treats the approximate margins as exact.
