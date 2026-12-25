#!/usr/bin/env python3
# The H.264 decoder against ffmpeg's, on interlaced streams no encoder at
# hand would make.
#
#   h264_fields.py <h264_conf> <rounds> [<seed>]
#   h264_fields.py write <file> <seed>    one of them, raw or as an .mp4
#
# Each round writes a stream bit by bit: every frame is one picture, or two
# of a field each, or one of macroblock pairs, at random; its macroblocks are
# raw samples, a mean of what is beside them, or taken from other pictures
# with any vectors, references, partitions, direct prediction and weights.
# What they refer to is reordered now and then. There are no coefficients:
# those are the same in every kind of picture, and h264_matrix.py has them.
# The checksum of all frames has to be the one of ffmpeg's decoder, on one
# thread: on several it now and then reads how a field moved before it is
# there. Each stream is decoded by one thread and by several. Same seed, same
# streams.
import hashlib
import os
import random
import subprocess
import sys
import tempfile

from h264_odd import Bits, file

P, B, I = 0, 1, 2
FRAME, TOP, BOTTOM = 0, 1, 2
# what the two parts of a B macroblock of two are predicted from: 1 the first
# list, 2 the second, 3 both. Its number is 4 and up, one for each shape.
TWO = ((1, 1), (2, 2), (1, 2), (2, 1), (1, 3), (2, 3), (3, 1), (3, 2), (3, 3))
# and of a quarter: from where, and in how many parts
QUARTER = ((0, 0), (1, 1), (2, 1), (3, 1), (1, 2), (1, 2), (2, 2), (2, 2), (3, 2), (3, 2), (1, 4), (2, 4), (3, 4))


