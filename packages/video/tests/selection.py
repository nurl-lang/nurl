#!/usr/bin/env python3
# The frames a selection gives are the ones a full decode shows.
#
#   selection.py <dump> <file> ...
#
# Every frame of the file is decoded once and its timestamp and checksum
# noted. Then seek, at and spread are asked for the same frames in many
# ways (fixed seed), and each answer is worked out here from the timestamps
# alone and compared, samples included.
#
# Then the same with some of the pictures spoilt, for files of JPEGs: what
# cannot be decoded is not chosen either.
import os
import random
import re
import subprocess
import sys
import tempfile


def dump(*args, damaged=False):
    r = subprocess.run([str(a) for a in args], capture_output=True, text=True)
    lines = r.stdout.splitlines()
    if r.returncode or (not damaged and any(x.startswith("trouble") for x in lines)):
        raise SystemExit("%s: %s" % (args, r.stdout[-300:] + r.stderr[-300:]))
    return [(int(f[0]), f[-1]) for f in (x.split() for x in lines) if f[0].lstrip("-").isdigit()]


def spoil(data, rnd):
    """Some pictures of a file of JPEGs, or a run of them, made none."""
    starts = [m.start() for m in re.finditer(rb"\xff\xd8\xff[\xdb\xe0\xfe]", data)]
    if len(starts) < 3:
        return None
    if rnd.random() < 0.5:
        hit = rnd.sample(starts, rnd.randint(1, len(starts) - 1))
    else:
        a = rnd.randrange(len(starts) - 1)
        hit = starts[a:rnd.randint(a + 1, len(starts))]
    data = bytearray(data)
    for at in hit:
        data[at:at + 2] = b"\0\0"
    return bytes(data)


def check(tool, path, rnd, damaged=False):
    """What is wrong with the selections from a file, and its frames."""
    run = lambda *a: dump(tool, *a, damaged=damaged)
    full = run("frames", path)
    pts = [p for p, _ in full]
    if pts != sorted(set(pts)):
        return "timestamps out of order", 0
    if not pts:
        return "" if damaged else "no frames", 0
    line = subprocess.run([tool, "info", path], capture_output=True, text=True).stdout.split()
    start, length = int(line[0]), int(line[1])
    by = dict(full)
    shown = lambda t: max([p for p in pts if p <= t], default=None)
    why = ""
    for n in sorted({1, 2, 3, 7, len(pts) - 1, len(pts), len(pts) * 2} - {0}):
        want = []
        for k in range(n):
            a = start - (-length * k // n)
            b = start - (-length * (k + 1) // n) if k + 1 < n else float("inf")
            inside = [p for p in pts if a <= p < b]
            want += inside[:1]
        got = run("spread", path, n)
        if got != [(p, by[p]) for p in want]:
            why = "spread %d: %s, wanted %s" % (n, [p for p, _ in got], want)
    for _ in range(6):
        times = sorted(rnd.randint(pts[0] - 3, pts[-1] + 3) for _ in range(rnd.randint(1, 9)))
        want = []
        for t in times:
            p = shown(t)
            if p is not None and p not in want:
                want.append(p)
        got = run("at", path, *times)
        if got != [(p, by[p]) for p in want]:
            why = "at %s: %s, wanted %s" % (times, [p for p, _ in got], want)
    for t in [pts[0] - 5, pts[0], pts[-1], pts[-1] + 5] + [rnd.randint(pts[0], pts[-1]) for _ in range(4)]:
        p = shown(t)
        want = full if p is None else full[pts.index(p):]
        got = run("seek", path, t)
        if got != want:
            why = "seek %d: starts %s, wanted %s" % (t, got[:2], want[:2])
    return why, len(pts)


def main():
    tool, bad = sys.argv[1], 0
    for path in sys.argv[2:]:
        rnd = random.Random(7)
        why, n = check(tool, path, rnd)
        data = open(path, "rb").read()
        for k in range(8):
            worse = spoil(data, rnd)
            if why or worse is None:
                break
            with tempfile.TemporaryDirectory() as d:
                name = os.path.join(d, os.path.basename(path))
                with open(name, "wb") as f:
                    f.write(worse)
                why, _ = check(tool, name, rnd, damaged=True)
            why = why and "spoilt %d: %s" % (k, why)
        print("%s %s%s" % ("BAD " if why else "ok  ", path.split("/")[-1], ": " + why if why else " (%d frames)" % n))
        bad += bool(why)
    return bad != 0


sys.exit(main())
