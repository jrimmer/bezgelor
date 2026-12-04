#!/usr/bin/env python3
"""Write apps/bezgelor_data/priv/data/guess_index.json: what `!guess` tells a player.

    python3 -I tools/provenance/guess_index.py            # (re)write the file
    python3 -I tools/provenance/guess_index.py --check    # exit 1 when the committed copy is stale

A compact JSON the game server loads at start-up (BezgelorData.Guesses), so the game never parses
Markdown. It is built from the same sources, by the same rules, as the documents it summarises:

  * the fidelity levels of the zones and instances: ZONES of tools/community/fidelity_map.py and
    LEVELS / WORLD_BOSS of tools/community/instance_results.py (docs/community/fidelity-map.md);
  * the labelled guesses of a creature: the records with `provenance: "guess"` found under that
    creature in apps/bezgelor_data/priv/data/instances/*.json (the rules of tools/provenance/report.py,
    which writes docs/community/wildstar-delta.md), the quest spawns we placed ourselves
    (designed_spawns.json), the open-world drop pool it draws from (loot/families.json, classified
    as a whole by apps/bezgelor_data/priv/provenance.json), the public events that name it
    (the `public_event*.json` files the registry lists) and the patrol path it walks when a spawn
    names one (patrol_paths.json);
  * the vendors whose stock is our own choice (the `guess` records of vendor_stock.json; the others
    carry the list of an archived retail page).

The per-file provenance rules (provenance + basis) are the ones tools/provenance/report.py applies;
`report.nonempty/1` and `report.citation/2` are reused, while the event files' shape needs a small
walk of its own (`record_ids`). Every drop-pool guess shares the one top-level `loot_basis` line
instead of repeating it per creature, so the file stays under its size cap.

No timestamps: the same inputs give the same bytes.
"""
import collections
import json
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'ground_truth'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'community'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'provenance'))

import fidelity_map as fm  # noqa: E402
import fidelity_scale as fs  # noqa: E402
import instance_results as ir  # noqa: E402
import report  # noqa: E402
from scope import Ours  # noqa: E402
from gt_common import jload  # noqa: E402

DATA = os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'data')
OUT = os.path.join(DATA, 'guess_index.json')

MAX_GUESSES = 8      # lines kept per creature
MAX_BASIS = 160      # characters of a basis kept
MAX_EVENTS = 2       # public-event lines kept per creature
MAX_PATROLS = 1      # patrol lines kept per creature
SIZE_LIMIT = 1_500_000   # bytes; loaded into ETS at start-up, so it stays small (raised from 1 MB when vendor and open-world guesses combined)

# The scale of docs/community/fidelity-map.md (tools/community/fidelity_scale.py): the word of each level and
# what a player is told in a zone or an instance.
LEVELS = {'words': fs.NAMES, 'zone': fs.PLAYER['zone'], 'instance': fs.PLAYER['instance']}


def load(path):
    with open(path, encoding='utf8') as f:
        return json.load(f)


# The committed index must not carry the client's text: a name is stored as the text id
# `texts.json` keys it by, and `BezgelorData.Names` resolves it at load. Our own text (a design
# label, a basis/citation) is kept as the string. `ref(value)` is the one place that decides.
_TEXTS = None
_TEXT_IDS = None


def texts():
    global _TEXTS
    if _TEXTS is None:
        _TEXTS = jload('texts.json')['texts']  # the extracted table, from BEZGELOR_DATA_DIR when it is set
    return _TEXTS


def text_id(value):
    """The text id whose string is `value`, or None when the client text has no such value."""
    global _TEXT_IDS
    if _TEXT_IDS is None:
        _TEXT_IDS = {}
        for k, v in texts().items():
            if isinstance(v, str):
                prev = _TEXT_IDS.get(v)
                if prev is None or int(k) < prev:
                    _TEXT_IDS[v] = int(k)  # several ids may share a string: the smallest is stable
    return _TEXT_IDS.get(value)


