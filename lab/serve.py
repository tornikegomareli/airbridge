#!/usr/bin/env python3
"""Serves the lab pages and keeps the configs that a page saves.

Run it on the Mac: python3 lab/serve.py
It listens on 127.0.0.1:47444. To reach it from the phone, publish it inside the tailnet:
tailscale serve --bg --https=47444 http://127.0.0.1:47444
"""
import http.server
import json
import os
import re
import time

ROOT = os.path.dirname(os.path.abspath(__file__))


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def saved_folder(self, suffix):
        """The folder of saved configs for a path such as /route/save, or None."""
        match = re.fullmatch(r"/([a-z-]+)/" + suffix, self.path.split("?")[0])
        if not match or not os.path.isdir(os.path.join(ROOT, match.group(1))):
            return None
        return os.path.join(ROOT, match.group(1), "saved")

    def reply(self, status, value):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        folder = self.saved_folder("saved")
        if folder is None:
            return super().do_GET()
        names = sorted(os.listdir(folder), reverse=True) if os.path.isdir(folder) else []
        configs = []
        for name in names[:12]:
            with open(os.path.join(folder, name)) as file:
                configs.append({"name": name, "config": json.load(file)})
        self.reply(200, configs)

    def do_POST(self):
        folder = self.saved_folder("save")
        length = int(self.headers.get("Content-Length") or 0)
        if folder is None or not 0 < length < 65536:
            return self.reply(400, {"error": "bad request"})
        try:
            config = json.loads(self.rfile.read(length))
        except ValueError:
            return self.reply(400, {"error": "not JSON"})
        if not isinstance(config, dict):
            return self.reply(400, {"error": "not an object"})
        os.makedirs(folder, exist_ok=True)
        name = time.strftime("%Y%m%d-%H%M%S") + ".json"
        with open(os.path.join(folder, name), "w") as file:
            json.dump(config, file, indent=2)
            file.write("\n")
        self.reply(200, {"path": os.path.relpath(os.path.join(folder, name), os.path.dirname(ROOT))})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", 47444), Handler).serve_forever()
