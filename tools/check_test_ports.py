#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""No two corpus tests bind the same fixed local port.

compiler/tests runs its programs in parallel. A test that listens on a
fixed port fails with NetAddrInUse whenever another test holds the same
port at that moment, so whether it passes depends on scheduling. The way
to stay clear of that is to listen on port 0 and read the kernel's pick
back with `tcp_local_port` / `udp_local_port`; a test that keeps a fixed
port owns that number alone.

Each program is read as tokens (backtick strings and `//` comments are
skipped the way the lexer skips them, and a call may span lines). A bind
is a call whose name holds `listen` or `bind`, on a loopback host, with a
port expression after it:

  * a number, a name the file binds once to a number (`: i port 18966`),
    or a sum of those (`+ port 1`);
  * a parameter of the function the call sits in: then every call of that
    function hands the port, as a number or one of the above, in that
    parameter's place (`( run_case `fiber` 18972 … )`).

The protocol is the bind call's (udp_*, quic_*, h3_* are UDP), so a UDP
and a TCP socket may share a number. A connect or a URL binds nothing.
A port bound by two files under one protocol is refused.

    python3 tools/check_test_ports.py [DIR]

Exit 0 when every fixed port belongs to one file; 1 with the clashes.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOSTS = {"127.0.0.1", "0.0.0.0", "localhost", "::1"}
BIND = re.compile(r"listen|bind")
UDP = re.compile(r"^(?:udp_|quic_|h3_)")
INT = re.compile(r"^\d+$")
NAME = re.compile(r"^[A-Za-z_]\w*$")
TYPE_MODS = {"inout", "sink", "in", "~"}


def tokens(text):
    """(kind, text, line): kind is 'str' for a backtick string, else 'w'."""
    out, i, n, line = [], 0, len(text), 1
    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            i += 1
        elif c in " \t\r":
            i += 1
        elif text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
        elif c == "`":
            j, start = i + 1, line
            buf = []
            while j < n and text[j] != "`":
                if text[j] == "\\" and j + 1 < n and text[j + 1] in "ntr\\":
                    buf.append(text[j:j + 2])
                    j += 2
                    continue
                if text[j] == "\n":
                    line += 1
                buf.append(text[j])
                j += 1
            out.append(("str", "".join(buf), start))
            i = j + 1
        elif c in "(){}":
            out.append(("w", c, line))
            i += 1
        else:
            j = i
            while j < n and text[j] not in " \t\r\n(){}`":
                j += 1
            out.append(("w", text[i:j], line))
            i = j
    return out


def skip_group(toks, i):
    """Index after the parenthesised group or the atom at i."""
    if toks[i][1] != "(" or toks[i][0] != "w":
        return i + 1
    depth = 0
    while i < len(toks):
        if toks[i][0] == "w":
            if toks[i][1] == "(":
                depth += 1
            elif toks[i][1] == ")":
                depth -= 1
                if depth == 0:
                    return i + 1
        i += 1
    return i


def skip_type(toks, i):
    """Index after one parameter type at i, or None when it is not one."""
    while i < len(toks) and toks[i][1] in TYPE_MODS:
        i += 1
    if i >= len(toks) or toks[i][0] != "w":
        return None
    t = toks[i][1]
    if t == "(":
        return skip_group(toks, i)
    if t == "!":
        j = skip_type(toks, i + 1)
        return None if j is None else skip_type(toks, j)
    if t.startswith("!"):
        return skip_type(toks, i + 1)
    if t in ("?", "*", "%", "&"):
        return skip_type(toks, i + 1)
    return i + 1 if NAME.match(t.lstrip("?*%&")) else None


