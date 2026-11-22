"""AP SpeedDash - CAN portal local server.

Serves the portal page on http://localhost:8765 (a secure context, required by the
browser's Web Serial API) and stores captures as JSON files in ../captures, where
they can be shared and analysed.

    python portal/server.py            # then open http://localhost:8765
"""
import json
import re
import sys
import threading
import webbrowser
from datetime import datetime
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PORT = 8765
HERE = Path(__file__).resolve().parent
CAPTURES = HERE.parent / "captures"
MAX_BODY = 20 * 1024 * 1024  # 20 MB per capture is plenty


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(HERE), **kwargs)

    def log_message(self, fmt, *args):  # quieter console: only API calls
        first = str(args[0]) if args else ""
        if "/api/" in first:
            sys.stderr.write("%s\n" % (fmt % args))

    def _json(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/api/captures":
            CAPTURES.mkdir(exist_ok=True)
            items = []
            for f in sorted(CAPTURES.glob("*.json")):
                try:
                    meta = json.loads(f.read_text(encoding="utf-8"))
                    items.append({"file": f.name, "label": meta.get("label"), "ref": meta.get("ref"),
                                  "unit": meta.get("unit"), "frames": len(meta.get("frames", []))})
                except (OSError, ValueError):
                    pass
            return self._json(200, items)
        if self.path.startswith("/api/capture/"):
            name = Path(self.path[len("/api/capture/"):]).name  # basename only: no path traversal
            f = CAPTURES / name
            if not name.endswith(".json") or not f.is_file():
                return self._json(404, {"error": "not found"})
            return self._json(200, json.loads(f.read_text(encoding="utf-8")))
        return super().do_GET()

    def do_POST(self):
        if self.path != "/api/capture":
            return self._json(404, {"error": "not found"})
        size = int(self.headers.get("Content-Length", "0"))
        if size <= 0 or size > MAX_BODY:
            return self._json(413, {"error": "capture too large or empty"})
        try:
            data = json.loads(self.rfile.read(size).decode("utf-8"))
        except ValueError:
            return self._json(400, {"error": "invalid JSON"})
        CAPTURES.mkdir(exist_ok=True)
        label = re.sub(r"[^a-zA-Z0-9_-]+", "_", str(data.get("label", "captura")))[:40] or "captura"
        name = f"{datetime.now():%Y%m%d_%H%M%S}_{label}.json"
        (CAPTURES / name).write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        return self._json(200, {"saved": name})


def main():
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    url = f"http://localhost:{PORT}"
    print(f"Portal CAN em {url}  (capturas em {CAPTURES})  Ctrl+C para sair")
    threading.Timer(0.8, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
