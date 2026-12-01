"""Tests for extract_maps.py.

    python3 -I -m unittest discover -s tools/extract

No client is needed: the textures are built here, byte by byte.
"""

import json
import os
import shutil
import struct
import sys
import tempfile
import unittest
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import extract_maps  # noqa: E402

RED, BLUE = 0xF800, 0x001F


def block(c0, c1, indices):
    """One DXT1 block; `indices` are 16 palette indices, row by row."""
    bits = 0
    for i, index in enumerate(indices):
        bits |= index << (2 * i)
    return struct.pack("<HHI", c0, c1, bits)


def tex(width, height, images, fmt=extract_maps.DXT1):
    """A .tex file; `images` are the levels' block data, largest first."""
    header = struct.pack("<4s7I", b"XFG\x00", 3, width, height, 1, 1, len(images), fmt)
    return header.ljust(extract_maps.HEADER_SIZE, b"\x00") + b"".join(reversed(images))


def read_png(data):
    """(width, height, rows) of a PNG written by extract_maps.png."""
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, chunks = 8, {}
    while pos < len(data):
        size, kind = struct.unpack_from(">I4s", data, pos)
        body = data[pos + 8:pos + 8 + size]
        assert struct.unpack_from(">I", data, pos + 8 + size)[0] == zlib.crc32(kind + body)
        chunks[kind] = chunks.get(kind, b"") + body
        pos += 12 + size
    width, height, depth, colour = struct.unpack_from(">IIBB", chunks[b"IHDR"])
    assert (depth, colour) == (8, 2)
    raw = zlib.decompress(chunks[b"IDAT"])
    stride = width * 3 + 1
    assert len(raw) == stride * height
    assert all(raw[y * stride] == 0 for y in range(height))
    return width, height, [raw[y * stride + 1:(y + 1) * stride] for y in range(height)]


def pixel(rows, x, y):
    return tuple(rows[y][x * 3:x * 3 + 3])


class Decode(unittest.TestCase):
    def test_four_colour_block_interpolates_in_thirds(self):
        data = tex(4, 4, [block(RED, BLUE, [0, 1, 2, 3] * 4)])
        _, _, rows = read_png(extract_maps.convert(data))
        self.assertEqual([pixel(rows, x, 0) for x in range(4)],
                         [(255, 0, 0), (0, 0, 255), (170, 0, 85), (85, 0, 170)])
        self.assertEqual(pixel(rows, 2, 3), (170, 0, 85))

    def test_three_colour_block_has_a_middle_and_black(self):
        data = tex(4, 4, [block(BLUE, RED, [0, 1, 2, 3] * 4)])
        _, _, rows = read_png(extract_maps.convert(data))
        self.assertEqual([pixel(rows, x, 0) for x in range(4)],
                         [(0, 0, 255), (255, 0, 0), (127, 0, 127), (0, 0, 0)])

    def test_each_row_of_a_block_has_its_own_indices(self):
        data = tex(4, 4, [block(RED, BLUE, [0] * 4 + [1] * 4 + [0] * 4 + [1] * 4)])
        _, _, rows = read_png(extract_maps.convert(data))
        self.assertEqual([pixel(rows, 0, y) for y in range(4)],
                         [(255, 0, 0), (0, 0, 255), (255, 0, 0), (0, 0, 255)])

    def test_blocks_are_placed_left_to_right_then_down(self):
        solid = lambda colour: block(colour, 0, [0] * 16)
        data = tex(8, 8, [solid(RED) + solid(BLUE) + solid(0x07E0) + solid(0xFFFF)])
        width, height, rows = read_png(extract_maps.convert(data))
        self.assertEqual((width, height), (8, 8))
        self.assertEqual(pixel(rows, 0, 0), (255, 0, 0))
        self.assertEqual(pixel(rows, 7, 0), (0, 0, 255))
        self.assertEqual(pixel(rows, 0, 7), (0, 255, 0))
        self.assertEqual(pixel(rows, 7, 7), (255, 255, 255))

    def test_the_full_size_image_is_the_last_one_in_the_file(self):
        large = block(RED, 0, [0] * 16) * 4
        small = block(BLUE, 0, [0] * 16)
        width, _, rows = read_png(extract_maps.convert(tex(8, 8, [large, small])))
        self.assertEqual(width, 8)
        self.assertEqual(pixel(rows, 0, 0), (255, 0, 0))

    def test_other_files_are_refused(self):
        good = tex(4, 4, [block(RED, BLUE, [0] * 16)])
        for data in (b"nope" * 40, good[:-1], tex(4, 4, [block(RED, BLUE, [0] * 16)], fmt=15)):
            with self.assertRaises(extract_maps.MapError):
                extract_maps.convert(data)


class Levels(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        self.instances = os.path.join(self.dir, "instances")
        os.makedirs(self.instances)
        self.dump("MapZone.json", {"mapzone": [
            {"ID": 1, "folder": "Upper"}, {"ID": 2, "folder": "Lower"},
            {"ID": 3, "folder": "Arena"}, {"ID": 4, "folder": "OpenWorld"}]})
        self.dump("MapZoneWorldJoin.json", {"mapzoneworldjoin": [
            {"mapZoneId": 1, "worldId": 10}, {"mapZoneId": 2, "worldId": 10},
            {"mapZoneId": 3, "worldId": 20}, {"mapZoneId": 4, "worldId": 30}]})
        self.dump("instances/a.json", {"kind": "dungeon", "world_id": 10})
        self.dump("instances/b.json", {"kind": "pvp", "world_id": 20})

    def dump(self, name, doc):
        with open(os.path.join(self.dir, name), "w", encoding="utf-8") as fh:
            json.dump(doc, fh)

    def test_only_the_levels_of_pve_instances(self):
        self.assertEqual(extract_maps.instance_levels([self.dir], self.instances), ["Lower", "Upper"])

    def test_a_folder_name_with_a_path_in_it_is_refused(self):
        self.dump("MapZone.json", {"mapzone": [{"ID": 1, "folder": "../x"}]})
        with self.assertRaises(extract_maps.MapError):
            extract_maps.instance_levels([self.dir], self.instances)

    def test_the_repository_has_97_levels(self):
        data = extract_maps.PRIV_DATA
        if not os.path.isfile(os.path.join(data, "MapZone.json")):
            self.skipTest("client tables are not part of this checkout")
        self.assertEqual(len(extract_maps.instance_levels([data], os.path.join(data, "instances"))), 97)


class Write(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)

    def test_writes_images_and_reports_what_is_missing_or_bad(self):
        good = tex(4, 4, [block(RED, BLUE, [0] * 16)])
        written, problems = extract_maps.write_maps(
            [("Good", good), ("Gone", None), ("Bad", b"x" * 200)], self.dir)
        self.assertEqual(written, 1)
        self.assertEqual(sorted(os.listdir(self.dir)), ["Good.png"])
        self.assertEqual([p.split(":")[0] for p in problems], ["Gone", "Bad"])

    def test_refuses_to_write_into_the_repository(self):
        out = os.path.join(extract_maps.REPO, "apps", "maps-must-not-land-here")
        self.assertEqual(extract_maps.main(["--client-dir", self.dir, "--out", out]), 1)
        self.assertFalse(os.path.exists(out))


class NoImagesCommitted(unittest.TestCase):
    def test_no_image_under_the_committed_data_directory(self):
        found = [os.path.join(root, name)
                 for root, _, names in os.walk(extract_maps.PRIV_DATA) for name in names
                 if name.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".tex", ".dds"))]
        self.assertEqual(found, [])


if __name__ == "__main__":
    unittest.main()
