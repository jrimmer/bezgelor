#!/usr/bin/env python3
"""The water of a map for the server (BezgelorData.Water): every water plane of the .area tiles.

    python tools/terrain/extract_water.py --maps NewCentral[,Arcterra...] [--export D:/export] [--out DIR]

A cell's GtAW sub-chunk (client FUN_1402e5720, read by D:/export/tools/area_eau.py) holds its water planes: u32
count, then per plane a 0x50-byte header (u32 WorldWaterType id: 8 lava, 6/10 poison, 4 tar...; 4 x u32
WorldWaterLayer; +0x40 u32 index count, +0x44 u32 vertex count), the u32 triangle indices and the 0x48-byte
vertices (3 f32 world x y z first). Checked: the retail creatures of NewCentral the props and terrain leave in the
air above a lake are under its surface (the "Unconscious" citizens of the Grimvault poison lake).
Output <Map>.bzw in the terrain directory:
    "BZWT" | version u32 = 1 | cells u32 | cells x (u16 x, u16 z, u32 offset, u32 count)   (x, z = (coord + 32768) / 32)
    per cell: count x (u32 WorldWaterType id, 9 f32: the triangle's three world points)
All little-endian."""
import argparse, collections, glob, math, os, struct, sys

HOME = os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share')


def extract(map_name, export, out_dir):
    sys.path.insert(0, os.environ.get('WILDSTAR_TOOLS', os.path.join(export, 'tools')))
    from area_cellules import cellules, cellule
    cells = collections.defaultdict(list)
    n = 0
    for f in glob.glob(os.path.join(export, 'Map', map_name, map_name + '.*.area')):
        if '_low' in f.lower(): continue
        for _idx, c in cellules(open(f, 'rb').read()):
            _fl, _ch, sb = cellule(c)
            for tag, o, _size in sb:
                if tag != 'GtAW': continue
                k = struct.unpack_from('<I', c, o)[0]; p = o + 4
                for _ in range(k):
                    h = struct.unpack_from('<20I', c, p); ni, nv = h[16], h[17]; p += 0x50
                    idx = struct.unpack_from(f'<{ni}I', c, p); p += ni * 4
                    pts = [struct.unpack_from('<3f', c, p + j * 0x48) for j in range(nv)]; p += nv * 0x48
                    for t in range(0, ni - ni % 3, 3):
                        if max(idx[t:t + 3]) >= nv: continue
                        a, b, cc = pts[idx[t]], pts[idx[t + 1]], pts[idx[t + 2]]
                        rec = struct.pack('<I9f', h[0], *a, *b, *cc)
                        for cx in range(math.floor((min(a[0], b[0], cc[0]) + 32768) / 32), math.floor((max(a[0], b[0], cc[0]) + 32768) / 32) + 1):
                            for cz in range(math.floor((min(a[2], b[2], cc[2]) + 32768) / 32), math.floor((max(a[2], b[2], cc[2]) + 32768) / 32) + 1):
                                cells[(cx, cz)].append(rec)
                        n += 1
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, map_name + '.bzw')
    keys = sorted(cells)
    with open(path, 'wb') as f:
        f.write(b'BZWT' + struct.pack('<II', 1, len(keys)))
        off = 12 + 12 * len(keys)
        for k in keys:
            f.write(struct.pack('<HHII', k[0], k[1], off, len(cells[k]))); off += 40 * len(cells[k])
        for k in keys: f.write(b''.join(cells[k]))
    print(f'{map_name}: {n} water triangles in {len(keys)} cells -> {path} ({os.path.getsize(path) / 2**20:.1f} MiB)', flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--maps', required=True)
    ap.add_argument('--export', default=os.environ.get('WILDSTAR_EXPORT', 'D:/export'))
    ap.add_argument('--out', default=os.environ.get('BEZGELOR_TERRAIN_DIR') or os.path.join(HOME, 'bezgelor', 'terrain'))
    a = ap.parse_args()
    for m in a.maps.split(','): extract(m.strip(), a.export, a.out)


if __name__ == '__main__':
    main()
