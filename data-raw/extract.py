"""Rebuild the small, pinned public survey snapshots with Python's standard library."""

import argparse
import csv
import hashlib
import io
import re
import subprocess
import tempfile
from pathlib import Path
from zipfile import ZipFile

REPO = Path(__file__).resolve().parents[1]
ACS_BASE = "https://www2.census.gov/programs-surveys/acs/replicate_estimates/2024/data/5-year"
ACS_2019_BASE = "https://www2.census.gov/programs-surveys/acs/replicate_estimates/2019/data/5-year"
SOURCES = {
    "acs": [
        ("B17001-040.zip", f"{ACS_BASE}/040/B17001.csv.zip",
         "cdf7cdb6d0a1fe0c681b980a85f9eb5c61007c872d76e30c18728272b05f39eb"),
        ("B17001-050.zip", f"{ACS_BASE}/050/B17001.csv.zip",
         "3d24fa18e9f005b3c9455d3bda4a4ab843eb8f443d423b56b00496b58ad0c605"),
    ],
    "acs-metro": [
        ("B17001-310.zip", f"{ACS_BASE}/310/B17001.csv.zip",
         "a9ca8a664bbee5afe66c4318210983796b591f558d2127bd6c497a2539c2e667"),
        ("B17001-050.zip", f"{ACS_BASE}/050/B17001.csv.zip",
         "3d24fa18e9f005b3c9455d3bda4a4ab843eb8f443d423b56b00496b58ad0c605"),
    ],
    "acs-metro-2019": [
        ("B17001-310-2019.zip", f"{ACS_2019_BASE}/310/B17001.csv.zip",
         "edd1494043a24b76ed9dc62311f1db8ea03fd9740d028c09420376c3e3015c07"),
        ("B17001-050-2019.zip", f"{ACS_2019_BASE}/050/B17001.csv.zip",
         "05bc088f51d2c31fbb0aff6fe328c08bab7a94c6de9b531ffb382918bb87de15"),
    ],
    "cchs": [
        ("13100972-eng.zip", "https://www150.statcan.gc.ca/n1/tbl/csv/13100972-eng.zip",
         "8c95f788fc498baef19beda343fc545ded18c264487ffd17056820a7cde595a7"),
    ],
}
ACS_MEASURES = {"1": "poverty_universe", "2": "below_poverty"}
ACS_PUBLISHED_VALUES = ("ESTIMATE", "MOE", "SE")
ACS_SOURCE_VALUES = (*ACS_PUBLISHED_VALUES, *(f"Var_Rep{i}" for i in range(1, 81)))
ACS_FIELDS = ("geoid", "area", "level", "measure", "estimate", "moe",
              "published_se", *(f"rep{i:02}" for i in range(1, 81)))
# CBSA 37980 has the same component counties in the 2019 and 2024 ACS.
PHILADELPHIA_COUNTIES = {
    "10003", "24015", "34005", "34007", "34015", "34033",
    "42017", "42029", "42045", "42091", "42101",
}
DELAWARE_COUNTIES = {"10001", "10003", "10005"}
CCHS_CHARACTERISTICS = {
    "Number of persons": "count",
    "Low 95% confidence interval, number of persons": "count_lower_95",
    "High 95% confidence interval, number of persons": "count_upper_95",
    "Percent": "percent",
}
CCHS_FIELDS = ("geography", "dguid", *CCHS_CHARACTERISTICS.values())


def archive_hash(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1048576), b""):
            digest.update(chunk)
    return digest.hexdigest()


