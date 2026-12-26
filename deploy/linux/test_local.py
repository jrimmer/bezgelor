"""Offline checks for the Linux worker, without Wine or a game installation."""
from pathlib import Path
import os
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "windows"))
import local
import client


class LinuxTest(unittest.TestCase):
    def test_private_environment(self):
        with tempfile.TemporaryDirectory() as tmp:
            world = Path(tmp)
            (world / "keys.json").write_text('{"postgres":"test","secret":"test","cloak":"test"}')
            with patch.dict(os.environ, {"PGHOST": "wrong", "LD_LIBRARY_PATH": "/foreign"}):
                env = local.environment(world)
            self.assertEqual(env["PGHOST"], "127.0.0.1")
            self.assertEqual(env["PATH"], "/usr/bin:/bin")
            self.assertNotIn("LD_LIBRARY_PATH", env)

    def test_client_build_and_archives(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "Client64"
            folder.mkdir()
            data = folder.parent / "Patch"
            data.mkdir()
            for table in ("ClientData", "ClientDataEN"):
                for ext in (".index", ".archive"):
                    (data / (table + ext)).touch()
            exe = folder / "WildStar64.exe"
            header = b"MZ" + "VS_VERSION_INFO\0".encode("utf-16le") + b"\0\0"
            for build in (16041, 16042):
                exe.write_bytes(header + struct.pack("<4I", 0xFEEF04BD, 0, 0, build))
                if build == 16041:
                    with self.assertRaisesRegex(ValueError, "16042"):
                        client.check(folder)
                else:
                    self.assertEqual(client.check(folder), data)
            (data / "ClientDataEN.index").unlink()
            with self.assertRaisesRegex(ValueError, "archive"):
                client.check(folder)

    def test_launch_is_local_and_keeps_path_as_data(self):
        folder = Path("/games/Space & WildStar/Client64")
        with patch.object(client, "check"), patch("shutil.which", return_value="/usr/bin/wine"), \
             patch("subprocess.run") as generate, patch("subprocess.Popen") as launch:
            client.play(folder)
        args = generate.call_args.args[0]
        self.assertEqual(args[-2], r"Z:\games\Space & WildStar\Client64\WildStar64.exe")
        self.assertTrue(args[-1].startswith("/auth 127.0.0.1 /authNc 127.0.0.1 "))
        self.assertEqual(launch.call_args.kwargs["cwd"], folder)
        self.assertEqual(launch.call_args.args[0][0], "/usr/bin/wine")


if __name__ == "__main__":
    unittest.main()
