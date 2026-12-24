#!/usr/bin/env python3
# The JPEG decoder against Pillow (libjpeg-turbo), pixel for pixel.
#
#   jpeg_matrix.py gen   <dir>     writes the files and cases.txt
#   jpeg_matrix.py check <dir>     compares <name>.out.ppm with Pillow's decode
#
# Sizes from one pixel up to several MCUs with odd edges, every subsampling
# Pillow writes, sequential and progressive, two qualities, smooth, sharp and
# random content, restart intervals of blocks and of rows, one file whose
# Huffman tables are left out, and sequential files coded in three scans, one
# of them with no byte to spare. A Pillow that writes no restart markers
# (before 10.2) leaves those cases out and says so.
import io
import os
import sys

import numpy as np
from PIL import Image


def picture(w, h, kind, rng):
    y, x = np.mgrid[0:h, 0:w]
    if kind == 0:
        a = np.stack([(x * 7) % 256, (y * 11) % 256, (x * y) % 256], -1)
    elif kind == 1:
        a = rng.integers(0, 256, (h, w, 3))
    else:
        a = np.stack([128 + 100 * np.sin(x / 9.0), 128 + 100 * np.cos(y / 7.0),
                      128 + 100 * np.sin((x + y) / 13.0)], -1)
    return Image.fromarray(a.astype(np.uint8))


def segments(b):
    """(marker, start, end) of each segment up to and with the first SOS"""
    p = 2
    while True:
        n = 2 + int.from_bytes(b[p + 2:p + 4], "big")
        yield b[p + 1], p, p + n
        if b[p + 1] == 0xDA:
            return
        p += n


def without(b, marker):
    out, last = b[:2], 0
    for m, s, e in segments(b):
        if m != marker:
            out += b[s:e]
        last = e
    return out + b[last:]


def flat(w, h, factors, scans):
    """A picture of nothing but zero blocks, two bits a block: the least a
    sequential file can be. Each scan codes the one component named."""
    def seg(marker, body):
        return bytes([0xFF, marker]) + (len(body) + 2).to_bytes(2, "big") + bytes(body)

    hmax, vmax = max(f[0] for f in factors), max(f[1] for f in factors)
    out = b"\xff\xd8" + seg(0xDB, [0] + [16] * 64)
    frame = [8, *h.to_bytes(2, "big"), *w.to_bytes(2, "big"), len(factors)]
    for k, (fh, fv) in enumerate(factors):
        frame += [k + 1, fh << 4 | fv, 0]
    out += seg(0xC0, frame)
    for table in (0x00, 0x10):
        out += seg(0xC4, [table, 1] + [0] * 15 + [0])  # one code, "0": nothing more
    for k in scans:
        fh, fv = factors[k]
        across, down = -(-w * fh // hmax), -(-h * fv // vmax)
        blocks = -(-across // 8) * -(-down // 8)
        bits = 2 * blocks
        data = bytearray((bits + 7) // 8)
        if bits % 8:
            data[-1] = (1 << (8 - bits % 8)) - 1
        out += seg(0xDA, [1, k + 1, 0, 0, 63, 0]) + bytes(data)
    return out + b"\xff\xd9"


def gen(d):
    rng, names = np.random.default_rng(1), []

    def add(name, data):
        with open(os.path.join(d, name + ".jpg"), "wb") as f:
            f.write(data)
        names.append(name)

    def save(name, im, **kw):
        buf = io.BytesIO()
        im.save(buf, "JPEG", **kw)
        add(name, buf.getvalue())
        return buf.getvalue()

    probe = io.BytesIO()
    picture(64, 48, 0, rng).save(probe, "JPEG", restart_marker_blocks=3)
    restarts = 0xDD in [m for m, _, _ in segments(probe.getvalue())]
    if not restarts:
        print("  (restart markers skipped: this Pillow writes none)")

    for w, h in ((1, 1), (2, 3), (5, 4), (8, 8), (15, 17), (17, 31), (33, 48), (101, 77), (200, 133)):
        for kind in range(3):
            im, base = picture(w, h, kind, rng), "%dx%d_%d" % (w, h, kind)
            for sub in (0, 1, 2):
                for prog in (False, True):
                    save("%s_s%d_%s" % (base, sub, "prog" if prog else "seq"), im, subsampling=sub,
                         progressive=prog, quality=30 if kind == 1 else 92, optimize=kind == 1)
            grey = im.convert("L")
            save(base + "_grey", grey, quality=85)
            save(base + "_grey_prog", grey, quality=85, progressive=True)
            if restarts:
                save(base + "_rst", im, quality=85, restart_marker_blocks=3)
                save(base + "_rst_prog", im, quality=85, restart_marker_rows=1, progressive=True)
    im = picture(64, 48, 1, rng)
    plain = save("standard_tables", im, quality=80)
    add("no_tables", without(plain, 0xC4))
    add("three_scans", flat(1, 16000, [(4, 2), (1, 1), (1, 1)], (0, 1, 2)))
    add("three_scans_wide", flat(333, 77, [(2, 2), (1, 1), (1, 1)], (2, 0, 1)))
    # for tests/jpeg_whole.nu: one component is all there is, or one comes
    # twice and the last is a scan too many
    for name, scans in (("one_scan_of_three", (0,)), ("a_scan_twice", (0, 0, 1, 2))):
        with open(os.path.join(d, name + ".jpg"), "wb") as f:
            f.write(flat(333, 77, [(2, 2), (1, 1), (1, 1)], scans))
    with open(os.path.join(d, "cases.txt"), "w") as f:
        f.write("\n".join(names) + "\n")


def check(d):
    names = open(os.path.join(d, "cases.txt")).read().split()
    bad = 0
    for n in names:
        src = "standard_tables" if n == "no_tables" else n
        want = np.asarray(Image.open(os.path.join(d, src + ".jpg")).convert("RGB")).astype(int)
        try:
            got = np.asarray(Image.open(os.path.join(d, n + ".out.ppm")).convert("RGB")).astype(int)
        except OSError as e:
            got = None
            why = str(e)
        if got is not None:
            why = "shape" if got.shape != want.shape else "differs by up to %d" % np.abs(got - want).max()
        if got is None or got.shape != want.shape or (got != want).any():
            bad += 1
            if bad < 8:
                print("  FAIL %s: %s" % (n, why))
    print("  %s JPEG decode identical to Pillow (%d of %d files)" % ("FAIL" if bad else "PASS", len(names) - bad, len(names)))
    return bad != 0


if sys.argv[1] == "gen":
    gen(sys.argv[2])
else:
    sys.exit(check(sys.argv[2]))
