#!/usr/bin/env python3
# The frames a selection gives are the ones a full decode shows.
#
#   selection.py <dump> <file> ...       (SPOIL=<n>: n damaged versions of each)
#
# Every frame of the file is decoded once and its timestamp and checksum
# noted. Then seek, at, spread and rate are asked for the same frames in many
# ways (fixed seed), and each answer is worked out here from the timestamps
# alone and compared, samples included.
#
# Then the same with some of the pictures spoilt, a JPEG's or an H.264
# picture's: what cannot be decoded is not chosen either. A frame marked
# `damaged` is made up in part, and of what depends on where decoding began,
# so of those only the mark is compared.
#
# How many threads decode is drawn for every run, and must not show.
import os
import random
import re
import subprocess
import sys
import tempfile


THREADS = random.Random(11)


def output(args, threads):
    return subprocess.run([str(a) for a in args], capture_output=True, text=True,
                          env=dict(os.environ, VIDEO_THREADS=str(threads)))


def dump(*args, damaged=False):
    r = output(args, THREADS.choice((1, 2, 4, 16)))
    lines = r.stdout.splitlines()
    if r.returncode or (not damaged and any(x.startswith("trouble") for x in lines)):
        raise SystemExit("%s: %s" % (args, r.stdout[-300:] + r.stderr[-300:]))
    return [(int(f[0]), "damaged" if "damaged" in f else f[-1])
            for f in (x.split() for x in lines) if f[0].lstrip("-").isdigit()]


def slices(data, at, size):
    """Where the slices of an H.264 packet begin: behind their sizes, or
    behind start codes."""
    out, p, end = [], at, at + size
    if data[at:at + 4] in (b"\0\0\0\1", b"\0\0\1\x09") or data[at:at + 3] == b"\0\0\1":
        out = [m.end() for m in re.finditer(rb"\x00\x00\x01", data[at:end])]
        out = [at + p for p in out]
    else:
        while p + 4 < end:
            out.append(p + 4)
            p += 4 + int.from_bytes(data[p:p + 4], "big")
    return [p for p in out if data[p] & 31 in (1, 5)]


def spoil(data, rnd, codec, places):
    """Some pictures, or a run of them, made none."""
    if codec == "mjpeg":
        starts = [m.start() for m in re.finditer(rb"\xff\xd8\xff[\xdb\xe0\xfe]", data)]
    elif codec == "h264" and data[:4] != b"RIFF":
        # (An AVI knows no times: with pictures lost, only their order counts
        # are left to say which is shown first, and those wrap around.)
        starts = [at for at, _ in places]
    else:
        return None
    if len(starts) < 3:
        return None
    if rnd.random() < 0.5:
        hit = rnd.sample(starts, rnd.randint(1, len(starts) - 1))
    else:
        a = rnd.randrange(len(starts) - 1)
        hit = starts[a:rnd.randint(a + 1, len(starts))]
    data = bytearray(data)
    for at in hit:
        if codec == "mjpeg":
            data[at:at + 2] = b"\0\0"
        else:
            for p in slices(data, at, dict(places)[at]):
                data[p] = 12  # a unit of filler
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
    start, length, num, den = map(int, line[:4])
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
    for a, b in ((1, 1), (10, 1), (3, 2), (30000, 1001), (500, 1)):
        want, k = [], 0
        while (t := (2 * k * b * den + a * num) // (2 * a * num)) < length:
            p, k = shown(start + t), k + 1
            if p is not None and p not in want:
                want.append(p)
        got = run("rate", path, a, b)
        if got != [(p, by[p]) for p in want]:
            why = "rate %d/%d: %s, wanted %s" % (a, b, [p for p, _ in got], want)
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
    # to the letter, with what is said of the damage
    for ask in (["frames", path], ["rate", path, 10, 1], ["at", path] + sorted(rnd.sample(pts, len(pts) // 4 + 1))):
        said = {output([tool] + ask, n).stdout for n in (1, 3, 16)}
        if len(said) > 1:
            why = "%s: %d answers with 1, 3 and 16 threads" % (ask, len(said))
    return why, len(pts)


def main():
    tool, bad = sys.argv[1], 0
    for path in sys.argv[2:]:
        rnd = random.Random(7)
        why, n = check(tool, path, rnd)
        data = open(path, "rb").read()
        codec, *lines = subprocess.run([tool, "places", path], capture_output=True, text=True).stdout.splitlines()
        places = [tuple(map(int, x.split())) for x in lines]
        for k in range(int(os.environ.get("SPOIL", 8))):
            worse = spoil(data, rnd, codec, places)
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
