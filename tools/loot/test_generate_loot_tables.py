#!/usr/bin/env python3
"""
Tests for generate_loot_tables.py: helper behaviour, and properties of the
generated tables (apps/bezgelor_data/priv/data/loot). Run:

    python3 -I tools/loot/test_generate_loot_tables.py
"""
import json
import os
import sys
import unittest
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import generate_loot_tables as gen  # noqa: E402

OUT = gen.DEFAULT_OUT
# The unpacked client tables: $WILDSTAR_DATA/DB, else the generator's default (the tests that
# need the client's item names read Item2 from here; they are skipped when it is absent).
DB = Path(os.environ['WILDSTAR_DATA']) / 'DB' if os.environ.get('WILDSTAR_DATA') else gen.DEFAULT_DB


def load(name):
    with open(OUT / f'{name}.json') as f:
        return json.load(f)


def names(items):
    """The client's name of each item: the tables carry the item id, not its text, and the
    server resolves it through Item2.localizedTextIdName (BezgelorData.Names)."""
    with open(gen.TEXTS) as f:
        texts = json.load(f)['texts']
    text_id = {i['ID']: i['localizedTextIdName'] for i in gen.load(DB, 'Item2')}
    return [gen.clean_name(texts.get(str(text_id.get(i['id'], '')), '')) for i in items]


class Helpers(unittest.TestCase):
    def test_words_and_names(self):
        self.assertEqual(gen.words('CragWolf'), 'crag wolf')
        self.assertEqual(gen.norm('Crag Wolf!'), 'cragwolf')
        self.assertEqual(gen.clean_name('Broken Yeti Tooth{p: Broken Yeti Teeth}'), 'Broken Yeti Tooth')

    def test_junk_types_have_body_types(self):
        self.assertEqual(gen.JUNK_TYPE_BODY[229], 'bird')
        self.assertEqual(gen.JUNK_TYPE_BODY[241], 'mechanical')
        self.assertEqual(gen.BODY_MATERIALS['beast'], ['leather', 'pelt', 'bone', 'meat'])


