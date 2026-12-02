# Retrieval and checksums

Run from the repository root. Python 3.9 or later and `curl` suffice for the network refresh. The normal analysis starts from the snapshots in [inst/extdata](../inst/extdata/README.md) and needs no download.

```sh
python3 data-raw/extract.py acs --download
python3 data-raw/extract.py acs-metro --download
python3 data-raw/extract.py acs-metro-2019 --download
python3 data-raw/extract.py cchs --download
```

The extractor checks SHA-256 before reading each archive. Downloads use a temporary directory beside the source repository that is removed when extraction ends. If the agency revises an archive, the checksum check reports the change and the frozen snapshot remains available. For archives downloaded manually, pass `--archives` instead of `--download`. Supply the ACS state or metro archive followed by the county archive, or a single CCHS archive.

ACS replicate fields may contain signed successive-difference pseudo-estimates, including negative and zero values. Extraction preserves them while requiring complete numeric replicate fields and nonnegative published estimates, margins and standard errors. [Census Bureau technical documentation, page 3](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/documentation/5-year/2020-2024_Variance_Replicate_Table_Documentation.pdf#page=3)

```sh
python3 data-raw/extract.py acs --archives B17001-040.zip B17001-050.zip
python3 data-raw/extract.py acs-metro --archives B17001-310.zip B17001-050.zip
python3 data-raw/extract.py acs-metro-2019 --archives B17001-310-2019.zip B17001-050-2019.zip
python3 data-raw/extract.py cchs --archives 13100972-eng.zip
```

| Official archive | SHA-256 |
| --- | --- |
| [ACS B17001 state](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/data/5-year/040/B17001.csv.zip) | `cdf7cdb6d0a1fe0c681b980a85f9eb5c61007c872d76e30c18728272b05f39eb` |
| [ACS B17001 metro](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/data/5-year/310/B17001.csv.zip) | `a9ca8a664bbee5afe66c4318210983796b591f558d2127bd6c497a2539c2e667` |
| [ACS B17001 county](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/data/5-year/050/B17001.csv.zip) | `3d24fa18e9f005b3c9455d3bda4a4ab843eb8f443d423b56b00496b58ad0c605` |
| [2019 ACS B17001 metro](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2019/data/5-year/310/B17001.csv.zip) | `edd1494043a24b76ed9dc62311f1db8ea03fd9740d028c09420376c3e3015c07` |
| [2019 ACS B17001 county](https://www2.census.gov/programs-surveys/acs/replicate_estimates/2019/data/5-year/050/B17001.csv.zip) | `05bc088f51d2c31fbb0aff6fe328c08bab7a94c6de9b531ffb382918bb87de15` |
| [CCHS table 13-10-0972-01](https://www150.statcan.gc.ca/n1/tbl/csv/13100972-eng.zip) | `8c95f788fc498baef19beda343fc545ded18c264487ffd17056820a7cde595a7` |

| Frozen snapshot | SHA-256 |
| --- | --- |
| [ACS B17001 subset](../inst/extdata/acs_b17001.csv) | `bed640f35c4b8c62b78e5a51f038166cc9fec396ec78aa2767b79f1052e7e57e` |
| [ACS B17001 metro subset](../inst/extdata/acs_metro_b17001.csv) | `386b9d0485cbcb591ef9d31709e7702750ea00d24df1079cfe60f4fbaf88957d` |
| [2019 ACS B17001 metro subset](../inst/extdata/acs_metro_b17001_2019.csv) | `7ba0fcf3c806631f67a1fb671e0356c9a6f2021bbbe1aef3381735078ecb2eaa` |
| [CCHS community belonging](../inst/extdata/cchs_bc.csv) | `f59d2438d0400574c49a1f6aabcf4c7e8f0defb9b57809578e2bd0f5d5fd8caf` |

The repository's software licence applies to the extraction code. The inputs have their own sources and terms. [Input definitions, attribution and terms](../inst/extdata/README.md)
