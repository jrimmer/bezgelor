import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import salvage_client_check as sc  # noqa: E402


class VerdictTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # client-derived tables are absent from a clean public checkout: skip there
        for name in ('items.json', 'Salvage.json', 'SalvageException.json'):
            if not os.path.exists(os.path.join(sc.DATA, name)):
                raise unittest.SkipTest('needs the game data tables (%s)' % name)
        cls.items, cls.by_type, cls.exceptions = sc.load()

    def v(self, item_id, level=15):
        return sc.verdict(item_id, self.items, self.by_type, self.exceptions, level)[0]

    def test_ordinary_armour_lights_for_a_level_15_player(self):
        # 1219 (type 15, flags 0x4000), 1138 (type 15, plain), 1463 (type 1)
        for i in (1219, 1138, 1463):
            self.assertTrue(self.v(i), i)

    def test_the_no_salvage_flag_refuses(self):
        # 84804: Item2 flags 257 = 0x101; the server's own rule does not look at this bit
        self.assertFalse(self.v(84804))

    def test_player_level_below_the_formula_refuses_ordinary_items_only(self):
        self.assertFalse(self.v(1219, level=7))
        # exception row without bit 0 (quest item 32895) is refused too; with bit 0 (rucksack 80875) it passes
        self.assertFalse(self.v(32895, level=7))
        self.assertTrue(self.v(80875, level=7))


if __name__ == '__main__':
    unittest.main()
