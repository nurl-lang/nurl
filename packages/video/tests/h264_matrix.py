#!/usr/bin/env python3
# The H.264 decoder against ffmpeg's, on streams x264 codes in many ways.
#
#   h264_matrix.py <h264_conf> <rounds> [<seed>]
#
# Each round takes a moving picture ffmpeg makes up, of any size, and codes
# it with settings drawn at random from all that decide what the stream is
# made of: entropy coder, transforms, partitions, references, B pictures and
# their pyramid, prediction weights, direct mode, slices, deblocking,
# quantiser and its matrices, intra refresh, open groups; and every third
# time with its macroblocks in pairs, for an interlaced picture (x264 has no
# other way to code one: pictures of one field are h264_fields.py's). The checksum of
# all frames has to be the one of ffmpeg's decoder: its plain C code, for its
# x86 code drops a bit of large scaling factors in a macroblock's DC values
# (8.5.10) and is off by one here and there. Each stream is decoded by one
# thread and by several. Same seed, same streams.
import hashlib
import os
import random
import subprocess
import sys
import tempfile

SOURCES = ("testsrc2=s=%s:r=25", "mandelbrot=s=%s:r=25:start_scale=0.4", "life=s=%s:r=25:mold=9:ratio=0.3",
           "smptehdbars=s=%s:r=25", "cellauto=s=%s:r=25:rule=110", "gradients=s=%s:r=25:speed=0.2:seed=5")
SHAKE = "crop=w=iw-16:h=ih-16:x='8+8*sin(n*%f)':y='8+8*cos(n*%f)'"


def settings(r):
    """x264's parameters, and the profile they come to"""
    profile = r.choice(("baseline", "main", "high", "high", "high"))
    base = profile == "baseline"
    o = {
        "ref": r.choice((1, 2, 3, 4, 8, 16)),
        "keyint": r.choice((1, 5, 12, 50)), "min-keyint": 1,
        "scenecut": r.choice((0, 40)),
        "me": r.choice(("dia", "hex", "umh", "esa")), "merange": r.choice((8, 16, 24)),
        "subme": r.randint(0, 10),
        "partitions": r.choice(("none", "all", "p8x8,b8x8,i4x4", "i4x4", "i8x8,i4x4", "p8x8,p4x4")),
        "deblock": r.choice(("0,0", "-6,-6", "6,6", "3,-2", "-1,4")),
        "chroma-qp-offset": r.choice((0, 0, -12, 12, 5)),
        "aq-mode": r.randint(0, 3), "trellis": r.randint(0, 2),
        "constrained-intra": r.choice((0, 0, 1)), "intra-refresh": r.choice((0, 0, 0, 1)),
        "mixed-refs": r.randint(0, 1), "no-chroma-me": r.randint(0, 1), "aud": r.randint(0, 1),
        "slices": r.choice((1, 1, 2, 5)), "threads": 1, "psy": 0,
    }
    if r.random() < 0.15:
        o["no-deblock"] = 1
    if r.random() < 0.2:
        o["slice-max-mbs"] = r.randint(1, 40)
    if not base:
        o["bframes"] = r.choice((0, 1, 2, 3, 7, 16))
        o["b-pyramid"] = r.choice(("none", "strict", "normal"))
        o["b-adapt"] = r.randint(0, 2)
        o["b-bias"] = r.choice((0, 60, 100))
        o["weightb"] = r.randint(0, 1)
        o["weightp"] = r.randint(0, 2)
        o["direct"] = r.choice(("none", "spatial", "temporal", "auto"))
        o["open-gop"] = r.randint(0, 1)
        o["cabac"] = r.randint(0, 1)
        if o["intra-refresh"]:
            o["ref"] = 1
    if profile == "high":
        o["8x8dct"] = r.choice((0, 1, 1))
        kind = r.randint(0, 3)
        if kind == 1:
            o["cqm"] = "jvt"
        elif kind == 2:
            four = lambda: ",".join(str(r.randint(1, 60)) for _ in range(16))
            eight = lambda: ",".join(str(r.randint(1, 60)) for _ in range(64))
            for name in ("cqm4iy", "cqm4py", "cqm4ic", "cqm4pc"):
                o[name] = four()
            for name in ("cqm8i", "cqm8p"):
                o[name] = eight()
    # (x264 takes matrices of its own only with a quantiser they leave room for)
    low = 16 if "cqm4iy" in o else 1
    if r.random() < 0.5:
        o["qp"] = r.randint(low, 51)
    else:
        o["crf"] = r.randint(max(low, 5), 45)
    return profile, o


