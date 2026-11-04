#!/usr/bin/env python3
"""Servidor local do teste de download. Só escuta em 127.0.0.1.

Aceita Range, registra cada pedido e pode cortar a conexão ou trocar o corpo.
DROP, SWAP e PACE_MS ficam na pasta servida e valem a cada pedido.
"""

import os
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


ROOT = sys.argv[1]
LOG = sys.argv[2]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        return

    def do_GET(self):
        name = self.path.split("?", 1)[0].lstrip("/")
        if not name or "/" in name or name.startswith("."):
            self.send_error(404)
            return
        path = os.path.join(ROOT, name)
        range_header = self.headers.get("Range")
        with open(LOG, "a", encoding="utf-8") as log:
            log.write(f"GET /{name} Range:{range_header or '-'}\n")
            log.flush()
        if name in ("DROP", "SWAP", "PACE_MS") or not os.path.isfile(path):
            self.send_error(404)
            return
        with open(path, "rb") as handle:
            data = handle.read()
        if os.path.isfile(os.path.join(ROOT, "SWAP")):
            data = bytes(byte ^ 0x5A for byte in data)
        start = 0
        status = 200
        if range_header and range_header.startswith("bytes="):
            spec = range_header.split("=", 1)[1]
            first = spec.split("-", 1)[0]
            start = int(first) if first else 0
            if start > len(data):
                self.send_error(416)
                return
            status = 206
        body = data[start:]
        drop = None
        drop_path = os.path.join(ROOT, "DROP")
        if os.path.isfile(drop_path):
            text = open(drop_path, encoding="utf-8").read().strip()
            if text:
                drop = int(text)
        pace = 0.0
        pace_path = os.path.join(ROOT, "PACE_MS")
        if os.path.isfile(pace_path):
            text = open(pace_path, encoding="utf-8").read().strip()
            if text:
                pace = int(text) / 1000.0
        self.close_connection = True
        self.send_response(status)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(len(body)))
        if status == 206:
            end = start + len(body) - 1 if body else start
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
        self.end_headers()
        chunk = 256 * 1024
        sent = 0
        try:
            while sent < len(body):
                if drop is not None and sent >= drop:
                    # detach solta o fd que o makefile ainda segura. O FIN chega
                    # antes do Content-Length e o cliente guarda o parcial.
                    os.close(self.connection.detach())
                    return
                piece = body[sent : sent + chunk]
                self.wfile.write(piece)
                self.wfile.flush()
                sent += len(piece)
                if pace:
                    time.sleep(pace)
        except (BrokenPipeError, ConnectionResetError, OSError):
            return


def main():
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    sys.stdout.write(f"port {port}\n")
    sys.stdout.flush()
    server.serve_forever()


if __name__ == "__main__":
    main()
