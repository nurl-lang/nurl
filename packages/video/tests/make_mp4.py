#!/usr/bin/env python3
# MP4 files put together at random, and what a reader has to see in them.
#
#   make_mp4.py <dump> <files> <seed> <dir>
#   make_mp4.py --edits <file>      eight pictures shown in four pieces
#
# ffmpeg writes MP4 its own way, and with several edits ffprobe is no judge:
# it shows the start of the track during an empty edit. So the files here are
# built from a list of samples, and the same list says which packets have to
# come out: for every edit the samples from the key sample before it to its
# end. The payloads are noise; dump prints a checksum of each.
import random
import struct
import subprocess
import sys
import zlib


def be(f, *a):
    return struct.pack(">" + f, *a)


def box(name, *body):
    d = b"".join(body)
    return be("I", len(d) + 8) + name + d


def full(name, version, flags, *body):
    return box(name, be("I", version << 24 | flags), *body)


def table(name, fmt, rows):
    return full(name, 0, 0, be("I", len(rows)), *[be(fmt, *r) for r in rows])


def runs(xs):
    out = []
    for x in xs:
        if out and out[-1][1] == x:
            out[-1][0] += 1
        else:
            out.append([1, x])
    return out


UP = be("9i", 65536, 0, 0, 0, 65536, 0, 0, 0, 1 << 30)


class Sample:
    def __init__(self, data, dur, dts, cts, key):
        self.data, self.dur, self.dts, self.cts, self.key = data, dur, dts, cts, key


def make_samples(r):
    gop, reorder = r.choice([1, 5, 12, 60]), r.choice([0, 0, 1, 2, 3])
    n = r.randint(1, 90)
    alike = r.random() < 0.2
    durs = [r.choice([20, 40, 40, 40, 60, 200]) if r.random() < 0.5 else 40 for _ in range(n)]
    show = list(range(n))  # decoding order -> place in showing order
    i = 1
    while reorder and i + reorder < n:
        if any((j % gop) == 0 for j in range(i, i + reorder + 1)) and r.random() < 0.8:
            i += 1
            continue
        show[i:i + reorder + 1] = [i + reorder] + list(range(i, i + reorder))
        i += reorder + 1
    at = [sum(durs[:i]) for i in range(n + 1)]
    late = r.choice([0, 0, 40, 80, -40]) + (80 if reorder and r.random() < 0.7 else 0)
    size = r.randint(1, 200)
    return [Sample(r.randbytes(size if alike else r.randint(1, 200)), durs[i], at[i], at[show[i]] + late, i % gop == 0)
            for i in range(n)]


def sizes_box(r, samples):
    sizes = [len(s.data) for s in samples]
    n = len(sizes)
    if n and len(set(sizes)) == 1:
        return full(b"stsz", 0, 0, be("II", sizes[0], n))
    if r.random() < 0.3:
        bits = 4 if max(sizes, default=0) < 16 else 8 if max(sizes, default=0) < 256 else 16
        bits = r.choice([b for b in (4, 8, 16) if b >= bits])
        if bits == 16:
            packed = be("%dH" % n, *sizes)
        elif bits == 8:
            packed = bytes(sizes)
        else:
            v = sizes + [0]
            packed = bytes(v[i] << 4 | v[i + 1] for i in range(0, n, 2))
        return full(b"stz2", 0, 0, be("II", bits, n), packed)
    return full(b"stsz", 0, 0, be("II", 0, n), *[be("I", x) for x in sizes])


