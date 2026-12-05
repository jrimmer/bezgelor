#!/usr/bin/env python3
"""The structure units of the Warplot plugs: which creature stands for a plug in a match, by upgrade tier.

A Warplot plug (HousingPlugItem with a HousingWarplotPlugInfo row) is named "<Family>: <grade>" (Silo: Basic,
Silo: Reinforced, ...). In a match it is a creature the enemy destroys, its "Structure Unit": Creature2 rows named
"Warplot Plug - <Family> Structure Unit - Base" (upgrade tier 0), "- Variant 1" / "- Var 1" (tier 1) and
"- Variant 2" / "- Var 2" (tier 2). The tables have no column between the two, so the link is the family name (derived by name; the
families whose name differs are listed in ALIASES).

Writes `apps/bezgelor_data/priv/data/warplot_structures.json`:

    {"plugs": {"<plug item id>": {"family", "tiers": [creature base, variant 1, variant 2]}}, "unmatched": [...]}

Usage (from the repository root):

    python3 -I tools/housing/generate_warplot_structures.py --client-db <DB>
"""
import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'tbl_extractor'))
DATA = os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'data')

# Plug family -> the words its structure unit names (where the creature's name differs from the plug's).
ALIASES = {
    'Warbot Factory': 'Bot Factory: Warbot',
    'Chompacabra Creature Pen': 'Chompacabra Pen',
    'Intraplot Transport Center': 'Interplot Transport',
    'Gas Processing Plant': 'Gas Factory',
    'Attack Ship Center': 'Attack Ship Structure Unit',
}


def norm(s):
    return re.sub(r'[^a-z0-9]+', ' ', s.lower()).strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--client-db', required=True)
    ap.add_argument('--texts', default=None, help='texts.json (id -> string) for the plug names')
    ap.add_argument('--out', default=os.path.join(DATA, 'warplot_structures.json'))
    args = ap.parse_args()

    from tbl_extractor import TblExtractor

    def table(name):
        return TblExtractor(os.path.join(args.client_db, name + '.tbl')).extract()

    texts = json.load(open(args.texts, encoding='utf-8')) if args.texts else {}
    texts = texts.get('texts', texts)
    plugs = {r['ID']: r for r in table('HousingPlugItem')}
    infos = table('HousingWarplotPlugInfo')
    units = [c for c in table('Creature2')
             if 'Warplot Plug' in (c.get('description') or '') and 'Structure Unit' in c['description']
             and 'DEPRECATE' not in c['description']]

    def tier_of(desc):
        if re.search(r'Var(iant)? 2', desc): return 2
        if re.search(r'Var(iant)? 1', desc): return 1
        return 0

    out, unmatched = {}, []
    for info in infos:
        plug = plugs.get(info['housingPlugItemId'])
        if not plug:
            continue
        name = texts.get(str(plug['localizedTextIdName']), '')
        family = name.split(':')[0].strip()
        want = norm(ALIASES.get(family, family))
        tiers = [None, None, None]
        for u in units:
            if want and want in norm(u['description']):
                t = tier_of(u['description'])
                if tiers[t] is None or 'Base' in u['description']:
                    tiers[t] = u['ID']
        if tiers[0] is None:
            unmatched.append({'plug': plug['ID'], 'name': name})
            continue
        tiers = [t or tiers[0] for t in tiers]
        out[str(plug['ID'])] = {'family': family, 'tiers': tiers}

    with open(args.out, 'w', encoding='utf-8') as f:
        json.dump({'source': 'client tables HousingPlugItem, HousingWarplotPlugInfo, Creature2 '
                             '(tools/housing/generate_warplot_structures.py)',
                   'provenance': 'derived',
                   'basis': 'the plug family name in the structure unit Creature2 description; Base / Variant 1 / '
                            'Variant 2 are the in-match upgrade tiers 0 / 1 / 2',
                   'plugs': out, 'unmatched': unmatched}, f, indent=1)
        f.write('\n')
    print('%d plugs with structure units, %d unmatched -> %s' % (len(out), len(unmatched), args.out))
    for u in unmatched:
        print('  unmatched', u['plug'], u['name'])


if __name__ == '__main__':
    main()
