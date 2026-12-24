#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Does nwasm refuse exactly the modules the reference refuses?

  fuzz_valid.py NWASM [--n 4000] [--seed 1] [--keep DIR] [MODULE.wasm ...]

Random modules (wasm-tools smith: vectors, threads, bulk memory, reference
types, several values) and the modules named on the command line are taken as
they are, with a few bytes of one function's body changed, or with a few bytes
changed anywhere. For each, `nwasm validate` and `wasm-tools validate` must
give the same verdict, but that nwasm may refuse a valid module that has
something it says it does not support.

Exit 1 when they disagree; the modules are kept in DIR.
"""
import argparse
import concurrent.futures
import os
import random
import subprocess
import sys
import tempfile

FEATURES = ("mvp,mutable-global,saturating-float-to-int,sign-extension,reference-types,"
            "multi-value,bulk-memory,simd,threads")
SMITH = ["--min-types", "1", "--min-funcs", "2", "--max-imports", "0", "--max-memories", "1", "--max-tables", "1", "--max-instructions", "150",
         "--simd-enabled", "true", "--relaxed-simd-enabled", "false", "--threads-enabled", "true",
         "--gc-enabled", "false", "--exceptions-enabled", "false", "--tail-call-enabled", "false",
         "--memory64-enabled", "false", "--custom-page-sizes-enabled", "false",
         "--extended-const-enabled", "false", "--wide-arithmetic-enabled", "false",
         "--shared-everything-threads-enabled", "false", "--reference-types-enabled", "true",
         "--bulk-memory-enabled", "true", "--multi-value-enabled", "true"]


def leb(b, i):
    r = s = 0
    while True:
        x = b[i]
        i += 1
        r |= (x & 127) << s
        s += 7
        if not x & 128:
            return r, i


def bodies(b):
    """[(start, end)] of every function's instructions."""
    out, i = [], 8
    while i < len(b):
        ident = b[i]
        size, i = leb(b, i + 1)
        end = i + size
        if ident == 10:
            n, i = leb(b, i)
            for _ in range(n):
                size, i = leb(b, i)
                stop = i + size
                nd, i = leb(b, i)
                for _ in range(nd):
                    _, i = leb(b, i)
                    i += 1
                out.append((i, stop))
                i = stop
        i = end
    return out


def change(b, rnd, anywhere):
    """A few bytes changed, in one body or anywhere behind the header; the
    length stays."""
    fs = [(8, len(b))] if anywhere else [f for f in bodies(b) if f[1] - f[0] > 1]
    if not fs or fs[0][1] < 10:
        return None
    lo, hi = rnd.choice(fs)
    b = bytearray(b)
    for _ in range(rnd.choice([1, 1, 1, 2, 3])):
        at = rnd.randrange(lo, hi)
        how = rnd.randrange(5)
        if how == 0:
            b[at] = rnd.randrange(256)
        elif how == 1:
            b[at] ^= 1 << rnd.randrange(8)
        elif how == 2:
            b[at] = (b[at] + rnd.choice([-1, 1, 2, -2])) & 255
        elif how == 3:
            other = rnd.randrange(lo, hi)
            b[at], b[other] = b[other], b[at]
        else:  # an opcode for an opcode
            b[at] = rnd.choice([0, 1, 11, 15, 26, 27, 106, 124, 146, 160, 69, 80, 167, 172, 173])
    return bytes(b)


def verdict(cmd):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    except subprocess.TimeoutExpired:
        return -1, "no answer in 60 s"
    return p.returncode, (p.stderr + p.stdout).strip().split("\n")[0][:160]


def one(seed, nwasm, mods, work, keep):
    rnd = random.Random(seed)
    base = os.path.join(work, str(seed))
    src = base + ".wasm"
    if mods and rnd.random() < 0.3:
        b = open(rnd.choice(mods), "rb").read()
    else:
        p = subprocess.run(["wasm-tools", "smith", *SMITH, "-o", src],
                           input=rnd.randbytes(rnd.choice([1500, 4000, 12000])), capture_output=True)
        if p.returncode:
            return seed, "skip", ""
        b = open(src, "rb").read()
    if rnd.random() < 0.9:
        b = change(b, rnd, rnd.random() < 0.4)
        if b is None:
            return seed, "skip", ""
    open(src, "wb").write(b)
    rc, ref = verdict(["wasm-tools", "validate", "--features", FEATURES, src])
    nc, got = verdict([nwasm, "validate", src])
    # a segment that does not fit is refused by whoever instantiates it
    outside = rc == 0 and ("segment does not fit" in got or "nsupported" in got)
    # an implementation's own limit: 50 000 locals there, a million here
    outside = outside or "too many locals" in ref
    state = "valid" if rc == 0 else "invalid"
    if rc < 0 or nc not in (0, 1) or (rc == 0) != (nc == 0) and not outside:
        state = "DISAGREE"
        if keep:
            os.makedirs(keep, exist_ok=True)
            open(os.path.join(keep, f"valid{seed}.wasm"), "wb").write(b)
    os.unlink(src)
    return seed, state, f"wasm-tools: {rc} {ref} | nwasm: {nc} {got}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("nwasm")
    ap.add_argument("modules", nargs="*")
    ap.add_argument("--n", type=int, default=4000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--keep")
    a = ap.parse_args()
    count = {}
    with tempfile.TemporaryDirectory() as work, concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as ex:
        for seed, state, msg in ex.map(lambda s: one(s, a.nwasm, a.modules, work, a.keep),
                                       range(a.seed, a.seed + a.n)):
            count[state] = count.get(state, 0) + 1
            if state == "DISAGREE" and count[state] <= 20:
                print(f"DISAGREE seed={seed} {msg}")
    print(" ".join(f"{k}={v}" for k, v in sorted(count.items())))
    bad = count.get("DISAGREE", 0)
    print("FUZZ-CLEAN" if not bad and count.get("valid") and count.get("invalid") else "FUZZ-BAD")
    return 1 if bad or not count.get("valid") or not count.get("invalid") else 0


if __name__ == "__main__":
    sys.exit(main())
