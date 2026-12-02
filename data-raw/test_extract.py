"""Regression tests for the ACS source fields used by the frozen snapshots."""

import csv
import io
import unittest
from zipfile import ZipFile

from extract import ACS_SOURCE_VALUES, read_acs


class ACSFieldsTest(unittest.TestCase):
    def read_count(self, **patched):
        row = dict.fromkeys(ACS_SOURCE_VALUES, "20")
        row.update(ORDER="2", GEOID="0400000US10", NAME="Delaware")
        row.update(patched)
        table = io.StringIO(newline="")
        writer = csv.DictWriter(table, fieldnames=list(row))
        writer.writeheader()
        writer.writerow(row)
        source = io.BytesIO()
        with ZipFile(source, "w") as archive:
            archive.writestr("040/B17001.csv", table.getvalue())
        source.seek(0)
        return read_acs(source, "040", "state", r"[0-9]{2}")["10"]["below_poverty"]

    def test_sdr_replicates_can_be_negative_or_zero(self):
        record = self.read_count(Var_Rep1="-1", Var_Rep2="0")
        self.assertIsNotNone(record, "Signed SDR pseudo-estimates are valid")
        self.assertEqual((record["rep01"], record["rep02"]), (-1, 0))

    def test_published_fields_reject_negative_values_and_sentinels(self):
        for field, value in (("ESTIMATE", "-666666666"), ("MOE", "-1"), ("SE", "-1")):
            with self.subTest(field=field):
                self.assertIsNone(self.read_count(**{field: value}))

    def test_incomplete_replicates_are_rejected(self):
        self.assertIsNone(self.read_count(Var_Rep80=""))


if __name__ == "__main__":
    unittest.main(verbosity=2)
