#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The official WebAssembly test suite on nwasm.

  spec.py SPEC_RUN SUITE_DIR_OR_WAST... [--engines all] [-v]

SPEC_RUN is tests/spec_run.nu, built. The .wast files go through `wasm-tools
json-from-wast`; what nwasm can take part in is written out for SPEC_RUN and
run on every engine. Left out, and counted: modules that import a table, a
memory or a global, or link to another module, text-format assertions
(assert_malformed on .wat), and files of proposals nwasm does not run.
"""
import argparse
import collections
import concurrent.futures
import json
import os
import subprocess
import sys
import tempfile

os.environ["NURL_NWASM_TIER"] = "0"  # code from the first call on, except where an engine says otherwise
ENGINES = {"tier8": {}, "tier8-nobmi2": {"NURL_NWASM_BMI2": "0"}, "mixed": {"NURL_NWASM_TIER": "2"}, "tier7": {"NURL_NWASM_RJIT": "0"},
           "tier7-checks": {"NURL_NWASM_GUARD": "0"}, "interp": {"NURL_NWASM_JIT": "0"}}

# The suite names traps as the reference interpreter does, nwasm as wasmtime.
TRAPS = {"out of bounds memory access": "memory access out of bounds|memory load out of bounds|memory store out of bounds|out of bounds memory access|memory.init: dropped",
         "out of bounds table access": "out of bounds table access|table.init: dropped",
         "uninitialized element 2": "call_indirect",
         "undefined element": "call_indirect", "undefined": "call_indirect",
         "uninitialized element": "call_indirect", "uninitialized": "call_indirect",
         "indirect call type mismatch": "call_indirect"}


def value(v):
    t, x = v["type"], v.get("value")
    if t in ("externref", "funcref"):
        return None if x not in ("null", None) else t + ":-1"
    if x in ("nan:canonical", "nan:arithmetic"):
        return "%s:%s" % (t, x[4])
    n = int(x)
    return "%s:%d" % (t, n - (n >> 63 << 64) if t in ("i64", "f64") and n >= 0 else n)


def signed(n):
    return n - (n >> 63 << 64)


def slots(v):
    """A value as spec_run takes it: a word for each slot of the frame"""
    if v["type"] != "v128":
        return [value(v)]
    lanes, x = v["lane_type"], v["value"]
    width = int(lanes[1:])
    if lanes[0] == "f" and any(str(y).startswith("nan") for y in x):
        part = [y[4] if y.startswith("nan") else str(signed(int(y))) for y in x]
        return ["f64:" + y for y in part] if width == 64 else ["p:%s:%s" % tuple(part[k:k + 2]) for k in (0, 2)]
    n = sum((int(y) & ((1 << width) - 1)) << (width * k) for k, y in enumerate(x))
    return ["i64:%d" % signed(n & (2**64 - 1)), "i64:%d" % signed(n >> 64)]


def script(wast, work):
    """The commands for spec_run, and what was left out: (path, Counter)"""
    name = os.path.basename(wast)[:-5]
    d = tempfile.mkdtemp(prefix=name + "-", dir=work)
    p = subprocess.run(["wasm-tools", "json-from-wast", wast, "-o", d + "/x.json", "--wasm-dir", d],
                       capture_output=True, text=True)
    out = collections.Counter()
    if p.returncode:
        return None, "%s: wasm-tools cannot read it: %s" % (name, p.stderr.strip()[:300])
    lines, usable, names = [], False, {}
    for c in json.load(open(d + "/x.json"))["commands"]:
        kind, line = c["type"], c["line"]
        path = os.path.join(d, c.get("filename", ""))
        if kind == "module":
            usable = c.get("module_type") != "text" and imports_ok(path)
            if usable:
                lines.append("M %d %s" % (line, path))
            out["module"] += 0 if usable else 1
            names[c.get("name")] = usable
        elif kind in ("assert_invalid", "assert_malformed", "assert_uninstantiable", "assert_unlinkable"):
            if c.get("module_type") == "text" or kind == "assert_unlinkable":
                out[kind] += 1
            elif kind == "assert_uninstantiable":
                if imports_ok(path):
                    lines.append("U %d %s" % (line, path))
            else:
                lines.append("I %d %s" % (line, path))
        elif kind in ("assert_return", "assert_trap", "assert_exhaustion", "action"):
            a = c["action"]
            args = [w for x in a.get("args", []) for w in slots(x)]
            want = [w for x in c.get("expected", []) for w in slots(x)]
            if not usable or a["type"] != "invoke" or a.get("module") or None in args + want or "\0" in a["field"]:
                out[kind] += 1
                if None in args:  # the module's state is another one from here on
                    usable = False
                continue
            f = a["field"].encode().hex() or "-"
            if kind in ("assert_trap", "assert_exhaustion"):
                lines.append("T %d %s %s" % (line, f, " ".join(args + ["=", TRAPS.get(c["text"], c["text"]).encode().hex()])))
            elif kind == "action":
                lines.append("A %d %s %s" % (line, f, " ".join(args + ["="])))
            else:
                lines.append("R %d %s %s" % (line, f, " ".join(args + ["="] + want)))
        else:
            out[kind] += 1
    path = d + "/script"
    open(path, "w").write("\n".join(lines) + "\n")
    return path, out


def imports_ok(path):
    """Can nwasm instantiate it: nothing imported, one table and one memory at most."""
    p = subprocess.run(["wasm-tools", "print", path], capture_output=True, text=True)
    return p.returncode == 0 and "(import " not in p.stdout \
        and p.stdout.count("\n  (table ") < 2 and p.stdout.count("\n  (memory ") < 2


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("runner")
    ap.add_argument("suite", nargs="+")
    ap.add_argument("--engines", default="all")
    ap.add_argument("-v", action="store_true")
    a = ap.parse_args()
    engines = {k: v for k, v in ENGINES.items() if a.engines in ("all", k) or k in a.engines.split(",")}
    files = []
    for s in a.suite:
        files += sorted(os.path.join(s, f) for f in os.listdir(s) if f.endswith(".wast")) if os.path.isdir(s) else [s]
    left, total, failed = collections.Counter(), collections.Counter(), 0
    with tempfile.TemporaryDirectory() as work, concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as ex:
        for f, (path, out) in zip(files, ex.map(lambda f: script(f, work), files)):
            if path is None:
                print("FAIL " + out)
                failed += 1
                continue
            left += out
            for e, env in engines.items():
                try:
                    p = subprocess.run([a.runner, path], capture_output=True, text=True, errors="replace",
                                       env={**os.environ, **env}, timeout=300)
                    tail = p.stdout.strip().split("\n")
                    good, bad = map(int, tail[-1].split())
                except (ValueError, subprocess.TimeoutExpired) as x:
                    good, bad, tail = 0, 1, ["%s: died (%s) %s" % (e, type(x).__name__, getattr(p, "stderr", "")[-300:])]
                total[e] += good
                failed += bad
                if bad:
                    print("FAIL %s on %s: %d of %d" % (os.path.basename(f), e, bad, good + bad))
                    for t in tail[: None if a.v else 6]:
                        print("    " + t)
    print("left out:", ", ".join("%s %d" % kv for kv in left.most_common()))
    print(" ".join("%s=%d" % kv for kv in total.items()), "failed=%d" % failed)
    print("SPEC-CLEAN" if not failed and total else "SPEC-BAD")
    return 1 if failed or not total else 0


if __name__ == "__main__":
    sys.exit(main())