def functions(toks):
    """name -> (param names, body start, body end) for each `@` function."""
    fns = {}
    for i, (k, t, _) in enumerate(toks):
        if k != "w" or t != "@" or i + 1 >= len(toks) or not NAME.match(toks[i + 1][1]):
            continue
        name, j, params = toks[i + 1][1], i + 2, []
        while j < len(toks) and toks[j][1] != "→":
            e = skip_type(toks, j)
            if e is None or e >= len(toks) or not NAME.match(toks[e][1]):
                params = None
                break
            params.append(toks[e][1])
            j = e + 1
        if params is None or j >= len(toks):
            continue
        b = j
        while b < len(toks) and toks[b][1] != "{":
            b += 1
        depth, e = 0, b
        while e < len(toks):
            if toks[e][1] == "{":
                depth += 1
            elif toks[e][1] == "}":
                depth -= 1
                if depth == 0:
                    break
            e += 1
        fns[name] = (params, b, e)
    return fns


def constants(toks):
    """Names the file binds once to a number and never assigns again."""
    seen, assigned = {}, set()
    for i, (k, t, _) in enumerate(toks):
        if k != "w":
            continue
        if t == ":" and i + 3 < len(toks):
            j = i + 1
            if toks[j][1] == "~":
                j += 1
            if j + 2 < len(toks) and toks[j][1] == "i" and NAME.match(toks[j + 1][1]) \
                    and INT.match(toks[j + 2][1]):
                seen.setdefault(toks[j + 1][1], []).append(int(toks[j + 2][1]))
        elif t == "=" and i + 1 < len(toks):
            assigned.add(toks[i + 1][1])
    return {n: v[0] for n, v in seen.items() if len(v) == 1 and n not in assigned}


def port_expr(toks, i, consts, params):
    """(value, param index or None) of the port expression at i, or None."""
    if i >= len(toks) or toks[i][0] != "w":
        return None
    t = toks[i][1]
    if INT.match(t):
        return int(t), None
    if t in params:
        return 0, params.index(t)
    if t in consts:
        return consts[t], None
    if t == "+":
        a = port_expr(toks, i + 1, consts, params)
        if a is None:
            return None
        b = port_expr(toks, skip_group(toks, i + 1), consts, params)
        if b is None or (a[1] is not None and b[1] is not None):
            return None
        return a[0] + b[0], a[1] if a[1] is not None else b[1]
    return None


def binds(toks):
    """(index, proto, value, param index or None) of each loopback bind."""
    out = []
    for i, (k, t, _) in enumerate(toks):
        if k == "w" and BIND.search(t) and i + 2 < len(toks) \
                and toks[i + 1][0] == "str" and toks[i + 1][1] in HOSTS:
            out.append((i, "udp" if UDP.match(t) else "tcp", i + 2))
    return out


def ports_of(path):
    """(port, proto) -> first line number, for one file."""
    with open(path, encoding="utf-8", errors="replace") as f:
        toks = tokens(f.read())
    consts, fns, found = constants(toks), functions(toks), {}

    def add(port, proto, line):
        if 1024 <= port <= 65535:
            found.setdefault((port, proto), line)

    helpers = {}  # function name -> [(param index, offset, proto)]
    for i, proto, at in binds(toks):
        owner = next((n for n, (_, b, e) in fns.items() if b < i < e), None)
        params = fns[owner][0] if owner else []
        v = port_expr(toks, at, consts, params)
        if v is None:
            continue
        if v[1] is None:
            add(v[0], proto, toks[i][2])
        else:
            helpers.setdefault(owner, []).append((v[1], v[0], proto))
    for i, (k, t, line) in enumerate(toks):
        if k == "w" and t == "(" and i + 1 < len(toks) and toks[i + 1][1] in helpers:
            args, j = [], i + 2
            while j < len(toks) and toks[j][1] != ")":
                args.append(j)
                j = skip_group(toks, j)
            for p, off, proto in helpers[toks[i + 1][1]]:
                if p < len(args):
                    v = port_expr(toks, args[p], consts, [])
                    if v is not None:
                        add(v[0] + off, proto, line)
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
        print("Listen on port 0 and read the port back with tcp_local_port or"
              " udp_local_port, or give each test a number no other test binds.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
