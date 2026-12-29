#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tests/tables.py GGUF: the tables of a file anyone may have written.

1. `verify` finds an overlap exactly in the files that have one, and names two
   tensors that share bytes: random offsets and sizes against every pair.
2. What a file of 4n keys, or 4n tensors, costs against one of n, in
   instructions (valgrind; skipped without it): linear is 4 times as much, the
   limit is 4.6. Each compared with every other takes 16.
"""
import random
import re
import shutil
import struct
import subprocess
import sys
import tempfile


def u32(x):
    return struct.pack("<I", x)


def u64(x):
    return struct.pack("<Q", x)


def text(s):
    return u64(len(s)) + s.encode()


def gguf(keys, tensors, data):
    """`keys` names, each a number; `tensors` (name, offset, f32 elements)."""
    b = b"GGUF" + u32(3) + u64(len(tensors)) + u64(len(keys))
    for k, name in enumerate(keys):
        b += text(name) + u32(4) + u32(k)
    for name, offset, n in tensors:
        b += text(name) + u32(1) + u64(n) + u32(0) + u64(offset)
    return b + b"\0" * (-len(b) % 32) + b"\0" * data


def main():
    exe = sys.argv[1]
    path = tempfile.mkdtemp() + "/f.gguf"

    def write(b):
        with open(path, "wb") as f:
            f.write(b)

    failed = 0
    r = random.Random(20261229)
    wrong = found = 0
    for _ in range(300):
        ts = [("t%d" % k, r.randrange(24) * 32, r.choice([4, 8, 8, 16, 40])) for k in range(r.randrange(1, 9))]
        write(gguf([], ts, 24 * 32 + 256))

        def share(a, b):
            return a[1] < b[1] + 4 * b[2] and b[1] < a[1] + 4 * a[2]

        want = any(share(a, b) for k, a in enumerate(ts) for b in ts[k + 1:])
        p = subprocess.run([exe, "verify", path], capture_output=True, check=False)
        out = (p.stdout + p.stderr).decode()
        found += want
        ok = ("OVERLAP" in out) == want and (want or "OK" in out) and p.returncode == int(want)
        if ok and want:
            a, b = (int(x) for x in re.findall(r"\bt(\d+)", out.split("OVERLAP")[1])[:2])
            ok = a != b and share(ts[a], ts[b])
        wrong += not ok
    print("tables: 300 files, %d with an overlap, %d answered wrong" % (found, wrong))
    failed += wrong

    if not shutil.which("valgrind"):
        print("tables: no valgrind, what grows is not counted")
        return 1 if failed else 0

    def cost(b, command):
        write(b)
        p = subprocess.run(["valgrind", "--tool=callgrind", "--callgrind-out-file=/dev/null", exe, command, path], capture_output=True, check=True)
        return int(re.search(rb"Collected : (\d+)", p.stderr).group(1))

    base = cost(gguf([], [], 0), "verify")
    for what, make in (
        ("keys", lambda n: gguf(["k.%d" % k for k in range(n)], [], 0)),
        ("tensors", lambda n: gguf([], [("blk.%d.weight" % k, k * 32, 8) for k in range(n)], n * 32)),
        ("tensors, last first", lambda n: gguf([], [("blk.%d.weight" % k, (n - 1 - k) * 32, 8) for k in range(n)], n * 32)),
    ):
        a, b = cost(make(1000), "verify") - base, cost(make(4000), "verify") - base
        ok = 100000 < a and b <= a * 4.6
        print("tables: %s %s: 1,000 to 4,000: %d to %d instructions, x%.2f" % ("ok  " if ok else "FAIL", what, a, b, b / a))
        failed += not ok
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
