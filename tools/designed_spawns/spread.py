#!/usr/bin/env python3
"""Lay out a world's designed spawns where they can stand: spread, on the ground, out of the map's props.

    python tools/designed_spawns/spread.py WORLD_ID [--props CSV] [--terrain DIR] [--check]

generate.py puts the units of an objective on a ring of 3-12 m round its marker: 20 kill targets on one marker
stand shoulder to shoulder, and without the terrain a unit keeps its marker's height. For the designed spawns of
WORLD_ID (designed_spawns.json), units sharing a marker (the WorldLocation2 their `basis` names) and a role are
laid out again:

  * area: the marker's own radius (WorldLocation2), at least enough room for the units at their spacing;
  * spacing: SPACING[role] metres between two units (kill targets 6, objects 3), a sunflower layout from
    the marker outwards, so the first units stay closest to it;
  * ground: a unit stands on the terrain (tools/terrain .bzt) when its marker stands within ON_GROUND of it;
    a marker above the terrain (a bridge, a tower) keeps the group at its height on a tighter layout;
  * props: no unit inside a structure, a rock or a tree of the map (D:/export props CSV, from the .area PROp
    chunks), each a disc of a radius by model kind and scale; a place inside one is skipped for the next.

Units alone on their marker (givers, receivers, talk) only get the ground and prop checks. Every moved unit's
`basis` says so. --check exits 1 when the file would change."""
import argparse, csv, json, math, os, re, struct, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA = os.path.join(ROOT, 'apps/bezgelor_data/priv/data/')
HOME = os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share')
SPACING = {'kill': 6.0, 'activate': 3.0, 'beacon': 3.0}
ON_GROUND = 3.0          # a marker this close to the terrain stands on it
GOLDEN = math.pi * (3 - math.sqrt(5))
EXPORT = os.environ.get('WILDSTAR_EXPORT', 'D:/export')   # the extracted game files (Art/...)
FLOOR_REACH = 4.0        # a building floor this close to the marker's height is the one the marker stands on
try:   # D:/export/tools/i3_collision.py: the triangles of the .i3 buildings under a point
    sys.path.insert(0, os.path.join(EXPORT, 'tools')); import i3_collision as I3
except Exception:
    I3 = None
# disc radius (m, times the prop's scale) by model path; props not listed (lights, effects, flowers) never block
BLOCKERS = [(r'\\Structure\\', 8.0), (r'Rock.*(Large|Huge|Cliff|Formation)', 5.0), (r'\\Rock\\', 2.0),
            (r'\\Tree', 1.5), (r'Crate|Barrel|Tent|Wall|Fence|Pillar|Statue|Ship|Wreck', 2.0)]


class Terrain:
    """tools/terrain .bzt heights (BezgelorData.Terrain.height/3)."""
    def __init__(self, path):
        self.f = open(path, 'rb') if os.path.exists(path) else None

    def _u32(self, off):
        self.f.seek(off); return struct.unpack('<I', self.f.read(4))[0]

    def height(self, x, z):
        if not self.f: return None
        tx, tz = x + 64 * 512, z + 64 * 512
        gx, gz = math.floor(tx / 512), math.floor(tz / 512)
        if not (0 <= gx < 128 and 0 <= gz < 128): return None
        grid = self._u32(8 + (gz * 128 + gx) * 4)
        if not grid: return None
        cell = self._u32(grid + ((math.floor(tz / 32) % 16) * 16 + math.floor(tx / 32) % 16) * 4)
        if not cell: return None
        self.f.seek(cell); h = self.f.read(17 * 17 * 2)
        raw = lambda vx, vz: struct.unpack_from('<H', h, (vz * 17 + vx) * 2)[0]
        v = lambda vx, vz: None if raw(vx, vz) & 0x8000 else raw(vx, vz) / 8 - 2048   # bit 0x8000: a hole, no terrain
        vx, vz = math.floor(tx / 2), math.floor(tz / 2); lx, lz = vx % 16, vz % 16
        if None in (v(lx, lz), v(lx + 1, lz), v(lx, lz + 1), v(lx + 1, lz + 1)): return None
        sx, sz = tx / 2 - vx, tz / 2 - vz
        p1, p2 = v(lx + 1, lz), v(lx, lz + 1)
        if sx + sz < 1:
            p0 = v(lx, lz); return p0 + (p1 - p0) * sx + (p2 - p0) * sz
        p3 = v(lx + 1, lz + 1); return p3 + (p1 - p3) * (1 - sz) + (p2 - p3) * (1 - sx)


