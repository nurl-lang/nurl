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
            # (a word ends where a comment starts: `18902//note` is 18902)
            j = i
            while j < n and text[j] not in " \t\r\n(){}`" and not text.startswith("//", j):
                j += 1
            out.append(("w", text[i:j], line))
            i = j
    return out


def is_w(toks, i, text):
    """Is token i the word `text` (not a string holding it)?"""
    return i < len(toks) and toks[i][0] == "w" and toks[i][1] == text


def skip_group(toks, i):
    """Index after the parenthesised group or the atom at i."""
    if not is_w(toks, i, "("):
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


def skip_braces(toks, i):
    """Index after the `{ … }` block at i (i itself when there is none)."""
    if not is_w(toks, i, "{"):
        return i
    depth = 0
    while i < len(toks):
        if toks[i][0] == "w":
            if toks[i][1] == "{":
                depth += 1
            elif toks[i][1] == "}":
                depth -= 1
                if depth == 0:
                    return i + 1
        i += 1
    return i


BINARY = {"+", "-", "*", "/", "%", "==", "!=", "<", ">", "<=", ">=", "&", "|",
          "^", "<<", ">>", "&&", "||"}


def expr_end(toks, i):
    """Index after the one complete prefix expression at i."""
    if i >= len(toks):
        return i
    k, t, _ = toks[i]
    if k != "w":
        return i + 1
    if t == "(":
        return skip_group(toks, i)
    if t in BINARY:
        return expr_end(toks, expr_end(toks, i + 1))
    if t == "!":
        return expr_end(toks, i + 1)
    if t == "?":  # `? c a b`
        return expr_end(toks, expr_end(toks, expr_end(toks, i + 1)))
    if t == ".":  # `. value field`
        return expr_end(toks, i + 1) + 1
    if t == "#":  # `# type value`
        j = skip_type(toks, i + 1)
        return expr_end(toks, j) if j is not None else i + 1
    if t == "@":  # `@ Type { … }`
        j = skip_type(toks, i + 1)
        return skip_braces(toks, j) if j is not None else i + 1
    return i + 1


def skip_type(toks, i):
    """Index after one parameter type at i, or None when it is not one."""
    while i < len(toks) and toks[i][0] == "w" and toks[i][1] in TYPE_MODS:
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
    """name -> (param names, body start, body end) for each `@` function
    with a body. A foreign declaration (`& `c` @ getpid → i32`) has none."""
    fns = {}
    for i, (k, t, _) in enumerate(toks):
        if k != "w" or t != "@" or i + 1 >= len(toks) or not NAME.match(toks[i + 1][1]):
            continue
        if i >= 2 and toks[i - 1][0] == "str" and is_w(toks, i - 2, "&"):
            continue
        name, j, params = toks[i + 1][1], i + 2, []
        while j < len(toks) and not is_w(toks, j, "→"):
            e = skip_type(toks, j)
            if e is None or e >= len(toks) or toks[e][0] != "w" or not NAME.match(toks[e][1]):
                params = None
                break
            params.append(toks[e][1])
            j = e + 1
        if params is None or j >= len(toks):
            continue
        # (the body follows the result type at once: its `{`)
        b = skip_type(toks, j + 1)
        if b is None or not is_w(toks, b, "{"):
            continue
        fns[name] = (params, b, skip_braces(toks, b) - 1)
    return fns


def bindings(toks, lo, hi, skip=()):
    """name -> constant value, from toks[lo:hi] outside the ranges in skip:
    a name bound there once, to a number, and never assigned. A name bound
    to anything else there, or assigned, maps to None (it is no constant)."""
    seen, other, assigned = {}, set(), set()
    i = lo
    while i < hi:
        r = next((r for r in skip if r[0] <= i <= r[1]), None)
        if r:
            i = r[1] + 1
            continue
        k, t, _ = toks[i]
        if k == "w" and t == ":":
            j = i + 1
            if is_w(toks, j, "~"):
                j += 1
            e = skip_type(toks, j)
            if e is not None and e + 1 < hi and toks[e][0] == "w" and NAME.match(toks[e][1]):
                n = toks[e][1]
                if toks[e + 1][0] == "w" and INT.match(toks[e + 1][1]) \
                        and expr_end(toks, e + 1) == e + 2:
                    seen.setdefault(n, []).append(int(toks[e + 1][1]))
                else:
                    other.add(n)
        elif k == "w" and t == "=" and i + 1 < hi:
            assigned.add(toks[i + 1][1])
        i += 1
    names = set(seen) | other | assigned
    return {n: (seen[n][0] if n in seen and len(seen[n]) == 1 and n not in other
                and n not in assigned else None) for n in names}


def scope(fns, toks, top):
    """The names a function body resolves: its own bindings over the file's
    top-level ones (a name it binds itself is never the top-level one)."""
    cache = {}

    def of(owner):
        if owner not in cache:
            own = {}
            if owner:
                _, b, e = fns[owner]
                own = bindings(toks, b, e + 1)
            merged = dict(top)
            merged.update(own)
            cache[owner] = {n: v for n, v in merged.items() if v is not None}
        return cache[owner]
    return of


def port_expr(toks, i, consts, params):
    """(value, param index or None, end) of the port expression at i, or None."""
    if i >= len(toks) or toks[i][0] != "w":
        return None
    t = toks[i][1]
    if INT.match(t):
        return int(t), None, i + 1
    if t in params:
        return 0, params.index(t), i + 1
    if t in consts:
        return consts[t], None, i + 1
    if t == "+":
        a = port_expr(toks, i + 1, consts, params)
        if a is None:
            return None
        b = port_expr(toks, a[2], consts, params)
        if b is None or (a[1] is not None and b[1] is not None):
            return None
        return a[0] + b[0], a[1] if a[1] is not None else b[1], b[2]
    return None


def binds(toks):
    """(index, proto, port expression index) of each loopback bind."""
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
    fns, found = functions(toks), {}
    bodies = [(b, e) for _, b, e in fns.values()]
    consts_of = scope(fns, toks, bindings(toks, 0, len(toks), bodies))

    def owner_of(i):
        return next((n for n, (_, b, e) in fns.items() if b < i < e), None)

    def add(port, proto, line):
        if 1024 <= port <= 65535:
            found.setdefault((port, proto), line)

    helpers = {}  # function name -> [(param index, offset, proto)]
    for i, proto, at in binds(toks):
        owner = owner_of(i)
        params = fns[owner][0] if owner else []
        v = port_expr(toks, at, consts_of(owner), params)
        if v is None:
            continue
        if v[1] is None:
            add(v[0], proto, toks[i][2])
        else:
            helpers.setdefault(owner, []).append((v[1], v[0], proto))
    for i, (k, t, line) in enumerate(toks):
        if k == "w" and t == "(" and i + 1 < len(toks) and toks[i + 1][0] == "w" \
                and toks[i + 1][1] in helpers:
            args, j = [], i + 2
            while j < len(toks) and not is_w(toks, j, ")"):
                args.append(j)
                j = expr_end(toks, j)
            consts = consts_of(owner_of(i))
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
