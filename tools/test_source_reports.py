"""Regression checks for source report validation. Run python tools/test_source_reports.py."""
import tempfile
import unittest
from pathlib import Path

import test_sources as audit


class SourceReports(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / 'rejected_sources.csv'
        self.addCleanup(audit.FAIL.clear)
        self.counts = {'rejected': 2, 'rejected_by_reason': {'loot/no-spawns': 1, 'vendor/unplaceable': 1}}
        self.items = {1: {'skin': [11, 1, 1, 1]}, 2: {}}
        self.cov = {
            '1': {'skin_kept': 1, 'skin_candidates': 1, 'loot_kept': 0, 'loot_candidates': 1},
            '2': {'skin_kept': 0, 'skin_candidates': 0, 'loot_kept': 0, 'loot_candidates': 0},
        }
        self.csv = ('item,method,reason,detail\n'
                    '1,loot,no-spawns,no coordinates\n'
                    '3,vendor,unplaceable,outside world\n')

    def validate(self, required=False):
        return audit.check_rejections(self.path, self.counts, self.cov, self.items, required)

    def test_missing_csv_reports_partial_or_fails_strict(self):
        self.assertFalse(self.validate())
        self.assertEqual(audit.FAIL, [])
        self.assertFalse(self.validate(required=True))
        self.assertIn('rejected_sources.csv missing', audit.FAIL[0])

    def test_summary_detects_candidate_loss(self):
        self.cov['1']['loot_candidates'] = 2
        self.validate()
        self.assertIn('coverage loot:', audit.FAIL[0])

    def test_summary_detects_missing_item(self):
        del self.cov['2']
        self.validate()
        self.assertIn('item IDs differ', audit.FAIL[0])

    def test_full_includes_vendors_outside_item_table(self):
        self.path.write_text(self.csv, encoding='utf-8')
        self.assertTrue(self.validate(required=True))
        self.assertEqual(audit.FAIL, [])

    def test_csv_is_always_checked_even_when_totals_balance(self):
        self.path.write_text(self.csv.replace('1,loot', '2,loot'), encoding='utf-8')
        self.validate()
        self.assertEqual(len(audit.FAIL), 2)
        self.assertIn('coverage', audit.FAIL[0])

    def test_missing_detail_rejected(self):
        self.path.write_text(self.csv.replace('no coordinates', ''), encoding='utf-8')
        self.validate()
        self.assertIn('missing reason/detail', audit.FAIL[0])

    def test_wrong_reason_rejected(self):
        self.path.write_text(self.csv.replace('no-spawns', 'city-only'), encoding='utf-8')
        self.validate()
        self.assertIn('reasons differ', audit.FAIL[0])


if __name__ == '__main__':
    unittest.main()
