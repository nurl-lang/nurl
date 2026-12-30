#!/usr/bin/env python3
# packages/video/tests/encode_matrix.py — random films, encoded.
#
#   encode_matrix.py <encode> <h264_conf> <how many> <seed> <dir>
#
# For each: ffmpeg must decode the stream without a word and give the samples
# the encoder expected, this package's decoder the same, and another number of
# threads the same stream.
import subprocess, sys

encode, conf, many, seed, where = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]


def total(data):
    a = 1
    for x in data:
        a = (a * 31 + x) & 1152921504606846975
    return a


bad = pictures = 0
for k in range(seed * 1000, seed * 1000 + many):
    a, b, yuv, own = (f"{where}/enc_{x}" for x in ("a.264", "b.264", "f.yuv", "o.yuv"))
    r = subprocess.run([encode, str(k), a, "1"], capture_output=True, text=True)
    said = r.stdout.split()
    why = []
    if r.returncode or len(said) < 3:
        why.append(f"exit {r.returncode}: {r.stderr[-300:]}")
    else:
        w, h, sums = int(said[0]), int(said[1]), [int(x) for x in said[2:]]
        subprocess.run([encode, str(k), b, str(2 + k % 11)], capture_output=True)
        if open(a, "rb").read() != open(b, "rb").read():
            why.append("another stream with more threads")
        f = subprocess.run(["ffmpeg", "-nostdin", "-v", "warning", "-xerror", "-y", "-i", a, "-fps_mode", "passthrough",
                            "-f", "rawvideo", "-pix_fmt", "yuv420p", yuv], capture_output=True, text=True)
        if f.returncode or f.stderr.strip():
            why.append("ffmpeg: " + f.stderr[:300])
        got = open(yuv, "rb").read()
        size = w * h * 3 // 2
        if len(got) != size * len(sums):
            why.append(f"{len(got) / size} pictures of {len(sums)}")
        else:
            wrong = [i for i, s in enumerate(sums) if total(got[i * size:(i + 1) * size]) != s]
            if wrong:
                why.append(f"{len(wrong)} pictures differ, the first is {wrong[0]}")
        c = subprocess.run([conf, a, own], capture_output=True, text=True)
        if c.returncode or open(own, "rb").read() != got:
            why.append("this package decodes it differently " + c.stderr[:200])
        pictures += len(sums)
    if why:
        bad += 1
        print("DIFF", k, said[:2], "; ".join(why))
print(f"{many} random films, {pictures} pictures, {bad} bad")
sys.exit(1 if bad else 0)
