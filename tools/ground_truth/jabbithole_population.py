#!/usr/bin/env python3
"""The creatures of a world no capture covers, where Jabbithole's users kept seeing them (designed_spawns.json, role
"population").

    python3 -I tools/ground_truth/jabbithole_population.py JABBITHOLE_SQL WORLD [WORLD ...]

For each Jabbithole creature of the world whose English name is one Creature2 row, its sightings are grouped
(within RADIUS of the group's first sighting); a group seen at least MIN_SIGHTINGS times is a place the creature
lives: one unit at the group's median (each axis). Creatures the world's designed spawns already place (quests,
missions) are left to those. Checked on the captured worlds (22, 51, 426, 1061): where the captures cover the
place well, 80 % of such groups have a captured spawn of the creature within 40 m (median 9 m); the rest are
patrols or event units. Every entry says so (provenance "reference"). The units wander as any creature does
(BezgelorWorld.Zone.Creatures); tools/designed_spawns/spread.py then puts them on the ground, the building
floors and out of the props. Rerunning replaces the world's "population" entries."""
import collections, json, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'designed_spawns'))
import jabbithole_positions as J   # noqa: E402

RADIUS = 40.0
MIN_SIGHTINGS = 5
RESPAWN_MS = 120_000
DATA = os.path.join(os.path.dirname(os.path.dirname(HERE)), 'apps/bezgelor_data/priv/data/')


def groups(points):
    out = []
    for p in points:
        for g in out:
            if math.dist((p[0], p[2]), (g[0][0], g[0][2])) <= RADIUS: g.append(p); break
        else: out.append([p])
    return [(len(g), [sorted(q[i] for q in g)[len(g) // 2] for i in range(3)]) for g in out]


def main():
    dump, worlds = sys.argv[1], {int(w) for w in sys.argv[2:]}
    import generate as G
    data_dir = os.environ.get('BEZGELOR_DATA_DIR') or os.path.join(G.DATA_HOME, 'data')
    G.DATA = DATA if os.path.exists(DATA + 'Creature2DisplayGroupEntry.json') else G.DATA
    creatures = {}
    for i in range(1, 5):
        for c in G.load('creatures_part%d.json' % i): creatures[c['ID']] = c
    entries = G.display_entries(os.environ.get('WILDSTAR_TBL', 'E:/bezgelor-tools/tbl'))
    by_name = J.creature_names(data_dir)
    J.TABLES = ('creatures', 'coordinates')
    d = J.read_dump(dump)
    seen = collections.defaultdict(list)
    for r in d['coordinates']: seen[r['location_id']].append((float(r['x']), float(r['y']), float(r['z'])))

    path = DATA + 'designed_spawns.json'
    raw = open(path, encoding='utf-8').read(); ds = json.loads(raw)
    ds['spawns'] = [s for s in ds['spawns'] if not (s['world_id'] in worlds and s.get('role') == 'population')]
    have = collections.defaultdict(set)
    for s in ds['spawns']: have[s['world_id']].add(s['creature_id'])
    area = {w: collections.Counter(s['area_id'] for s in ds['spawns'] if s['world_id'] == w).most_common(1) for w in worlds}
    added = collections.Counter()
    for c in d['creatures']:
        w = int(c['worldid']) if c.get('worldid', '').isdigit() else None
        if w not in worlds or c['id'] not in seen: continue
        ids = by_name.get(c['name'].strip().lower(), set())
        if len(ids) != 1: continue
        cid = next(iter(ids))
        if cid in have[w] or cid not in creatures: continue
        row = creatures[cid]
        es = sorted(entries.get(row.get('creature2DisplayGroupId', 0), []), key=lambda e: e['id'])
        for n, pos in groups(seen[c['id']]):
            if n < MIN_SIGHTINGS: continue
            ds['spawns'].append({
                'world_id': w, 'creature_id': cid, 'entity_type': G.entity_type(row), 'position': [round(v, 3) for v in pos],
                'rotation': [0.0, 0.0, 0.0], 'area_id': area[w][0][0] if area[w] else 0,
                'display_info': es[0]['creature2DisplayInfoId'] if es else 0,
                'faction1': row.get('factionId', 0), 'faction2': row.get('factionId', 0),
                'level': row.get('maxLevel') or row.get('minLevel') or 1, 'respawn_time_ms': RESPAWN_MS, 'quest_id': 0,
                'role': 'population',
                'basis': f'Jabbithole: {n} sightings of "{c["name"]}" within {RADIUS:.0f} m (median); such groups hold a '
                         f'captured spawn within 40 m 80 % of the time where captures cover the place',
                'provenance': 'reference'})
            added[w] += 1
    open(path, 'w', encoding='utf-8', newline='\n').write(
        json.dumps(ds, indent=2, ensure_ascii=(chr(92) + 'u00' in raw)) + ('\n' if raw.endswith('\n') else ''))
    print(dict(added))


if __name__ == '__main__':
    main()
