#!/usr/bin/env python3
# Compare the packets `dump` sees with ffprobe's, stream by stream: size,
# timestamps, key flag, and which packets an edit list hides.
#
#   packets_vs_ffprobe.py <dump> <file> ...
#
# ffprobe knows a few things a container does not say (a decoder's or a
# parser's guess): a timestamp it has and the container has not is no
# difference, and neither is a duration.
import json
import subprocess
import sys


def ours(dump, path):
    r = subprocess.run([dump, "packets", path], capture_output=True, text=True)
    if r.returncode:
        return None, r.stdout.strip()
    out = {}
    for line in r.stdout.splitlines():
        f = line.split()
        out.setdefault(int(f[0]), []).append(
            (int(f[4]), None if f[1] == "N/A" else int(f[1]), None if f[2] == "N/A" else int(f[2]),
             f[5] == "K", "hidden" in f))
    return out, ""


def theirs(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_packets", "-show_entries",
                        "packet=stream_index,pts,dts,size,flags", "-of", "json", path],
                       capture_output=True, text=True, check=True)
    out = {}
    for p in json.loads(r.stdout)["packets"]:
        out.setdefault(p["stream_index"], []).append(
            (int(p["size"]), p.get("pts"), p.get("dts"), "K" in p["flags"], "D" in p["flags"]))
    return out


def main():
    dump, bad = sys.argv[1], 0
    for path in sys.argv[2:]:
        a, err = ours(dump, path)
        b = theirs(path)
        why = err if a is None else ""
        n = 0
        for k in sorted(set(a or {}) | set(b)):
            if why:
                break
            x, y = a.get(k, []), b.get(k, [])
            n += len(y)
            if len(x) != len(y):
                why = "stream %d: %d packets, ffprobe %d" % (k, len(x), len(y))
            for i, (p, q) in enumerate(zip(x, y)):
                same = p[0] == q[0] and p[3:] == q[3:]
                for j in (1, 2):
                    same = same and (p[j] == q[j] or p[j] is None or q[j] is None)
                if not same:
                    why = "stream %d packet %d: %s, ffprobe %s" % (k, i, p, q)
                    break
        print("%s %s%s" % ("DIFF" if why else "same", path.split("/")[-1], ": " + why if why else " (%d packets)" % n))
        bad += bool(why)
    return bad != 0


sys.exit(main())
