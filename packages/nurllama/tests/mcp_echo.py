#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# A tiny MCP server for the tests (src/mcp.nu, stdlib/ext/mcp_conn.nu):
# `echo` answers with its `text` (and MARK, from the environment, when
# set: env reaches the server); `fail` answers with isError. With --more,
# also `die`, which exits (stdio) or drops the connection (HTTP) without
# an answer, after adding a line to the file DIED names, and `end`, which
# ends the HTTP session (as a server that restarted: the old id is
# answered 404 from then on).
#
#   mcp_echo.py [--more] [--names a,b]  stdio: one JSON-RPC message a line;
#                               --names adds tools of those names that echo too
#   mcp_echo.py --http PORT [--more] [--slow-reinit S]
#                               Streamable HTTP at /mcp: a session id from
#                               initialize on, each reply as an event stream;
#                               every initialize after the first answers S
#                               seconds late
#   mcp_echo.py --hang PORT [S] takes connections, answers nothing, closes them S
#                               (3) seconds later
import json
import os
import socket
import sys
import threading
import time

INITS = [0]
SLOW_REINIT = [0.0]

TOOLS = [
    {"name": "echo", "description": "Say the text back.",
     "inputSchema": {"type": "object", "properties": {"text": {"type": "string"}}, "required": ["text"]}},
    {"name": "fail", "description": "Always fails.", "inputSchema": {"type": "object", "properties": {}}},
]
MORE = [
    {"name": "die", "description": "Exits without an answer.", "inputSchema": {"type": "object", "properties": {}}},
    {"name": "end", "description": "Ends the HTTP session.", "inputSchema": {"type": "object", "properties": {}}},
]
if "--more" in sys.argv:
    TOOLS = TOOLS + MORE
EXTRA = []
SESSION = [42]


class Die(Exception):
    pass


def answer(msg):
    """The reply to one message (None for a notification)."""
    if "id" not in msg:
        return None
    method, mid = msg.get("method"), msg["id"]
    if method == "initialize":
        res = {"protocolVersion": msg.get("params", {}).get("protocolVersion", "2025-06-18"),
               "capabilities": {"tools": {}}, "serverInfo": {"name": "mcp_echo", "version": "1"}}
    elif method == "tools/list":
        res = {"tools": TOOLS + [{"name": n, "inputSchema": {"type": "object"}} for n in EXTRA]}
    elif method == "tools/call":
        p = msg.get("params", {})
        if p.get("name") == "die" and "--more" in sys.argv:
            with open(os.environ.get("DIED", os.devnull), "a") as f:
                f.write("called\n")
            raise Die()
        if p.get("name") == "end" and "--more" in sys.argv:
            SESSION[0] += 1
            res = {"content": [{"type": "text", "text": "the session is over"}]}
        elif p.get("name") == "echo" or p.get("name") in EXTRA:
            text = str(p.get("arguments", {}).get("text", ""))
            mark = os.environ.get("MARK", "")
            res = {"content": [{"type": "text", "text": ("[" + mark + "] " if mark else "") + text}]}
        elif p.get("name") == "fail":
            res = {"content": [{"type": "text", "text": "it failed on purpose"}], "isError": True}
        else:
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32602, "message": "no such tool"}}
    else:
        return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": "no such method"}}
    return {"jsonrpc": "2.0", "id": mid, "result": res}


def stdio():
    for line in sys.stdin:
        if not line.strip():
            continue
        try:
            out = answer(json.loads(line))
        except Die:
            sys.exit(3)
        if out is not None:
            sys.stdout.write(json.dumps(out) + "\n")
            sys.stdout.flush()


def http(port):
    from http.server import BaseHTTPRequestHandler, HTTPServer

    class H(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_POST(self):
            if self.path != "/mcp":
                self.send_response(404)
                self.end_headers()
                return
            if self.headers.get("Authorization") != "Bearer t0k":
                self.send_response(401)
                self.end_headers()
                return
            msg = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
            init = msg.get("method") == "initialize"
            if init:
                INITS[0] += 1
                if INITS[0] > 1 and SLOW_REINIT[0] > 0:
                    time.sleep(SLOW_REINIT[0])
            sid = "s-%d" % SESSION[0]
            if not init and self.headers.get("Mcp-Session-Id") is None:
                self.send_response(400)
                self.end_headers()
                return
            # (a session it does not know — one it ended — is 404, as the
            # spec has it)
            if not init and self.headers.get("Mcp-Session-Id") != sid:
                self.send_response(404)
                self.end_headers()
                return
            try:
                out = answer(msg)
            except Die:
                self.close_connection = True
                self.connection.shutdown(socket.SHUT_RDWR)
                return
            if out is None:
                self.send_response(202)
                self.end_headers()
                return
            body = ("event: message\ndata: " + json.dumps(out) + "\n\n").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Content-Length", str(len(body)))
            if init:
                self.send_header("Mcp-Session-Id", sid)
            self.end_headers()
            self.wfile.write(body)

    HTTPServer(("127.0.0.1", port), H).serve_forever()


def hang(port, secs):
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", port))
    srv.listen(16)
    while True:
        c, _ = srv.accept()
        # (no answer: the connection is closed `secs` later)
        threading.Timer(secs, c.close).start()


if len(sys.argv) > 2 and sys.argv[1] == "--http":
    if "--slow-reinit" in sys.argv:
        SLOW_REINIT[0] = float(sys.argv[sys.argv.index("--slow-reinit") + 1])
    http(int(sys.argv[2]))
elif len(sys.argv) > 2 and sys.argv[1] == "--hang":
    hang(int(sys.argv[2]), float(sys.argv[3]) if len(sys.argv) > 3 else 3.0)
else:
    if "--names" in sys.argv:
        EXTRA.extend(sys.argv[sys.argv.index("--names") + 1].split(","))
    stdio()
