#!/usr/bin/env python3
"""Check a collision source against the retail creatures: what stands under each creature the captures saw above the
terrain (on a bridge, a roof, a rock, an asteroid).

    python tools/terrain/check_collision.py WORLD [N] [--export D:/export]

For N captured creatures of WORLD (creature_spawns.json) standing more than 1 m above the terrain (.bzt) or over a
terrain hole, every triangle of the props placed over their 32 m cell is tested straight under them
(extract_collision.py's readers): a .i3 building triangle (flags & 0x18), a triangle of a .m3 model's header +0x490
mesh, or nothing within 0.5 m. Prints the share of each, and the median gap to the nearest surface below: a source
that carries the creatures is a collision source; one that never does is not."""
import argparse, collections, csv, json, math, os, random, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'designed_spawns'))
import extract_collision as X   # noqa: E402
import spread as S              # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))


def under(tris, x, z):
    """Heights of the triangles straight under (x, z)."""
    for a, b, c in tris:
        d = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
        if abs(d) < 1e-8: continue
        l1 = ((b[2] - c[2]) * (x - c[0]) + (c[0] - b[0]) * (z - c[2])) / d
        l2 = ((c[2] - a[2]) * (x - c[0]) + (a[0] - c[0]) * (z - c[2])) / d
        l3 = 1 - l1 - l2
        if min(l1, l2, l3) >= -1e-5: yield l1 * a[1] + l2 * b[1] + l3 * c[1]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('world', type=int); ap.add_argument('n', type=int, nargs='?', default=300)
    ap.add_argument('--export', default=os.environ.get('WILDSTAR_EXPORT', 'D:/export'))
    a = ap.parse_args()
    data_dir = os.environ.get('BEZGELOR_DATA_DIR') or os.path.join(S.HOME, 'bezgelor', 'data')
    worlds = json.load(open(os.path.join(data_dir, 'World.json'))); worlds = worlds.get('world', worlds) if isinstance(worlds, dict) else worlds
    asset = next(w['assetPath'] for w in worlds if w['ID'] == a.world).split('\\')[-1]
    terrain = S.Terrain(os.path.join(S.HOME, 'bezgelor', 'terrain', asset + '.bzt'))
    if not terrain.f: sys.exit(f'no terrain for {asset}: tools/terrain/extract_terrain.py --maps {asset}')
    spawns = [s['position'] for z in json.load(open(os.path.join(ROOT, 'apps/bezgelor_data/priv/data/creature_spawns.json')))['zone_spawns']
              if z['world_id'] == a.world for s in z['creature_spawns']]
    up = [p for p in spawns if (h := terrain.height(p[0], p[2])) is None or p[1] - h > 1.0]
    random.seed(1); random.shuffle(up); up = up[:a.n]
    rows = list(csv.DictReader(open(os.path.join(a.export, 'analyse/Map/props', asset + '_props.csv'), encoding='utf-8')))
    M = X.Models(a.export)
    by_cell = collections.defaultdict(list)
    for m, p, q, s, decor in X.placed(rows, M):
        r = 0
        for v, _t in M.mesh(m): r = max(r, max(math.hypot(x, z) for x, _y, z in v) * s)
        for cx in range(math.floor((p[0] - r) / 32), math.floor((p[0] + r) / 32) + 1):
            for cz in range(math.floor((p[2] - r) / 32), math.floor((p[2] + r) / 32) + 1):
                by_cell[(cx, cz)].append((m, p, q, s, decor))
    world_tris = {}
    def tris(key):
        if key not in world_tris:
            m, p, q, s, _d = key
            out = []
            for v, t in M.mesh(m):
                w = [X.rot(q, (x * s, y * s, z * s)) for x, y, z in v]; w = [(x + p[0], y + p[1], z + p[2]) for x, y, z in w]
                out += [(w[i], w[j], w[k]) for i, j, k in t]
            world_tris[key] = out
        return world_tris[key]
    res = collections.Counter(); gaps = collections.defaultdict(list)
    for x, y, z in up:
        best = None
        for key in by_cell.get((math.floor(x / 32), math.floor(z / 32)), ()):
            for h in under(tris(key), x, z):
                if h <= y + 0.5 and (best is None or h > best[0]): best = (h, 'decor .m3 (+0x490)' if key[4] else 'batiment .i3')
        if best is None: res['rien dessous'] += 1; continue
        gap = y - best[0]; gaps[best[1]].append(gap)
        res[best[1] + (' : pose dessus (< 0.5 m)' if abs(gap) < 0.5 else ' : plus bas que la creature')] += 1
    print(f'monde {a.world} ({asset}) : {len(up)} creatures retail au-dessus du relief')
    for k, n in res.most_common(): print(f'  {n:5}  {k}')
    for k, g in gaps.items():
        g.sort(); print(f'  ecart median {k} : {g[len(g) // 2]:.2f} m')


if __name__ == '__main__':
    main()