def ref(value):
    """`value` as the index stores it, so that the committed file carries no client string.

    A value that is the client's text becomes `{"text_id": N}`. An annotation in the instance
    data of the shape `name (note)` is split, so a name and its note each become a text id
    (`{"text_id": N, "note_text_id": M}`) rather than one copied string. A note of our own
    stays a string (`{"text_id": N, "note": "..."}`). Our own text (a design label, a
    citation) and `None` are kept as they are; `BezgelorData.Names.resolve/1` resolves all of
    these when the index is read."""
    if value is None:
        return None
    tid = text_id(value)
    if tid is not None:
        return {'text_id': tid}
    m = re.match(r'^(.*) \((.*)\)$', value)
    if m:
        name, note = m.group(1), m.group(2)
        name_id, note_id = text_id(name), text_id(note)
        if name_id is not None and note_id is not None:
            return {'text_id': name_id, 'note_text_id': note_id}
        if name_id is not None:
            return {'text_id': name_id, 'note': note}
        if note_id is not None:
            return {'name': name, 'note_text_id': note_id}
    return value


def clip(s, n=MAX_BASIS):
    s = re.sub(r'\s+', ' ', s or '').strip()
    s = re.sub(r'\[[A-Z]{1,4}\]:?\s*', '', s)   # source keys such as [BW] mean nothing to a player
    if len(s) > n:
        # a long basis mixes what is known and what is not: keep the parts that say "guess"
        parts = [p for p in re.split(r'(?<=[.;]) ', s) if re.search(r'guess|designed|chosen', p, re.I)]
        if parts:
            s = ' '.join(parts)
    return s if len(s) <= n else s[:n - 3].rstrip() + '...'


def own_basis(own, inherited):
    """A record's own basis when it says something, else the inherited one. A basis that is only a
    client string (a phase label such as "Opening", not a reason) is kept as the text id that
    spells it: the line reaches a player and the index carries no client text, since
    `BezgelorData.Guesses` resolves it at load, as it resolves `what`."""
    if not (isinstance(own, str) and own.strip()):
        return inherited
    return basis_ref(own)


def basis_ref(value):
    """A basis as the index stores it: our own reason stays a string, a value that is exactly a
    client string (a phase label) becomes the text id that spells it. Unlike a name, a basis is
    not split at a trailing annotation: it is our sentence, not a client name."""
    if isinstance(value, str):
        tid = text_id(value)
        return {'text_id': tid} if tid is not None else value
    return value


def clip_basis(value):
    """`clip` of a basis that may already be a text reference (which is not clipped)."""
    if isinstance(value, dict):
        return value
    return basis_ref(clip(value))


def ids_of(o):
    """Creature ids named by a record: creature_id (int or {normal, veteran}), creature_ids, creatures[]."""
    out = []

    def add(v):
        if isinstance(v, bool):
            return
        if isinstance(v, int):
            out.append(v)
        elif isinstance(v, dict):
            for k in ('normal', 'veteran'):
                if isinstance(v.get(k), int):
                    out.append(v[k])

    add(o.get('creature_id'))
    for v in o.get('creature_ids') or []:
        add(v)
    for c in o.get('creatures') or []:
        if isinstance(c, dict):
            add(c.get('creature_id'))
    return sorted(set(out))


def instance_docs(doc):
    return doc['instances'] if isinstance(doc.get('instances'), list) else [doc]


def instance_level(entry):
    lvl = str(entry['level'])
    return lvl.replace('-', ' to ')


# -- open-world guesses ----------------------------------------------------------------
# report.nonempty/1 and report.citation/2 are reused for the per-file provenance rules; the event
# and patrol shapes need a small walk of their own (record_ids) to find the creature ids they name.

def file_class(reg, name):
    """`(provenance, basis)` of a whole file in the registry, or `(None, None)`."""
    c = reg.get('files', {}).get(name)
    return (c.get('provenance'), c.get('basis')) if c else (None, None)


