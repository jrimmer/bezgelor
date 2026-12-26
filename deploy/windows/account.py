"""A single-use setup page, available only while the player requests it."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import secrets
import time
from urllib.parse import parse_qs


def credentials(open_page):
    path = "/" + secrets.token_urlsafe(32)
    result = []

    class Form(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send_page(self, body):
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("Content-Security-Policy",
                             "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'")
            self.end_headers()
            self.wfile.write(("<!doctype html><title>Bezgelor local setup</title>"
                              "<style>body{background:#181b1d;color:#eee;font:18px system-ui;"
                              "max-width:30em;margin:10vh auto;padding:1em}input,button{display:block;"
                              "font:inherit;margin:.4em 0 1em;padding:.5em}button{background:#ff964a}"
                              "</style><h1>Local Bezgelor account</h1>" + body).encode())

        def allowed(self):
            return self.headers.get("Host") == host and self.path == path

        def do_GET(self):
            if not self.allowed():
                return self.send_error(404)
            self.send_page("""<p>This login is just for this computer. No email is sent.
                Choose a new password of 10 to 16 characters. You’ll be the local administrator.</p>
                <form method="post"><label>Email<input name="email" type="email" required></label>
                <label>New password<input name="password" type="password" minlength="10"
                maxlength="16" autocomplete="new-password" required></label>
                <button>Create local account</button></form>""")

        def do_POST(self):
            if not self.allowed() or self.headers.get("Origin") != "http://" + host:
                return self.send_error(403)
            length = self.headers.get("Content-Length", "")
            if not length.isdigit() or len(length) > 4 or int(length) > 2048:
                return self.send_error(400)
            fields = parse_qs(self.rfile.read(int(length)).decode(), max_num_fields=3)
            email = fields.get("email", [""])[0].strip().lower()
            password = fields.get("password", [""])[0]
            if "@" not in email or not 10 <= len(password) <= 16 or "\0" in email + password:
                return self.send_error(400)
            result.append((email, password))
            self.send_page("<p>Return to DRED to check that your account was created. "
                           "You can close this window.</p>")

    class Server(HTTPServer):
        allow_reuse_address = False

        def get_request(self):
            conn, addr = super().get_request()
            conn.settimeout(3)
            return conn, addr

    with Server(("127.0.0.1", 0), Form) as server:
        host = "127.0.0.1:%d" % server.server_port
        server.timeout = 1
        deadline = time.monotonic() + 300
        open_page("http://" + host + path)
        while not result and time.monotonic() < deadline:
            server.handle_request()
    if not result:
        raise TimeoutError()
    return result[0]
