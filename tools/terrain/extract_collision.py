#!/usr/bin/env python3
"""The solid triangles of a map's buildings, interiors and props, for the server (BezgelorData.Collision).

    python tools/terrain/extract_collision.py --maps Arcterra[,Farsidesque...] [--export D:/export] [--out DIR]

Read from the client's files as the client places them (D:/export/analyse/Map/CARTES.md, ".i3"):
  * the map props (PROp chunks of the .area tiles, world transforms from D:/export/tools/extract_props.py's
    <Map>_props.csv: wx wy wz, wq*, wscale);
  * type 1 (.i3, buildings and rock formations): every sector file <model>.<Sector>.i3 ('FEDS', base 0x1b0:
    +0x38/+0x40 vertices (3 f32), +0x58/+0x60 u32 indices, +0x68/+0x70 one u16 per triangle); solid triangles
    are those with flags & 0x18 (0x8 collision-only mesh, 0x10 visible geometry that blocks): checked on retail
    creatures standing on buildings (100 % on a solid triangle, median gap 0.00, tools/i3_collision.py);
  * type 3 (.dgn): its .i3 model ('NGND' +0x28) and the .m3 props of the dressing the prop picks (its section
    field: NGND +0x38 entries -> <name>.N.dgn, 0x80-byte props in the building's frame);
  * type 0 (.m3) not flagged 0x20/0x40 (the client's ray / collision queries skip those): the model's collision
    mesh (header +0x490: 0x40-byte elements, [u64 n, u64 offset] x 4 = submeshes, vertices, u32 indices, tree).
The +0x490 mesh is checked as a collision mesh by tools/terrain/check_collision.py (NewCentral: 169 of 300 retail
creatures above the terrain stand on one, median gap 0.00 m).
Output <Map>.bzc in the terrain directory, every model once and its placements (a few MB, not the hundreds of MB of
world triangles):
    "BZCL" | version u32 = 2 | models u32 | instances u32 | cells u32
    models x (u32 vertices, u32 triangles, u32 flags: 1 = a .m3 decor mesh, 0 = a building .i3), then its vertices
        (3 f32, the model's frame) and triangles (3 u32)
    instances x (u32 model, 3 f32 position, 4 f32 rotation (x y z w), f32 scale)
    cells x (u16 x, u16 z, u32 count, count x u32 instance)   (x, z = (coord + 32768) / 32: every 32 m cell the
        instance's x-z bounds touch)
All little-endian. A world point p is p_model = rot(conj(q), p - position) / scale."""
import argparse, collections, csv, math, os, struct, sys

HOME = os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share')


def rot(q, v):
    x, y, z, w = q
    tx, ty, tz = 2 * (y * v[2] - z * v[1]), 2 * (z * v[0] - x * v[2]), 2 * (x * v[1] - y * v[0])
    return (v[0] + w * tx + y * tz - z * ty, v[1] + w * ty + z * tx - x * tz, v[2] + w * tz + x * ty - y * tx)


def mul(a, b):
    return (a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1], a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
            a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3], a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2])