class Props:
    """Blocking props as solids in 64 m cells: a disc (footprint) between a bottom and a top height. A unit standing on
    a prop (an asteroid of Farside, a platform) is above its top, not inside it."""
    def __init__(self, path):
        self.cells = {}
        if not path or not os.path.exists(path): return
        for r in csv.DictReader(open(path, encoding='utf-8')):
            if r['type'] not in ('0', '1', '3') or int(r['flags'], 16) & 0x20: continue
            rad = next((b for rx, b in BLOCKERS if re.search(rx, r['model'], re.I)), None)
            if rad is None: continue
            x, y, z, s = float(r['wx']), float(r['wy']), float(r['wz']), float(r['wscale'] or 1)
            box = self._box(r['model'])
            if box and not re.search(r'\\Tree', r['model'], re.I): rad = box[0]
            lo, hi = (box[1] * s, box[2] * s) if box else (-rad, rad + 6)
            self.cells.setdefault((int(x // 64), int(z // 64)), []).append((x, y + lo, z, rad * max(s, 0.3), y + hi))

    _sizes = {}

    def _box(self, model):
        """(footprint, bottom, top) of the model in its own frame (m, before the prop's scale), from its .m3 bounding
        box (header +0x390, D:/export/tools/m3_analyse.bornes): footprint = 60 % of the mean half-width, at most
        40 m. None when unreadable or spilling over 150 m (effects in the box). Trees keep a trunk radius: their box
        is the crown."""
        if model not in self._sizes:
            try:
                with open(os.path.join(EXPORT, model.replace('\\', '/')), 'rb') as f: d = f.read(0x3b0)
                v = struct.unpack_from('<8f', d, 0x390) if d[:4] == b'LDOM' else None
                w = v and ((v[4] - v[0]) + (v[6] - v[2])) / 4
                self._sizes[model] = (min(0.6 * w, 40.0), v[1], v[5]) if w and 0 < w < 150 else None
            except OSError:
                self._sizes[model] = None
        return self._sizes[model]

    def blocked(self, x, y, z):
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                for px, bottom, pz, r, top in self.cells.get((int(x // 64) + dx, int(z // 64) + dz), ()):
                    # inside: within the footprint and between its bottom and 1 m under its top (standing on it is fine)
                    if (x - px) ** 2 + (z - pz) ** 2 < r * r and bottom - 2 < y < top - 1: return True
        return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('world', type=int)
    ap.add_argument('--props')
    ap.add_argument('--terrain', default=os.environ.get('BEZGELOR_TERRAIN_DIR') or os.path.join(HOME, 'bezgelor', 'terrain'))
    ap.add_argument('--check', action='store_true')
    a = ap.parse_args()
    data_dir = os.environ.get('BEZGELOR_DATA_DIR') or os.path.join(HOME, 'bezgelor', 'data')
    worlds = json.load(open(os.path.join(data_dir, 'World.json')))
    worlds = worlds.get('world', worlds) if isinstance(worlds, dict) else worlds
    asset = next(w['assetPath'] for w in worlds if w['ID'] == a.world).split('\\')[-1]
    terrain = Terrain(os.path.join(a.terrain, asset + '.bzt'))
    props = Props(a.props or f'D:/export/analyse/Map/props/{asset}_props.csv')
    floors = I3.charger_props(asset) if I3 else []   # the map's buildings (.i3, and the .i3 of its .dgn): real floors
    wl = json.load(open(os.path.join(data_dir, 'world_locations.json')))
    wl = {w['ID']: w for w in (wl.get('world_locations') or next(v for v in wl.values() if isinstance(v, list)))} if isinstance(wl, dict) else {w['ID']: w for w in wl}

    path = DATA + 'designed_spawns.json'
    raw = open(path, encoding='utf-8').read(); d = json.loads(raw)
    mine = [s for s in d['spawns'] if s['world_id'] == a.world]
    groups = {}
    for s in mine:
        m = re.search(r'WorldLocation2 (\d+)', s.get('basis', ''))
        # a unit with no marker (Jabbithole population) is its own group, round its own position
        key = (int(m.group(1)), s.get('role'), s.get('quest_id')) if m else (-len(groups) - 1, s.get('role'), s.get('quest_id'))
        groups.setdefault(key, []).append(s)
    placed = []   # every unit laid out so far: no two closer than 1.5 m
    moved = 0
    for (mid, role, _q), units in sorted(groups.items(), key=lambda g: (g[0][0] or 0, str(g[0][1]), g[0][2] or 0)):
        mk = wl.get(mid)
        centre = (mk['position0'], mk['position1'], mk['position2']) if mk else tuple(units[0]['position'])
        ground = terrain.height(centre[0], centre[2])
        on_ground = ground is not None and abs(centre[1] - ground) <= ON_GROUND
        gap = SPACING.get(role, 2.0) if len(units) > 1 else 0.0
        area = max((mk or {}).get('radius', 0) or 0, gap * math.sqrt(len(units)) * 0.75)
        if not on_ground: area = min(area, 8.0)   # on a bridge or a roof: stay close to the marker
        k = 0
        for s in units:
            while True:
                rr = (gap or 2.0) * 0.75 * math.sqrt(k)   # a single unit stays on its marker unless another stands there
                if gap and rr > area * 1.6: rr, k = area * 1.6, k   # no room left: the outer ring
                x, z = centre[0] + rr * math.cos(k * GOLDEN), centre[2] + rr * math.sin(k * GOLDEN)
                h = terrain.height(x, z) if on_ground else None
                y = h if h is not None else centre[1]
                floor = None
                if not on_ground and floors:   # in or on a building: its own floor nearest the marker's height
                    near = [fy for fy, _fl, _m in I3.surfaces(floors, x, z) if abs(fy - centre[1]) <= FLOOR_REACH]
                    floor = min(near, key=lambda fy: abs(fy - centre[1])) if near else None
                    if floor is not None: y = floor
                k += 1
                if floors and not on_ground and floor is None and rr > 0 and k <= 400: continue   # off the floor: next place
                free = all((x - p[0]) ** 2 + (z - p[2]) ** 2 + (y - p[1]) ** 2 >= 2.25 for p in placed)
                # no free place out of the props after 400 tries: a free place on a prop rather than on another unit
                if k > 1200 or (free and (k > 400 or not props.blocked(x, y, z))): break
            new = [round(x, 3), round(y, 3), round(z, 3)]
            if new != [round(v, 3) for v in s['position']]:
                moved += 1
                s['position'] = new
                if 'spread.py' not in s.get('basis', ''):
                    s['basis'] = s.get('basis', '') + '; laid out by tools/designed_spawns/spread.py (spacing, terrain, building floors, props)'
            placed.append(new)
    out = json.dumps(d, indent=2, ensure_ascii=(chr(92) + 'u00' in raw)) + ('\n' if raw.endswith('\n') else '')
    print(f'world {a.world} ({asset}): {len(mine)} units, {moved} moved; terrain {"yes" if terrain.f else "missing"}, '
          f'{sum(len(c) for c in props.cells.values())} blocking props')
    if a.check: sys.exit(1 if out != raw else 0)
    open(path, 'w', encoding='utf-8', newline='\n').write(out)


if __name__ == '__main__':
    main()
