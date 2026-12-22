#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Local file server for install tests: Range support, a speed limit, and one network cut.
Usage: slow-range-server.py <dir> <port> [--rate BYTES_PER_S] [--cut-at BYTES --cut-for S]
After --cut-at bytes the connection is reset and every request is reset for --cut-for seconds. Prints one line per event."""
import argparse, http.server, os, re, socket, struct, sys, time

a = argparse.ArgumentParser()
a.add_argument("dir"); a.add_argument("port", type=int)
a.add_argument("--rate", type=float, default=0); a.add_argument("--cut-at", type=int, default=0); a.add_argument("--cut-for", type=float, default=30)
o = a.parse_args()
cut_until = None


def log(*m):
    print(time.strftime("%T"), *m, flush=True)


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def reset(self):
        self.connection.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        self.connection.close()
        self.close_connection = True

    def do_GET(self):
        global cut_until
        if cut_until and time.time() < cut_until:
            log("REFUSED during the cut")
            return self.reset()
        p = os.path.join(o.dir, os.path.basename(self.path))
        if not os.path.isfile(p):
            return self.send_error(404)
        size = os.path.getsize(p)
        m = re.fullmatch(r"bytes=(\d+)-", self.headers.get("Range", ""))
        off = int(m[1]) if m else 0
        if off >= size:
            self.send_response(416); self.send_header("Content-Length", "0"); self.end_headers(); return
        self.send_response(206 if m else 200)
        self.send_header("Content-Length", str(size - off)); self.send_header("Accept-Ranges", "bytes")
        if m:
            self.send_header("Content-Range", f"bytes {off}-{size - 1}/{size}")
        self.end_headers()
        log("GET", os.path.basename(p), "from", off, "of", size)
        t, sent = time.time(), 0
        try:
            with open(p, "rb") as f:
                f.seek(off)
                while b := f.read(65536):
                    if o.cut_at and cut_until is None and off + sent >= o.cut_at:
                        cut_until = time.time() + o.cut_for
                        log("CUT at", off + sent)
                        return self.reset()
                    self.wfile.write(b); sent += len(b)
                    if o.rate:
                        time.sleep(max(0, t + sent / o.rate - time.time()))
            log("DONE", sent, "bytes in", round(time.time() - t, 1), "s")
        except OSError as e:
            log("client gone after", sent, e)
            self.close_connection = True


http.server.ThreadingHTTPServer(("127.0.0.1", o.port), H).serve_forever()