class Models:
    def __init__(self, export):
        self.export, self.cache, self.listing = export, {}, {}

    def read(self, rel):
        try:
            with open(os.path.join(self.export, rel.replace('\\', '/')), 'rb') as f: return f.read()
        except OSError:
            return b''

    def utf16(self, d, o, n):
        return d[o:o + 2 * n].decode('utf-16-le', 'replace').split('\x00')[0]

    def i3(self, rel):
        """[(vertices, indices)] of the solid triangles of a .i3 model's sector files."""
        base = os.path.join(self.export, rel.replace('\\', '/'))
        folder, stem = os.path.dirname(base), os.path.splitext(os.path.basename(base))[0].lower()
        if folder not in self.listing:
            try: self.listing[folder] = os.listdir(folder)
            except OSError: self.listing[folder] = []
        out = []
        for n in self.listing[folder]:
            low = n.lower()
            if not (low.startswith(stem + '.') and low.endswith('.i3') and len(low) > len(stem) + 4): continue
            with open(os.path.join(folder, n), 'rb') as f: d = f.read()
            if len(d) < 0x1b0 or d[:4] != b'FEDS': continue
            B = 0x1b0
            nv, ni, nt = struct.unpack_from('<I', d, 0x38)[0], struct.unpack_from('<I', d, 0x58)[0], struct.unpack_from('<I', d, 0x68)[0]
            ov, oi, ot = (B + struct.unpack_from('<Q', d, o)[0] for o in (0x40, 0x60, 0x70))
            if not nv or ni != 3 * nt or ov + nv * 12 > len(d) or oi + ni * 4 > len(d) or ot + nt * 2 > len(d): continue
            v = [struct.unpack_from('<3f', d, ov + 12 * k) for k in range(nv)]
            idx = struct.unpack_from(f'<{ni}I', d, oi); fl = struct.unpack_from(f'<{nt}H', d, ot)
            tris = [idx[3 * t:3 * t + 3] for t in range(nt) if fl[t] & 0x18 and max(idx[3 * t:3 * t + 3]) < nv]
            if tris: out.append((v, tris))
        return out

    def m3(self, rel):
        """[(vertices, indices)] of a .m3 model's collision mesh (header +0x490)."""
        d = self.read(rel)
        if len(d) < 0x630 or d[:4] != b'LDOM': return []
        n, e = struct.unpack_from('<Q', d, 0x490)[0], 0x630 + struct.unpack_from('<Q', d, 0x498)[0]
        if not n or n > 64 or e + n * 0x40 > len(d): return []
        base = (e + n * 0x40 + 15) & ~15
        out = []
        for k in range(n):
            h = e + k * 0x40
            nv, ov = struct.unpack_from('<Q', d, h + 0x10)[0], base + struct.unpack_from('<Q', d, h + 0x18)[0]
            ni, oi = struct.unpack_from('<Q', d, h + 0x20)[0], base + struct.unpack_from('<Q', d, h + 0x28)[0]
            if not nv or ni < 3 or ov + nv * 12 > len(d) or oi + ni * 4 > len(d): continue
            v = [struct.unpack_from('<3f', d, ov + 12 * j) for j in range(nv)]
            idx = struct.unpack_from(f'<{ni - ni % 3}I', d, oi)
            tris = [idx[t:t + 3] for t in range(0, len(idx), 3) if max(idx[t:t + 3]) < nv]
            if tris: out.append((v, tris))
        return out

    def mesh(self, rel):
        if rel not in self.cache:
            self.cache[rel] = self.m3(rel) if rel.lower().endswith('.m3') else self.i3(rel)
        return self.cache[rel]

    def dgn_model(self, rel):
        d = self.read(rel)
        if len(d) < 0x50 or d[:4] != b'NGND': return ''
        return self.utf16(d, 0x50 + struct.unpack_from('<Q', d, 0x30)[0], struct.unpack_from('<Q', d, 0x28)[0])

    def dressing(self, rel, num):
        """[(model, position, rotation, scale)] of a .dgn's dressing number `num`, in the building's frame."""
        d = self.read(rel)
        if len(d) < 0x50 or d[:4] != b'NGND': return []
        n, o = struct.unpack_from('<Q', d, 0x38)[0], 0x50 + struct.unpack_from('<Q', d, 0x40)[0]
        sb = (o + n * 0x28 + 15) & ~15
        path = ''
        for k in range(min(n, 64)):
            e = o + k * 0x28
            if struct.unpack_from('<q', d, e)[0] == num:
                path = self.utf16(d, sb + struct.unpack_from('<Q', d, e + 0x20)[0], struct.unpack_from('<Q', d, e + 0x18)[0])
        if not path: return []
        h = self.read(path)
        if len(h) < 0x30: return []
        np_, op = struct.unpack_from('<I', h, 8)[0], 0x30 + struct.unpack_from('<Q', h, 0x10)[0]
        if op + np_ * 0x80 > len(h): return []
        sp = (op + np_ * 0x80 + 15) & ~15
        out = []
        for k in range(np_):
            e = op + k * 0x80
            m = self.utf16(h, sp + struct.unpack_from('<Q', h, e + 0x10)[0], struct.unpack_from('<I', h, e + 8)[0])
            if m: out.append((m, struct.unpack_from('<3f', h, e + 0x40), struct.unpack_from('<4f', h, e + 0x50), struct.unpack_from('<f', h, e + 0x30)[0]))
        return out


