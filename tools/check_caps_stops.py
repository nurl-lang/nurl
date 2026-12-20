#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/check_caps_stops.py: every runtime function that can stop the
process with an error has `panic` among its classes in stdlib/caps.tsv.

A certificate's N.cap claim (docs/dev/CERTIFICATE.md "N.cap") is the union
of the classes of the runtime functions a program's calls reach, and every
class outside the union is a "never". A function that writes a message and
ends the process when something fails (a file it cannot open, a lock its
caller already holds, a canvas call on a build with no canvas) does that
besides its main effect. Without `panic` in its row, a claim would say the
program never stops with an error.

The call graph comes from the compiler, not from reading C: clang compiles
the runtime to LLVM IR for this host at -O0 (no inlining), and every
`define` with the functions its body names (a call, or a function handed
on as a pointer) is an edge. A function reaches a stop when its body names
exit, _exit, quick_exit, abort or nurl_panic, or a function that does.
The machine's resources running out (a failed allocation, nurl__oom; the
panic journal's 64-bit sequence, nurl__jrnl_exhausted) is not followed:
N.cap states that premise for every program (the `caps-table` row), where
a class would put `panic` in almost every claim.

    tools/check_caps_stops.py            check the table against this host
    tools/check_caps_stops.py --list     print each stopping row with a path

A row needs `panic` even where it has `exit`: only the functions whose
stop is the program's own request to end (REQUESTED_EXIT: nurl_exit,
_exit) are classed `exit` alone.

The graph is this host's: an #ifdef branch another platform compiles is
checked where CI runs this there (ci.yml on Linux, windows-tests.yml on
Windows); a platform CI does not run it on is not checked.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = ["stdlib/runtime.c", "stdlib/canvas.c"]
STOPS = {"exit", "_exit", "quick_exit", "abort", "nurl_panic"}
# The machine's resources running out: a failed allocation, and the panic
# journal's 64-bit sequence (2^64 registrations). N.cap states them as a
# premise (the `caps-table` row) instead of classing every allocating call.
EXHAUSTED = {"nurl__oom", "nurl__jrnl_exhausted"}
DEFINE = re.compile(r"^define\b[^@]*@\"?([\w.$]+)\"?\(")
NAMED = re.compile(r"@\"?([\w.$]+)\"?")
# The rows whose stop is what the program asked for, not an error: ending
# the process is their effect, their class `exit`. Every other row that
# reaches a stop needs `panic`, whatever else it has; a new function that
# ends the process on request is named here, in review.
REQUESTED_EXIT = {"nurl_exit", "_exit"}


def ir_of(src, out, clang):
    """Compile `src` to LLVM IR at -O0, as build.sh compiles the runtime
    (its include path, no optimisation)."""
    cmd = [clang, "-O0", "-S", "-emit-llvm", "-w", "-I", os.path.join(ROOT, "stdlib"),
           os.path.join(ROOT, src), "-o", out]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(f"check_caps_stops: clang could not compile {src}:\n{r.stderr}")
        sys.exit(2)


def graph(paths):
    """name -> the names its body mentions, over every IR file."""
    g = {}
    for p in paths:
        cur = None
        with open(p, encoding="utf-8", errors="replace") as f:
            for line in f:
                if cur is None:
                    m = DEFINE.match(line)
                    if m:
                        cur = m.group(1)
                        g.setdefault(cur, set())
                elif line.startswith("}"):
                    cur = None
                else:
                    g[cur].update(NAMED.findall(line))
    return g


def stopping(g):
    """name -> the next step of a path to a stop, for each function that
    reaches one (a failed allocation's stop not followed)."""
    via = {}
    for k, names in g.items():
        hit = names & STOPS
        if hit and k not in EXHAUSTED:
            via[k] = sorted(hit)[0]
    changed = True
    while changed:
        changed = False
        for k, names in g.items():
            if k in via or k in EXHAUSTED or k in STOPS:
                continue
            nxt = sorted(n for n in names if n in via)
            if nxt:
                via[k] = nxt[0]
                changed = True
    return via


def path(via, k):
    out, seen = [k], {k}
    while k in via:
        k = via[k]
        if k in seen:
            break
        out.append(k)
        seen.add(k)
    return " -> ".join(out)


def rows():
    out = []
    with open(os.path.join(ROOT, "stdlib", "caps.tsv"), encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            fs = line.rstrip("\n").split("\t")
            out.append((fs[0], set(fs[1].split("+")) if len(fs) > 1 else set()))
    return out


def main(argv):
    clang = os.environ.get("CLANG") or shutil.which("clang")
    if not clang:
        sys.stderr.write("check_caps_stops: no clang (set CLANG)\n")
        return 2
    with tempfile.TemporaryDirectory() as d:
        irs = []
        for i, src in enumerate(SOURCES):
            out = os.path.join(d, f"{i}.ll")
            ir_of(src, out, clang)
            irs.append(out)
        g = graph(irs)
    via = stopping(g)
    table = rows()
    if "--list" in argv:
        for sym, cls in table:
            if sym in via:
                print(f"{'+'.join(sorted(cls))}\t{path(via, sym)}")
        return 0
    bad = [(sym, cls) for sym, cls in table
           if not sym.endswith("*") and sym in via and "panic" not in cls
           and not (sym in REQUESTED_EXIT and "exit" in cls)]
    for sym, cls in bad:
        print(f"caps.tsv: {sym} ({'+'.join(sorted(cls))}) can stop the process with an error, "
              f"but its row has no panic: {path(via, sym)}", file=sys.stderr)
    if bad:
        print("Add +panic to each row's class (stdlib/caps.tsv), or make the function "
              "report the failure to its caller.", file=sys.stderr)
        return 1
    n = sum(1 for sym, _ in table if sym in via)
    print(f"check_caps_stops: {len(table)} rows, {n} that can stop with an error, every one classed panic or a requested exit")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