def moov(r, samples, chunks, base, scale, movie, edits, whole, shape, coding=b"tst0", w=64, h=48):
    offs, runs3, o, i = [], [], base, 0
    for k, c in enumerate(chunks):
        offs.append(o)
        o += sum(len(s.data) for s in samples[i:i + c]) + 3
        i += c
        if not runs3 or runs3[-1][1] != c:
            runs3.append((k + 1, c, 1))
    entry = box(coding, bytes(6) + be("H", 1) + bytes(16) + be("HH", w, h) + bytes(50))
    parts = [full(b"stsd", 0, 0, be("I", 1), entry),
             table(b"stts", "II", runs([s.dur for s in samples])),
             table(b"stsc", "III", runs3), sizes_box(random.Random(shape["sizes"]), samples),
             full(b"co64" if shape["co64"] else b"stco", 0, 0, be("I", len(offs)),
                  *[be("Q" if shape["co64"] else "I", x) for x in offs])]
    if any(s.cts != s.dts for s in samples):
        parts.append(table(b"ctts", "Ii", runs([s.cts - s.dts for s in samples])))
    if not all(s.key for s in samples):
        parts.append(table(b"stss", "I", [(i + 1,) for i, s in enumerate(samples) if s.key]))
    random.Random(shape["order"]).shuffle(parts)
    v, T, edts = shape["wide"], sum(s.dur for s in samples), b""
    if edits:
        edts = box(b"edts", full(b"elst", v, 0, be("I", len(edits)),
                                 *[be("QqI" if v else "IiI", d, m, 0 if held else 65536) for d, m, held in edits]))
    t = "QQ" if v else "II"
    d = "Q" if v else "I"
    mvhd = full(b"mvhd", v, 0, be(t + "I" + d, 0, 0, movie, T), be("IH", 65536, 256), bytes(10), UP, bytes(24), be("I", 8))
    tkhd = full(b"tkhd", v, 3, be(t + "II" + d, 0, 0, 7, 0, T), bytes(16), UP, be("II", w << 16, h << 16))
    mdhd = full(b"mdhd", v, 0, be(t + "I" + d + "I", 0, 0, scale, T, 0))
    hdlr = full(b"hdlr", 0, 0, be("I", 0), b"vide", bytes(13))
    trak = box(b"trak", tkhd, edts, box(b"mdia", mdhd, hdlr, box(b"minf", box(b"stbl", *parts))))
    mvex = b"" if whole else box(b"mvex", full(b"trex", 0, 0, be("IIIII", 7, 1, *shape["trex"])))
    return box(b"moov", mvhd, trak, mvex)


def fragment(r, samples, trex, at, version):
    """One moof and its mdat, at offset `at` of the file."""
    own_base, first_dts, v = r.random() < 0.3, samples[0].dts, r.randint(0, 1)
    pieces, left = [], samples
    while left:
        c = r.randint(1, len(left))
        pieces.append(left[:c])
        left = left[c:]
    dflt = list(trex)
    tf, extra = 0 if own_base else 0x20000, b""
    if r.random() < 0.5:
        tf, dflt[0], extra = tf | 8, samples[0].dur, extra + be("I", samples[0].dur)
    if r.random() < 0.5:
        tf, dflt[1], extra = tf | 16, len(samples[-1].data), extra + be("I", len(samples[-1].data))
    if r.random() < 0.5:
        tf, dflt[2], extra = tf | 32, 0x1010000, extra + be("I", 0x1010000)

    def flags(s):
        return 0x2000000 if s.key else 0x1010000

    def build(start):
        truns, off = [], start
        for i, p in enumerate(pieces):
            f, head = 0, b""
            if i == 0 or build.say[i]:
                f, head = 1, be("i", off - at)
            if any(s.dur != dflt[0] for s in p):
                f |= 0x100
            if any(len(s.data) != dflt[1] for s in p):
                f |= 0x200
            if any(flags(s) != dflt[2] for s in p[1:]):
                f |= 0x400
            elif flags(p[0]) != dflt[2]:
                f, head = f | 4, head + be("I", flags(p[0]))
            if any(s.cts != s.dts for s in p):
                f |= 0x800
            rows = b"".join((be("I", s.dur) if f & 0x100 else b"") + (be("I", len(s.data)) if f & 0x200 else b"")
                            + (be("I", flags(s)) if f & 0x400 else b"") + (be("i", s.cts - s.dts) if f & 0x800 else b"") for s in p)
            truns.append(full(b"trun", version, f, be("I", len(p)), head, rows))
            off += sum(len(s.data) for s in p)
        base = be("Q", at) if own_base else b""
        tfhd = full(b"tfhd", 0, tf | (1 if own_base else 0), be("I", 7), base, extra)
        tfdt = full(b"tfdt", v, 0, be("Q" if v else "I", first_dts))
        other = box(b"traf", full(b"tfhd", 0, 0x20000, be("I", 9)), full(b"trun", 0, 1, be("Ii", 0, 0)))
        return box(b"moof", full(b"mfhd", 0, 0, be("I", 1)), *([other] if build.other else []),
                   box(b"traf", tfhd, tfdt, *truns), *([other] if build.after else []))

    build.say = [r.random() < 0.5 for _ in pieces]
    build.other, build.after = r.random() < 0.3, r.random() < 0.3
    head = build(0)
    return build(at + len(head) + 8) + box(b"mdat", b"".join(s.data for s in samples))