def write_csv(path, fields, rows):
    with path.open("w", encoding="utf-8", newline="") as destination:
        writer = csv.DictWriter(destination, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def read_acs(path, summary_level, level, fips_pattern, variant="0000", member=None):
    domains = {}
    pattern = re.compile(f"{summary_level}{variant}US({fips_pattern})")
    with ZipFile(path).open(member or f"{summary_level}/B17001.csv") as archive:
        # The upstream file uses a single-byte encoding for accented place names.
        for row in csv.DictReader(io.TextIOWrapper(archive, encoding="cp1252")):
            measure = ACS_MEASURES.get(row["ORDER"])
            match = pattern.fullmatch(row["GEOID"])
            if measure is None or match is None:
                continue
            fips = match.group(1)
            domain = domains.setdefault(fips, {})
            if measure in domain:
                raise ValueError(f"Duplicate {measure} for {row['GEOID']}")
            try:
                values = tuple(int(row[key]) for key in ACS_SOURCE_VALUES)
            except (TypeError, ValueError):
                values = ()
            # Census SDR pseudo-estimates can be signed even for count data.
            # Published point counts, margins and standard errors cannot.
            if not values or any(value < 0 for value in values[:len(ACS_PUBLISHED_VALUES)]):
                domain[measure] = None
                continue
            domain[measure] = dict(zip(
                ACS_FIELDS, (row["GEOID"], row["NAME"], level, measure, *values)
            ))
    return domains


def complete(domain):
    return set(domain) == set(ACS_MEASURES.values()) and all(domain.values())


def extract_acs(sources, destination):
    states = read_acs(sources[0], "040", "state", r"[0-9]{2}")
    counties = read_acs(sources[1], "050", "county", r"[0-9]{5}")
    members = {}
    for fips, domain in counties.items():
        members.setdefault(fips[:2], []).append((fips, domain))

    # Geography selection uses the number of counties, not the observed overlap.
    eligible = []
    for fips, domain in states.items():
        # Puerto Rico and DC are outside the set of 50 states.
        if fips == "11" or not 1 <= int(fips) <= 56 or not complete(domain):
            continue
        partition = sorted(members.get(fips, []))
        if len(partition) > 1 and all(complete(area) for _, area in partition):
            eligible.append((len(partition), fips, partition))
    if not eligible:
        raise ValueError("No eligible multi-county state")
    count, fips, partition = min(eligible)
    domains = [states[fips], *(area for _, area in partition)]
    rows = [domain[measure] for domain in domains for measure in ACS_MEASURES.values()]
    write_csv(destination, ACS_FIELDS, rows)
    print(f"Selected {domains[0]['below_poverty']['area']} ({count} counties; state FIPS {fips}).")


def extract_acs_metro(sources, destination, legacy=False):
    member = "B17001.csv" if legacy else None
    metros = read_acs(sources[0], "310", "metro", "37980", "00" if legacy else "M700", member)
    counties = read_acs(sources[1], "050", "county", r"[0-9]{5}", "00" if legacy else "0000", member)
    domains = [(True, metros.get("37980", {}))] + [
        (fips in PHILADELPHIA_COUNTIES, counties.get(fips, {}))
        for fips in sorted(DELAWARE_COUNTIES | PHILADELPHIA_COUNTIES)
    ]
    if not all(complete(domain) for _, domain in domains):
        raise ValueError("Missing a metro or county replicate record")
    rows = [dict(domain[measure], in_metro=int(member))
            for member, domain in domains for measure in ACS_MEASURES.values()]
    write_csv(destination, (*ACS_FIELDS, "in_metro"), rows)


def extract_cchs(sources, destination):
    areas = {}
    dimension = (b'"Total, 18 years and over","Both sexes",'
                 b'"Sense of belonging to local community, somewhat strong or very strong",')
    with ZipFile(sources[0]).open("13100972.csv") as archive:
        # Filter before decoding the full archive. The remaining rows fit in memory.
        lines = [archive.readline().decode("utf-8-sig")]
        for line in archive:
            if line.startswith(b'"2023/2024"') and dimension in line:
                lines.append(line.decode("utf-8"))
    for row in csv.DictReader(lines):
        geo = row["GEO"]
        if geo != "British Columbia" and not geo.endswith(
            " Health Service Delivery Area, British Columbia"
        ):
            continue
        column = CCHS_CHARACTERISTICS.get(row["Characteristics"])
        if column is None:
            continue
        if row["STATUS"] or row["SYMBOL"] or not row["VALUE"]:
            raise ValueError(f"Unavailable or quality-flagged estimate for {geo}: {column}")
        area = areas.setdefault(row["DGUID"], {"geography": geo, "dguid": row["DGUID"]})
        if column in area:
            raise ValueError(f"Duplicate estimate for {geo}: {column}")
        area[column] = row["VALUE"]
    if len(areas) != 17 or any(set(area) != set(CCHS_FIELDS) for area in areas.values()):
        raise ValueError("Unexpected source schema or incomplete BC geography partition")
    write_csv(destination, CCHS_FIELDS, (areas[key] for key in sorted(areas)))


def rebuild(kind, paths):
    specifications = SOURCES[kind]
    for source, (_, _, expected) in zip(paths, specifications):
        actual = archive_hash(source)
        if actual != expected:
            raise ValueError(f"Checksum mismatch for {source.name}: expected {expected}, got {actual}")

    output_name = {"acs": "acs_b17001.csv", "acs-metro": "acs_metro_b17001.csv",
                   "acs-metro-2019": "acs_metro_b17001_2019.csv", "cchs": "cchs_bc.csv"}[kind]
    output = REPO / "inst" / "extdata" / output_name
    if kind.startswith("acs-metro"):
        extract_acs_metro(paths, output, legacy=(kind == "acs-metro-2019"))
    else:
        {"acs": extract_acs, "cchs": extract_cchs}[kind](paths, output)
    print(f"{output.relative_to(REPO)} SHA-256 {archive_hash(output)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", choices=tuple(SOURCES))
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--download", action="store_true", help="fetch the pinned public archives")
    mode.add_argument("--archives", nargs="+", type=Path, help="use existing source ZIP files")
    args = parser.parse_args()
    packages = SOURCES[args.dataset]
    if args.archives:
        if len(args.archives) != len(packages):
            parser.error(f"{args.dataset} needs {len(packages)} source archive(s)")
        rebuild(args.dataset, args.archives)
        return

    with tempfile.TemporaryDirectory(prefix=".survey-download-", dir=REPO.parent) as work:
        paths = []
        for filename, url, _ in packages:
            path = Path(work) / filename
            subprocess.run(["curl", "-fLsS", "--max-time", "120", url, "-o", str(path)],
                           check=True)
            paths.append(path)
        rebuild(args.dataset, paths)


if __name__ == "__main__":
    main()
