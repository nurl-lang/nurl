#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""bench/ledger.py - one toolchain's cost on every row of bench/LEDGER.md.

A row is a program and its inputs. For each one this records retired
user-space instructions, wall time, allocations, peak RSS and system calls,
with the output checked, for the tree it is pointed at; `compare` sets two
such records side by side. Both trees get the sources, inputs and flags of
the tree this script lies in, so a candidate cannot change the question.

  ledger.py run --tree DIR --label NAME [--rows A,B] [--reps N] [--no-insns]
  ledger.py turns --tree DIR --cand DIR --out T.json [--rows A,B] [--reps N] [--wasm]
  ledger.py compare BASE.json CAND.json [--turns T.json]

Rows:
  micro/<name>  bench/manifest.tsv, native, the flags of bench/bench.sh
  wasm/<name>   the same programs as wasm32-wasi modules on packages/nwasm
                (the runtime is the NURL program measured), only with --wasm
  self          DIR/build/nurlc compiling the frozen compiler/nurlc.nu given
                by --self-src (default: that of the tree this script lies in)
  real/<name>   bench/real/*.nu over the files bench/real/gen_data.py writes

Measured how:
  insns    DynamoRIO's inscount client ($DYNAMORIO_HOME), all threads, run on
           a copy of the program: DynamoRIO answers the runtime's "am I on
           Valgrind?" request with yes, which switches the small-block cache
           to its slow form, so the copy asks with two of the request's four
           rotations swapped: the same work, and no request. A kernel without hardware
           counters (most VMs) has nothing better; two runs of a
           single-threaded row agree to about 1 in 10^5.
  wall     CLOCK_MONOTONIC around fork/wait4 (bench/wasmraw_spawn.c): the
           least and the median of --reps runs. A machine that is not one's
           own drifts by more in an hour than most changes are worth, so
           `turns` times two trees run by run, now the one first and now the
           other, and `compare --turns` takes the times from there.
  allocs   malloc + calloc + realloc calls with the runtime's small-block
           cache off (NURL_ALLOC_CACHE=0), so every nurl_alloc is one.
  rss      ru_maxrss of the run.
  syscalls strace -f -c.
"""
import argparse
import hashlib
import json
import math
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BENCH = os.path.join(ROOT, "bench")
REAL_ARGS = {
    "etl_log": ["access.log", "OUT"],
    "etl_csv": ["orders.csv", "OUT"],
    "json_events": ["events.json", "OUT"],
    "wordfreq": ["text.txt"],
}
COUNT_C = r"""
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
extern void *__libc_malloc(size_t); extern void *__libc_calloc(size_t, size_t);
extern void *__libc_realloc(void *, size_t);
static unsigned long n;
void *malloc(size_t s) { __atomic_fetch_add(&n, 1, 0); return __libc_malloc(s); }
void *calloc(size_t a, size_t b) { __atomic_fetch_add(&n, 1, 0); return __libc_calloc(a, b); }
void *realloc(void *p, size_t s) { __atomic_fetch_add(&n, 1, 0); return __libc_realloc(p, s); }
__attribute__((destructor)) static void done(void) {
  char b[32]; int k = snprintf(b, sizeof b, "%lu\n", n); const char *f = getenv("LEDGER_COUNT");
  int fd = f ? open(f, O_WRONLY | O_CREAT | O_TRUNC, 0644) : -1;
  if (fd >= 0) { if (write(fd, b, k) < 0) {} close(fd); }
}
"""


# The end of Valgrind's client-request sequence (stdlib/runtime_core.c,
# nurl__on_valgrind): four rotates of rdi, 128 bits in all.
VG_REQUEST = bytes.fromhex("48c1c70348c1c70d48c1c73d48c1c733")
VG_BROKEN = bytes.fromhex("48c1c70d48c1c70348c1c73d48c1c733")


def without_valgrind_request(exe, copy):
    code = open(exe, "rb").read()
    code = code.replace(VG_REQUEST, VG_BROKEN)
    with open(copy, "wb") as f:
        f.write(code)
    os.chmod(copy, 0o755)
    return copy


def sh(argv, **kw):
    r = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kw)
    if r.returncode != 0:
        sys.exit("ledger.py: %s\n%s" % (" ".join(argv), (r.stderr + r.stdout).decode("utf-8", "replace")[-3000:]))
    return r.stdout


class Bench:
    def __init__(self, a):
        self.a = a
        self.tree = os.path.abspath(a.tree)
        self.nurlc = os.path.join(self.tree, "build", "nurlc")
        self.runtime = os.path.join(self.tree, "stdlib", "runtime.o")
        self.work = os.path.abspath(a.work or tempfile.mkdtemp(prefix="ledger-"))
        self.data = os.path.abspath(a.data)
        os.makedirs(self.work, exist_ok=True)
        self.built = set()  # the wasm tools built by this run: a --work of another tree's is not used
        self.spawn = os.path.join(self.work, "spawn")
        sh(["clang", "-O2", os.path.join(BENCH, "wasmraw_spawn.c"), "-o", self.spawn])
        c = os.path.join(self.work, "count.c")
        open(c, "w").write(COUNT_C)
        self.count = os.path.join(self.work, "count.so")
        sh(["clang", "-O2", "-shared", "-fPIC", c, "-o", self.count])
        # json_parse reads bench/data.json, and says 0 parses where there is none.
        if not os.path.exists(os.path.join(BENCH, "data.json")):
            sh([sys.executable, os.path.join(BENCH, "gen_data.py")])
        self.dr = os.environ.get("DYNAMORIO_HOME")
        if not a.no_insns and not self.dr:
            sys.exit("ledger.py: set DYNAMORIO_HOME, or pass --no-insns")

    # The flags of bench/bench.sh, and nurl.sh's function alignment, so that a
    # hot loop's place does not depend on unrelated code.
    def build(self, src, out, extra=()):
        env = dict(os.environ, NURL_STDLIB=self.tree)
        ll = out + ".ll"
        with open(ll, "wb") as f:
            r = subprocess.run([self.nurlc, src], stdout=f, stderr=subprocess.PIPE, env=env, cwd=self.tree)
        if r.returncode != 0:
            sys.exit("ledger.py: nurlc %s\n%s" % (src, r.stderr.decode()[-3000:]))
        sh(["clang", "-O2", "-flto=thin", "-c", ll, "-o", out + ".o"])
        libs = subprocess.run(["pkg-config", "--libs", "sqlite3"], stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL).stdout.decode().split()
        sh(["clang", "-O2", "-flto=thin", "-Wl,-plugin-opt,O3", "-Wl,-plugin-opt,-align-all-functions=6",
            "-Wl,--as-needed", out + ".o", self.runtime, *extra, "-lm", "-lpthread"] + libs + ["-o", out])

    def rows(self):
        a, out = self.a, []
        names = [ln.split("\t")[0] for ln in open(os.path.join(BENCH, "manifest.tsv"))
                 if ln.strip() and not ln.startswith("#")]
        for n in names:
            out.append(("micro/" + n, "native", os.path.join(BENCH, n + ".nu"), []))
        if a.wasm:
            for n in names:
                out.append(("wasm/" + n, "wasm", os.path.join(BENCH, n + ".nu"), []))
        out.append(("self", "self", None, []))
        for f in sorted(os.listdir(os.path.join(BENCH, "real"))):
            if f.endswith(".nu"):
                n = f[:-3]
                args = [p if p == "OUT" else os.path.join(self.data, p) for p in REAL_ARGS.get(n, [])]
                out.append(("real/" + n, "native", os.path.join(BENCH, "real", f), args))
        want = a.rows.split(",") if a.rows else None
        out = [r for r in out if not want or any(r[0] == w or (w.endswith("/") and r[0].startswith(w)) for w in want)]
        if not out:
            sys.exit("ledger.py: no row is called " + a.rows)
        return out

    def command(self, name, kind, src, args):
        out = os.path.join(self.work, name.replace("/", "."))
        if kind == "self":
            return [self.nurlc, self.a.self_src or os.path.join(ROOT, "compiler", "nurlc.nu")]
        if kind == "wasm":
            env = dict(os.environ, NURLC=self.nurlc, NURL_STDLIB=self.tree, NURL_WASM_NO_DOWNLOAD="1",
                       NURL_HOME=os.path.join(self.work, "nurl-home"))
            os.makedirs(env["NURL_HOME"], exist_ok=True)
            # (The zig of an installed toolchain is found by NURL_HOME, which is another here.)
            zig = os.path.join(os.environ.get("NURL_HOME", os.path.expanduser("~/.nurl")), "zig", "zig")
            if not env.get("NURL_ZIG") and os.access(zig, os.X_OK):
                env["NURL_ZIG"] = zig
            for pkg in ("wasmbuilder", "nwasm"):
                p = os.path.join(self.work, pkg)
                if pkg not in self.built:
                    self.built.add(pkg)
                    # nwasm can compute on a GPU; these stubs stand in for the driver, as in nurl.sh.
                    stubs = [os.path.join(self.tree, "stdlib", o) for o in ("cuda_stubs.o", "nvrtc_stubs.o")]
                    self.build(os.path.join(self.tree, "packages", pkg, "src", "main.nu"), p, stubs)
            sh([os.path.join(self.work, "wasmbuilder"), "-q", src, "-o", out + ".wasm"], env=env, cwd=self.tree)
            return [os.path.join(self.work, "nwasm"), "run", "--dir", ".", out + ".wasm"]
        self.build(src, out)
        return [out] + [os.path.join(self.work, "out.txt") if p == "OUT" else p for p in args]

    def run(self):
        res = {"label": self.a.label, "tree": commit(self.tree), "inputs": inputs(self.a), "rows": {}}
        outtxt = os.path.join(self.work, "out.txt")
        stdout = os.path.join(self.work, "stdout")
        env = dict(os.environ, NURL_STDLIB=self.tree)
        for name, kind, src, args in self.rows():
            argv = self.command(name, kind, src, args)
            if os.path.exists(outtxt):
                os.unlink(outtxt)
            row, walls, rss = {}, [], []
            for k in range(self.a.reps + 1):
                line = sh([self.spawn, "1800", stdout if k == 0 else "-", "--"] + argv, cwd=ROOT, env=env).split()
                if line[0] != b"ok":
                    sys.exit("ledger.py: %s: %s" % (name, line))
                if k == 0:
                    h = hashlib.sha256(open(stdout, "rb").read())
                    if os.path.exists(outtxt):
                        h.update(open(outtxt, "rb").read())
                    row["output"] = h.hexdigest()[:16]
                if k > 0 or self.a.reps == 0:
                    walls.append(int(line[2]) / 1e6)
                    rss.append(int(line[5]))
            row["wall_min_ms"], row["wall_med_ms"] = min(walls), statistics.median(walls)
            row["rss_kib"] = max(rss)
            if not self.a.no_insns:
                r = subprocess.run([os.path.join(self.dr, "bin64", "drrun"), "-c",
                                    os.path.join(self.dr, "samples", "bin64", "libinscount.so"), "--",
                                    without_valgrind_request(argv[0], os.path.join(self.work, "insns.bin"))] + argv[1:],
                                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, cwd=ROOT, env=env)
                ended_well(name, "drrun", r)
                m = re.search(rb"Instrumentation results: (\d+) instructions", r.stdout)
                row["insns"] = int(m.group(1)) if m else None
            cf = os.path.join(self.work, "count.txt")
            if os.path.exists(cf):
                os.unlink(cf)
            r = subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, cwd=ROOT,
                               env=dict(env, LD_PRELOAD=self.count, LEDGER_COUNT=cf, NURL_ALLOC_CACHE="0"))
            ended_well(name, "the count of allocations", r)
            row["allocs"] = int(open(cf).read()) if os.path.exists(cf) else None
            st = os.path.join(self.work, "strace.txt")
            r = subprocess.run(["strace", "-f", "-c", "-o", st] + argv, stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, cwd=ROOT, env=env)
            ended_well(name, "strace", r)
            m = re.search(r"^\s*100\.00\s+\S+\s+(?:\S+\s+)?(\d+)\s+(?:\d+\s+)?total", open(st).read(), re.M)
            row["syscalls"] = int(m.group(1)) if m else None
            res["rows"][name] = row
            sys.stderr.write("%-34s %s\n" % (name, json.dumps(row)))
            sys.stderr.flush()
            keep(res, self.a.out + ".part")
        os.replace(self.a.out + ".part", self.a.out)


def ended_well(name, how, r):
    if r.returncode != 0:
        sys.exit("ledger.py: %s: exit %d under %s" % (name, r.returncode, how))


def human(n):
    if n is None:
        return "n/a"
    for u, d in (("G", 1e9), ("M", 1e6), ("k", 1e3)):
        if n >= d * 10 or (n >= d and u != "k"):
            return "%.4g %s" % (n / d, u)
    return str(n)


# What both sides are given: the source `self` compiles and the files of the real rows.
def inputs(a):
    h = hashlib.sha256()
    for p in [a.self_src or os.path.join(ROOT, "compiler", "nurlc.nu")] + sorted(
            os.path.join(a.data, f) for f in os.listdir(a.data)):
        with open(p, "rb") as f:
            h.update(hashlib.file_digest(f, "sha256").digest())
    return h.hexdigest()[:16]


# (A record is called by its name only when every row of it was measured.)
def keep(res, path):
    with open(path, "w") as f:
        json.dump(res, f, indent=1)


def commit(tree):
    return sh(["git", "-C", tree, "rev-parse", "HEAD"]).decode().strip()


def turns(a):
    a.no_insns, a.label = True, "turns"
    sides = []
    for tree in (a.tree, a.cand):
        side = argparse.Namespace(**vars(a))
        side.tree, side.work = tree, tempfile.mkdtemp(prefix="ledger-")
        sides.append(Bench(side))
    res = {"trees": [commit(a.tree), commit(a.cand)], "inputs": inputs(a), "rows": {}}
    for name, kind, src, args in sides[0].rows():
        argv = [s.command(name, kind, src, args) for s in sides]
        walls = ([], [])
        for k in range(a.reps + 1):
            for i in (0, 1) if k % 2 else (1, 0):
                env = dict(os.environ, NURL_STDLIB=sides[i].tree)
                line = sh([sides[i].spawn, "1800", "-", "--"] + argv[i], cwd=ROOT, env=env).split()
                if line[0] != b"ok":
                    sys.exit("ledger.py: %s: %s" % (name, line))
                if k > 0 or a.reps == 0:
                    walls[i].append(int(line[2]) / 1e6)
        res["rows"][name] = [{"wall_min_ms": min(w), "wall_med_ms": statistics.median(w)} for w in walls]
        sys.stderr.write("%-34s %s\n" % (name, json.dumps(res["rows"][name])))
        keep(res, a.out + ".part")
    os.replace(a.out + ".part", a.out)
    for s in sides:
        shutil.rmtree(s.work, ignore_errors=True)


def compare(base, cand, timed):
    b, c = json.load(open(base)), json.load(open(cand))
    t = json.load(open(timed)) if timed else {"rows": {}}
    if timed and t["trees"] != [b["tree"], c["tree"]]:
        sys.exit("ledger.py: %s is about %s and %s, in this order" % (timed, *t["trees"]))
    if len({r.get("inputs", "unknown") for r in (b, c, t) if r["rows"]} | {b.get("inputs")}) != 1:
        sys.exit("ledger.py: the records are not of the same inputs")
    b, c = b["rows"], c["rows"]
    for n, (x, y) in t["rows"].items():
        if n in b and n in c:
            b[n].update(x)
            c[n].update(y)
    ri, rw, bad = [], [], []
    print("| Row | insns base | insns new | ratio | wall base ms | wall new ms | ratio | allocs base | allocs new | RSS base MiB | RSS new MiB | syscalls base | syscalls new |")
    print("|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|")
    for n in b:
        if n not in c:
            continue
        x, y = b[n], c[n]
        # (a compiler's output is the module it writes, and that is its own)
        if x["output"] != y["output"] and n != "self":
            bad.append(n)
        i = x["insns"] / y["insns"] if x.get("insns") and y.get("insns") else None
        w = x["wall_min_ms"] / y["wall_min_ms"]
        if i:
            ri.append(i)
        rw.append(w)
        print("| %s | %s | %s | %s | %.1f | %.1f | %.2fx | %s | %s | %.1f | %.1f | %s | %s |" % (
            n, human(x.get("insns")), human(y.get("insns")), "%.2fx" % i if i else "", x["wall_min_ms"],
            y["wall_min_ms"], w, human(x["allocs"]), human(y["allocs"]), x["rss_kib"] / 1024,
            y["rss_kib"] / 1024, x["syscalls"], y["syscalls"]))
    geo = lambda v: math.exp(sum(map(math.log, v)) / len(v)) if v else float("nan")
    print("\nGeomean over %d rows: instructions %.3fx, wall %.3fx" % (len(rw), geo(ri), geo(rw)))
    if bad:
        print("OUTPUT DIFFERS: " + ", ".join(bad))
    alone = sorted(set(b) ^ set(c))
    if alone:
        print("ONLY ON ONE SIDE, not compared: " + ", ".join(alone))
    if bad or alone:
        sys.exit(1)


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    v = sub.add_parser("turns")
    for s in (r, v):
        s.add_argument("--tree", default=ROOT)
        s.add_argument("--rows")
        s.add_argument("--reps", type=int, default=5)
        s.add_argument("--data", default=os.path.join(BENCH, "real", "_data"))
        s.add_argument("--self-src")
        s.add_argument("--wasm", action="store_true")
    r.add_argument("--label", required=True)
    r.add_argument("--out")
    r.add_argument("--work")
    r.add_argument("--no-insns", action="store_true")
    v.add_argument("--cand", required=True)
    v.add_argument("--out", required=True)
    c = sub.add_parser("compare")
    c.add_argument("base")
    c.add_argument("cand")
    c.add_argument("--turns")
    a = p.parse_args()
    if a.cmd != "compare" and a.reps < 0:
        p.error("--reps: no less than 0")
    if a.cmd == "compare":
        return compare(a.base, a.cand, a.turns)
    if a.cmd == "turns":
        sh([sys.executable, os.path.join(BENCH, "real", "gen_data.py"), a.data])
        return turns(a)
    a.out = a.out or "ledger-%s.json" % a.label
    if shutil.which("strace") is None:
        sys.exit("ledger.py: strace is not installed")
    sh([sys.executable, os.path.join(BENCH, "real", "gen_data.py"), a.data])
    Bench(a).run()


if __name__ == "__main__":
    main()
