#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# A tiny MCP server for the tests (src/mcp.nu, src/mcp_conn.nu): one tool,
# `echo`, that answers with its `text` (and MARK, from the environment,
# when set: env reaches the server). `fail` answers with isError.
#
#   mcp_echo.py                 stdio: one JSON-RPC message a line
#   mcp_echo.py --http PORT     Streamable HTTP at /mcp: a session id from
#                               initialize on, each reply as an event stream
import json
import os
import sys

TOOLS = [
    {"name": "echo", "description": "Say the text back.",
     "inputSchema": {"type": "object", "properties": {"text": {"type": "string"}}, "required": ["text"]}},
    {"name": "fail", "description": "Always fails.", "inputSchema": {"type": "object", "properties": {}}},
]


def answer(msg):
    """The reply to one message (None for a notification)."""
    if "id" not in msg:
        return None
    method, mid = msg.get("method"), msg["id"]
    if method == "initialize":
        res = {"protocolVersion": msg.get("params", {}).get("protocolVersion", "2025-06-18"),
               "capabilities": {"tools": {}}, "serverInfo": {"name": "mcp_echo", "version": "1"}}
    elif method == "tools/list":
        res = {"tools": TOOLS}
    elif method == "tools/call":
        p = msg.get("params", {})
        if p.get("name") == "echo":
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
        out = answer(json.loads(line))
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
            if not init and self.headers.get("Mcp-Session-Id") != "s-42":
                self.send_response(400)
                self.end_headers()
                return
            out = answer(msg)
            if out is None:
                self.send_response(202)
                self.end_headers()
                return
            body = ("event: message\ndata: " + json.dumps(out) + "\n\n").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Content-Length", str(len(body)))
            if init:
                self.send_header("Mcp-Session-Id", "s-42")
            self.end_headers()
            self.wfile.write(body)

    HTTPServer(("127.0.0.1", port), H).serve_forever()


if len(sys.argv) > 2 and sys.argv[1] == "--http":
    http(int(sys.argv[2]))
else:
    stdio()
