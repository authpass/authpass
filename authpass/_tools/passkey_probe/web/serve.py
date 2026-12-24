"""Serves the test page on this machine only and prints what it reports."""
import http.server
import pathlib

PAGE = pathlib.Path(__file__).with_name("index.html")


class Handler(http.server.BaseHTTPRequestHandler):
    def _send(self, body, kind):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send(PAGE.read_bytes(), "text/html; charset=utf-8")

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        print(body.decode(errors="replace"), flush=True)
        self._send(b"", "text/plain")

    def log_message(self, *args):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", 8767), Handler).serve_forever()