def interlaced(r, o, h):
    """Turn the settings into those of an interlaced stream: its height, and
    what makes such a picture of a progressive one."""
    o[r.choice(("tff", "bff"))] = 1
    # x264 then predicts now and then from a macroblock it must not look at,
    # and ffmpeg calls such a stream damaged
    o["constrained-intra"] = 0
    lines = ",interlace=lowpass=0:scan=" + ("tff" if "tff" in o else "bff") if r.random() < 0.7 else ""
    return max(h // 4 * 4, 16), lines


def fade(r, frames):
    """Now and then a fade: what explicit weights are for."""
    if r.random() < 0.3:
        return ",fade=t=%s:s=2:n=%d:color=%s" % (r.choice(("in", "out")), frames - 3, r.choice(("black", "white")))
    return ""


def main():
    tool, rounds = sys.argv[1], int(sys.argv[2])
    seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    bad = 0
    with tempfile.TemporaryDirectory() as d:
        for k in range(rounds):
            r = random.Random(seed * 1000003 + k)
            w, h = (r.choice((16, 18, 30, 34, 62, 100, 176, 322)) for _ in range(2))
            frames = r.randint(6, 40)
            src = r.choice(SOURCES) % ("%dx%d" % (max(w, 160) + 32, max(h, 160) + 32))
            shake, dim, lines = SHAKE % (r.random(), r.random()), fade(r, frames), ""
            profile, o = settings(r)
            pairs = random.Random("%d %d" % (seed, k))
            if profile != "baseline" and pairs.random() < 0.45:
                h, lines = interlaced(pairs, o, h)
            view = shake + lines + ",crop=%d:%d" % (w, h) + dim + ",format=yuv420p"
            path = os.path.join(d, "s.264")
            made = None
            while made is None or made.returncode and any(a.startswith("cqm") for a in o):
                if made:
                    # some matrices leave x264 no quantiser it could use
                    o = {a: b for a, b in o.items() if not a.startswith("cqm")}
                params = ":".join("%s=%s" % (a, str(b).replace(":", "\\:")) for a, b in o.items())
                cmd = ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-f", "lavfi", "-i", src, "-vf", view,
                       "-frames:v", str(frames), "-c:v", "libx264", "-profile:v", profile, "-x264-params", params, path]
                made = subprocess.run(cmd, capture_output=True, text=True)
            if made.returncode:
                print("NONE %d: %s\n%s" % (k, " ".join(cmd), made.stderr.strip()[-600:]))
                bad += 1
                continue
            raw = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1", "-cpuflags", "0", "-i", path, "-fps_mode", "passthrough",
                                  "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"], capture_output=True).stdout
            want = "%d %s" % (len(raw) // (w * h * 3 // 2), hashlib.md5(raw).hexdigest())
            for threads in (1, r.randint(2, 9)):
                r2 = subprocess.run([tool, path, "-", str(threads)], capture_output=True, text=True)
                got = " ".join(r2.stdout.split()[:2])
                if got != want or r2.stderr:
                    break
            if got != want or r2.stderr:
                bad += 1
                keep = "h264_%d_%d.264" % (seed, k)
                with open(path, "rb") as a, open(keep, "wb") as b:
                    b.write(a.read())
                print("DIFF %d %dx%d %s %s, %d threads: %s, ffmpeg %s %s (%s)"
                      % (k, w, h, profile, params, threads, got, want, r2.stderr.strip()[:200], keep))
    print("%d of %d streams decode as ffmpeg decodes them" % (rounds - bad, rounds))
    return bad != 0


sys.exit(main())
