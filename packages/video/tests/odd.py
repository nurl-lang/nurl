#!/usr/bin/env python3
# Small files that ask for a lot, or are put together in ways no program does.
#
#   odd.py <dump> <dir>
#
# Each is written into <dir>, decoded, and held to a time and an
# amount of memory with much room to spare. Without a guard for its case each
# took from ten times that to forever.
import os
import resource
import struct
import subprocess
import sys
import time


def box(kind, *parts):
    body = b"".join(parts)
    return struct.pack(">I", 8 + len(body)) + kind + body


def full(kind, flags, *parts):
    return box(kind, struct.pack(">I", flags), *parts)


def entry(kind, w, h, *more):
    """A sample description."""
    return box(kind, struct.pack(">6xH16xHHII4xH32xHh", 1, w, h, 72 << 16, 72 << 16, 1, 24, -1), *more)


def mp4(data, keys, w, h, entries, tick=1, scale=25, late=None):
    """`data`: the packets, `keys` which of them are, counted from 0.
    `entries`: sample descriptions, each with how many packets are coded as it
    says, one after the other. `late`: how long after it is decoded each is
    shown."""
    n, last = len(data), 4294967295
    runs, starts, k = [], [], 0
    for e, many in entries:
        runs.append(struct.pack(">III", len(runs) + 1, many, len(runs) + 1))
        starts.append(sum(map(len, data[:k])))
        k += many
    straight = struct.pack(">9I", 65536, 0, 0, 0, 65536, 0, 0, 0, 1 << 30)
    head = box(b"ftyp", b"isom\0\0\2\0isomavc1")

    def movie(off):
        table = box(
            b"stbl",
            full(b"stsd", 0, struct.pack(">I", len(entries)), *(e for e, _ in entries)),
            full(b"stts", 0, struct.pack(">III", 1, n, tick)),
            *([full(b"ctts", 0, struct.pack(">I", n), *(struct.pack(">II", 1, x) for x in late))] if late else []),
            full(b"stss", 0, struct.pack(">%dI" % (len(keys) + 1), len(keys), *(k + 1 for k in keys))),
            full(b"stsc", 0, struct.pack(">I", len(runs)), *runs),
            full(b"stsz", 0, struct.pack(">%dI" % (n + 2), 0, n, *map(len, data))),
            full(b"stco", 0, struct.pack(">%dI" % (len(starts) + 1), len(starts), *(off + x for x in starts))))
        media = box(
            b"mdia",
            full(b"mdhd", 0, struct.pack(">IIIIHH", 0, 0, scale, min(n * tick, last), 0x55c4, 0)),
            full(b"hdlr", 0, b"\0\0\0\0vide" + b"\0" * 13),
            box(b"minf", full(b"vmhd", 1, b"\0" * 8), table))
        track = full(b"tkhd", 3, struct.pack(">5I16x", 0, 0, 1, 0, 0), straight, struct.pack(">II", w << 16, h << 16))
        return box(b"moov", full(b"mvhd", 0, struct.pack(">4IIH10x", 0, 0, 1000, 0, 65536, 256), straight, b"\0" * 24, struct.pack(">I", 2)),
                   box(b"trak", track, media))

    return head + movie(len(head) + len(movie(0)) + 8) + box(b"mdat", *data)


def run(args, seconds, megabytes, threads=4):
    """What the program says, and whether it took too much."""
    t = time.monotonic()
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=dict(os.environ, VIDEO_THREADS=str(threads)),
                         preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CPU, (seconds * 4, seconds * 4 + 1)))
    out = p.stdout.read()
    _, end, use = os.wait4(p.pid, 0)
    took = time.monotonic() - t
    if end:
        return [], "ended with %d after %.1f s" % (end, took)
    if use.ru_maxrss > megabytes * 1024:
        return [], "took %d MB" % (use.ru_maxrss // 1024)
    return out.splitlines(), "took %.1f s" % took if took > seconds * 4 else ""


def frames(lines):
    return [x.split() for x in lines if x[:1].isdigit()]


def whole(n):
    """Every answer has n frames."""
    return lambda got: "" if all(len(frames(x)) == n for x in got) else "%s frames, wanted %d" % ([len(frames(x)) for x in got], n)


class Checks:
    def __init__(self, tool, where):
        self.tool, self.where, self.bad = tool, where, 0

    def __call__(self, name, data, asks, seconds, megabytes, right):
        """`asks`: how many threads, then what `dump` is asked for. `right`
        says of the answers what is wrong with them."""
        path = os.path.join(self.where, "odd_" + name.replace(" ", "_") + ".mp4")
        with open(path, "wb") as f:
            f.write(data)
        got, why = [], ""
        for threads, what, *more in asks:
            lines, said = run([self.tool, what, path] + [str(x) for x in more], seconds, megabytes, threads)
            why = why or said
            got.append(lines)
        why = why or right(got)
        print("%s %s, %d bytes%s" % ("BAD " if why else "ok  ", name, len(data), ": " + why if why else ""))
        self.bad += bool(why)


def main():
    check = Checks(*sys.argv[1:3])
    clip = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "mjpeg_422.avi"), "rb").read()
    at = clip.index(b"00dc", clip.index(b"movi")) + 8
    jpeg = clip[at:at + struct.unpack("<I", clip[at - 4:at])[0]]
    kind = entry(b"jpeg", 64, 48)

    # Nothing in a long stretch decodes, and frames are asked for all along.
    n = 20000
    check("nothing decodes", mp4([b"none"] * n, [0], 64, 48, [(kind, n)]),
          [(1, "rate", 25, 1), (4, "rate", 25, 1), (4, "at", *range(0, n, 20))], 5, 60, whole(0))
    # Three frames, each on screen for months.
    check("a long pause", mp4([jpeg] * 3, [0, 1, 2], 64, 48, [(kind, 3)], tick=1400000000, scale=1),
          [(1, "rate", 10, 1), (4, "rate", 1000, 1)], 5, 60, whole(3))
    # The same with a clock that ticks once in thirteen years, in an AVI,
    # whose clock can be any fraction.
    at = clip.index(b"strh") + 8
    check("a slow clock", clip[:at + 20] + struct.pack("<II", 2122317696, 5) + clip[at + 28:],
          [(1, "rate", 500, 1), (4, "rate", 1, 1), (4, "rate", 2147483647, 1)], 5, 60, whole(9))
    # A wrapper in a wrapper in a wrapper, a hundred thousand deep.
    deep = b"".join(struct.pack(">I", 8 * (100000 - k)) + b"wave" for k in range(100000))
    check("boxes in boxes", mp4([jpeg] * 3, [0, 1, 2], 64, 48, [(entry(b"jpeg", 64, 48, deep), 3)]),
          [(1, "frames")], 5, 60, whole(3))
    # Put together from parts in two codecs.
    check("another codec halfway", mp4([jpeg] * 5 + [b"none"] * 5, range(10), 64, 48, [(kind, 5), (entry(b"mp4v", 64, 48), 5)]),
          [(1, "frames"), (4, "spread", 10)], 5, 60,
          lambda got: whole(5)(got) or ("" if all(x[-1] == "trouble the video goes on in another codec, mp4v" for x in got) else "it does not say why"))
    return check.bad != 0


if __name__ == "__main__":
    sys.exit(main())
