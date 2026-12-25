#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""A program that speaks HTTP brings no telemetry along.

What a program imports, it compiles. The HTTP servers and clients of the
library tell whoever listens (stdlib/ext/http_watch.nu); what listens, and all
it needs, is brought in by who turns it on. This follows the imports of each
HTTP module and refuses a way that leads to a telemetry module.

"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLAIN = [f"stdlib/ext/{m}.nu" for m in (
    "http", "http_full", "http_middleware", "http_proxy", "http_pure", "http_request", "http_response", "http_router",
    "http_server", "http_watch", "http_watch_server", "http2_client", "http2_conn", "http2_mux", "http3_client",
    "http3_conn", "rpc_watch", "websocket")]
TELEMETRY = re.compile(r"^stdlib/(std/(trace|span_data|otel_|otlp_|semconv|metric|baggage|log_record|log_encode)|"
                       r"ext/(http_telemetry|http_span|http_trace|http_measure|prometheus|rpc_telemetry))")


def imports(path):
    return re.findall(r"^\$ `([^`]+)`", (ROOT / path).read_text(encoding="utf-8"), re.M)


def way_to_telemetry(module, follow=imports):
    """The first chain of imports from `module` to a telemetry module."""
    seen, queue = {module}, [[module]]
    for chain in queue:
        if TELEMETRY.match(chain[-1]):
            return chain
        for m in follow(chain[-1]):
            if m not in seen:
                seen.add(m)
                queue.append([*chain, m])
    return None


def self_test():
    tree = {"stdlib/ext/http.nu": ["stdlib/ext/a.nu"], "stdlib/ext/a.nu": ["stdlib/std/trace.nu"], "stdlib/std/trace.nu": []}
    assert way_to_telemetry("stdlib/ext/http.nu", tree.get) == ["stdlib/ext/http.nu", "stdlib/ext/a.nu", "stdlib/std/trace.nu"]
    assert way_to_telemetry("stdlib/ext/http_telemetry.nu"), "http_telemetry.nu is one itself"


def main():
    self_test()
    bad = [chain for chain in map(way_to_telemetry, PLAIN) if chain]
    for chain in bad:
        print("check_plain_http: " + " -> ".join(chain), file=sys.stderr)
    if bad:
        return 1
    print(f"check_plain_http: {len(PLAIN)} HTTP modules, none brings telemetry along")
    return 0


if __name__ == "__main__":
    sys.exit(main())
