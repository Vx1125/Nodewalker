"""Offline regression cases for Material Finder coverage."""
import unittest

from test_recipes import effective_rows, source_types, disenchant_outputs


class RecipeCoverage(unittest.TestCase):
    def test_disenchant_includes_remainder_ignores_quantities(self):
        group = dict(enumerate([10940, 80, 1, 2, 10938, 0, 1, 2], 1))
        other = dict(enumerate([14344, 100, 1, 1], 1))
        self.assertEqual(disenchant_outputs({1: group, 9: other}), {10940, 10938, 14344})

    def test_bad_reference_cannot_silently_hide_outputs(self):
        for tables in ({}, {1: {1: 14344}}, {2: {1: 0, 2: 100, 3: 1, 4: 1}}):
            with self.assertRaises(ValueError):
                disenchant_outputs(tables)

    def test_catalog_metadata_does_not_duplicate_reagents(self):
        base = ('base', 'alchemy', 'Oil', 1, [(3, 2)], 'R')
        by_name = ('catalog', 'alchemy', 'Oil', 2, [(4, 1)], 'C')
        by_item = ('catalog', 'alchemy', 'Oil variant', 1, [], 'C')
        other = ('catalog', 'cooking', 'Oil', 1, [], 'C')
        self.assertEqual(list(effective_rows([base, by_name, by_item, other])), [base, other])

    def test_spells_and_catalog_only_rows_remain_distinct(self):
        base = ('base', 'enchanting', 'A', None, [], 'R')
        extra = ('catalog', 'enchanting', 'B', None, [], 'C')
        rows = [base, extra, extra]
        self.assertEqual(list(effective_rows(rows)), rows)

    def test_nonempty_object_sources_count(self):
        self.assertEqual(source_types({'obj': [1], 'loot': [], 'skin': []}), ['obj'])
        self.assertEqual(source_types({'obj': []}), [])


if __name__ == '__main__':
    unittest.main()
