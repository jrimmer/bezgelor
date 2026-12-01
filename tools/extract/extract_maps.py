#!/usr/bin/env python3
"""Instance map images for Holotable, from your own client.

    python3 -I tools/extract/extract_maps.py --client-dir "<your install>/Patch" [--out DIR] [--data DIR]

For every map level of every instance in apps/bezgelor_data/priv/data/instances
(dungeons, adventures, expeditions and raids), reads the client's
UI/Maps/<folder>/UI_CRB_Revealed.tex and writes <out>/<folder>.png. The levels
come from MapZone and MapZoneWorldJoin. The images are the game's, so they are
written outside the repository and are never committed.

Out: --out, else $BEZGELOR_DATA_DIR/maps, else $XDG_DATA_HOME/bezgelor/data/maps.
Tables: --data, else $BEZGELOR_DATA_DIR, else the repository's priv/data.
Python 3 standard library only.
"""

import argparse
import glob
import json
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
PRIV_DATA = os.path.join(REPO, "apps", "bezgelor_data", "priv", "data")
sys.path.insert(0, os.path.join(REPO, "tools", "archive"))
import unpack  # noqa: E402

KINDS = ("dungeon", "adventure", "expedition", "raid")
HEADER_SIZE = 112
TEX_MAGIC = b"XFG\x00"
DXT1 = 13
MAP_FILE = "UI/Maps/%s/UI_CRB_Revealed.tex"


class MapError(Exception):
    pass


# -- the texture -------------------------------------------------------------------


