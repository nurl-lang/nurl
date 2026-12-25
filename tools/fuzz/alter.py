#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""Whole programs of the tree, each altered by a word: what nurlc accepts,
LLVM accepts (AGORA-1379).

A program that compiles is one slip away from many that should not. The slips
here are the ones a writer makes, at a random word of a random small program of
compiler/tests, examples and tools/fuzz/holes:

  rep   a word replaced by another word of the same program
  ins   another word of the program put in front of it
  del   one to four words left out
  dup   a word written twice
  swap  two neighbours the other way round
  cut   the file ends here

typematrix.py lists the pairs of a construct and a type; this finds what no list
has: a type's name called like a function, an enum's variant named as a function
of the library, a block that returns where a value stands.

For every program (typematrix.py's judge):
  exit 0    llvm-as must accept the module, clang too with --backend, and the
            module has the `main` that the source declares;
  exit > 0  stderr has a `file:line:col: error: …` inside the file, with the
            source line and a caret, in NURL's own spelling;
  a signal, a time-out, an empty stderr: a crash.

    python3 tools/fuzz/alter.py                       # 2 000 programs, seed 1
    python3 tools/fuzz/alter.py --n 60000 --seed 7 --backend
    python3 tools/fuzz/alter.py --kinds rep,ins --corpus 'closure'

A finding's program is written to --out, and the same seed makes it again.
Exit 1 on any. FUZZ_SUMMARY=path.json writes the counts for report.py.
"""
import argparse
import collections
import concurrent.futures as cf
import hashlib
import json
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from typematrix import ROOT, Oracle, fingerprint  # noqa: E402

KINDS = ("rep", "ins", "del", "dup", "swap", "cut")
WORD = re.compile(r"`[^`]*`|//[^\n]*|&&|\|\||\^\^|<<|>>|==|!=|<=|>=|\?\?|→|[A-Za-z_]\w*|\d[\w.]*|\S")
SIZE = 4000  # bytes; a larger program tells no more and takes longer


def corpus(only):
    names = subprocess.run(["git", "ls-files", "compiler/tests/*.nu", "examples/*.nu", "tools/fuzz/holes/*.nu"],
                           cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
    out = []
    for name in sorted(names):
        path = os.path.join(ROOT, name)
        if name and re.search(only, name) and os.path.getsize(path) < SIZE:
            with open(path, encoding="utf-8") as f:
                src = f.read()
            words = [m for m in WORD.finditer(src) if not m.group(0).startswith("//")]
            if len(words) >= 8:
                out.append((os.path.basename(name)[:-3], src, words))
    return out


def alter(kind, src, words, rng):
    """`src` with one slip of the kind at a word that is not in the first three
    (an import's), and what was done."""
    k = rng.randrange(3, len(words) - 1)
    w, nxt = words[k], words[k + 1]
    if kind == "cut":
        return src[:w.start()], f"cut before {w.group(0)[:30]!r}"
    if kind == "del":
        e = min(len(words) - 1, k + rng.randint(1, 4))
        return src[:w.start()] + src[words[e].start():], f"left out {src[w.start():words[e].start()].strip()[:60]!r}"
    if kind == "dup":
        return src[:w.end()] + " " + w.group(0) + src[w.end():], f"twice {w.group(0)[:30]!r}"
    if kind == "swap":
        return (src[:w.start()] + nxt.group(0) + src[w.end():nxt.start()] + w.group(0) + src[nxt.end():],
                f"swapped {w.group(0)[:30]!r} and {nxt.group(0)[:30]!r}")
    other = rng.choice(words).group(0)
    if kind == "ins":
        return src[:w.start()] + other + " " + src[w.start():], f"{other[:30]!r} put before {w.group(0)[:30]!r}"
    return src[:w.start()] + other + src[w.end():], f"{other[:30]!r} for {w.group(0)[:30]!r}"


class Altered(Oracle):
    def assembled(self, ll):
        line, whole = super().assembled(ll)
        if line is None:
            # (what a construct swallowed is a module without its `main`)
            with open(os.path.join(os.path.dirname(ll), "a.nu"), encoding="utf-8") as f:
                declared = re.search(r"(?m)^\s*(pub )?@ main ", re.sub(r"`[^`]*`|//[^\n]*", "", f.read()))
            with open(ll, encoding="utf-8", errors="replace") as f:
                if declared and not re.search(r"(?m)^define .*@(main|_nurl_main)\(", f.read()):
                    return "the module has no `main`, which the source declares", ""
        return line, whole


def draw(programs, kinds, n, seed):
    """`n` alterations. Each has a number of its own, made of the seed, the
    program's name, the kind and a count, and the `n` lowest are taken: a
    program that comes, goes or changes touches its own alterations and a few
    at the edge, and leaves the others as they were. Drawn one after another
    from one generator, a single new test gave every pull request 4 000 other
    programs, and with them faults it had no part in."""
    rounds = 1 + 4 * n // (len(programs) * len(kinds))
    keys = []
    for program in programs:
        for kind in kinds:
            for k in range(rounds):
                key = f"{seed}/{program[0]}/{kind}/{k}"
                keys.append((hashlib.sha256(key.encode()).digest(), key, kind, program))
    keys.sort(key=lambda x: x[0])
    for _, key, kind, (name, src, words) in keys[:n]:
        yield kind, name, src, words, random.Random(key)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--nurlc", default=os.path.join(ROOT, "build", "nurlc"))
    ap.add_argument("--n", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--kinds", default=",".join(KINDS))
    ap.add_argument("--corpus", default="", help="regular expression on the program's path")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--timeout", type=int, default=30)
    ap.add_argument("--backend", action="store_true", help="clang -c each accepted module too")
    ap.add_argument("--out", default=os.path.join(ROOT, "tools", "fuzz", "failures"))
    a = ap.parse_args()
    if not os.path.isfile(a.nurlc):
        print(f"alter: {a.nurlc} not built — run ./build.sh", file=sys.stderr)
        return 2
    kinds = a.kinds.split(",")
    if set(kinds) - set(KINDS):
        ap.error("--kinds: of " + ",".join(KINDS))
    programs = corpus(a.corpus)
    if not programs:
        ap.error("no program selected: nothing would be checked")
    todo = []
    for kind, name, src, words, rng in draw(programs, kinds, a.n, a.seed):
        text, done = alter(kind, src, words, rng)
        todo.append((f"{kind} {name}: {done}", text, []))
    work = tempfile.mkdtemp(prefix="alter-")
    tally = collections.Counter()
    groups = collections.OrderedDict()
    try:
        nurlc = os.path.join(work, "nurlc")
        shutil.copy2(a.nurlc, nurlc)
        orc = Altered(nurlc, work, a.backend, a.timeout)
        with cf.ThreadPoolExecutor(a.jobs) as ex:
            for name, src, kind, verdict, _, _ in ex.map(orc.run, todo, chunksize=1):
                tally[kind] += 1
                if verdict:
                    groups.setdefault(fingerprint(verdict), []).append((name, src, verdict))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    total = sum(map(len, groups.values()))
    if groups:
        os.makedirs(a.out, exist_ok=True)
    for j, hits in enumerate(sorted(groups.values(), key=len, reverse=True)):
        name, src, verdict = min(hits, key=lambda h: len(h[1]))
        path = os.path.join(a.out, f"alter_{a.seed}_{j:03d}.nu")
        with open(path, "w", encoding="utf-8") as f:
            f.write(src)
        print(f"{len(hits):6d}  {verdict}\n        {name}  ({path})")
    print(f"alter: {len(todo)} programs, {tally['accept']} accepted, {tally['reject']} rejected, "
          f"{len(groups)} kinds of finding in {total} programs (seed {a.seed})")
    if os.environ.get("FUZZ_SUMMARY"):
        os.makedirs(os.path.dirname(os.path.abspath(os.environ["FUZZ_SUMMARY"])), exist_ok=True)
        with open(os.environ["FUZZ_SUMMARY"], "w", encoding="utf-8") as f:
            json.dump({"family": "altered-programs", "seed": a.seed, "executions": len(todo), "pass": len(todo) - total,
                       "findings": total, "accepted": tally["accept"], "rejected": tally["reject"]}, f, indent=2)
    return 1 if groups else 0


if __name__ == "__main__":
    sys.exit(main())
