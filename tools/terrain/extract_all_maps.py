#!/usr/bin/env python3
"""Every map of the client for the server: terrain (.bzt/.bzz), props, collision (.bzc) and water (.bzw).

    python tools/terrain/extract_all_maps.py [--export D:/export] [--out DIR] [--only Map1,Map2]

Runs the per-map tools one map at a time at below-normal priority: tools/terrain/extract_terrain.py,
D:/export/tools/extract_props.py, tools/terrain/extract_collision.py, tools/terrain/extract_water.py. A map whose four
outputs exist is skipped, so a stopped run picks up where it was. Writes <out>/_maps.tsv (map, sizes in MiB)."""
import argparse, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share')
TOOLS = os.environ.get('WILDSTAR_TOOLS', 'D:/export/tools')   # extract_props.py and the .area readers


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--export', default=os.environ.get('WILDSTAR_EXPORT', 'D:/export'))
    ap.add_argument('--out', default=os.environ.get('BEZGELOR_TERRAIN_DIR') or os.path.join(HOME, 'bezgelor', 'terrain'))
    ap.add_argument('--only')
    a = ap.parse_args()
    try:
        import psutil; psutil.Process().nice(psutil.BELOW_NORMAL_PRIORITY_CLASS if os.name == 'nt' else 10)
    except Exception: pass
    root = os.path.join(a.export, 'Map')
    maps = a.only.split(',') if a.only else sorted(d for d in os.listdir(root) if os.path.isdir(os.path.join(root, d))
                                                     and any(f.endswith('.area') for f in os.listdir(os.path.join(root, d))))
    env = dict(os.environ, PYTHONUTF8='1', WILDSTAR_EXPORT=a.export, WILDSTAR_TOOLS=TOOLS)
    for i, m in enumerate(maps, 1):
        outs = [os.path.join(a.out, m + e) for e in ('.bzt', '.bzc', '.bzw')]
        props = os.path.join(a.export, 'analyse/Map/props', m + '_props.csv')
        if all(os.path.exists(p) for p in outs) and os.path.exists(props):
            continue
        steps = [[sys.executable, os.path.join(HERE, 'extract_terrain.py'), '--maps', m, '--areas', a.export, '--out', a.out],
                 [sys.executable, os.path.join(TOOLS, 'extract_props.py'), m],
                 [sys.executable, os.path.join(HERE, 'extract_collision.py'), '--maps', m, '--export', a.export, '--out', a.out],
                 [sys.executable, os.path.join(HERE, 'extract_water.py'), '--maps', m, '--export', a.export, '--out', a.out]]
        for s in steps:
            r = subprocess.run(s, cwd=os.path.dirname(s[1]), env=env, capture_output=True, text=True)
            if r.returncode: print(f'{m}: {os.path.basename(s[1])} failed: {r.stderr.strip().splitlines()[-1:]}', flush=True)
        sizes = [os.path.getsize(p) / 2**20 if os.path.exists(p) else 0 for p in outs]
        with open(os.path.join(a.out, '_maps.tsv'), 'a', encoding='utf-8') as f:
            f.write(m + '\t' + '\t'.join(f'{s:.1f}' for s in sizes) + '\n')
        print(f'{i}/{len(maps)} {m}: terrain {sizes[0]:.1f} MiB, collision {sizes[1]:.1f} MiB, water {sizes[2]:.1f} MiB', flush=True)
    print('done', flush=True)


if __name__ == '__main__':
    main()