def placed(rows, models):
    """(model, position, rotation, scale, decor) of everything that blocks in the map."""
    for r in rows:
        t, m = r['type'], r['model']
        if not m: continue
        p = (float(r['wx']), float(r['wy']), float(r['wz'])); q = tuple(float(r[k]) for k in ('wqx', 'wqy', 'wqz', 'wqw'))
        s = float(r['wscale'] or 1); low = m.lower()
        if t == '3' and low.endswith('.dgn'):
            for lm, lp, lq, ls in models.dressing(m, int(r['section'] or 0)):
                o = rot(q, (lp[0] * s, lp[1] * s, lp[2] * s))
                yield lm, (p[0] + o[0], p[1] + o[1], p[2] + o[2]), mul(q, lq), s * ls, lm.lower().endswith('.m3')
            i3 = models.dgn_model(m)
            if i3: yield i3, p, q, s, False
        elif t == '1' and low.endswith('.i3'):
            yield m, p, q, s, False
        elif t == '0' and low.endswith('.m3') and not (int(r['flags'], 16) & 0x60):
            yield m, p, q, s, True


def extract(map_name, export, out_dir):
    csv_path = os.path.join(export, 'analyse/Map/props', map_name + '_props.csv')
    rows = list(csv.DictReader(open(csv_path, encoding='utf-8')))
    models = Models(export)
    ids, blobs, insts = {}, [], []
    cells = collections.defaultdict(list)
    for m, p, q, s, decor in placed(rows, models):
        mesh = models.mesh(m)
        if not mesh: continue
        if m not in ids:   # the model's submeshes merged into one vertex / triangle list
            verts, tris = [], []
            for v, t in mesh:
                base = len(verts); verts += v; tris += [(i + base, j + base, k + base) for i, j, k in t]
            ids[m] = len(blobs)
            blobs.append(struct.pack('<III', len(verts), len(tris), 1 if decor else 0)
                         + b''.join(struct.pack('<3f', *x) for x in verts) + b''.join(struct.pack('<3I', *t) for t in tris))
            ids[m, 'r'] = max(math.hypot(x, z) for x, _y, z in verts)
        inst = len(insts)
        insts.append(struct.pack('<I8f', ids[m], *p, *q, s))
        r = ids[m, 'r'] * s + 1
        for cx in range(math.floor((p[0] - r + 32768) / 32), math.floor((p[0] + r + 32768) / 32) + 1):
            for cz in range(math.floor((p[2] - r + 32768) / 32), math.floor((p[2] + r + 32768) / 32) + 1):
                if 0 <= cx < 2048 and 0 <= cz < 2048: cells[(cx, cz)].append(inst)
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, map_name + '.bzc')
    with open(path, 'wb') as f:
        f.write(b'BZCL' + struct.pack('<IIII', 2, len(blobs), len(insts), len(cells)))
        f.write(b''.join(blobs)); f.write(b''.join(insts))
        for k in sorted(cells):
            f.write(struct.pack('<HHI', k[0], k[1], len(cells[k])) + struct.pack(f'<{len(cells[k])}I', *cells[k]))
    print(f'{map_name}: {len(blobs)} models, {len(insts)} placements, {len(cells)} cells -> {path} '
          f'({os.path.getsize(path) / 2**20:.1f} MiB)', flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--maps', required=True)
    ap.add_argument('--export', default=os.environ.get('WILDSTAR_EXPORT', 'D:/export'))
    ap.add_argument('--out', default=os.environ.get('BEZGELOR_TERRAIN_DIR') or os.path.join(HOME, 'bezgelor', 'terrain'))
    a = ap.parse_args()
    for m in a.maps.split(','): extract(m.strip(), a.export, a.out)


if __name__ == '__main__':
    main()
