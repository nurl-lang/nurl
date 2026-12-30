#!/usr/bin/env python3
"""The additional rows on one or more NURL trees, side by side.

    python3 bench/additional/run.py --corpora DIR [--tree ROOT]... [--runs 7] [--rows crc32,inflate]

Each tree must have been built (build/nurlc and stdlib/runtime.o). Its own compiler, library and packages
make its binaries; the programs are this folder's. Runs are pinned to one core and taken in turns, a
row's time is the program's own timer, and a row whose checksums differ stops the run.
"""
import argparse, os, resource, statistics, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
# (The one the trees were built with, as build.sh takes it: an older one cannot read their runtime.o.)
CLANG = os.environ.get("CLANG") or "clang"
LIB = [  # row, input, what it does
    ("json_parse", "geo.json", "JSON to a tree: floats"),
    ("json_parse", "catalog.json", "JSON to a tree: indented records"),
    ("json_parse", "gsoc.json", "JSON to a tree: long strings"),
    ("json_walk", "geo.json", "the tree made, every value read, dropped"),
    ("json_walk", "catalog.json", "the tree made, every value read, dropped"),
    ("json_walk", "gsoc.json", "the tree made, every value read, dropped"),
    ("json_doc", "geo.json", "one table made, every value read"),
    ("json_doc", "catalog.json", "one table made, every value read"),
    ("json_doc", "gsoc.json", "one table made, every value read"),
    ("json_filter", "events.json", "13 MB parsed, filtered, written back"),
    ("deflate", "source.txt", "deflate, default level"),
    ("deflate", "log16.txt", "deflate, default level"),
    ("deflate1", "source.txt", "deflate, level 1"),
    ("deflate1", "log16.txt", "deflate, level 1"),
    ("deflate9", "source.txt", "deflate, level 9"),
    ("deflate9", "log16.txt", "deflate, level 9"),
    ("inflate", "source.txt.deflate", "inflate"),
    ("inflate", "log16.txt.deflate", "inflate"),
    ("zstd_c", "source.txt", "zstd, default level"),
    ("zstd_c", "log16.txt", "zstd, default level"),
    ("zstd_d", "source.txt.zst", "zstd decode"),
    ("zstd_d", "log16.txt.zst", "zstd decode"),
    ("floats", "floats_map.txt", "111k coordinates to f64"),
    ("floats", "floats_long.txt", "500k decimals of 19 to 39 digits to f64"),
    ("re_literal", "app.log", "ERROR parser"),
    ("re_mixed", "app.log", "took [0-9]+ms user=[a-z]+[0-9]+@"),
    ("re_class", "app.log", "[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+"),
    ("re_alt", "app.log", "(kernel|compiler|protocol) (cache|thread|index)"),
    ("re_words", "app.log", "[A-Za-z]+, 5.6M matches"),
    ("csv_sum", "table.csv", "600k rows gone through, one column summed"),
    ("csv_table", "table.csv", "a table of 600k rows made, one column summed"),
    ("image", "photo.jpg", "4K baseline JPEG"),
    ("image", "photo_prog.jpg", "4K progressive JPEG"),
    ("image", "photo.png", "4K PNG"),
    ("sha256", "app.log", "SHA-256, 50 MB"),
    ("blake3", "app.log", "BLAKE3, 50 MB"),
    ("crc32", "app.log", "CRC-32, 50 MB"),
    ("xxh64", "app.log", "XXH64, 50 MB"),
    ("base64", "app.log", "base64 encode, 50 MB"),
    ("wordfreq", "log16.txt", "words of 16 MB counted in a map of Strings"),
    ("sort_int", "table.csv", "1M random integers sorted"),
    ("map_int", "table.csv", "1M updates, 2M lookups in an integer map"),
]
LAYOUT = [("sum", "sum one u64 field"), ("filter", "count on two f64 fields"),
          ("step", "x += v * dt on three pairs of fields"), ("gather", "whole records at random indices"),
          ("push", "build by pushing records")]


def sh(cmd, **kw):
    r = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, **kw)
    if r.returncode:
        sys.exit(f"run.py: {' '.join(map(str, cmd))}\n{(r.stdout + r.stderr)[-4000:]}")
    return r.stdout