def guess_basis(o, inherited):
    """The basis report.py would show for a record: its own, then a citation on `source`, else inherited."""
    for b in (o.get('basis'), report.citation(o)):
        if report.nonempty(b):
            return b
    return inherited


def event_files(reg):
    """The generated public-event files the registry lists, wherever an event carries provenance."""
    return sorted(f for f in reg.get('records', {})
                  if f.endswith('.json') and os.path.basename(f).startswith('public_event'))


def record_ids(o):
    """Every creature id a guess-labelled record names, wherever it nests.

    `ids_of` reads the instance shape (`creature_id`, `creature_ids`, `creatures`); events and
    patrols also use `kill` / `spawn` lists and a `credit` block whose `interact` / `activate`
    entries point at the creatures credited by an objective, so this walks the whole record.
    Only the keys that name a creature are followed, never id-like numbers elsewhere; the caller
    keeps only ids the creature table knows.
    """
    out = set()

    def add(v):
        if isinstance(v, bool):
            return
        if isinstance(v, int):
            out.add(v)
        elif isinstance(v, list):
            for x in v:
                add(x)
        elif isinstance(v, dict):
            for k in ('normal', 'veteran'):
                add(v.get(k))

    def walk(v):
        if isinstance(v, dict):
            for k, x in v.items():
                if k in ('creature_id', 'creature_ids', 'kill', 'boss_creature_id', 'spawn',
                         'interact', 'activate'):
                    add(x)
                else:
                    walk(x)
        elif isinstance(v, list):
            for x in v:
                walk(x)

    walk(o)
    return out


def instance_creature_ids():
    """Every creature id named by a built instance (its spawns, encounters and nested records)."""
    out = set()
    for fn in os.listdir(os.path.join(DATA, 'instances')):
        if fn.endswith('.json'):
            for inst in instance_docs(load(os.path.join(DATA, 'instances', fn))):
                _collect_ids(inst, out)
    return out


def lootable_creatures(ours):
    """Open-world creature ids with a drop pool, by the test `Loot.Profile.lootable?/1` applies.

    `Loot.Profile` gives a creature a family when its Creature2ModelInfo maps to one in
    loot/families.json, and gives a ranked creature whose Creature2 row names no model
    (`model_info_id` nil or 0) the designed humanoid fallback; either way its Creature2Difficulty
    id must be a rank (1..24). The creatures of a built instance are left to their fight. Only the
    retail spawn captures say where it stands, so an unspawned creature is not an open-world one.
    """
    models = load(os.path.join(DATA, 'loot', 'families.json'))['models']
    instance_ids = instance_creature_ids()
    out = set()
    for zs in load(os.path.join(DATA, 'creature_spawns.json'))['zone_spawns']:
        for s in zs['creature_spawns']:
            cid = s['creature_id']
            if cid in instance_ids:
                continue
            c = ours.creatures.get(cid)
            if not c or not 1 <= (c.get('difficulty_id') or 0) <= 24:
                continue
            mid = c.get('model_info_id')
            if str(mid) in models or mid in (None, 0):
                out.add(cid)
    return out


def _collect_ids(o, out):
    """The creature ids of an instance document (its spawns, encounters and nested records)."""
    if isinstance(o, dict):
        for k, v in o.items():
            if k in ('creature_id', 'boss_creature_id'):
                if isinstance(v, int) and not isinstance(v, bool):
                    out.add(v)
                elif isinstance(v, dict):
                    for kk in ('normal', 'veteran'):
                        if isinstance(v.get(kk), int):
                            out.add(v[kk])
            elif k == 'creature_ids' and isinstance(v, list):
                out.update(x for x in v if isinstance(x, int) and not isinstance(x, bool))
            else:
                _collect_ids(v, out)
    elif isinstance(o, list):
        for v in o:
            _collect_ids(v, out)


