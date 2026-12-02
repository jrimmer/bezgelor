#!/usr/bin/env python3
"""The buff crafted food gives after eating (`apps/bezgelor_data/priv/data/designed_food_buffs.json`).

Eating crafted food is a channel. Smoked Cubacon (Item2 18489, ItemSpecial 4941) casts Spell4 82357,
a 6 s channel (channelInitialDelay 1000, channelPulseTime 1000, channelMaxTime 6000) whose one effect
is a Proxy of Spell4 82351 (a heal and a Focus VitalModifier) each pulse. Its action bar tooltip
(localizedTextId 702911) says what each pulse restores and that the eater gets a buff for 30 minutes
after eating, and prints that buff's own tooltip with the token `$(spell=34816.cTooltip)`. Spell4
34816 is two UnitPropertyModifier rows lasting 1,800,000 ms (Spell4Effects 69347 and 69348). No client
table links 82357 to 34816: no effect of any spell, no ItemSpecial, Item2, Spell4 column or other
table names 34816. Carbine's server cast it from data the client never had; the tooltip is the
only record of the link.

The rule (derived; docs/design/designed-values.md, "Spells: auras and effects", "Food buffs"): a
Spell4 links to the buff Spell4 N when

  * an ItemSpecial casts it on use (`spell4IdOnActivate`) and an Item2 has that ItemSpecial;
  * it is a channel (`channelMaxTime` > 0);
  * its en-US action bar tooltip prints N's tooltip (`$(spell=N.cTooltip)`), and no effect of the
    spell or of the spells it reaches (AddSpell and the Proxy family) is a row of N;
  * every effect of N lasts (`durationTime` > 0);
  * and there is exactly one such N.

In the 1.7.8 client tables the rule links 16 spells, cast by 267 items; no tooltip of any other
spell an item casts on use (channel or not) prints the tooltip of a spell its effects do not reach. The server casts N on the eater when
the channel's last pulse executes (`BezgelorWorld.Spell.FoodBuffs`): a meal stopped before its end
gives no buff.

    python3 -I tools/food_buffs.py [--client-db DIR] [--lang-file FILE] [--out FILE] [--check]

`--client-db` defaults to $WILDSTAR_DB, else $XDG_DATA_HOME/bezgelor/client-data/DB; `--lang-file`
to the en-US.bin in the `lang` directory beside it. `--check` exits 1 when the committed file would
change (2 without the client tables). The file holds ids and counts only.
"""
import argparse
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'data', 'designed_food_buffs.json')
DATA_HOME = os.path.join(os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share'), 'bezgelor')
sys.path.insert(0, os.path.join(ROOT, 'tools', 'tbl_extractor'))

from language_extractor import LanguageExtractor  # noqa: E402
from tbl_extractor import TblExtractor  # noqa: E402

# Effects that give a spell to the unit or cast it from another: AddSpell, the Proxy family.
GRANTING_EFFECTS = {0x39, 0x13, 0x19, 0x1A, 0x5E, 0x60}
SPELL_TOOLTIP = re.compile(r'\$\(spell=(\d+)\.cTooltip\)')


def load(db, name):
    return TblExtractor(os.path.join(db, name + '.tbl')).extract()


def by_id(rows):
    return {r['ID']: r for r in rows}


def reached(spell_id, spells, effects_of, seen=None):
    """The spell and every spell its effects cast or grant, transitively."""
    seen = set() if seen is None else seen
    if spell_id in seen:
        return seen
    seen.add(spell_id)
    for e in effects_of.get(spell_id, []):
        if e['effectType'] in GRANTING_EFFECTS:
            for key in ('dataBits00', 'dataBits01', 'dataBits02'):
                if e.get(key) in spells:
                    reached(e[key], spells, effects_of, seen)
    return seen


def build(db, texts):
    spells = by_id(load(db, 'Spell4'))
    specials = by_id(load(db, 'ItemSpecial'))
    effects_of = {}
    for e in load(db, 'Spell4Effects'):
        effects_of.setdefault(e['spellId'], []).append(e)

    items_of = {}
    for item in load(db, 'Item2'):
        special = specials.get(item.get('itemSpecialId00') or 0)
        spell_id = (special or {}).get('spell4IdOnActivate') or 0
        if spell_id in spells:
            items_of.setdefault(spell_id, []).append(item['ID'])

    buffs = []
    for spell_id in sorted(items_of):
        spell = spells[spell_id]
        if not spell.get('channelMaxTime'):
            continue
        tooltip = texts.get(spell.get('localizedTextIdActionBarTooltip') or 0) or ''
        own = reached(spell_id, spells, effects_of)
        named = sorted({int(n) for n in SPELL_TOOLTIP.findall(tooltip)} - own)
        named = [n for n in named
                 if effects_of.get(n) and all((e.get('durationTime') or 0) > 0 for e in effects_of[n])]
        if len(named) != 1:
            continue
        buff = named[0]
        buffs.append({
            'spell4_id': spell_id,
            'buff_spell4_id': buff,
            'items': len(items_of[spell_id]),
            'provenance': 'derived',
            'basis': ('Spell4 %d, cast on use by %d items, is a %d ms channel; its action bar tooltip (text %d) '
                      'prints the tooltip of Spell4 %d, which no effect of it reaches and whose %d effects all '
                      'last %d ms' % (spell_id, len(items_of[spell_id]), spell['channelMaxTime'],
                                      spell['localizedTextIdActionBarTooltip'], buff, len(effects_of[buff]),
                                      max(e['durationTime'] for e in effects_of[buff]))),
        })

    return {
        '_comment': ('The buff crafted food gives after eating: generated by tools/food_buffs.py from the client '
                     'tables (the rule is in its docstring). Each entry casts `buff_spell4_id` on the eater when '
                     'the last pulse of the channel `spell4_id` executes (BezgelorWorld.Spell.FoodBuffs).'),
        'buffs': buffs,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--client-db', default=os.environ.get('WILDSTAR_DB') or os.path.join(DATA_HOME, 'client-data', 'DB'))
    parser.add_argument('--lang-file')
    parser.add_argument('--out', default=OUT)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()

    lang = args.lang_file or os.path.join(os.path.dirname(os.path.abspath(args.client_db)), 'lang', 'en-US.bin')
    if not os.path.exists(os.path.join(args.client_db, 'Spell4.tbl')) or not os.path.exists(lang):
        print('no client tables in %s (or no %s)' % (args.client_db, lang), file=sys.stderr)
        sys.exit(2)

    text = json.dumps(build(args.client_db, LanguageExtractor(lang).extract()), indent=1) + '\n'
    if args.check:
        current = open(args.out, encoding='utf8').read() if os.path.exists(args.out) else ''
        if current != text:
            print('%s is stale: run tools/food_buffs.py' % os.path.relpath(args.out, ROOT), file=sys.stderr)
            sys.exit(1)
        return
    with open(args.out, 'w', encoding='utf8') as f:
        f.write(text)
    print('wrote %s' % os.path.relpath(args.out, ROOT))


if __name__ == '__main__':
    main()
