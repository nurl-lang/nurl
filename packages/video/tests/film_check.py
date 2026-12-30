#!/usr/bin/env python3
# packages/video/tests/film_check.py — films the CLI makes of images and a WAV.
#
#   film_check.py <video> <dir>
#
# Asks ffprobe and ffmpeg: that nothing is complained of, that the tables lie
# in front, that the colours are the images' and said to be BT.709, that each
# picture has its time, and that a click in the sound is where it was put, to
# the sample. Leaves the films in <dir>.
import json, math, os, struct, subprocess, sys, wave

video, where = sys.argv[1], sys.argv[2]
bad = 0


def check(right, what):
    global bad
    if not right:
        bad += 1
    print("ok  " if right else "BAD ", what)


def run(*a):
    return subprocess.run(a, capture_output=True)


COLOURS = [(230, 30, 30), (30, 200, 40), (40, 50, 220), (240, 240, 240), (12, 12, 12), (120, 120, 120), (230, 200, 40), (30, 190, 200)]


def picture(w, h, k):
    # patches of colour, and a bar that moves
    row = bytearray()
    for x in range(w):
        row += bytes(COLOURS[x * 8 // w])
    out = bytearray(row * h)
    for y in range(h // 2 - 4, h // 2 + 4):
        for x in range(k * 3 % w, min(w, k * 3 % w + 10)):
            out[3 * (y * w + x):3 * (y * w + x) + 3] = b"\xff\xff\xff"
    return b"P6 %d %d 255\n" % (w, h) + bytes(out)


def images(name, w, h, n):
    d = os.path.join(where, name)
    os.makedirs(d, exist_ok=True)
    for k in range(n):
        open(f"{d}/{k:04}.ppm", "wb").write(picture(w, h, k))
    return d


CLICKS = [0, 1000, 5003, 24001, 47999]


def sound(name, rate, channels, seconds):
    p = os.path.join(where, name)
    n = int(rate * seconds)
    x = [0] * n
    for c in CLICKS:
        if c < n:
            x[c] = 26000
    with wave.open(p, "wb") as w:
        w.setnchannels(channels), w.setsampwidth(2), w.setframerate(rate)
        w.writeframes(b"".join(struct.pack("<h", v) * channels for v in x))
    return p


def boxes(path):
    d, at, out = open(path, "rb").read(), 0, []
    while at + 8 <= len(d):
        size, kind = struct.unpack(">I4s", d[at:at + 8])
        out.append(kind.decode())
        at += struct.unpack(">Q", d[at + 8:at + 16])[0] if size == 1 else size
    return out


# name, size, pictures, rate, crf, sound (rate, channels)
FILMS = [
    ("film_plain.mp4", 160, 96, 40, "25", "12", (48000, 2)),
    ("film_ntsc.mov", 162, 90, 61, "30000/1001", "20", (44100, 1)),
    ("film_decimal.mp4", 64, 48, 9, "23.976", "28", (48000, 1)),
    ("film_silent.mp4", 64, 48, 7, "24", "28", None),
    ("film_one.m4v", 33, 17, 1, "10", "18", None),
]
for name, w, h, n, fps, crf, heard in FILMS:
    out = os.path.join(where, name)
    args = [video, "join", images(name + ".d", w, h, n), "--out", out, "--fps", fps, "--crf", crf]
    num, den = (24000, 1001) if fps == "23.976" else (int(x) for x in (fps + "/1").split("/")[:2])
    if heard:
        args += ["--audio", sound(name + ".wav", heard[0], heard[1], n * den / num + 1)]
    r = run(*args)
    check(r.returncode == 0, f"{name}: written {r.stdout.decode()[-200:].strip()}")
    if r.returncode:
        continue
    r = run("ffmpeg", "-nostdin", "-v", "warning", "-xerror", "-i", out, "-f", "null", "-")
    check(r.returncode == 0 and not r.stderr, f"{name}: ffmpeg says nothing {r.stderr.decode()[:300]}")
    check(boxes(out) == ["ftyp", "moov", "mdat"], f"{name}: the tables are in front")
    said = json.loads(run("ffprobe", "-v", "error", "-show_streams", "-show_packets", "-of", "json", out).stdout)
    v = said["streams"][0]
    check((v["codec_name"], v["profile"], v["width"], v["height"]) == ("h264", "High", w + w % 2, h + h % 2), f"{name}: High profile, {w} x {h}")
    check([v.get(x) for x in ("color_range", "color_space", "color_transfer", "color_primaries")] == ["tv", "bt709", "bt709", "bt709"], f"{name}: BT.709 is said")
    times = sorted(float(p["pts_time"]) for p in said["packets"] if p["stream_index"] == 0)
    check(len(times) == n and all(abs(t - k * den / num) < 1e-5 for k, t in enumerate(times)), f"{name}: {n} pictures, each at its time")
    check(abs(float(v["duration"]) - n * den / num) < 0.001, f"{name}: as long as it should be")
    rgb = run("ffmpeg", "-nostdin", "-v", "error", "-i", out, "-frames:v", "1", "-vf", "scale=in_color_matrix=bt709:in_range=tv:flags=accurate_rnd+full_chroma_int", "-f", "rawvideo", "-pix_fmt", "rgb24", "-").stdout
    ww, worst = w + w % 2, 0
    if w >= 160:  # (else the patches run into each other)
        for k, c in enumerate(COLOURS):
            at = 3 * (2 * ww + (2 * k + 1) * w // 16)
            worst = max(worst, max(abs(a - b) for a, b in zip(rgb[at:at + 3], c)))
        check(worst <= 6, f"{name}: colours are off by {worst} at most")
    if heard:
        a = said["streams"][1]
        check((a["codec_name"], int(a["sample_rate"]), a["channels"]) == ("aac",) + heard, f"{name}: AAC")
        want = round(n * den * heard[0] / num)
        raw = run("ffmpeg", "-nostdin", "-v", "error", "-i", out, "-map", "0:a", "-f", "s16le", "-").stdout
        x = [abs(s) for s in struct.unpack(f"<{len(raw) // 2}h", raw)][::heard[1]]
        # (a decoder gives whole units of 1024)
        check(0 <= len(x) - want < 1024 or abs(len(x) - want) <= 1, f"{name}: {len(x)} samples of sound for {want}")
        off = []
        for c in CLICKS[1:]:
            if c + 300 < want:
                part = x[c - 300:c + 300]
                off.append(part.index(max(part)) - 300)
        check(off and max(map(abs, off)) <= 1, f"{name}: clicks are off by {off} samples")

bad and print(f"{bad} bad")
sys.exit(1 if bad else 0)