class Stream:
    def __init__(self, seed):
        r = self.r = random.Random("fields %d" % seed)
        self.w, self.h = r.randint(1, 5), 2 * r.randint(1, 3)
        self.pairs = r.random() < 0.5
        self.refs = r.randint(1, 4)
        self.count_kind = r.choice((0, 0, 0, 2))
        self.weighted, self.bipred = r.randint(0, 1), r.randint(0, 2)
        self.direct8 = 1
        self.top_first = r.randint(0, 1)
        self.held = []  # what may be referred to: frame numbers, the newest last
        self.lost = False  # some reference frame is no longer held
        self.units = [self.sequence(), self.picture_set()]
        self.frames = []  # for each frame its pictures, one or two: the kind, and the units
        self.shown = []  # when: a count
        self.idrs = 0

    def sequence(self):
        b = Bits().u(8, 77).u(8, 0).u(8, 40).ue(0).ue(4)
        b = b.ue(0).ue(4) if self.count_kind == 0 else b.ue(2)
        b.ue(self.refs).u(1, 0).ue(self.w - 1).ue(self.h // 2 - 1).u(1, 0).u(1, self.pairs).u(1, 1)
        # nothing cropped, and how far pictures are out of order
        return b.u(1, 0).u(1, 1).u(8, 0b00000000 >> 0).u(1, 1).u(1, 1).ue(0).ue(0).ue(10).ue(10).ue(2).ue(4).unit(3, 7)

    def picture_set(self):
        return (Bits().ue(0).ue(0).u(1, 0).u(1, 1).ue(0).ue(0).ue(0).u(1, self.weighted).u(2, self.bipred)
                .se(0).se(0).se(self.r.choice((0, -4, 5))).u(3, 0b100).unit(3, 8))

    # A picture: a whole frame, or one field of it.
    def picture(self, kind, part, number, count, ref, idr, first_field):
        r = self.r
        rows = self.h if part == FRAME else self.h // 2
        paired = self.pairs and part == FRAME
        # Direct prediction looks at the first picture of the second list. When
        # that may be the first field of the same frame it is left out: ffmpeg
        # then takes what it knows of the macroblock from the wrong picture.
        self.direct = not (kind == B and first_field is not None)
        # All slices of a picture others refer to have the same lists: ffmpeg
        # remembers one slice's, for temporal prediction.
        self.names = r.random() if ref else None
        total = self.w * rows
        usable = len(self.held) * (1 if part == FRAME else 2) + (first_field is not None)
        before = len(self.units)
        at = 0
        while at < total:
            step = 2 if paired else 1
            end = total if r.random() < 0.7 else min(total, at + step * r.randint(1, max(1, total // step)))
            self.slice(kind, part, number, count, ref, idr, usable, at, end, paired)
            at = end
        self.frames[-1].append((kind, self.units[before:]))

    def slice(self, kind, part, number, count, ref, idr, usable, at, end, paired):
        r = self.r
        b = Bits().ue(at // 2 if paired else at).ue(kind).ue(0).u(8, number % 256).u(1, part != FRAME)
        if part != FRAME:
            b.u(1, part == BOTTOM)
        if idr:
            b.ue(self.idrs % 2)
        if self.count_kind == 0:
            # the count of the top field, or of the one that this is
            second = 1 if self.top_first else -1
            b.u(8, (2 * count + (second if part == BOTTOM else 0)) % 256)
            if part == FRAME:
                b.se(second)
        active = [0, 0]
        names = random.Random(self.names or r.random())
        if kind == B:
            # In temporal prediction the first list has to have whatever that
            # picture referred to: every picture there is, that is.
            spatial = 1 if self.lost else names.randint(0, 1)
            b.u(1, spatial)
        if kind != I:
            active = [names.randint(1, usable) for _ in range(1 + (kind == B))]
            if kind == B and not spatial:
                active[0] = usable
            b.u(1, 1)
            for n in active:
                b.ue(n - 1)
            for l, n in enumerate(active):
                if kind == B and not spatial and l == 0:
                    b.u(1, 0)
                else:
                    self.reorder(b, names, part, number, n)
            if self.weighted and kind == P or self.bipred == 1 and kind == B:
                self.weights(b, active)
        if ref:
            b.u(2, 0) if idr else b.u(1, 0)
        b.se(r.randint(-10, 20))
        idc = r.choice((0, 0, 0, 1, 2))
        b.ue(idc)
        if idc != 1:
            b.se(r.randint(-6, 6)).se(r.randint(-6, 6))
        self.blocks(b, kind, active, at, end, paired)
        self.units.append(b.unit(2 if ref else 0, 5 if idr else 1))

    def reorder(self, b, r, part, number, n):
        """Name some of the pictures by how far they are behind."""
        if r.random() < 0.6 or not self.held:
            b.u(1, 0)
            return
        b.u(1, 1)
        numbers = [2 * k + 1 - s for k in self.held for s in (0, 1)] if part else [k for k in self.held]
        now = 2 * number + 1 if part else number
        for _ in range(r.randint(1, n)):
            to = r.choice(numbers)
            if to == now:
                continue
            b.ue(to > now).ue(abs(to - now) - 1)
            now = to
        b.ue(3)

    def weights(self, b, active):
        r = self.r
        shifts = r.randint(0, 6), r.randint(0, 6)
        b.ue(shifts[0]).ue(shifts[1])
        for n in active:
            for _ in range(n):
                for shift, comps in zip(shifts, (1, 2)):
                    said = r.randint(0, 1)
                    b.u(1, said)
                    for _ in range(comps * said):
                        b.se((1 << shift) + r.randint(-9, 9) * (1 << shift) // 16).se(r.randint(-20, 20))

    def blocks(self, b, kind, active, at, end, paired):
        r = self.r
        run, skipped, field = 0, False, 0
        raw = {}  # which are samples as they are
        still = r.random() < 0.3
        for k in range(at, end):
            low = paired and (k - at) % 2 == 1
            if paired and not low:
                field, said = r.randint(0, 1), False
            skip = kind != I and self.direct | (kind == P) and r.random() < (0.7 if still else 0.25)
            if skip:
                run += 1
                skipped = True
                continue
            if kind != I:
                b.ue(run)
                run = 0
            if paired and (not low or not said):
                b.u(1, field)
                said = True
            intra = kind == I or r.random() < 0.15
            if intra:
                b_kind = {I: 0, P: 5, B: 23}[kind]
                if paired or kind == I and r.random() < 0.6 or r.random() < 0.3:
                    b.ue(b_kind + 25)
                    self.samples(b)
                    raw[k] = True
                else:
                    self.mean(b, b_kind, raw, k, at)
            elif kind == P:
                self.moved_p(b, active[0] << (paired and field))
            else:
                self.moved_b(b, [n << (paired and field) for n in active])
            skipped = False
        if run:
            b.ue(run)

    def samples(self, b):
        """Raw samples: a slope with some noise, so that vectors show."""
        r = self.r
        n = sum(len(x) for x in b.s)
        b.s = ["".join(b.s)]
        b.u(-n % 8, 0)
        for side, times in ((16, 1), (8, 2)):
            for _ in range(times):
                a, dx, dy, noise = r.randint(20, 235), r.randint(-9, 9), r.randint(-9, 9), r.choice((0, 3, 30))
                b.s.append("".join(format(min(255, max(1, a + dx * x + dy * y + r.randint(-noise, noise))), "08b")
                                   for y in range(side) for x in range(side)))

    def mean(self, b, first, raw, k, at):
        """The mean of what is beside it, and no coefficients. How that is
        said depends on whether raw samples lie beside it."""
        left, top = k % self.w > 0 and k - 1 >= at, k - self.w >= at
        beside = [16 * (n in raw) for n, there in ((k - 1, left), (k - self.w, top)) if there]
        many = (sum(beside) + 1) // 2 if len(beside) == 2 else sum(beside)
        b.ue(first + 3).ue(0).se(self.r.randint(-3, 3))
        b.u(6, 3) if many >= 8 else b.u(1, 1)

    def ref(self, b, n):
        k = self.r.randint(0, n - 1)
        if n == 2:
            b.u(1, 1 - k)
        elif n > 2:
            b.ue(k)

    def vector(self, b):
        r = self.r
        far = r.choice((0, 2, 9, 40))
        b.se(r.randint(-far, far)).se(r.randint(-far, far))

    def moved_p(self, b, n):
        r = self.r
        shape = r.randint(0, 3)
        b.ue(shape)
        if shape < 3:
            parts = 1 + (shape > 0)
            for _ in range(parts):
                self.ref(b, n)
            for _ in range(parts):
                self.vector(b)
        else:
            quarters = [r.randint(0, 3) for _ in range(4)]
            for q in quarters:
                b.ue(q)
            for _ in quarters:
                self.ref(b, n)
            for q in quarters:
                for _ in range((1, 2, 2, 4)[q]):
                    self.vector(b)
        b.ue(0)

    def moved_b(self, b, active):
        r = self.r
        how = r.randint(0 if self.direct else 1, 22)
        b.ue(how)
        if how == 0:
            b.ue(0)
            return
        if how == 22:
            quarters = [r.randint(0 if self.direct else 1, 12) for _ in range(4)]
            for q in quarters:
                b.ue(q)
            parts = [QUARTER[q] for q in quarters]
        else:
            parts = [(how, 1)] if how < 4 else [(x, 1) for x in TWO[(how - 4) // 2]]
        for l in (1, 2):
            for of, _ in parts:
                if of & l:
                    self.ref(b, active[l - 1])
        for l in (1, 2):
            for of, many in parts:
                for _ in range(many if of & l else 0):
                    self.vector(b)
        b.ue(0)

    # A frame, in one picture or in two.
    def frame(self, kind, number, count, ref, idr):
        r = self.r
        self.frames.append([])
        self.shown.append(count)
        self.idrs += idr
        if r.random() < 0.4:
            self.picture(kind, FRAME, number, count, ref, idr, None)
        else:
            order = (TOP, BOTTOM) if self.top_first else (BOTTOM, TOP)
            self.picture(kind, order[0], number, count, ref, idr, None)
            other = r.choice((kind, P)) if kind == I else kind
            if idr and other == I:
                other = r.choice((I, P))
            if ref:
                # the first field has taken a place already
                self.held = ([] if idr else self.held)[-self.refs:]
                if len(self.held) == self.refs:
                    self.held.pop(0)
                    self.lost = True
            self.picture(other, order[1], number, count, ref, False, number if ref else None)
        if ref:
            self.held = ([] if idr else self.held) + [number]
            if len(self.held) > self.refs:
                self.held.pop(0)
                self.lost = True

    def scenes(self, many, each):
        """So many scenes of so many frames, in the order they are shown.
        Each begins with a key picture."""
        for _ in range(many):
            self.held, self.lost = [], False
            for k in range(each):
                self.frame(P if k else I, k, k, True, k == 0)
        self.shown = list(range(many * each))

    def write(self, frames):
        r = self.r
        number, shown = 0, 0
        self.frame(I, 0, 0, True, True)
        while shown < frames - 1:
            between = 0 if self.count_kind else r.randint(0, 2)
            number += 1
            self.frame(r.choice((P, P, P, B if self.count_kind == 0 else P, I)), number, shown + between + 1, True, False)
            for k in range(between):
                self.frame(B, number + 1, shown + 1 + k, False, False)
            shown += between + 1
            if self.count_kind and r.random() < 0.3:
                self.frame(P, number + 1, shown + 1, False, False)
                shown += 1
        return b"".join(b"\0\0\0\1" + u for u in self.units)


def main():
    if sys.argv[1] == "write":
        s = Stream(int(sys.argv[3]))
        data = s.write(12)
        if sys.argv[2].endswith(".mp4"):
            packets = [[u for _, units in f for u in units] for f in s.frames]
            data = file(packets, 16 * s.w, 16 * s.h, [(s.units[0], s.units[1], len(packets))], tick=2, scale=50,
                        late=[2 * (at + 2 - k) for k, at in enumerate(s.shown)])
        with open(sys.argv[2], "wb") as f:
            f.write(data)
        return 0
    tool, rounds = sys.argv[1], int(sys.argv[2])
    seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    bad = 0
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "s.264")
        for k in range(rounds):
            r = random.Random("%d %d" % (seed, k))
            s = Stream(seed * 1000003 + k)
            with open(path, "wb") as f:
                f.write(s.write(r.randint(2, 14)))
            ff = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1", "-cpuflags", "0", "-i", path, "-fps_mode", "passthrough",
                                 "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"], capture_output=True)
            want = "%d %s" % (len(ff.stdout) // (s.w * s.h * 384), hashlib.md5(ff.stdout).hexdigest())
            for threads in (1, r.randint(2, 9)):
                us = subprocess.run([tool, path, "-", str(threads)], capture_output=True, text=True)
                got = " ".join(us.stdout.split()[:2])
                if got != want or us.stderr or ff.stderr:
                    bad += 1
                    keep = "h264_fields_%d_%d.264" % (seed, k)
                    with open(path, "rb") as a, open(keep, "wb") as b:
                        b.write(a.read())
                    print("DIFF %d %dx%d, %d threads: %s %s, ffmpeg %s %s (%s)" % (
                        k, 16 * s.w, 16 * s.h, threads, got, us.stderr.strip()[:200], want, ff.stderr.decode().strip()[:200], keep))
                    break
    print("%d of %d interlaced streams made by hand decode as ffmpeg decodes them" % (rounds - bad, rounds))
    return bad != 0


if __name__ == "__main__":
    sys.exit(main())