def event_guesses(ours, reg):
    """creature id -> [(event name, basis)] for the open-world public events that name it.

    Every generated event file is read. A creature of a built instance has its own fight and its
    own guesses from the instance walk, and an event line there is the fight's, not the
    creature's; so only non-instance creatures are returned.
    """
    instance_ids = instance_creature_ids()
    out = collections.defaultdict(list)
    for fn in event_files(reg):
        for ev in load(os.path.join(DATA, fn)).get('events') or []:
            if ev.get('provenance') != 'guess':
                continue
            basis = clip_basis(guess_basis(ev, file_class(reg, fn)[1] or ''))
            name = ev.get('name') or ('event %s' % ev.get('id'))
            named = record_ids(ev) & set(ours.creatures)
            for cid in sorted(named - instance_ids):
                out[cid].append((name, basis))
    return out


def patrol_guesses(ours, reg):
    """creature id -> [(path name, basis)] for the patrol routes we placed (patrol_paths.json).

    NexusForever's entity_splines.json is a reference import and is not read; only the named paths
    we wrote in patrol_paths.json are ours. A spawn opts into one with `patrol_path`; the retail
    captures instead carry `patrol_path_id` (an entity_spline reference), so today this yields no
    lines for the captured spawns and is kept for the designed spawns that name a path.
    """
    prov, basis = file_class(reg, 'patrol_paths.json')
    if prov != 'guess':
        return {}
    named = load(os.path.join(DATA, 'patrol_paths.json'))['patrol_paths']
    basis = clip_basis(basis or 'the route is a hand-written placeholder')
    out = collections.defaultdict(list)
    for zs in load(os.path.join(DATA, 'creature_spawns.json'))['zone_spawns']:
        for s in zs['creature_spawns']:
            path = s.get('patrol_path')
            if path in named:
                out[s['creature_id']].append((named[path].get('name', path), basis))
    return out