def make(r):
    samples = make_samples(r)
    n, scale, movie = len(samples), 1000, r.choice([1000, 600, 1000, 90000])
    end = samples[-1].dts + 400
    edits = []
    if r.random() < 0.7:
        for _ in range(r.choice([1, 1, 1, 2, 3, 6])):
            empty = r.random() < 0.2
            edits.append((r.randint(1, end) * movie // scale, -1 if empty else r.choice([0, 80, r.randint(0, end)]), r.random() < 0.15))
        # (one that shows nothing at all is rare enough)
        if all(m < 0 for _, m, _ in edits) and r.random() < 0.8:
            edits.append((end * movie // scale, 0, False))
        if r.random() < 0.2:
            edits[-1] = (0, max(0, edits[-1][1]), False)
    whole = r.random() < 0.5
    inside = n if whole else r.choice([0, 0, r.randint(0, n)])
    head, rest = samples[:inside], samples[inside:]
    chunks, left = [], inside
    each = r.choice([1, 3, 1000])
    while left:
        c = min(left, each if r.random() < 0.7 else r.randint(1, 9))
        chunks.append(c)
        left -= c
    shape = {"sizes": r.random(), "order": r.random(), "co64": r.random() < 0.3, "wide": r.randint(0, 1),
             "trex": r.choice([(0, 0, 0), (40, 50, 0x1010000)])}
    data, i = b"", 0
    for c in chunks:
        data += b"".join(s.data for s in head[i:i + c]) + b"xyz"
        i += c
    ftyp = box(b"ftyp", b"isom", be("I", 512), b"isommp41")
    if r.random() < 0.3:
        ftyp += box(b"free", bytes(r.randint(0, 20)))
    args = (scale, movie, edits, whole, shape)
    big = r.random() < 0.2
    mdat = be("I", 1) + b"mdat" + be("Q", len(data) + 16) + data if big else box(b"mdat", data)
    skip = 16 if big else 8
    if whole and r.random() < 0.5:
        out = ftyp + mdat + moov(r, head, chunks, len(ftyp) + skip, *args)
    else:
        size = len(moov(r, head, chunks, 0, *args))
        out = ftyp + moov(r, head, chunks, len(ftyp) + size + skip, *args) + mdat
    # what the first version is for, and what the later one may do
    version = 1 if any(s.cts < s.dts for s in samples) else r.randint(0, 1)
    while rest:
        c = r.randint(1, len(rest))
        out += fragment(r, rest[:c], shape["trex"], len(out), version)
        rest = rest[c:]
        if r.random() < 0.2:
            out += box(b"free", b"abc")
    return out, samples, edits, movie, scale, inside


def edited(path):
    """Pictures at uneven times, an empty edit, one that begins inside a
    picture's time, and one that goes back."""
    p = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-bitexact", "-f", "lavfi", "-i", "testsrc2=s=50x34:r=10:d=0.8",
                        "-c:v", "mjpeg", "-q:v", "9", "-f", "image2pipe", "-"], capture_output=True, check=True).stdout
    pics = [b"\xff\xd8\xff" + x for x in p.split(b"\xff\xd8\xff")[1:]]
    durs = [40, 40, 60, 20, 100, 40, 40, 30]
    samples = [Sample(x, d, sum(durs[:i]), sum(durs[:i]), True) for i, (x, d) in enumerate(zip(pics, durs))]
    edits = [(50, -1, False), (120, 150, False), (70, -1, False), (200, 0, False)]
    r, shape = random.Random(1), {"sizes": 1, "order": 1, "co64": False, "wide": 0, "trex": (0, 0, 0)}
    ftyp, args = box(b"ftyp", b"isom", be("I", 512), b"isommp41"), (1000, 1000, edits, True, shape, b"jpeg", 50, 34)
    size = len(moov(r, samples, [3, 3, 2], 0, *args))
    data = b"".join(b"".join(pics[i:i + 3]) + b"xyz" for i in (0, 3, 6))
    with open(path, "wb") as f:
        f.write(ftyp + moov(r, samples, [3, 3, 2], len(ftyp) + size + 8, *args) + box(b"mdat", data))
    return 0


def nearest(a, b):
    return (2 * a + b) // (2 * b)


def expected(samples, edits, movie, scale, inside):
    """(pts, size, crc, key, hidden) of every packet, in order."""
    def line(s, pts, key, hidden):
        return (pts, len(s.data), zlib.crc32(s.data), key, hidden)

    if not edits:
        return [line(s, s.cts, s.key, False) for s in samples]
    out, shown = [], 0
    for i, (length, media, held) in enumerate(edits):
        ticks = nearest(length * scale, movie)
        endless = length == 0 and i == len(edits) - 1 and not held  # (held for no time shows nothing)
        if media >= 0 and (ticks > 0 or endless):
            end = 1 << 60 if endless else media + 1 if held else media + ticks
            keys = [k for k, s in enumerate(samples) if s.key]
            start = max([0] + [k for k in keys if all(samples[q].cts <= media for q in keys if q <= k)])
            for k in range(start, len(samples)):
                s = samples[k]
                if not endless and s.cts >= end and all(q.cts >= end for q in samples[k:]):
                    break
                if s.cts >= end:
                    out.append(line(s, None, False, True))
                elif held and (s.cts == media or s.cts + s.dur > media):
                    # on screen at that moment, and for as long as the edit is
                    out.append(line(s, shown, s.key, False))
                elif s.cts >= media:
                    out.append(line(s, shown + s.cts - media, s.key, False))
                elif s.key or s.cts >= samples[start].cts:
                    out.append(line(s, None, s.key, True))
        shown += ticks
    return out


def seen(dump, path):
    p = subprocess.run([dump, "packets", path], capture_output=True, text=True, timeout=60)
    out = []
    for f in (x.split() for x in p.stdout.splitlines()):
        if p.returncode or f[0] == "error":
            return p.stdout.strip() or "exit %d" % p.returncode
        hidden = "hidden" in f
        out.append((None if hidden else int(f[1]), int(f[4]), int(f[5], 16), f[6] == "K", hidden))
    return out


def main():
    if sys.argv[1] == "--edits":
        return edited(sys.argv[2])
    dump, files, seed, where = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    bad = places = 0
    # files that were read wrong once: a picture shown before it is decoded, at an edit's end
    again = [40000231, 59000346, 75000361]
    for i, at in enumerate(again + [seed * 1000003 + i for i in range(files)], -len(again)):
        r = random.Random(at)
        data, *rest = make(r)
        path = "%s/made.mp4" % where
        with open(path, "wb") as f:
            f.write(data)
        want, got = expected(*rest), seen(dump, path)
        # places the tables name are ones a walk comes by
        p = subprocess.run([dump, "index", path], capture_output=True, text=True, timeout=60)
        named, off = map(int, p.stdout.split()) if p.returncode == 0 else (0, 1)
        places += named
        if off or isinstance(got, str) or [x for x in got if not x[4]] != [x for x in want if not x[4]] or [
                x for x in got if x[4] and x[3]] != [x for x in want if x[4] and x[3]] or not set(want) <= set(got):
            bad += 1
            keep = "%s/differs_%d_%d.mp4" % (where, seed, i)
            with open(keep, "wb") as f:
                f.write(data)
            print("DIFF %s: edits %s of %d, %d places by index are none" % (keep, rest[1], rest[2], off))
            if isinstance(got, str):
                print("  " + got)
            else:
                for a, b in zip(want + [None] * len(got), got + [None] * len(want)):
                    if a != b:
                        print("  wanted %s\n  got    %s" % (a, b))
                        break
    print("%d files, %d places looked up, %d differ" % (files + len(again), places, bad))
    return bad != 0


sys.exit(main())
