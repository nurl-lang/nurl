#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""No two corpus tests bind the same fixed local port.

compiler/tests runs its programs in parallel. A test that listens on a
fixed port fails with NetAddrInUse whenever another test holds the same
port at that moment, so whether it passes depends on scheduling. The way
to stay clear of that is to listen on port 0 and read the kernel's pick
back with `tcp_local_port`; a test that keeps a fixed port owns that
number alone.

This check collects every fixed port a corpus program binds:

  * a listen or bind call on a loopback host and a number,
    ( tcp_listen `127.0.0.1` 18917 ), ( udp_bind `127.0.0.1` 18962 );
  * a number handed with a test-case name to a helper that listens on
    it, ( run_case `name` 18971 ... ), when the file also listens on a
    port parameter.

A connect or a URL binds nothing (a URL parser's test names ports it
never opens), so only binds can clash.

Ports are told apart by protocol (a UDP and a TCP socket may share a
number): a line that binds or dials UDP (udp_*, quic_*, h3_*) is UDP.
A number shared by two files under one protocol is refused.

    python3 tools/check_test_ports.py [DIR]

Exit 0 when every fixed port belongs to one file; 1 with the clashes.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOST = r"(?:127\.0\.0\.1|0\.0\.0\.0|localhost|::1)"
BIND_NUM = re.compile(r"\b(?:\w*listen\w*|\w*bind\w*)\s+`" + HOST + r"`\s+(\d+)\b")
# A helper call naming a case and its port: ( f `name` 18971 ...
CASE_NUM = re.compile(r"\(\s*\w+\s+`[^`]*`\s+(\d{4,5})\b")
# The file listens on a port held in a variable (a helper's parameter).
LISTENS_ON_VAR = re.compile(r"\b(?:\w*listen\w*|\w*bind\w*)\s+`" + HOST + r"`\s+[a-z_]\w*")
# A `//` comment; the `//` of a URL scheme follows a colon.
COMMENT = re.compile(r"(?<!:)//.*")
UDP = re.compile(r"\b(?:udp_\w+|quic_\w+|h3_\w+)")


def ports_of(path):
    """(port, proto) -> first line number, for one file."""
    found = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        lines = [COMMENT.sub("", l) for l in f.read().split("\n")]
    listens_on_var = any(LISTENS_ON_VAR.search(l) for l in lines)
    for n, code in enumerate(lines, 1):
        nums = BIND_NUM.findall(code)
        if listens_on_var:
            nums += CASE_NUM.findall(code)
        proto = "udp" if UDP.search(code) else "tcp"
        for s in nums:
            p = int(s)
            if 1024 <= p <= 65535:
                found.setdefault((p, proto), n)
    return found


def main(argv):
    d = argv[1] if len(argv) > 1 else os.path.join(ROOT, "compiler", "tests")
    owners = {}
    for name in sorted(os.listdir(d)):
        if name.endswith(".nu"):
            for key, line in ports_of(os.path.join(d, name)).items():
                owners.setdefault(key, []).append((name, line))
    bad = {k: v for k, v in owners.items() if len(v) > 1}
    for (port, proto), where in sorted(bad.items()):
        print(f"{proto} port {port} is fixed in {len(where)} tests (they run in parallel):")
        for name, line in where:
            print(f"  {os.path.join(d, name)}:{line}")
    if bad:
        print("Listen on port 0 and read the port back with tcp_local_port,"
              " or give each test a number no other test names.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