def build(tree, program, out):
    """`program` made by the tree's own toolchain, as its nurl.sh makes a release: one module, in one pass or,
    in a tree from before that, through ThinLTO at O3."""
    ll, o = out.with_suffix(".ll"), out.with_suffix(".o")
    hot = tree / "stdlib/runtime.hot.bc"
    whole = ["--whole-program"] if hot.exists() else []
    ll.write_text(sh([tree / "build/nurlc", *whole, program], cwd=tree, env=dict(os.environ, NURL_STDLIB=str(tree))))
    # (The runtime names SQLite where build.sh found it, and says so in this file.)
    libs = ["-lm", "-lpthread", "-ldl"] + (["-lsqlite3"] if (tree / "stdlib/runtime.sqlite3").exists() else [])
    if whole:
        sh([CLANG, "-O3", "-ffunction-sections", "-mllvm", "-align-all-functions=6", "-mllvm", "-cold-callsite-rel-freq=0",
            "-Xclang", "-mlink-builtin-bitcode", "-Xclang", hot, "-c", ll, "-o", o])
        sh([CLANG, "-Wl,--as-needed", "-Wl,--gc-sections", o, tree / "stdlib/runtime.native.o", *libs, "-o", out])
    else:
        sh([CLANG, "-O2", "-flto=thin", "-c", ll, "-o", o])
        sh([CLANG, "-O2", "-flto=thin", "-fuse-ld=lld", "-Wl,--lto-O3", "-Wl,--as-needed", o,
            tree / "stdlib/runtime.o", *libs, "-o", out])
    return out


def once(cmd, core):
    """One pinned run: (checksum, ms, output bytes)."""
    s, ns, n = sh(["taskset", "-c", core, *cmd]).split()
    return s, int(ns) / 1e6, int(n)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--corpora", required=True, type=Path, help="made by gen_corpora.py")
    ap.add_argument("--tree", action="append", type=Path, help="a built NURL tree; the first is the baseline")
    ap.add_argument("--runs", type=int, default=7)
    ap.add_argument("--core", type=int, default=1)
    ap.add_argument("--rows", help="only these rows, by name")
    a = ap.parse_args()
    if a.runs < 1:
        ap.error("--runs: one at least")
    trees = [t.resolve() for t in a.tree or [HERE.parents[1]]]
    want = a.rows.split(",") if a.rows else None
    jobs = [("lib", r, f, w, [r, a.corpora / f, 3]) for r, f, w in LIB]
    jobs += [("layout", f"{lay}_{r}", str(n), w, [f"{lay}_{r}", n, 9])
             for n in (4096, 1048576) for r, w in LAYOUT for lay in ("aos", "soa")]
    unknown = set(want or []) - {j[1] for j in jobs}
    if unknown:
        sys.exit(f"run.py: no such row: {', '.join(sorted(unknown))}")
    jobs = [j for j in jobs if not want or j[1] in want]
    tmp = Path(tempfile.mkdtemp(prefix="nurl-additional-"))
    # (A tree's own copy of a program, where it has one: this tree's may call what that library has not got.)
    progs = {p: [q if (q := t / f"bench/additional/{p}.nu").exists() else HERE / f"{p}.nu" for t in trees] for p in {j[0] for j in jobs}}
    # What rows a copy has, the run.py beside it says.
    text = {q: (q.parent / "run.py").read_text() for qs in progs.values() for q in qs}
    bins = {(p, k): build(trees[k], q, tmp / f"{p}.{k}") for p, qs in progs.items() for k, q in enumerate(qs)}
    print("| Row | Input | Work | " + " | ".join(f"{t.name}, ms" for t in trees) + (" | × |" if len(trees) > 1 else " |"))
    print("|---|---|---|" + "---:|" * (len(trees) + (len(trees) > 1)))
    ratios = []
    for prog, row, inp, what, args in jobs:
        ms, want_sum = [[] for _ in trees], None
        # (Not timed in a tree whose copy has no such row.)
        has = [f'("{row.split("_", 1)[1] if prog == "layout" else row}", "' in text[q] for q in progs[prog]]
        for r in range(a.runs):
            for k in range(len(trees)):
                k = (k + r) % len(trees)
                if not has[k]:
                    continue
                got, t, _ = once([bins[prog, k], *args], a.core)
                want_sum = want_sum or got
                if got != want_sum:
                    sys.exit(f"run.py: {row} {inp}: {trees[k].name} gives {got}, the first run gave {want_sum}")
                ms[k].append(t)
        med = [statistics.median(m) if m else None for m in ms]
        cells = ["none" if m is None else f"{m:.3f}" if m < 10 else f"{m:.1f}" for m in med]
        if len(trees) > 1:
            if med[0] and med[-1]:
                ratios.append(med[0] / med[-1])
            cells.append(f"{med[0] / med[-1]:.2f}" if med[0] and med[-1] else "")
        print(f"| `{row}` | {inp} | {what.replace('|', chr(92) + '|')} | " + " | ".join(cells) + " |", flush=True)
    if ratios:
        print(f"\nGeometric mean, first / last: {statistics.geometric_mean(ratios):.2f}")
    print(f"Peak RSS of the largest process: {resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss // 1024} MiB")


main()