def build():
    ours = Ours()
    names = [z[0] for z in fm.ZONES]
    zone_of = fm.zone_resolver(ours, set(names))

    def name_of(zid):
        return ours.text(ours.zones[zid]['name_text_id']) if zid in ours.zones else None

    # A rated zone is the fidelity map's ZONES entry, by name. The index stores its WorldZone id,
    # not its name (the name is the client's text; `BezgelorData.Names.name(:zone, id)` resolves
    # it). The canonical id is the smallest WorldZone named like the map's that is the outermost
    # of its same-named chain (its parent has another name); a sub-zone maps to it.
    rated_names = {z[0] for z in fm.ZONES}
    canonical = {}
    for zid in sorted(ours.zones):
        n = name_of(zid)
        if n in rated_names and name_of(ours.zones[zid].get('parent_zone_id')) != n:
            canonical.setdefault(n, zid)
    zones = {}
    for zid in sorted(ours.zones):
        n = zone_of(zid)
        if n in canonical:
            zones[str(zid)] = canonical[n]
    rated = {str(canonical[z[0]]): {'level': z[2], 'kind': z[1]}
             for z in fm.ZONES if z[0] in canonical}

    levels_by_slug = {e['slug']: e for e in ir.LEVELS + [ir.WORLD_BOSS]}

    creatures = collections.OrderedDict()
    instances = collections.OrderedDict()
    placed = collections.defaultdict(lambda: [0, 0])  # creature id -> [guessed placements, placements]

    def entry(cid):
        return creatures.setdefault(cid, {'guesses': []})

    files = sorted(f for f in os.listdir(os.path.join(DATA, 'instances')) if f.endswith('.json'))
    for fn in files:
        doc = load(os.path.join(DATA, 'instances', fn))
        for inst in instance_docs(doc):
            slug = inst.get('slug')
            if not slug:
                continue
            meta = levels_by_slug.get(slug)
            # The instance's name is client text (its World's localizedTextIdName or its own): store
            # the text id, not the string (BezgelorData.Names resolves it).
            rec = {'name': ref(inst.get('name')), 'kind': inst.get('kind'), 'world_id': inst.get('world_id')}
            if meta:
                rec['level'] = instance_level(meta)
                if meta.get('level_override'):
                    rec['creature_levels'] = {k: str(v).replace('-', ' to ') for k, v in sorted(meta['level_override'].items())}
            instances[slug] = rec

            for s in inst.get('spawns') or []:
                for cid in ids_of(s):
                    placed[cid][1] += 1
                    placed[cid][0] += s.get('provenance') == 'guess'

            def walk(o, ids, label, basis, in_spawns):
                if isinstance(o, dict):
                    own = ids_of(o)
                    ids = own or ids
                    name = o.get('name') if isinstance(o.get('name'), str) else None
                    label = name or label
                    b = own_basis(o.get('basis'), basis)
                    if o.get('provenance') == 'guess' and ids and not in_spawns:
                        for cid in ids:
                            e = entry(cid)
                            e.setdefault('instance', slug)
                            what = ref(name) if name else 'the fight as a whole'
                            e['guesses'].append({'what': what, 'basis': clip_basis(b)})
                    for k, v in o.items():
                        walk(v, ids, label, b, in_spawns or k == 'spawns')
                elif isinstance(o, list):
                    for v in o:
                        walk(v, ids, label, basis, in_spawns)

            walk(inst, [], inst.get('name') or slug, '', False)

            for e in inst.get('encounters') or []:
                for cid in ids_of(e):
                    c = entry(cid)
                    c['instance'] = slug
                    c['encounter'] = ref(e.get('name')) if e.get('name') else e.get('id')
                    if e.get('name'):
                        c['name'] = ref(e['name'])

    # quest spawns we placed ourselves
    for sp in load(os.path.join(DATA, 'designed_spawns.json'))['spawns']:
        cid = sp.get('creature_id')
        if isinstance(cid, int):
            placed[cid][1] += 1
            placed[cid][0] += sp.get('provenance') == 'guess'
            if sp.get('provenance') == 'guess':
                e = entry(cid)
                e.setdefault('quest_spawn', True)

    # the creatures that already had a purpose before the open-world pass (a fight, a quest spawn,
    # an encounter); an open-world-only creature gets no name, to keep the file small (its id and
    # its drop-pool line are enough for !guess)
    pre_existing = set(creatures)

    # open-world creatures: the drop pool they draw from, the public events that name them, and
    # the patrols we placed. The creature ids come from the retail spawn captures; the guesses
    # are the labelled records of those sources (the rules of tools/provenance/report.py).
    reg = load(os.path.join(ROOT, 'apps', 'bezgelor_data', 'priv', 'provenance.json'))
    open_guess = collections.defaultdict(list)

    def open_add(cid, what, basis):
        g = {'what': what}
        if basis is not None:
            g['basis'] = clip_basis(basis)
        open_guess[cid].append(g)

    # the drop pool: one line per lootable open-world creature, from the pool's own classification.
    # The basis is shared by every creature (top-level `loot_basis`), so it is not repeated here.
    loot_prov, loot_basis = file_class(reg, 'loot/families.json')
    if loot_prov == 'guess':
        for cid in sorted(lootable_creatures(ours)):
            open_add(cid, 'drops', None)

    # public events that name the creature. The event files are read by their own provenance;
    # the instance events already reach the fight through the instance walk above.
    for cid, events in event_guesses(ours, reg).items():
        for name, basis in events[:MAX_EVENTS]:
            open_add(cid, 'it appears in the public event "%s"' % name, basis)

    # patrols we placed ourselves (patrol_paths.json is a hand-written guess)
    for cid, paths in patrol_guesses(ours, reg).items():
        for name, basis in paths[:MAX_PATROLS]:
            open_add(cid, 'it walks the patrol "%s"' % name, basis)

    # fold the open-world guesses in. Each creature keeps its instance guesses first (they name
    # the fight), then the open-world lines the cap has room for; the whole file must stay within
    # SIZE_LIMIT.
    for cid in sorted(open_guess):
        e = entry(cid)
        e.setdefault('guesses', []).extend(open_guess[cid])

    out_creatures = collections.OrderedDict()
    for cid in sorted(creatures):
        e = creatures[cid]
        seen, kept = set(), []
        for g in e.pop('guesses'):
            key = (json.dumps(g['what'], sort_keys=True), json.dumps(g.get('basis'), sort_keys=True))
            if key in seen:
                continue
            seen.add(key)
            kept.append(g)
        n_guessed, n_total = placed.get(cid, [0, 0])
        if not kept and not n_guessed:
            continue
        e['guesses'] = kept[:MAX_GUESSES]
        if len(kept) > MAX_GUESSES:
            e['more'] = len(kept) - MAX_GUESSES
        if n_guessed:
            e['placed'] = [n_guessed, n_total]
        if 'name' not in e and cid in pre_existing:
            cr = ours.creatures.get(cid)
            if cr and ours.text(cr.get('name_text_id')):
                # the creature's own text: its id, so the file carries no client string
                e['name'] = {'text_id': cr['name_text_id']}
        out_creatures[str(cid)] = e

    # vendors whose stock is our own choice: the records labelled guess (the others carry the list of an
    # archived retail page, tools/vendor_inventory_generator.py; vendor_stock.json is what the Store serves).
    inv = load(os.path.join(DATA, 'vendor_stock.json'))['vendor_stock']
    vendors = sorted({v['creature_id'] for v in inv if v.get('provenance') == 'guess'})

    return collections.OrderedDict([
        ('schema', 'bezgelor.guess_index.v1'),
        ('generated_by', 'tools/provenance/guess_index.py'),
        ('levels', LEVELS),
        ('loot_basis', clip_basis(loot_basis) if loot_prov == 'guess' else None),
        ('rated_zones', rated),
        ('zones', zones),
        ('instances', instances),
        ('creatures', out_creatures),
        ('vendors_guessed', vendors),
    ])


