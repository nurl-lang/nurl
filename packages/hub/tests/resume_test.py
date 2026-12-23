#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tests/resume_test.py - what hub does with a staging file an earlier run
left, against a server of its own on 127.0.0.1 (no network).

A server that is asked to go on from the end of a file answers 416. hub took
that for a failed download, and every rerun failed the same way: a staging file
that was whole (the run was stopped between the last byte and the rename), or
longer than the file, had to be removed by hand.

Run from the package dir: python3 tests/resume_test.py
Env: NURL (build driver; defaults to ../../nurl.sh in a checkout)"""
import hashlib
import http.server
import os
import subprocess
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
DATA = bytes((k * 31 + k // 251) & 255 for k in range(300000))
seen = []       # (Range header, status) of every GET
cut = [False]   # send half of the body and hang up


class Files(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def do_GET(self):
        rng = self.headers.get('Range')
        a = int(rng[6:].rstrip('-')) if rng else 0
        status = 416 if a >= len(DATA) else 206 if rng else 200
        seen.append((rng, status))
        body = b'' if status == 416 else DATA[a:]
        self.send_response(status)
        if status == 416:
            self.send_header('Content-Range', 'bytes */%d' % len(DATA))
        elif status == 206:
            self.send_header('Content-Range', 'bytes %d-%d/%d' % (a, len(DATA) - 1, len(DATA)))
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Connection', 'close')
        self.end_headers()
        self.wfile.write(body[:len(body) // 2] if cut[0] else body)
        self.close_connection = True

    def log_message(self, *a):
        pass


def main():
    nurl = os.environ.get('NURL', os.path.join(REPO, 'nurl.sh'))
    srv = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Files)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    url = 'http://127.0.0.1:%d/model.bin' % srv.server_address[1]
    name = 'sha256-' + hashlib.sha256(DATA).hexdigest()
    bad = 0
    with tempfile.TemporaryDirectory(prefix='hub.') as tmp:
        hub = os.path.join(tmp, 'hub')
        p = subprocess.run([nurl, os.path.join(os.path.dirname(HERE), 'src', 'main.nu'), hub], capture_output=True, text=True,
                           env=dict(os.environ, NURL_STDLIB=os.environ.get('NURL_STDLIB', REPO)))
        if not os.path.exists(hub):
            sys.exit('resume_test: hub does not build:\n' + (p.stdout + p.stderr)[-1500:])

        def fetch(root):
            seen.clear()
            r = subprocess.run([hub, 'file', url], env=dict(os.environ, NURL_MODELS=root), capture_output=True, text=True, timeout=120)
            return r.returncode, r.stdout + r.stderr

        def case(what, staged, requests):
            nonlocal bad
            root = os.path.join(tmp, 'c%d' % case.n)
            case.n += 1
            blobs = os.path.join(root, 'blobs')
            cut[0] = True               # a run that ends half way names the staging file
            fetch(root)
            cut[0] = False
            part = [f for f in os.listdir(blobs) if f.endswith('.part')]
            ok = len(part) == 1
            if ok and staged is not None:
                with open(os.path.join(blobs, part[0]), 'wb') as f:
                    f.write(staged)
            rc, said = fetch(root)
            left = sorted(os.listdir(blobs))
            ok = ok and rc == 0 and name in left and not [f for f in left if f.endswith('.part')] \
                and open(os.path.join(blobs, name), 'rb').read() == DATA and [s for _, s in seen] == requests
            bad += not ok
            print('%-34s %s' % (what, 'ok' if ok else 'FAIL: exit %d, %r, answers %r\n%s' % (rc, left, seen, said[-300:])))
        case.n = 0
        case('half of the file', None, [206])
        case('the whole file', DATA, [416])
        case('more than the file', DATA + b'more', [416, 200])
        case('nothing', b'', [200])
    print('resume_test: ' + ('%d failed' % bad if bad else 'ok'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