def _level_size(width, height, level):
    w, h = max(width >> level, 1), max(height >> level, 1)
    return ((w + 3) // 4) * ((h + 3) // 4) * 8


def largest_level(tex):
    """(width, height, DXT1 blocks) of the full-size image in a .tex file.

    A 112-byte header, then the image and its smaller copies, smallest first, so
    the full-size one is last."""
    if len(tex) < HEADER_SIZE or tex[:4] != TEX_MAGIC:
        raise MapError("not a texture file")
    _, _version, width, height, _depth, _sides, levels, fmt = struct.unpack_from("<4s7I", tex, 0)
    if fmt != DXT1:
        raise MapError("texture format %d, expected %d (DXT1)" % (fmt, DXT1))
    if not (0 < width <= 8192 and 0 < height <= 8192 and 0 < levels <= 16):
        raise MapError("implausible size %d x %d, %d levels" % (width, height, levels))
    expected = HEADER_SIZE + sum(_level_size(width, height, i) for i in range(levels))
    if len(tex) != expected:
        raise MapError("%d bytes, expected %d" % (len(tex), expected))
    return width, height, tex[-_level_size(width, height, 0):]


def _rgb565(value):
    r, g, b = value >> 11, (value >> 5) & 63, value & 31
    return (r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)


def _palette(c0, c1):
    a, b = _rgb565(c0), _rgb565(c1)
    if c0 > c1:
        c = tuple((2 * x + y) // 3 for x, y in zip(a, b))
        d = tuple((x + 2 * y) // 3 for x, y in zip(a, b))
    else:
        c = tuple((x + y) // 2 for x, y in zip(a, b))
        d = (0, 0, 0)  # transparent in the game; the maps have no see-through parts to keep
    return bytes(a), bytes(b), bytes(c), bytes(d)


def decode_dxt1(width, height, blocks):
    """The image as RGB rows (a list of `height` byte strings)."""
    across, down = (width + 3) // 4, (height + 3) // 4
    palettes, runs, rows = {}, {}, []
    for by in range(down):
        lines = ([], [], [], [])
        for c0, c1, bits in struct.iter_unpack("<HHI", blocks[by * across * 8:(by + 1) * across * 8]):
            colours = c0 << 16 | c1
            for y in range(4):
                key = colours << 8 | (bits >> (8 * y)) & 255
                run = runs.get(key)
                if run is None:
                    palette = palettes.get(colours)
                    if palette is None:
                        palette = palettes[colours] = _palette(c0, c1)
                    run = runs[key] = b"".join(palette[(key >> (2 * x)) & 3] for x in range(4))
                lines[y].append(run)
        rows.extend(b"".join(line)[:width * 3] for line in lines)
    return rows[:height]


def png(width, height, rows):
    """An 8-bit RGB PNG."""
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    pixels = zlib.compress(b"".join(b"\x00" + row for row in rows), 6)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", pixels) + chunk(b"IEND", b"")


def convert(tex):
    width, height, blocks = largest_level(tex)
    return png(width, height, decode_dxt1(width, height, blocks))


# -- which levels ------------------------------------------------------------------


def table(data_dirs, name, key):
    for directory in data_dirs:
        path = os.path.join(directory, name)
        if os.path.isfile(path):
            with open(path, encoding="utf-8") as fh:
                return json.load(fh)[key]
    raise MapError("%s not found in %s" % (name, " or ".join(data_dirs)))


def instance_levels(data_dirs, instances_dir):
    """The MapZone folders of every instance's world, sorted."""
    folders = {row["ID"]: row["folder"] for row in table(data_dirs, "MapZone.json", "mapzone")}
    joins = table(data_dirs, "MapZoneWorldJoin.json", "mapzoneworldjoin")
    worlds = set()
    for path in glob.glob(os.path.join(instances_dir, "*.json")):
        with open(path, encoding="utf-8") as fh:
            doc = json.load(fh)
        if doc.get("kind") in KINDS:
            worlds.add(doc["world_id"])
    found = {folders[j["mapZoneId"]] for j in joins if j["worldId"] in worlds and j["mapZoneId"] in folders}
    # A folder names a file in the archive and on disk: plain names only.
    bad = sorted(f for f in found if not f.isalnum())
    if bad:
        raise MapError("unexpected map folder names: %s" % ", ".join(bad))
    return sorted(found)


# -- extraction --------------------------------------------------------------------


def read_textures(client_dir, folders):
    """Yield (folder, bytes or None) from the client's ClientData archive."""
    index_path = os.path.join(client_dir, "ClientData.index")
    index = unpack.Index(index_path)
    wanted = {(MAP_FILE % f).lower(): f for f in folders}
    entries = {wanted[e.path.lower()]: e for e in index.entries if e.path.lower() in wanted}
    archive = unpack.ArchiveData(unpack.archive_path_for(index_path))
    try:
        for folder in folders:
            entry = entries.get(folder)
            yield folder, None if entry is None else b"".join(unpack.file_data(archive, entry))
    finally:
        archive.close()


def write_maps(textures, out):
    """Write each (folder, tex) as <out>/<folder>.png. Returns (written, problems)."""
    os.makedirs(out, exist_ok=True)
    written, problems = 0, []
    for folder, tex in textures:
        if tex is None:
            problems.append("%s: no map file in the client" % folder)
            continue
        try:
            image = convert(tex)
        except MapError as err:
            problems.append("%s: %s" % (folder, err))
            continue
        path = os.path.join(out, folder + ".png")
        with open(path + ".tmp", "wb") as fh:
            fh.write(image)
        os.replace(path + ".tmp", path)
        written += 1
    return written, problems


def default_out():
    data = os.environ.get("BEZGELOR_DATA_DIR")
    if not data:
        home = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
        data = os.path.join(home, "bezgelor", "data")
    return os.path.join(data, "maps")


def inside_repository(path):
    return os.path.commonpath([os.path.realpath(path), os.path.realpath(REPO)]) == os.path.realpath(REPO)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--client-dir", required=True, help="your install's Patch folder")
    parser.add_argument("--out", help="where the images go (outside the repository)")
    parser.add_argument("--data", help="directory with MapZone.json and MapZoneWorldJoin.json")
    args = parser.parse_args(argv)
    out = args.out or default_out()
    if inside_repository(out):
        print("error: %s is inside the repository; the images are the game's and stay out of it" % out,
              file=sys.stderr)
        return 1
    data_dirs = [d for d in (args.data, os.environ.get("BEZGELOR_DATA_DIR"), PRIV_DATA) if d]
    try:
        folders = instance_levels(data_dirs, os.path.join(PRIV_DATA, "instances"))
        written, problems = write_maps(read_textures(args.client_dir, folders), out)
    except (MapError, unpack.ArchiveError, OSError) as err:
        print("error: %s" % err, file=sys.stderr)
        return 1
    for problem in problems:
        print("error: %s" % problem, file=sys.stderr)
    print("Wrote %d of %d map levels -> %s" % (written, len(folders), out))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