def render():
    """One line per top-level key, and per creature or zone: small diffs, no 700 KB single line.

    The large `creatures` object is written one line per creature; a drop-pool guess carries no
    basis of its own because every creature shares the top-level `loot_basis` line.
    """
    index = build()
    lines = ['{']
    keys = list(index)
    for i, key in enumerate(keys):
        value = index[key]
        comma = ',' if i < len(keys) - 1 else ''
        if key in ('creatures', 'zones', 'instances', 'rated_zones') and isinstance(value, dict):
            lines.append(' %s: {' % json.dumps(key))
            items = list(value.items())
            for j, (k, v) in enumerate(items):
                lines.append('  %s: %s%s' % (json.dumps(k), json.dumps(v, ensure_ascii=False, separators=(',', ':')),
                                              ',' if j < len(items) - 1 else ''))
            lines.append(' }%s' % comma)
        else:
            lines.append(' %s: %s%s' % (json.dumps(key), json.dumps(value, ensure_ascii=False, separators=(',', ':')), comma))
    lines.append('}')
    text = '\n'.join(lines) + '\n'
    if len(text.encode('utf8')) > SIZE_LIMIT:
        raise SystemExit('the guess index would be %d bytes, over the %d byte cap: '
                         'lower MAX_GUESSES / MAX_EVENTS or shorten a line' %
                         (len(text.encode('utf8')), SIZE_LIMIT))
    return text


def stale():
    """True when the committed file differs from what the sources give."""
    cur = open(OUT, encoding='utf8').read() if os.path.exists(OUT) else ''
    return cur != render()


def write():
    text = render()
    with open(OUT, 'w', encoding='utf8') as f:
        f.write(text)
    print('wrote', os.path.relpath(OUT, ROOT), '(%d bytes)' % len(text.encode('utf8')))


def main():
    """Also run by tools/provenance/report.py and tools/community/fidelity_map.py, with the same --check."""
    if '--check' in sys.argv:
        if stale():
            print('apps/bezgelor_data/priv/data/guess_index.json is stale: run python3 -I tools/provenance/guess_index.py')
            sys.exit(1)
        return
    write()


if __name__ == '__main__':
    main()
