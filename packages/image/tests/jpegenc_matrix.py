#!/usr/bin/env python3
# The coded data of a JPEG is what libjpeg-turbo writes for the same pixels.
#
#   jpegenc_matrix.py <jpegenc> <dir> [<pictures>]
#
# Pictures of every size from 1 x 1 up, smooth and noisy, in colour, with
# alpha and grey, at all qualities and the three subsamplings, are encoded
# here and by Pillow, and everything behind the last header compared byte for
# byte. The headers are laid out differently, so their tables are compared.
import random
import subprocess
import sys

import numpy as np
from PIL import Image


def parts(data):
    """The quantisation tables, and the coded data."""
    p, tables = 2, {}
    while True:
        assert data[p] == 0xFF
        m, n = data[p + 1], data[p + 2] << 8 | data[p + 3]
        body = data[p + 4:p + 2 + n]
        while m == 0xDB and body:
            tables[body[0]] = body[1:65]
            body = body[65:]
        p += 2 + n
        if m == 0xDA:
            return tables, data[p:]


def main():
    tool, where = sys.argv[1], sys.argv[2]
    rnd, rng, bad = random.Random(3), np.random.default_rng(3), 0
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 240
    for k in range(count):
        w, h = (1 + k % 18, 1 + k // 18 % 18) if k < 100 else (rnd.randint(1, 90), rnd.randint(1, 90))
        y, x = np.mgrid[0:h, 0:w]
        a = np.stack([128 + 90 * np.sin(x / 7 + c) + 30 * np.cos(y / (3 + c)) for c in range(4)], axis=2)
        a += rng.normal(0, rnd.choice([0, 2, 20, 90]), a.shape)
        a = np.clip(a, 0, 255).astype(np.uint8)
        mode = rnd.choice(["RGB", "RGB", "RGBA", "L"])
        im = Image.fromarray(a[:, :, 0] if mode == "L" else a[:, :, :4 if mode == "RGBA" else 3], mode)
        q, sub = rnd.choice([1, 10, 49, 50, 75, 90, 95, 100, rnd.randint(1, 100)]), rnd.randint(0, 2)
        im.save(where + "/one.png")
        (im if mode == "L" else im.convert("RGB")).save(where + "/theirs.jpg", quality=q, subsampling=sub)
        r = subprocess.run([tool, "one", where + "/one.png", where + "/ours.jpg", str(q), str(sub)])
        ours, theirs = [parts(open(where + f, "rb").read()) for f in ("/ours.jpg", "/theirs.jpg")]
        if r.returncode or ours != theirs:
            bad += 1
            print("  DIFF %dx%d %s quality %d subsampling %d" % (w, h, mode, q, sub))
    print("  %s encode: %d of %d pictures coded as libjpeg-turbo codes them" % ("FAIL" if bad else "PASS", count - bad, count))
    return bad != 0


sys.exit(main())
