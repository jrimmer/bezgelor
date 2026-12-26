"""Check the offline world-copy boundary without a game or database."""
import importlib.util
import http.client
import threading
import urllib.parse
import os
import sys
from pathlib import Path
import tempfile
import unittest

os.environ.setdefault("SystemRoot", "/")
sys.path.insert(0, str(Path(__file__).resolve().parent))
spec = importlib.util.spec_from_file_location("worker", Path(__file__).with_name("local.py"))
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)


class UpgradeTest(unittest.TestCase):
    def test_setup_respects_the_game_password_limit(self):
        statuses = []
        email = "player@example.org"

        def submit(url):
            target = urllib.parse.urlsplit(url)
            for length in (17, 16):
                conn = http.client.HTTPConnection(target.hostname, target.port, timeout=3)
                body = urllib.parse.urlencode({"email": email, "password": "a" * length})
                conn.request("POST", target.path, body, {"Origin": "http://" + target.netloc})
                response = conn.getresponse()
                response.read()
                conn.close()
                statuses.append(response.status)
                if response.status == 200:
                    return

        def browse(url):
            self.browser = threading.Thread(target=submit, args=(url,))
            self.browser.start()

        login = worker.account.credentials(browse)
        self.browser.join()
        self.assertEqual(statuses, [400, 200])
        self.assertEqual(login, (email, "a" * 16))

    def test_copy_requires_stopped_compatible_database(self):
        with tempfile.TemporaryDirectory() as tmp:
            source, dest = Path(tmp) / "personal", Path(tmp) / "new"
            db = source / "db"
            db.mkdir(parents=True)
            major = db / "PG_VERSION"
            major.write_text("15")
            with self.assertRaisesRegex(RuntimeError, "version"):
                worker.copy_stopped_world(source, dest)
            major.write_text("16")
            pid = db / "postmaster.pid"
            pid.touch()
            with self.assertRaisesRegex(RuntimeError, "still in use"):
                worker.copy_stopped_world(source, dest)
            self.assertFalse(dest.exists())
            pid.unlink()
            worker.copy_stopped_world(source, dest)
            (dest / "db/PG_VERSION").write_text("changed")
            self.assertEqual(major.read_text(), "16")


if __name__ == "__main__":
    unittest.main()