class GeneratedTables(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.families = load('families')
        cls.materials = load('materials')
        cls.gear = load('gear')
        cls.pinata = load('pinata')

    def test_each_junk_item_belongs_to_one_family(self):
        owners = Counter(j['id'] for f in self.families['families'].values() for j in f['junk'])
        self.assertTrue(owners)
        self.assertEqual([i for i, n in owners.items() if n > 1], [])

    @unittest.skipUnless((DB / 'Item2.tbl').exists(), 'no client tables (WILDSTAR_DATA)')
    def test_family_junk_is_named_after_the_family_and_sorted(self):
        for key, f in self.families['families'].items():
            pls = [j['pl'] for j in f['junk']]
            self.assertEqual(pls, sorted(pls), key)
            for j in f['junk']:
                self.assertIn(j['q'], (1, 2), (key, j))
        yeti = self.families['families']['yeti']
        self.assertTrue(all('Yeti' in n for n in names(yeti['junk'])))
        self.assertEqual(yeti['body'], 'beast')

    def test_spawned_families_mostly_have_named_junk(self):
        fams = self.families['families']
        with_junk = sum(1 for f in fams.values() if f['junk'])
        # 47 of the client's creature families have junk named after them (2026-10-11).
        self.assertGreaterEqual(with_junk, 45)

    def test_gear_is_the_world_drop_pool_evenly_spread(self):
        items = self.gear['items']
        self.assertGreater(len(items), 10000)
        self.assertTrue(all(3 <= g['q'] <= 6 for g in items))
        # Bands 5..45: every (band, quality 3-5) has a similar number of items.
        counts = Counter((min(g['rl'] // 5 * 5, 50), g['q']) for g in items if 10 <= g['rl'] < 50)
        for q in (3, 4, 5):
            per_band = [counts[(b, q)] for b in range(10, 50, 5)]
            self.assertTrue(min(per_band) > 0, q)
            self.assertLess(max(per_band) / min(per_band), 1.5, (q, per_band))

    def test_every_class_has_gear_at_every_band(self):
        masks = {int(k): v for k, v in self.gear['class_proficiency'].items()}
        self.assertEqual(sorted(masks), [1, 2, 3, 4, 5, 7])
        for cls, mask in masks.items():
            for band in range(10, 50, 5):
                usable = [g for g in self.gear['items']
                          if band <= g['rl'] < band + 5 and g['q'] == 3 and (g['prof'] == 0 or g['prof'] & mask)]
                self.assertTrue(usable, (cls, band))

    @unittest.skipUnless((DB / 'Item2.tbl').exists(), 'no client tables (WILDSTAR_DATA)')
    def test_material_tiers_rise_with_power_level(self):
        for kind, tiers in self.materials['tiers'].items():
            pls = [t['pl'] for t in tiers]
            self.assertEqual(pls, sorted(pls), kind)
        meat = names(self.materials['tiers']['meat'])
        self.assertIn('Tough Meat', meat)
        self.assertNotIn('Mammodin Flank', meat)

    @unittest.skipUnless((DB / 'Item2.tbl').exists(), 'no client tables (WILDSTAR_DATA)')
    def test_no_pool_drops_a_retired_item(self):
        flags = {i['ID']: i['flags'] for i in gen.load(DB, 'Item2')}
        pools = {
            'junk': [j for f in self.families['families'].values() for j in f['junk']],
            'generic_junk': [j for v in self.families['generic_junk'].values() for j in v],
            'tiers': [m for v in self.materials['tiers'].values() for m in v],
            'family_meat': [m for v in self.materials['family_meat'].values() for m in v],
            'signs': self.materials['signs'],
            'gear': self.gear['items'],
        }
        for pool, items in pools.items():
            retired = [i['id'] for i in items if flags[i['id']] & gen.ITEM_FLAG_DEPRECATED]
            self.assertEqual(retired, [], pool)
        # A tester report: the first system's Sign of Air (29604) and Sign of Logic (29600) dropped
        # at level 15 and above; the signs that drop are the later seven, whatever the level.
        self.assertEqual(sorted(s['id'] for s in self.materials['signs']), list(range(78089, 78096)))

    def test_every_body_material_kind_has_tiers(self):
        for body, kinds in self.materials['body_materials'].items():
            for kind in kinds:
                self.assertTrue(self.materials['tiers'].get(kind), (body, kind))

class PathResources(unittest.TestCase):
    """The Settler hub resource drops (PathSettlerHub item2IdResource00-02) from
    the archived Jabbithole pages (ground_truth/jabbithole_drops.json)."""

    def test_hub_resource_items_are_read_from_every_resource_column(self):
        resources = gen.load_path_resources()
        self.assertIn(14400, resources)
        # Hubs 153-155 (Mystwood Forest, Elderoot Refuge, Bloodbloom Vale).
        self.assertEqual(resources[14400]['column'], 'item2IdResource00')
        self.assertIn(153, resources[14400]['hubs'])
        # The other two columns are read too, and one item may be named by many hubs.
        self.assertEqual({r['column'] for r in resources.values()}, {'item2IdResource00', 'item2IdResource01', 'item2IdResource02'})
        self.assertEqual(resources[14401]['hubs'], resources[14402]['hubs'])

    @unittest.skipUnless((DB / 'Item2.tbl').exists(), 'no client tables (WILDSTAR_DATA)')
    def test_an_archived_page_lists_14400_at_its_recorded_share_as_a_guessed_rate(self):
        with open(gen.TEXTS) as f:
            texts = json.load(f)['texts']
        path = gen.build_path_drops(DB, texts, gen.load(DB, 'Item2'))

        # Elderoot Deathcap (Creature2 36173): 342 of 2845 recorded drops = 12.0%.
        rows = path['creatures'][36173]
        row = next(r for r in rows if r['item_id'] == 14400)
        self.assertEqual((row['count'], row['of']), (342, 2845))
        self.assertEqual(row['chance'], round(342 / 2845, 6))
        # The share is of recorded drops, not kills: using it per kill is a guess.
        self.assertEqual(row['provenance'], 'guess')
        self.assertIn('not a per-kill rate', row['basis'])
        self.assertIn('elderoot-deathcap-27', row['basis'])
        self.assertIn('342 of 2845', row['basis'])

        # The item's own record names the hubs and the page set, with a reference basis.
        item = path['items'][14400]
        self.assertEqual(item['provenance'], 'reference')
        self.assertIn(36173, item['sources'])
        self.assertEqual(row['quality'], 2)

    def test_items_no_archived_page_lists_are_reported_as_unplaced(self):
        with open(OUT / 'path.json') as f:
            path = json.load(f)
        self.assertIn('14400', path['items'])
        self.assertFalse(set(path['items']) & set(path['unplaced']))
        # 6894 is a hub 4/5 resource with no page in the archive.
        self.assertIn(6894, path['unplaced'])
        # Every hub item is either placed or listed as unplaced.
        self.assertEqual({int(k) for k in path['items']} | set(path['unplaced']), set(gen.load_path_resources()))

    @unittest.skipUnless((DB / 'Item2.tbl').exists(), 'no client tables (WILDSTAR_DATA)')
    def test_every_placed_item_is_a_hub_resource_with_a_page(self):
        with open(gen.TEXTS) as f:
            texts = json.load(f)['texts']
        path = gen.build_path_drops(DB, texts, gen.load(DB, 'Item2'))
        resources = gen.load_path_resources()
        for item_id, item in path['items'].items():
            # The rule is general: every item is a hub resource column, category 111, family 29.
            self.assertIn(item_id, resources)
            self.assertEqual(item['category'], gen.CATEGORY_SETTLER_RESOURCE)
            self.assertEqual(item['family'], 29)
            self.assertTrue(item['sources'])
            for cid in item['sources']:
                self.assertIn(item_id, [r['item_id'] for r in path['creatures'][cid]])


class Pinatas(unittest.TestCase):
    def test_pinatas(self):
        cash = load('pinata')['cash']
        self.assertEqual(set(cash), {'copper', 'silver', 'gold', 'platinum'})
        self.assertEqual(load('pinata')['default'], 17512)
        rows = {r['id']: r for r in load('pinata')['rows']}
        self.assertEqual(rows[70]['type'], 225)  # Trash - Claw


if __name__ == '__main__':
    unittest.main()
