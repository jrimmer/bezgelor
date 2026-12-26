# CI only. Appended to client.py inside the disposable package, never a runtime flag.
import http.client
import os
import threading
import urllib.parse


def check(folder):
    assert folder.is_absolute()


def extract(folder, world):
    (world / "data").mkdir()
    (world / "terrain").mkdir()


def submit(url):
    parsed = urllib.parse.urlsplit(url)
    assert parsed.hostname == "127.0.0.1"
    conn = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=10)
    try:
        body = urllib.parse.urlencode(dict(email="smoke@example.org", password=os.environ["PROOF_PASSWORD"]))
        for origin, code in (("https://invalid.example", 403), ("http://" + parsed.netloc, 200)):
            conn.request("POST", parsed.path, body, {"Origin": origin})
            reply = conn.getresponse()
            assert reply.status == code
            reply.read()
    finally:
        conn.close()


os.startfile = lambda url: threading.Thread(target=submit, args=(url,)).start()
