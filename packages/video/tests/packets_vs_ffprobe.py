#!/usr/bin/env python3
# Compare the packets `dump` sees with ffprobe's, stream by stream: size,
# checksum, timestamps, key flag, and which packets an edit list hides.
#
#   packets_vs_ffprobe.py <dump> <file> ...
#
# ffprobe knows a few things a container does not say (a decoder's or a
# parser's guess): a timestamp it has and the container has not is no
# difference, and neither is a duration. Two more may differ, and are named:
#   - How far past the end of an edit packets go on that are not shown. There
#     may be fewer here, never more. Of those before it, sizes must agree.
#   - Where the first picture of an edit comes a little after the edit begins,
#     ffprobe moves the stream so that it begins with it. Here it keeps the
#     time the file gives it.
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
             f[6] == "K", "hidden" in f, f[5]))
    return out, ""


def theirs(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_packets", "-show_data_hash", "CRC32", "-show_entries",
                        "packet=stream_index,pts,dts,size,flags,data_hash", "-of", "json", path],
                       capture_output=True, text=True, check=True)
    out = {}
    for p in json.loads(r.stdout)["packets"]:
        out.setdefault(p["stream_index"], []).append(
            (int(p["size"]), p.get("pts"), p.get("dts"), "K" in p["flags"], "D" in p["flags"],
             p["data_hash"].split(":")[1]))
    return out


def main():
    dump, bad = sys.argv[1], 0
    for path in sys.argv[2:]:
        a, err = ours(dump, path)
        b = theirs(path)
        why = err if a is None else ""
        n, note = 0, ""
        for k in sorted(set(a or {}) | set(b)):
            if why:
                break
            x, y = [[p for p in s if not p[4]] for s in (a.get(k, []), b.get(k, []))]
            n += len(y)
            hidden = [[p[0] for p in s if p[4]] for s in (a.get(k, []), b.get(k, []))]
            lead = [next((i for i, p in enumerate(s) if not p[4]), 0) for s in (a.get(k, []), b.get(k, []))]
            if len(x) != len(y):
                why = "stream %d: %d packets, ffprobe %d" % (k, len(x), len(y))
            elif len(hidden[0]) > len(hidden[1]) or hidden[0][:lead[0]] != hidden[1][:lead[1]]:
                why = "stream %d: other packets are hidden: %s, ffprobe %s" % (k, hidden[0], hidden[1])
            first = [min((p[1] for p in s if p[1] is not None), default=0) for s in (x, y)]
            move = max(0, first[0] - first[1])
            if move:
                note += ", stream %d begins %d later" % (k, move)
            for i, (p, q) in enumerate(zip(x, y)):
                same = p[0] == q[0] and p[3] == q[3] and p[5] == q[5]
                for j in (1, 2):
                    same = same and (p[j] is None or q[j] is None or p[j] - move == q[j])
                if not same:
                    why = why or "stream %d packet %d: %s, ffprobe %s" % (k, i, p, q)
        print("%s %s%s" % ("DIFF" if why else "same", path.split("/")[-1], ": " + why if why else " (%d packets%s)" % (n, note)))
        bad += bool(why)
    return bad != 0


sys.exit(main())
