#!/usr/bin/env python3
# Matroska files put together at random, and what a reader has to see in them.
#
#   make_mkv.py <dump> <files> <seed> <dir>
#   make_mkv.py --one <seed> <file>
#
# For what no tool at hand writes: frames laced into one block in all three
# ways, groups that say durations and references, bytes stripped from every
# frame, clusters and segments of unknown size, sizes written longer than
# they need be, junk between elements, indexes that lie. The list of frames a
# file is made from says which packets have to come out; dump prints a
# checksum of each. The first track's frames are JPEG pictures, so that
# seeking can be held against a full decode as well.
import random
import struct
import subprocess
import sys
import zlib


def ident(x):
    return x.to_bytes((x.bit_length() + 7) // 8, "big")


def size(n, r=None, width=None):
    w = 1
    while n >= (1 << 7 * w) - 1:
        w += 1
    if r and r.random() < 0.2:
        w = r.randint(w, 8)
    w = width or w
    return (n | 1 << 7 * w).to_bytes(w, "big")


def el(x, body, r=None, unknown=False):
    if isinstance(body, int):
        body = body.to_bytes(max(1, (body.bit_length() + 7) // 8), "big")
    return ident(x) + (b"\x01" + b"\xff" * 7 if unknown else size(len(body), r)) + body


def signed(n):
    w = 1
    while not -(1 << 7 * w - 1) < n < (1 << 7 * w - 1):
        w += 1
    return size(n + (1 << 7 * w - 1) - 1, width=w)


class Frame:
    def __init__(self, data, dur, key):
        self.data, self.dur, self.key = data, dur, key


def laces(r, frames):
    """The lacing flag and what comes before the frames."""
    n = len(frames)
    if n == 1 and r.random() < 0.8:
        return 0, b""
    sizes = [len(f) for f in frames]
    ways = [1, 3] + ([2, 2] if len(set(sizes)) == 1 else [])
    way = r.choice(ways)
    head = bytes([n - 1])
    if way == 1:
        for s in sizes[:-1]:
            head += b"\xff" * (s // 255) + bytes([s % 255])
    elif way == 3 and n > 1:
        head += size(sizes[0])
        for a, b in zip(sizes, sizes[1:-1]):
            head += signed(b - a)
    return way, head


class Track:
    def __init__(self, r, number, kind, pics):
        self.number, self.kind = number, kind
        self.each = r.choice([0, 40000000, 33366666, 20000000])
        self.delay = r.choice([0, 0, 0, 6500000]) if kind == 2 else 0
        front = b"" if kind == 1 else r.choice([b"", b"", b"\x0b\x77", bytes(range(9))])
        # left out at the front of 1: the frames, 2: the setup, 3: both
        self.scope = r.choice([0, 1, 2, 3])
        self.front, self.prefix = front, front if self.scope != 2 else b""
        self.setup = r.randint(0, 30)
        self.whole_setup = self.setup + (len(front) if self.scope > 1 else 0)
        self.pics = pics
        self.packets = []

    def entry(self, r):
        parts = [el(0xD7, self.number), el(0x73C5, self.number + 77), el(0x83, self.kind),
                 el(0x86, b"V_MJPEG" if self.kind == 1 else b"A_TEST\0\0")]
        if self.each:
            parts.append(el(0x23E383, self.each))
        if self.delay:
            parts.append(el(0x56AA, self.delay))
        if self.kind == 1:
            parts.append(el(0xE0, el(0xB0, 50) + el(0xBA, 34) + el(0x54B0, 100) + el(0x54BA, 34)))
        else:
            parts.append(el(0xE1, el(0xB5, struct.pack(">f", 44100.0)) + el(0x9F, 2)))
        if self.setup:
            parts.append(el(0x63A2, bytes(self.setup)))
        if self.front:
            said = [el(0x5034, el(0x4254, 3) + el(0x4255, self.front))] + ([el(0x5032, self.scope)] if self.scope else [])
            r.shuffle(said)
            parts.append(el(0x6D80, el(0x6240, b"".join(said))))
        r.shuffle(parts)
        return el(0xAE, b"".join(parts), r)


def nearest(a, b):
    return (2 * a + b) // (2 * b)


def make(r, pics):
    tick = r.choice([1000000, 1000000, 100000])
    tracks = [Track(r, 1, 1, pics)] + [Track(r, n, 2, None) for n in range(2, r.randint(2, 4))]
    if r.random() < 0.3:
        tracks[0].number, tracks[0].each = 200, 0
    # blocks in time order: one picture each, sound laced as it comes
    blocks, base = [], r.choice([0, 0, 700])
    for t in tracks:
        now, i = base, 0
        for _ in range(r.randint(1, 40)):
            if t.kind == 1:
                data, n = [pics[i % len(pics)]], 1
                i += 1
            else:
                n = r.choice([1, 1, 2, 8, r.randint(1, 256)])
                one = r.randint(0, 700)
                data = [r.randbytes(one if n > 1 and r.random() < 0.3 else r.randint(0, 700)) for _ in range(n)]
                if r.random() < 0.3:
                    data = [r.randbytes(one) for _ in range(n)]
            dur = r.choice([0, 0, 40 * n, r.randint(1, 90)])
            blocks.append((now, t, data, dur, r.random() < 0.5 or t.kind == 1))
            now += r.choice([20, 40, 40, 41, 400])
    blocks.sort(key=lambda b: b[0])
    clusters, cues = [], []
    limit = r.choice([200, 1000, 30000])
    for b in blocks:
        if not clusters or b[0] - clusters[-1][0] > limit:
            clusters.append((b[0], []))
        clusters[-1][1].append(b)
    out = b""
    for start, inside in clusters:
        early = r.choice([0, 0, min(start, 15)])
        body = el(0xE7, start - early) + (el(0xEC, bytes(r.randint(0, 9))) if r.random() < 0.2 else b"")
        spots = []
        for now, t, data, dur, key in inside:
            way, head = laces(r, data)
            simple = r.random() < 0.5 and not dur
            unseen = r.random() < 0.1
            flags = way << 1 | (0x80 if simple and key else 0) | (8 if unseen else 0)
            block = size(t.number) + struct.pack(">hB", now - start + early, flags) + head + b"".join(data)
            spots.append((now, t, len(body)))
            if simple:
                body += el(0xA3, block, r)
            else:
                parts = [el(0xA1, block, r)] + ([el(0x9B, dur)] if dur else []) + ([] if key else [el(0xFB, b"\xd8")])
                r.shuffle(parts)
                body += el(0xA0, b"".join(parts), r)
            each = dur or nearest(len(data) * t.each, tick)
            at = now - nearest(t.delay, tick)
            for k, d in enumerate(data):
                share = each * k // len(data)
                d = t.prefix + d
                t.packets.append((at + share if each or k == 0 else None, len(d), "%08x" % zlib.crc32(d), key, unseen))
        for now, t, off in spots:
            if t.kind == 1 and r.random() < 0.7:
                cues.append((now, t.number, len(out), off))
        out += el(0x1F43B675, body, r, unknown=r.random() < 0.3)
        if r.random() < 0.1:
            out += el(0xEC, bytes(5))
    lie = r.random() < 0.2
    exact = r.random() < 0.7
    info = el(0x1549A966, el(0x2AD7B1, tick) + (b"" if r.random() < 0.5 else el(0x4489, struct.pack(">d", max(b[0] for b in blocks) + 40.0))))
    tracks_el = el(0x1654AE6B, b"".join(t.entry(r) for t in tracks), r)
    front = info + tracks_el if r.random() < 0.7 else tracks_el + info
    if r.random() < 0.3:
        front = el(0xEC, bytes(20)) + front

    def index(shift):
        points = b""
        for now, number, cluster, off in cues:
            if lie:
                now, cluster = now + r.randint(-90, 90), cluster + r.choice([0, 0, 1, 7])
            spot = el(0xF7, number) + el(0xF1, cluster + shift) + (el(0xF0, off) if exact else b"")
            points += el(0xBB, el(0xB3, max(0, now)) + el(0xB7, spot))
        return el(0x1C53BB6B, points)

    def heads(where):
        return el(0x114D9B74, el(0x4DBB, el(0x53AB, ident(0x1C53BB6B)) + ident(0x53AC) + b"\x88" + where.to_bytes(8, "big")))

    if cues and r.random() < 0.8:
        shift = len(heads(0)) + len(front)
        body = heads(shift + len(out)) + front + out + index(shift)
    else:
        body = front + out
    seg = el(0x18538067, body, r, unknown=r.random() < 0.3)
    head = el(0x1A45DFA3, el(0x4282, b"matroska") + el(0x4287, 4))
    return head + seg, tracks


def main():
    if sys.argv[1] == "--one":
        with open(sys.argv[3], "wb") as f:
            f.write(make(random.Random(int(sys.argv[2])), pictures())[0])
        return 0
    dump, files, seed, where = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    pics = pictures()
    bad = 0
    for i in range(files):
        r = random.Random(seed * 1000003 + i)
        data, tracks = make(r, pics)
        path = "%s/made.mkv" % where
        with open(path, "wb") as f:
            f.write(data)
        run = subprocess.run([dump, "packets", path], capture_output=True, text=True, timeout=60)
        got = [[] for _ in tracks]
        why = "" if run.returncode == 0 else run.stdout.strip()[-200:] or "exit %d" % run.returncode
        for f in (x.split() for x in run.stdout.splitlines()):
            if f[0].isdigit():
                got[int(f[0])].append((None if f[1] == "N/A" else int(f[1]), int(f[4]), f[5], f[6] == "K", "hidden" in f))
        for k, t in enumerate(tracks):
            if not why and got[k] != t.packets:
                pair = next(((a, b) for a, b in zip(t.packets + [None] * 999, got[k] + [None] * 999) if a != b), None)
                why = "track %d of %d packets, got %d: wanted %s, got %s" % (k, len(t.packets), len(got[k]), *pair)
        told = [x.split() for x in subprocess.run([dump, "streams", path], capture_output=True, text=True, timeout=60).stdout.splitlines()]
        if not why and [int(x[6]) for x in told] != [t.whole_setup for t in tracks]:
            why = "the setups have %s bytes, wanted %s" % ([x[6] for x in told], [t.whole_setup for t in tracks])
        if why:
            bad += 1
            keep = "%s/differs_%d_%d.mkv" % (where, seed, i)
            with open(keep, "wb") as f:
                f.write(data)
            print("DIFF %s: %s" % (keep, why))
    print("%d files, %d differ" % (files, bad))
    return bad != 0


def pictures():
    """Small grey JPEG pictures, all different: one block of 8 x 8, of which
    only the DC value is said."""
    out = []
    # DC: "0" is a difference of 4 bits, "10" one of 5; AC: "0" ends a block
    dc = b"\x00" + bytes([1, 1] + [0] * 14) + bytes([4, 5])
    ac = b"\x10" + bytes([1] + [0] * 15) + bytes([0])
    for v in range(12):
        bits = ("0" + format(8 + v, "04b") if v < 8 else "10" + format(8 + v, "05b")) + "0"
        bits += "1" * (-len(bits) % 8)
        scan = int(bits, 2).to_bytes(len(bits) // 8, "big").replace(b"\xff", b"\xff\x00")
        out.append(b"\xff\xd8\xff\xdb\x00\x43\x00" + bytes([8] * 64)
                   + b"\xff\xc0\x00\x0b\x08\x00\x08\x00\x08\x01\x01\x11\x00"
                   + b"\xff\xc4" + struct.pack(">H", 2 + len(dc)) + dc + b"\xff\xc4" + struct.pack(">H", 2 + len(ac)) + ac
                   + b"\xff\xda\x00\x08\x01\x01\x00\x00\x3f\x00" + scan + b"\xff\xd9")
    return out


sys.exit(main())
