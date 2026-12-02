# Public survey inputs

These two compact snapshots contain published aggregate estimates. The reproducibility commands use the snapshots offline. The original archives are available from the statistical agencies. [Retrieval and checksums](../../data-raw/README.md)

## American Community Survey variance replicates

U.S. Census Bureau, *2020–2024 American Community Survey 5-Year Variance Replicate Estimate Tables*, B17001, state and county tables. Accessed December 1, 2026. These are public federal aggregate statistics. The Census Bureau public-use statement asks users to credit the original source and take responsibility for their own analysis. [Variance replicate tables](https://www.census.gov/programs-surveys/acs/data/variance-tables.2024.html) · [Public-use statement](https://www.census.gov/about/policies/citation.html) · [Census Bureau public-access policy](https://www2.census.gov/foia/ds_policies/ds027.pdf)

`acs_b17001.csv` contains the state of Delaware and its complete county partition of Kent, New Castle and Sussex. The extractor selects the eligible multi-county state with the fewest counties, breaking ties by ascending FIPS code. Eligibility requires complete point estimates, margins, standard errors and replicate columns for both measures in the state and every county. The Census Bureau geography guide independently confirms that the three included counties comprise all of Delaware. [Delaware census geography guide](https://www2.census.gov/geo/pdfs/reference/guidestloc/de_gslcg.pdf)

Each `geoid` and `measure` pair identifies one row. `poverty_universe` is B17001 line 1, the population for whom poverty status is determined. `below_poverty` is line 2, the subset with income below the poverty level in the past 12 months. `estimate`, `moe` and `published_se` are the published point estimate, 90% margin and standard error, respectively, in persons. `rep01` through `rep80` are the published successive-differences replicates in their original order. The state is followed by the counties in GEOID order.

To compute the joint design covariance, center each area's replicates on its own published point estimate and take the cross-product of the centered replicate matrix with factor `4/80`. The method preserves the alignment of the state, county, numerator and denominator replicates. The Census Bureau uses `1.645 * SE` for the corresponding count margins. Both B17001 count measures add exactly at the released point values and across the matched replicates. This makes the published state count an exact duplicate of its county sum for this partition. [Technical documentation, formulas 1–2](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=4)

For a derived poverty-rate check, recompute the ratio separately within each geography and replicate, using that replicate's numerator and denominator. The statewide rate is a weighted mean of the county rates with poverty-universe shares specific to each replicate. A linear audit with weights frozen at the published point-estimate shares is a fixed-reference approximation. Its scope concerns those weights because the true population shares are unknown. The raw table contains counts. Rate margins can be computed from these derived replicates. [Technical documentation, derived percentages](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=7)

## Canadian Community Health Survey margins

`cchs_bc.csv` contains the published values for British Columbia and its health service delivery areas, for adults aged 18 and older reporting somewhat or very strong community belonging, both sexes combined, reference period 2023/2024. `dguid` is the published geographic identifier. `count`, `count_lower_95` and `count_upper_95` are in persons, and `percent` is in percentage points. The published intervals use bootstrapping. Accessed December 1, 2026. [Official table and notes](https://doi.org/10.25318/1310097201-eng) · [Statistics Canada Open Licence](https://www.statcan.gc.ca/en/terms-conditions/open-licence)

This snapshot supplies a Canadian margin-anchored scenario. Its bootstrap endpoints supply approximate marginal standard errors through interval width divided by twice the normal critical value. Province–area and cross-area sampling covariances are unobserved in the public table. The tolerance for a released count comparison accounts for rounding each count to the nearest hundred.

Source: Statistics Canada, Health characteristics, two-year period estimates, table 13-10-0972-01, 2023/2024. Reproduced and distributed on an "as is" basis with the permission of Statistics Canada.

Adapted from Statistics Canada, Health characteristics, two-year period estimates, table 13-10-0972-01, 2023/2024. This does not constitute an endorsement by Statistics Canada of this product.
