#!/usr/bin/env python3
# Small files that ask for a lot, or are put together in ways no encoder does.
#
#   h264_odd.py <dump> <dir>
#
# Each is written bit by bit into <dir>, decoded, and held to a time and an
# amount of memory with much room to spare. Without a guard for its case each
# took from ten times that to forever.
import os
import struct
import sys

from odd import Checks, box, entry, frames, mp4, run, whole


class Bits:
    def __init__(self):
        self.s = []

    def u(self, n, v):
        if n:
            self.s.append(format(v, "0%db" % n))
        return self

    def ue(self, v):
        n = (v + 1).bit_length()
        return self.u(2 * n - 1, v + 1)

    def se(self, v):
        return self.ue(2 * v - 1 if v > 0 else -2 * v)

    def unit(self, ref, kind):
        s = "".join(self.s) + "1"
        s += "0" * (-len(s) % 8)
        out, zeros = bytearray([ref << 5 | kind]), 0
        for x in int(s, 2).to_bytes(len(s) // 8, "big"):
            if zeros >= 2 and x <= 3:
                out.append(3)
                zeros = 0
            out.append(x)
            zeros = zeros + 1 if x == 0 else 0
        return bytes(out)


def sequence(w, h, refs=1, timed=False):
    """Sizes in macroblocks. `timed`: pictures carry an order count, else
    they are shown as they come."""
    b = Bits().u(8, 77).u(8, 0).u(8, 62).ue(0).ue(4)
    b = b.ue(0).ue(4) if timed else b.ue(2)
    return b.ue(refs).u(1, 0).ue(w - 1).ue(h - 1).u(4, 0b1100).unit(3, 7)


def picture_set(refs=1, qp=26):
    return Bits().ue(0).ue(0).u(2, 0).ue(0).ue(refs - 1).ue(refs - 1).u(3, 0).se(qp - 26).se(0).se(0).u(3, 0b100).unit(3, 8)


def slice_(kind, number, idr=None, count=None, ref=1, first=0):
    """The header of a P (0), B (1) or I (2) slice, without a filter."""
    b = Bits().ue(first).ue(kind).ue(0).u(8, number % 256)
    if idr is not None:
        b.ue(idr)
    if count is not None:
        b.u(8, count % 256)
    if kind == 1:
        b.u(1, 1)
    if kind != 2:
        b.u(1, 0).u(1 + (kind == 1), 0)
    if ref:
        b.u(1 + (idr is not None), 0)
    return b.se(0).ue(1)


def grey(blocks, idr=0, count=None):
    """An I picture with nothing in it but the prediction."""
    b = slice_(2, 0, idr=idr, count=count)
    b.u(8 * blocks, int("00100111" * blocks, 2))
    return b.unit(3, 5)


def raw(blocks, number, idr, level):
    """An I picture of raw samples, all of one level."""
    b = slice_(2, number, idr=idr)
    for _ in range(blocks):
        b.ue(25)
        b.u(-len("".join(b.s)) % 8, 0)
        b.u(8 * 384, int.from_bytes(bytes([level] * 256 + [128] * 128), "big"))
    return b.unit(3, 1 if idr is None else 5)


def file(packets, w, h, sets, keys=None, **more):
    """`packets`: lists of units. `sets`: (sequence, picture set, how many
    packets were coded with them), one after the other. `keys`: other key
    packets than those that clear all before them."""
    size = lambda s: struct.pack(">H", len(s)) + s
    return mp4([b"".join(struct.pack(">I", len(u)) + u for u in p) for p in packets],
               keys or [k for k, p in enumerate(packets) if any(u[0] & 31 == 5 for u in p)], w, h,
               [(entry(b"avc1", w, h, box(b"avcC", b"\1" + s[1:4] + b"\xff\xe1" + size(s) + b"\1" + size(p))), many) for s, p, many in sets],
               **more)


def main():
    tool, where = sys.argv[1:3]
    check = Checks(tool, where)

    # Sixty large pictures in one packet, nearly all of them skipped.
    blocks = 256 * 136
    many = [grey(blocks)] + [slice_(0, k).ue(blocks).unit(1, 1) for k in range(1, 60)]
    check("many pictures in a packet", file([many], 4096, 2176, [(sequence(256, 136), picture_set(), 1)]),
          [(4, "frames")], 20, 250, whole(60))

    # A picture in 300 000 slices, all of which begin at the same place.
    refs = [slice_(0, k, count=2 * k).ue(1).unit(1, 1) for k in range(1, 17)]
    cut = slice_(1, 17, count=34, ref=0).ue(1).unit(0, 1)
    check("many slices in a picture", file([[grey(1, count=0)]] + [[u] for u in refs] + [[cut] * 300000], 16, 16, [(sequence(1, 1, 16, True), picture_set(16), 18)]),
          [(4, "frames")], 10, 100, whole(18))

    # Of a long stretch only the key picture decodes, and frames are asked
    # for all along it.
    blocks = 120 * 68
    lost = [slice_(0, k).ue(5000000).unit(1, 1) for k in range(1, 300)]
    check("nothing decodes", file([[slice_(2, 0, idr=0).ue(200).unit(3, 5)]] + [[u] for u in lost], 1920, 1088, [(sequence(120, 68), picture_set(), 300)]),
          [(1, "rate", 25, 1), (4, "rate", 25, 1), (4, "at", *range(0, 300, 2))], 10, 250, whole(0))

    # Three frames, each on screen for months.
    three = [[grey(1)], [slice_(0, 1).ue(1).unit(1, 1)], [slice_(0, 2).ue(1).unit(1, 1)]]
    check("a long pause", file(three, 16, 16, [(sequence(1, 1), picture_set(), 3)], tick=1400000000, scale=1),
          [(1, "rate", 10, 1), (4, "rate", 1000, 1)], 5, 60, whole(3))

    # An AVI, which knows no times, with a clock that ticks once in years.
    clip = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "h264_cavlc.avi"), "rb").read()
    at = clip.index(b"strh") + 8
    check("a slow clock", clip[:at + 20] + struct.pack("<II", 2130706304, 5) + clip[at + 28:],
          [(1, "rate", 500, 1), (4, "rate", 1, 1), (4, "frames")], 5, 60, whole(16))

    # Two pictures a packet: the first of them is the packet's, whoever asks.
    pairs = [[raw(4, 2 * k % 8, 0 if k % 4 == 0 else None, 20 + 10 * k), raw(4, 2 * k % 8 + 1, None, 21 + 10 * k)] for k in range(12)]
    check("two pictures in a packet", file(pairs, 32, 32, [(sequence(2, 2), picture_set(), 12)]),
          [(n, "at", 1, 5, 6) for n in (1, 2, 16)] + [(1, "frames")], 5, 60,
          lambda got: "" if got[0] == got[1] == got[2] and frames(got[0]) == frames(got[3])[2::2][0:1] + frames(got[3])[10::2][:2] else "frames differ")

    # A file put together from two that were coded differently, and one whose
    # second half says so in the stream.
    def part(k):
        if k % 5 == 0:
            return [grey(16, k // 5 % 2)]
        # one block moved, with one coefficient in its first corner
        return [slice_(0, k % 5).ue(0).ue(0).se(3).se(k % 5).ue(2).se(0).u(7, 0b0101111).ue(15).unit(1, 1)]
    packets, s, a, b = [part(k) for k in range(20)], sequence(4, 4), picture_set(), picture_set(qp=44)
    one = lambda p: file(packets, 64, 64, [(s, p, 20)])
    tell = {}
    for name, p in (("a", a), ("b", b)):
        path = os.path.join(where, "odd_part_%s.mp4" % name)
        with open(path, "wb") as f:
            f.write(one(p))
        tell[name] = frames(run([tool, "frames", path], 5, 60)[0])
    joined = tell["a"][:10] + tell["b"][10:]
    if tell["a"][11] == tell["b"][11] or any("damaged" in x for x in joined):
        print("BAD  the two parts are not what they should be")
        check.bad += 1
    check("two sample descriptions", file(packets, 64, 64, [(s, a, 10), (s, b, 10)]),
          [(1, "frames"), (4, "frames"), (4, "spread", 20), (1, "seek", 15, 3, 12)], 5, 60,
          lambda got: "" if [frames(x) for x in got] == [joined, joined, joined, joined[12:]] else "frames differ")
    packets[10] = [b] + packets[10]
    check("a new picture set in the stream", file(packets, 64, 64, [(s, a, 20)]),
          [(1, "frames"), (1, "seek", 3), (1, "seek", 12, 3)], 5, 60,
          lambda got: "" if [frames(x) for x in got] == [joined, joined[3:], joined[3:]] else "frames differ")

    # Interlaced frames whose two fields share a packet, as the format wants
    # it, or have one each, as some programs write them. Every frame is found
    # by its time and by the time of its second field.
    from h264_fields import Stream
    for seed in (3, 4, 6, 142, 150):
        s = Stream(seed)
        if seed < 100:
            s.scenes(4, 6)
        else:
            s.write(24)  # with B pictures, and one key picture
        w, h, plain = 16 * s.w, 16 * s.h, {}
        order = sorted(range(len(s.frames)), key=lambda k: s.shown[k])
        for name, frame in (("together", [[(f[0][0], sum((u for _, u in f), []))] for f in s.frames]), ("apart", s.frames)):
            each = [u for f in frame for _, u in f]
            # Of each packet, when it is shown; and of the frames, in the
            # order they are shown, when they and their last parts are.
            wide = 1 + (name == "apart")
            at = [wide * s.shown[k] + j for k, f in enumerate(frame) for j in range(len(f))]
            wait = max(k - t for k, t in enumerate(at))
            times = [wide * s.shown[k] + wait for k in order]
            last = [t + len(frame[k]) - 1 for t, k in zip(times, order)]
            keys = [k for k, (kind, u) in enumerate(p for f in frame for p in f) if kind == 2 and (seed < 100 or k == 0)]
            many = len(times)
            all_ = range(many)
            asks = [((1, "frames"), all_), ((4, "frames"), all_), ((1, "at", *times), all_), ((2, "at", *last), all_)]
            asks += [((1, "at", last[k]), [k]) for k in (5, 6, 7, 12, many - 1)]

            def right(got):
                tick = lambda lines: [(times.index(int(x[0])), *x[1:]) for x in frames(lines)]
                plain[name] = tick(got[0])
                if len(got[0]) != many + 1 or [x[1:] for x in plain[name]] != [x[1:] for x in plain["together"]]:
                    return "%d frames, or not the same" % len(plain[name])
                for (ask, these), x in zip(asks, got):
                    if tick(x) != [plain[name][k] for k in these]:
                        return "%s: %s" % (" ".join(map(str, ask)), tick(x))
                return ""
            if seed < 100:
                # …and the first one that begins in each of ten parts of the time
                part = lambda k: (len(each) * k + 9) // 10
                asks.append(((3, "spread", 10), [next(n for n, t in enumerate(times) if t >= part(k)) for k in range(10) if any(part(k) <= t < part(k + 1) for t in times)]))
            check("two fields %s %d" % (name, seed), file(each, w, h, [(s.units[0], s.units[1], len(each))], keys, late=[t + wait - k for k, t in enumerate(at)]),
                  [a for a, _ in asks], 5, 60, right)
    return check.bad != 0


if __name__ == "__main__":
    sys.exit(main())
