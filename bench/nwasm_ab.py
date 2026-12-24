#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""bench/nwasm_ab.py — two or more nwasm builds, and wasmtime, on one host.

  bench/nwasm_ab.py --engine base=/path/nwasm --engine new=/path/nwasm
                    [--engine ra0=NURL_NWASM_RA=0:/path/nwasm] [--wasmtime]
                    [--rows sieve,fib] [--langs nurl,c,rust] [--scale 10]
                    [--reps 5] [--limit 120] [--work DIR] [--md FILE]

Builds the wasm modules of bench/manifest.tsv with bench/wasmraw.py's own
commands, runs every engine on every module, interleaved in random order,
and prints the least user + system CPU time of each cell and its ratio to
the first engine's. The least of several runs is the time with the least
interference; compare within a row only. An engine whose output differs
from the first engine's, that fails or that runs past --limit seconds is
reported and gets no time.

`NAME=VAR=VALUE,VAR=VALUE:PATH` runs PATH with that environment, for the
switches a tier has. Needs what wasmraw.py needs.
"""
import argparse
import math
import os
import random
import signal
import subprocess
import sys
import tempfile
import threading
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wasmraw  # noqa: E402


def build(tc, work, rows, langs, scale):
    src = os.path.join(work, "src")
    os.makedirs(src, exist_ok=True)

    def one(cell):
        row, lang = cell
        out = os.path.join(work, f"{row}.{lang}.wasm")
        path = wasmraw.scaled_source(row, wasmraw.EXT[lang], scale, src)
        for _label, argv, so in wasmraw.artefact_commands(tc, lang, "wasm", path, out):
            wasmraw.timed_build(argv, env=tc.wb_env if lang == "nurl" else None, stdout_path=so)

    cells = [(r, l) for r in rows for l in langs]
    with ThreadPoolExecutor(os.cpu_count()) as ex:
        list(ex.map(one, cells))
    return cells


def engine(spec):
    name, _, rest = spec.partition("=")
    env = {}
    if ":" in rest:
        settings, rest = rest.split(":", 1)
        env = dict(s.split("=", 1) for s in settings.split(","))
    return name, env, [rest, "run", "--dir", "."]


def run(argv, env, limit):
    """(CPU seconds, stdout) of one run from the repository root. NaN when it
    fails or takes more than `limit` seconds: its process group is killed, so
    that a wrapper's children go with it."""
    with tempfile.TemporaryFile() as out:
        pid = os.fork()
        if pid == 0:
            os.setsid()
            os.dup2(out.fileno(), 1)
            os.chdir(wasmraw.ROOT)
            os.execvpe(argv[0], argv, env)

        def kill():
            for send in (os.killpg, os.kill):  # by its number while it has no group of its own yet
                try:
                    return send(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
        clock = threading.Timer(limit, kill)
        clock.start()
        _, status, ru = os.wait4(pid, 0)
        clock.cancel()
        out.seek(0)
        text = out.read()
    return (ru.ru_utime + ru.ru_stime if status == 0 else math.nan), text


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--engine", action="append", default=[], required=True)
    ap.add_argument("--wasmtime", action="store_true")
    ap.add_argument("--rows", default="")
    ap.add_argument("--langs", default="nurl,c,rust")
    ap.add_argument("--scale", type=int, default=10)
    ap.add_argument("--reps", type=int, default=5)
    ap.add_argument("--limit", type=float, default=120, help="seconds one run may take")
    ap.add_argument("--work")
    ap.add_argument("--md")
    a = ap.parse_args()
    rows = [r["name"] for r in wasmraw.read_manifest()]
    if a.rows:
        want = a.rows.replace(",", " ").split()
        bad = [r for r in want if r not in rows]
        if bad:
            wasmraw.die("unknown rows: " + " ".join(bad))
        rows = want
    langs = a.langs.split(",")
    work = a.work or tempfile.mkdtemp(prefix="nwasm-ab-")
    os.makedirs(work, exist_ok=True)
    tc = wasmraw.Toolchain()
    tc.build_packages(work)
    subprocess.run([sys.executable, os.path.join(wasmraw.BENCH, "gen_data.py")], cwd=wasmraw.ROOT,
                   stdout=subprocess.DEVNULL, check=True)
    cells = build(tc, work, rows, langs, a.scale)
    engines = [engine(s) for s in a.engine]
    if a.wasmtime:
        engines.append(("wasmtime", {}, [tc.wasmtime, "run", "-C", "cache=n", "--dir", "."]))
    names = [e[0] for e in engines]
    best, bad = {}, []
    for cell in cells:
        path = os.path.join(work, "%s.%s.wasm" % cell)
        want = None
        for rep in range(a.reps):
            order = engines if rep == 0 else random.sample(engines, len(engines))
            for name, env, argv in order:
                t, text = run(argv + [path], dict(os.environ, **env), a.limit)
                if want is None:
                    want = text
                if text != want or math.isnan(t):
                    bad.append(f"{cell[0]}.{cell[1]} {name}: other output or a failure")
                    t = math.nan
                # a cell that failed once has no time: min() would forget a NaN
                old = best.get((cell, name), math.inf)
                best[cell, name] = math.nan if math.isnan(t) or math.isnan(old) else min(old, t)
        wasmraw.log("  %s.%s" % cell)
    host = wasmraw.host_facts()
    out = [f"CPU: {host['cpu_model']} (`{host['cpu_family']}`), scale ×{a.scale}, least of {a.reps} runs, ms of CPU time", ""]
    head = ["module"] + names + [f"{n} / {names[0]}" for n in names[1:]]
    out += ["| " + " | ".join(head) + " |", "|---|" + "---:|" * (len(head) - 1)]
    logs = {}
    for cell in cells:
        v = [best[cell, n] for n in names]
        q = [x / v[0] for x in v[1:]]
        for n, x in zip(names[1:], q):
            if not math.isnan(x):
                logs.setdefault((cell[1], n), []).append(math.log(x))
        out.append("| %s.%s | " % cell + " | ".join(["–" if math.isnan(x) else f"{x * k:{d}}" for x, k, d in
                                                      [(x, 1000, ".1f") for x in v] + [(x, 1, ".3f") for x in q]]) + " |")
    for lang in langs:
        g = [f"{math.exp(sum(v) / len(v)):.3f}" if v else "–" for v in (logs.get((lang, n)) for n in names[1:])]
        out.append(f"| geometric mean, {lang} | " + " | ".join([""] * len(names) + g) + " |")
    out += [""] + sorted(set(bad))
    text = "\n".join(out) + "\n"
    print(text)
    if a.md:
        with open(a.md, "a", encoding="utf-8") as f:
            f.write(text)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
