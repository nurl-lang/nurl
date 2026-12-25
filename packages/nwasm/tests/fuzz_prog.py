#!/usr/bin/env python3
"""Differential fuzz for nwasm with structured programs.

  tests/fuzz_prog.py <nwasm-binary> [--n 400] [--seed 1] [--jobs 4] [--keep DIR]

tests/fuzz_diff.sh feeds random bytes to `wasm-tools smith`: any instruction,
little structure. This one writes the code compilers write, and more of it
than there are registers: functions that call each other with values waiting
on the operand stack, nested counted loops over many live locals, loop
counters compared against spilled bounds, selects, br_table, branches that
carry values, bulk memory, indirect calls, byte orders put together by hand,
128-bit vectors of every instruction. Every module exports `run`, which folds
each function's results, the globals and the memory into one i64; that number
must be the same on tier 8, tier 8 without AVX-512 and without BMI2, tier 7,
tier 7 with bounds checks, the interpreter and wasmtime (a trap must be the
same trap everywhere).

Needs wasm-tools and wasmtime on PATH.
"""
import argparse
import os
import random
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

INTS = ("i32", "i64")
FLOATS = ("f32", "f64")
BITS = {"i32": 32, "i64": 64}
EDGE = {
    32: [0, 1, 2, 3, 7, 8, 10, 31, 32, 33, 63, 127, 128, 255, 256, 65535, 65536,
         0x7FFFFFFF, -1, -2, -8, -128, -129, -65536, -0x80000000],
    64: [0, 1, 2, 3, 7, 8, 10, 31, 32, 63, 64, 255, 65535, 0x7FFFFFFF, 0x80000000,
         0xFFFFFFFF, 0x100000000, 0x7FFFFFFFFFFFFFFF, -1, -2, -128, -0x80000000,
         -0x80000001, -0x8000000000000000],
}
FEDGE = ["0", "-0", "1", "-1", "0.5", "1.5", "2.5", "-3.75", "1e10", "-1e10", "3.4e37",
         "inf", "-inf", "1e-30", "255", "4294967296"]
VINT = ("i8x16", "i16x8", "i32x4", "i64x2")
VBIN = [f"{v}.{o}" for v, w in zip(VINT, (8, 16, 32, 64))
        for o in ["add", "sub"] + ["eq", "ne", "lt_s", "gt_s", "le_s", "ge_s"]
        + (["mul"] if w > 8 else []) + (["min_s", "min_u", "max_s", "max_u", "lt_u", "gt_u", "le_u", "ge_u"] if w < 64 else [])
        + (["add_sat_s", "add_sat_u", "sub_sat_s", "sub_sat_u", "avgr_u"] if w < 32 else [])] \
    + [f"{a}.extmul_{h}_{b}_{s}" for a, b in (("i16x8", "i8x16"), ("i32x4", "i16x8"), ("i64x2", "i32x4"))
       for h in ("low", "high") for s in "su"] \
    + [f"{a}.narrow_{b}_{s}" for a, b in (("i8x16", "i16x8"), ("i16x8", "i32x4")) for s in "su"] \
    + ["i16x8.q15mulr_sat_s", "i32x4.dot_i16x8_s", "i8x16.swizzle"] + ["v128." + o for o in ("and", "andnot", "or", "xor")] * 3
VUN = [f"{v}.{o}" for v in VINT for o in ("abs", "neg")] \
    + [f"{a}.extend_{h}_{b}_{s}" for a, b in (("i16x8", "i8x16"), ("i32x4", "i16x8"), ("i64x2", "i32x4"))
       for h in ("low", "high") for s in "su"] \
    + [f"{a}.extadd_pairwise_{b}_{s}" for a, b in (("i16x8", "i8x16"), ("i32x4", "i16x8")) for s in "su"] \
    + ["i8x16.popcnt", "v128.not"]
# float lanes: a result that can be a NaN is made one with the engine's choices taken out
VFBIN = [f"{v}.{o}" for v in ("f32x4", "f64x2") for o in ("add", "sub", "mul", "div", "min", "max", "pmin", "pmax")]
VFUN = [f"{v}.{o}" for v in ("f32x4", "f64x2") for o in ("sqrt", "ceil", "floor", "trunc", "nearest", "abs", "neg")] \
    + ["f32x4.demote_f64x2_zero", "f64x2.promote_low_f32x4"]
VFCMP = [f"{v}.{o}" for v in ("f32x4", "f64x2") for o in ("eq", "ne", "lt", "gt", "le", "ge")]
VCVT = ["f32x4.convert_i32x4_s", "f32x4.convert_i32x4_u", "f64x2.convert_low_i32x4_s", "f64x2.convert_low_i32x4_u"]
VTRUNC = ["i32x4.trunc_sat_f32x4_s", "i32x4.trunc_sat_f32x4_u", "i32x4.trunc_sat_f64x2_s_zero", "i32x4.trunc_sat_f64x2_u_zero"]
VLOAD = [("load", 16)] + [(f"load{a}x{b}_{s}", 8) for a, b in ((8, 8), (16, 4), (32, 2)) for s in "su"] \
    + [(f"load{w}_splat", w // 8) for w in (8, 16, 32, 64)] + [("load32_zero", 4), ("load64_zero", 8)]
# shuffles compilers make: interleaves, one 32-bit lane order, a slide
SHUF = [[k // 2 + (16 if k & 1 else 0) + h for k in range(16)] for h in (0, 8)] \
    + [[(k // w // 2) * w + k % w + (16 if k // w & 1 else 0) + h for k in range(16)] for w in (2, 4, 8) for h in (0, 8)]
CMPS = ("eq", "ne", "lt_s", "lt_u", "gt_s", "gt_u", "le_s", "le_u", "ge_s", "ge_u")
PAGE = 65536


class Func:
    def __init__(self, idx, params, results):
        self.idx, self.params, self.results = idx, params, results
        self.locals = []
        self.cost = 0
        self.rec = False    # calls itself while its first parameter, an i32, is above 0


# The two bodies toolchains link for a 64×64→128 product, byte for byte what
# nwasm recognises (interp.nu, __m3_crt and __m3_rust).
MULTI3 = (
    (
     "(local i64) local.get 0 local.get 4 local.get 1 i64.mul local.get 2 local.get 3 i64.mul "
     "i64.add local.get 3 i64.const 32 i64.shr_u local.tee 2 local.get 1 i64.const 32 "
     "i64.shr_u local.tee 4 i64.mul i64.add local.get 3 i64.const 4294967295 i64.and local.tee "
     "3 local.get 1 i64.const 4294967295 i64.and local.tee 1 i64.mul local.tee 5 i64.const 32 "
     "i64.shr_u local.get 3 local.get 4 i64.mul i64.add local.tee 3 i64.const 32 i64.shr_u "
     "i64.add local.get 3 i64.const 4294967295 i64.and local.get 2 local.get 1 i64.mul i64.add "
     "local.tee 1 i64.const 32 i64.shr_u i64.add i64.store offset=8 local.get 0 local.get 1 "
     "i64.const 32 i64.shl local.get 5 i64.const 4294967295 i64.and i64.or i64.store"
    ),
    (
     "(local i64 i64 i64 i64 i64 i64) local.get 0 local.get 3 i64.const 4294967295 i64.and "
     "local.tee 5 local.get 1 i64.const 4294967295 i64.and local.tee 6 i64.mul local.tee 7 "
     "local.get 3 i64.const 32 i64.shr_u local.tee 8 local.get 6 i64.mul local.tee 6 local.get "
     "5 local.get 1 i64.const 32 i64.shr_u local.tee 9 i64.mul i64.add local.tee 5 i64.const "
     "32 i64.shl i64.add local.tee 10 i64.store local.get 0 local.get 8 local.get 9 i64.mul "
     "local.get 5 local.get 6 i64.lt_u i64.extend_i32_u i64.const 32 i64.shl local.get 5 "
     "i64.const 32 i64.shr_u i64.or i64.add local.get 10 local.get 7 i64.lt_u i64.extend_i32_u "
     "i64.add local.get 4 local.get 1 i64.mul local.get 3 local.get 2 i64.mul i64.add i64.add "
     "i64.store offset=8"
    ),
)


class Gen:
    """One module. Statements are lists of WAT lines; cost is an upper bound
    on the instructions executed, so loops and calls cannot blow up."""

    def __init__(self, seed):
        self.r = random.Random(seed)
        self.funcs = []
        self.out = []
        self.nglob = self.r.randint(1, 4)
        self.gty = [self.r.choice(INTS) for _ in range(self.nglob)]
        self.fp = self.r.random() < 0.45          # floats in this module at all
        self.vec = self.r.random() < 0.4          # vectors
        self.types = INTS + (FLOATS if self.fp else ()) + (("v128",) * self.r.randint(1, 4) if self.vec else ())
        if self.vec and self.r.random() < 0.5:
            self.gty[0] = "v128"
        self.calls = self.r.random() < 0.85
        self.risky = self.r.random() < 0.12       # may trap: unmasked divisors, addresses, conversions
        self.wides = self.r.random() < 0.3        # 128-bit products
        self.copies = self.r.random() < 0.25      # loops that copy a byte a turn
        self.bytes = self.r.random() < 0.3        # byte orders put together by hand
        self.budget = 400_000
        self.q = random.Random(seed ^ 0xC01D)     # what the cold calls draw from
        self.cold = False

    # ── expressions ─────────────────────────────────────────────
    def const(self, t):
        r = self.r
        if t in INTS:
            b = BITS[t]
            if r.random() < 0.7:
                v = r.choice(EDGE[b])
            else:
                v = r.getrandbits(b) - (1 << (b - 1))
            return [f"{t}.const {v}"]
        if t == "v128":
            k = r.random()
            if k < 0.15:
                return ["v128.const i32x4 " + " ".join([r.choice(("0", "-1"))] * 4)]
            if k < 0.35:
                v = r.choice(("f32x4", "f64x2"))
                return [f"v128.const {v} " + " ".join(r.choice(FEDGE) for _ in range(int(v[-1])))]
            w = r.choice((8, 16, 32, 64))
            pool = [x for x in EDGE.get(w, EDGE[32]) if -(1 << (w - 1)) <= x < 1 << w] + [r.getrandbits(w) for _ in range(4)]
            n = 128 // w
            lanes = [r.choice(pool)] * n if k < 0.5 else [r.choice(pool) for _ in range(n)]
            return [f"v128.const i{w}x{n} " + " ".join(map(str, lanes))]
        return [f"{t}.const {r.choice(FEDGE)}"]

    def leaf(self, t):
        r = self.r
        mine = [k for k, x in enumerate(self.f.locals) if x == t]
        if mine and r.random() < 0.85:
            return [f"local.get {r.choice(mine)}"]
        gs = [k for k, x in enumerate(self.gty) if x == t]
        if gs and r.random() < 0.3:
            return [f"global.get {r.choice(gs)}"]
        return self.const(t)

    def addr(self, d):
        mask = self.r.choice([0xFF8, 0xFFF, 0x7FF0, 0x3C])
        if self.risky and self.r.random() < 0.05:
            return self.expr("i32", d - 1) + [f"i32.const {0x1FFFF}", "i32.and"]
        a = self.expr("i32", d - 1) + [f"i32.const {mask}", "i32.and"]
        if self.r.random() < 0.3:    # base + index, as an array access has it
            a += self.expr("i32", 0) + ["i32.const 1020", "i32.and", "i32.add"]
        return a

    def off(self):
        return self.r.choice(["", "", " offset=8", " offset=16", " offset=1", f" offset={self.r.randrange(4096)}"])

    def cond(self, d):
        r = self.r
        k = r.random()
        ints = [(q, x) for q, x in enumerate(self.f.locals) if x in INTS and q not in self.busy]
        if k < 0.15 and ints:
            # x = a + b, compared as it is made: the sum's web may start where the
            # compared value's ends (and sometimes the sum is compared with itself)
            q, t = r.choice(ints)
            rhs = [f"local.get {q}"] if r.random() < 0.1 else self.leaf(t)
            y = self.const(t) if r.random() < 0.5 else self.leaf(t)
            return self.leaf(t) + y + [f"{t}.add", f"local.tee {q}"] + rhs + [f"{t}.{r.choice(CMPS)}"]
        if k < 0.25 and ints:
            t = r.choice(ints)[1]    # a sum only this compare reads
            y = self.const(t) if r.random() < 0.3 else self.leaf(t)
            return self.leaf(t) + y + [f"{t}.add"] + self.leaf(t) + [f"{t}.{r.choice(CMPS)}"]
        if k < 0.6:
            t = r.choice(self.types)
            a, b = self.expr(t, d - 1), self.expr(t, d - 1)
            if t == "v128":
                return self.scalar_of("i32", d)
            op = r.choice(CMPS) if t in INTS else r.choice(("eq", "ne", "lt", "gt", "le", "ge"))
            return a + b + [f"{t}.{op}"]
        t = r.choice(INTS)
        if k < 0.7:
            return self.expr(t, d - 1) + [f"{t}.eqz"]
        if k < 0.8:
            return self.expr(t, d - 1) + [f"{t}.eqz", "i32.eqz"]
        if k < 0.9:
            return self.expr("i32", d - 1) + [f"i32.const {1 << r.randrange(31)}", "i32.and"]
        return self.expr("i32", d - 1)

    def call(self, want, d):
        """A call whose one result has type `want`, or None."""
        r = self.r
        if not self.calls:
            return None
        room = self.budget // max(1, self.mult)
        c = [g for g in self.funcs if g.results == [want] and g.cost < room - self.f.cost // max(1, self.mult)]
        if not c:
            return None
        g = r.choice(c)
        self.charge(g.cost + 4)
        a = []
        for k, t in enumerate(g.params):
            a += self.expr(t, d - 1) + (["i32.const 3", "i32.and"] if g.rec and k == 0 else [])
        if r.random() < 0.2:
            # the index in a register half of the time; in a risky program now
            # and then an entry of another type, a null one or none at all
            k = r.randrange(10) if self.risky and r.random() < 0.1 else g.idx
            i = [f"i32.const {k}"]
            if r.random() < 0.5:
                i = self.expr("i32", 1) + ["i32.const 0", "i32.and"] + i + ["i32.or"]
            return a + i + [f"call_indirect (type $t{g.idx})"]
        return a + [f"call $f{g.idx}"]

    def charge(self, n):
        self.f.cost += n * self.mult

    def expr(self, t, d):
        r = self.r
        self.charge(1)
        if d <= 0 or r.random() < 0.15:
            return self.leaf(t)
        k = r.random()
        if k < 0.14:
            c = self.call(t, d)
            if c:
                return c
        if k < 0.24:
            return self.expr(t, d - 1) + self.expr(t, d - 1) + self.cond(d - 1) + ["select"]
        if k < 0.28:
            return self.cond(d - 1) + [f"if (result {t})"] + self.expr(t, d - 1) + ["else"] + self.expr(t, d - 1) + ["end"]
        if r.random() < 0.06:
            return self.carried(t, d)
        if t == "v128":
            return self.vexpr(d)
        if self.vec and k > 0.28 and r.random() < 0.18:
            return self.scalar_of(t, d)
        if t in FLOATS:
            return self.fexpr(t, d, k)
        if self.bytes and r.random() < 0.12:
            c = self.byteorder(t, d)
            if c:
                return c
        b = BITS[t]
        if k < 0.40:
            ld = r.choice(["load", "load8_u", "load8_s", "load16_u", "load16_s"] + (["load32_u", "load32_s"] if b == 64 else []))
            return self.addr(d) + [f"{t}.{ld}{self.off()}"]
        if k < 0.46:
            o = "i64" if t == "i32" else "i32"
            cv = ["i32.wrap_i64"] if t == "i32" else [r.choice(["i64.extend_i32_s", "i64.extend_i32_u"])]
            return self.expr(o, d - 1) + cv
        if k < 0.50:
            op = r.choice(["clz", "ctz", "popcnt", "extend8_s", "extend16_s"] + (["extend32_s"] if b == 64 else []))
            return self.expr(t, d - 1) + [f"{t}.{op}"]
        if k < 0.54:
            if t == "i32":
                return self.cond(d - 1)
            if self.fp:
                f = r.choice(FLOATS)
                sat = "" if self.risky and r.random() < 0.3 else "_sat"
                return self.expr(f, d - 1) + [f"i64.trunc{sat}_{f}_{r.choice('su')}"]
        if k < 0.60:
            op = r.choice(["div_s", "div_u", "rem_s", "rem_u"])
            if r.random() < 0.6:
                kq = r.choice([x for x in EDGE[b] if x not in (0, -1)])
                return self.expr(t, d - 1) + [f"{t}.const {kq}", f"{t}.{op}"]
            if self.risky and r.random() < 0.2:
                return self.expr(t, d - 1) + self.expr(t, d - 1) + [f"{t}.{op}"]
            return self.expr(t, d - 1) + self.expr(t, d - 1) + [f"{t}.const 1", f"{t}.or", f"{t}.const {(1 << (b - 1)) - 1}", f"{t}.and", f"{t}.{op}"]
        op = r.choice(["add"] * 5 + ["sub"] * 2 + ["mul"] * 3 + ["and", "or", "xor"] * 2 + ["shl", "shr_s", "shr_u", "rotl", "rotr"])
        x = self.expr(t, d - 1)
        y = self.const(t) if r.random() < 0.4 else self.expr(t, d - 1)
        return x + y + [f"{t}.{op}"]

    def carried(self, t, d):
        """A block's value that a branch takes out of it, past what else is
        on the stack: the moves of a br, a br_if or a br_table."""
        r = self.r
        lab = f"$b{self.nlab}"
        self.nlab += 1
        under = [self.expr(r.choice(self.types), r.randint(0, 1)) for _ in range(r.randint(0, 3))]
        out = [f"block {lab} (result {t})"] + [x for u in under for x in u] + self.expr(t, d - 1)
        k = r.random()
        self.charge(6)
        if k < 0.4:
            return out + [f"br {lab}", "end"]
        if k < 0.55:
            return out + self.expr("i32", d - 1) + [f"br_table {lab} {lab}", "end"]
        return out + self.cond(d - 1) + [f"br_if {lab}"] + ["drop"] * (len(under) + 1) + self.expr(t, d - 1) + ["end"]

    def byteorder(self, t, d):
        """The bytes of one value, or nearly, put together in another order:
        reversed most of the time, by any tree of shifts, rotates and masks."""
        r = self.r
        st = r.choice(INTS)                       # the source's type
        ks = [k for k, x in enumerate(self.f.locals) if x == st and k not in self.busy]
        ts = [k for k, x in enumerate(self.f.locals) if x == t and k not in self.busy]
        if not ks:
            return None
        k = r.choice(ks)
        w, sw = BITS[t] // 8, BITS[st] // 8
        top = r.choice((min(w, sw) - 1,) * 4 + (sw - 1, 1, r.randrange(1, sw)))
        order = [top - i if i <= top else None for i in range(w)]
        j = r.random()
        if j < 0.15:
            order[r.randrange(w)] = r.choice([None] + list(range(sw)))
        elif j < 0.2:
            order = [r.choice([None] + list(range(sw))) for _ in range(w)]
        pieces = {}                               # by how far a byte moves
        for i, b in enumerate(order):
            if b is not None:
                pieces.setdefault((b - i, r.randrange(3) if r.random() < 0.3 else 0), []).append(i)
        if not pieces:
            return None
        ct = "i64" if "i64" in (t, st) else "i32"  # what it is computed in
        cw = BITS[ct] // 8
        x = [f"local.get {k}"]
        if ct != st:
            x += [r.choice(("i64.extend_i32_u", "i64.extend_i32_s"))]
        pre = self.expr(st, d - 1) + [f"local.set {k}"] if r.random() < 0.5 else []
        if r.random() < 0.15 and len(ks) > 1:     # the source moves while it is read
            k2 = r.choice(ks)
            pre += [f"local.get {k}", f"local.set {k2}"]
            x[0] = f"local.get {k2}"
        out = []
        for (by, _), to in r.sample(sorted(pieces.items()), len(pieces)):
            mask = sum(255 << 8 * i for i in to)
            sh, n = ("shr_u" if by > 0 else "shl"), abs(by) * 8
            src = sum(255 << 8 * (i + by) for i in to)
            if r.random() < 0.15:
                sh, n = r.choice((("rotr", by * 8 % (8 * cw)), ("rotl", -by * 8 % (8 * cw))))
            signed = lambda m: m - (1 << 8 * cw) if m >> (8 * cw - 1) else m
            move = [f"{ct}.const {n}", f"{ct}.{sh}"] if n or r.random() < 0.1 else []
            lost = (1 << 8 * cw) - 1 & (((1 << 8 * cw) - 1) << n if sh == "shl" else ((1 << 8 * cw) - 1) >> n)
            c = list(x)
            if mask == lost and sh in ("shl", "shr_u"):
                c += move                         # what the shift drops needs no mask
            elif r.random() < 0.5:
                c += [f"{ct}.const {signed(src)}", f"{ct}.and"] + move
            else:
                c += move + [f"{ct}.const {signed(mask)}", f"{ct}.and"]
            out.append(c)
        while len(out) > 1:                       # any tree
            a = out.pop(r.randrange(len(out)))
            q = r.randrange(len(out))
            c = a + out[q] + [f"{ct}.{r.choice(('or', 'or', 'or', 'xor', 'add'))}"]
            if ts and ct == t and r.random() < 0.15:
                c.append(f"local.tee {r.choice(ts)}")
            if r.random() < 0.03:                 # another value from here on
                c += [f"local.get {k}", f"{st}.const 1", f"{st}.add", f"local.set {k}"]
            out[q] = c
        self.charge(8 * w)
        c = pre + out[0]
        if ct != t:
            c.append("i32.wrap_i64")
        return c

    def fexpr(self, t, d, k):
        r = self.r
        if k < 0.38:
            return self.addr(d) + [f"{t}.load{self.off()}"] + self.canon(t)
        if k < 0.46:
            i = r.choice(INTS)
            return self.expr(i, d - 1) + [f"{t}.convert_{i}_{r.choice('su')}"]
        if k < 0.50:
            o = "f32" if t == "f64" else "f64"
            return self.expr(o, d - 1) + ["f64.promote_f32" if t == "f64" else "f32.demote_f64"]
        if k < 0.60:
            return self.expr(t, d - 1) + [f"{t}.{r.choice(['sqrt', 'abs', 'neg', 'ceil', 'floor', 'trunc', 'nearest'])}"]
        op = r.choice(["add", "sub", "mul"] * 3 + ["div", "min", "max"])
        return self.expr(t, d - 1) + self.expr(t, d - 1) + [f"{t}.{op}"]

    def scalar_of(self, t, d):
        """A scalar out of a vector."""
        r = self.r
        self.charge(3)
        x = self.expr("v128", d - 1)
        if t in FLOATS:
            v = "f32x4" if t == "f32" else "f64x2"
            return x + [f"{v}.extract_lane {r.randrange(int(v[-1]))}"] + self.canon(t)
        if t == "i64":
            return x + [f"i64x2.extract_lane {r.randrange(2)}"]
        if r.random() < 0.4:
            return x + [r.choice(["v128.any_true"] + [f"{v}.{o}" for v in VINT for o in ("all_true", "bitmask")])]
        v, n, s = r.choice((("i8x16", 16, "_s"), ("i8x16", 16, "_u"), ("i16x8", 8, "_s"), ("i16x8", 8, "_u"), ("i32x4", 4, "")))
        return x + [f"{v}.extract_lane{s} {r.randrange(n)}"]

    def vcanon(self, lanes):
        # a NaN lane becomes 0: x & (x == x)
        return ["local.tee $cv", "local.get $cv", "local.get $cv", f"{lanes}.eq", "v128.and"]

    def vexpr(self, d):
        r = self.r
        k = r.random()
        self.charge(3)
        if k < 0.34:
            return self.expr("v128", d - 1) + self.expr("v128", d - 1) + [r.choice(VBIN)]
        if k < 0.42:
            return self.expr("v128", d - 1) + [r.choice(VUN)]
        if k < 0.52:
            v = r.choice(VINT)
            n = self.expr("i32", d - 1) if r.random() < 0.5 else [f"i32.const {r.choice((0, 1, 3, 7, 8, 15, 16, 31, 33, 63, 64, 100, -1))}"]
            return self.expr("v128", d - 1) + n + [f"{v}.{r.choice(('shl', 'shr_s', 'shr_u'))}"]
        if k < 0.62:
            a, b = self.expr("v128", d - 1), self.expr("v128", d - 1)
            j = r.random()
            if j < 0.35:
                q = r.choice(SHUF)
                q = [x ^ 16 for x in q] if r.random() < 0.3 else q
            elif j < 0.5:
                z = r.randrange(16)
                q = [z + x for x in range(16)]
            elif j < 0.8:
                w = r.choice((2, 4, 4, 8))
                top = r.choice((16 // w, 32 // w))
                q = [x * w + y for x in (r.randrange(top) for _ in range(16 // w)) for y in range(w)]
            else:
                q = [r.randrange(32) for _ in range(16)]
            return a + b + ["i8x16.shuffle " + " ".join(map(str, q))]
        if k < 0.66:
            return self.expr("v128", d - 1) + self.expr("v128", d - 1) + self.expr("v128", d - 1) + ["v128.bitselect"]
        if k < 0.72:
            v, t = r.choice((("i8x16", "i32"), ("i16x8", "i32"), ("i32x4", "i32"), ("i64x2", "i64"), ("f32x4", "f32"), ("f64x2", "f64")))
            return self.expr(t, d - 1) + (self.canon(t) if t in FLOATS else []) + [f"{v}.splat"]
        if k < 0.77:
            v, t = r.choice((("i8x16", "i32"), ("i16x8", "i32"), ("i32x4", "i32"), ("i64x2", "i64"), ("f32x4", "f32"), ("f64x2", "f64")))
            return self.expr("v128", d - 1) + self.expr(t, d - 1) + (self.canon(t) if t in FLOATS else []) \
                + [f"{v}.replace_lane {r.randrange(int(v.split('x')[1]))}"]
        if k < 0.87:
            if r.random() < 0.25:
                w = r.choice((8, 16, 32, 64))
                return self.addr(d) + self.expr("v128", d - 1) + [f"v128.load{w}_lane{self.off()} {r.randrange(128 // w)}"]
            return self.addr(d) + [f"v128.{r.choice(VLOAD)[0]}{self.off()}"]
        j = r.random()
        if j < 0.45:
            o = r.choice(VFBIN)
            return self.expr("v128", d - 1) + self.expr("v128", d - 1) + [o] + self.vcanon(o[:5])
        if j < 0.65:
            o = r.choice(VFUN)
            return self.expr("v128", d - 1) + [o] + self.vcanon(o[:5])
        if j < 0.8:
            return self.expr("v128", d - 1) + self.expr("v128", d - 1) + [r.choice(VFCMP)]
        return self.expr("v128", d - 1) + [r.choice(VCVT + VTRUNC)]

    def canon(self, t):
        # a NaN's sign and payload are the engine's choice: make it one
        return [f"call $canon_{t}"]

    # ── statements ──────────────────────────────────────────────
    def assign(self, d):
        r = self.r
        free = [k for k in range(len(self.f.locals)) if k not in self.busy]
        if not free:
            return []
        k = r.choice(free)
        return self.expr(self.f.locals[k], d) + [f"local.set {k}"]

    def shuffle(self):
        """Rotate a few locals of one type: a parallel copy in disguise."""
        r = self.r
        t = r.choice(self.types)
        ks = [k for k, x in enumerate(self.f.locals) if x == t and k not in self.busy]
        r.shuffle(ks)
        ks = ks[: r.randint(2, 8)]
        if len(ks) < 2:
            return []
        self.charge(2 * len(ks))
        if r.random() < 0.5:
            return [f"local.get {k}" for k in ks] + [f"local.set {k}" for k in ks]
        out = []
        for a, b in zip(ks, ks[1:]):
            out += [f"local.get {b}", f"local.set {a}"]
        return out

    def store(self, d):
        r = self.r
        t = r.choice(self.types)
        if t in FLOATS:
            return self.addr(d) + self.expr(t, d) + self.canon(t) + [f"{t}.store{self.off()}"]
        if t == "v128":
            w = r.choice((8, 16, 32, 64, 128, 128, 128, 128))
            op = f"store{self.off()}" if w == 128 else f"store{w}_lane{self.off()} {r.randrange(128 // w)}"
            return self.addr(d) + self.expr(t, d) + [f"v128.{op}"]
        st = r.choice(["store", "store", "store8", "store16"] + (["store32"] if t == "i64" else []))
        return self.addr(d) + self.expr(t, d) + [f"{t}.{st}{self.off()}"]

    def loop(self, depth):
        r = self.r
        cs = [k for k, x in enumerate(self.f.locals) if x in INTS and k not in self.busy]
        if len(cs) < 3 or self.mult > 4000:
            return self.assign(2)
        c = r.choice(cs)
        t = self.f.locals[c]
        n = r.randint(1, 9)
        step = r.choice([1, 1, 1, 2, 4, 8])
        self.busy.add(c)
        held = {c}
        # the bound: a constant, or a local that is as long-lived as the loop
        bs = [k for k in cs if k != c and self.f.locals[k] == t]
        head = [f"{t}.const 0", f"local.set {c}"]
        if bs and r.random() < 0.6:
            b = r.choice(bs)
            self.busy.add(b)
            held.add(b)
            head += [f"{t}.const {n * step}", f"local.set {b}"]
            bound = [f"local.get {b}"]
        else:
            bound = [f"{t}.const {n * step}"]
        # counted down to zero, and often read between its start and the loop
        down = r.random() < 0.25
        if down:
            head = [f"{t}.const {n * step}", f"local.set {c}"] + self.block(r.randint(0, 2), depth + 1)
        old = self.mult
        self.mult *= n
        self.charge(6)
        lab = f"$l{self.nlab}"
        ex = f"$x{self.nlab}"
        self.nlab += 1
        self.brk.append((ex, self.mult))
        body = self.block(r.randint(1, 5), depth + 1)
        self.brk.pop()
        inc = [f"local.get {c}", f"{t}.const {step}", f"{t}.add"]
        form = r.random()
        if down:
            zero = r.choice([[f"{t}.const 0", f"{t}.ne"], [f"{t}.eqz", "i32.eqz"]] + ([[]] if t == "i32" else []))
            tail = [f"local.get {c}", f"{t}.const -{step}", f"{t}.add", f"local.tee {c}"] + zero + [f"br_if {lab}"]
        elif form < 0.65:
            tail = inc + [f"local.tee {c}"] + bound + [f"{t}.{r.choice(['lt_s', 'lt_u', 'ne'])}", f"br_if {lab}"]
        elif form < 0.8:
            tail = inc + [f"local.set {c}"] + bound + [f"local.get {c}", f"{t}.gt_u", f"br_if {lab}"]
        else:   # tested at the top
            body = [f"local.get {c}"] + bound + [f"{t}.ge_u", f"br_if {ex}"] + body
            tail = inc + [f"local.set {c}", f"br {lab}"]
        self.mult = old
        self.busy -= held
        return head + [f"block {ex}", f"loop {lab}"] + body + tail + ["end", "end"]

    def copyloop(self):
        """A byte a turn from one place to another, as a compiler writes a copy
        nobody called memcpy: close together, on top of each other or apart,
        with offsets, and now and then over the end of the memory. Some are
        almost such a loop and must stay what they are."""
        r = self.r
        cs = [k for k, x in enumerate(self.f.locals) if x == "i32" and k not in self.busy]
        if len(cs) < 4 or self.mult > 300:
            return self.assign(2)
        i, d, s, n = r.sample(cs, 4)
        near = r.random() < 0.6
        out = self.expr("i32", 1) + ["i32.const 16383", "i32.and", f"local.set {s}"]
        if near:
            out += [f"local.get {s}", f"i32.const {r.randint(0, 48)}", "i32.add", f"i32.const {r.randint(0, 24)}", "i32.sub", f"local.set {d}"]
        else:
            out += self.expr("i32", 1) + ["i32.const 16383", "i32.and", f"local.set {d}"]
        if self.risky and r.random() < 0.15:      # over the end: what came before it is written
            out += [f"i32.const {PAGE - r.randint(1, 60)}", f"local.set {r.choice((d, s))}"]
        first = r.choice([0, 0, 0, 1, 5])
        size = r.choice([r.randint(1, 20), r.randint(16, 90)])
        self.charge(12 * size)
        cmp = r.choice(["lt_u", "lt_u", "ne", "lt_s"])
        k = first + size if cmp == "ne" or r.random() < 0.9 else 0
        out += [f"i32.const {first}", f"local.set {i}", f"i32.const {k}", f"local.set {n}"]
        bound = [f"local.get {n}"] if r.random() < 0.7 else [f"i32.const {k}"]
        od, os = (r.choice([0, 0, 0, 1, 4, 15]) for _ in range(2))

        def at(b):
            x = [f"local.get {b}", f"local.get {i}"]
            return (x if r.random() < 0.7 else x[::-1]) + ["i32.add"]

        step = 1
        load, store, extra = "i32.load8_u", "i32.store8", []
        odd = r.random()
        if odd < 0.08:
            step = 2
        elif odd < 0.14:
            load = "i32.load8_s"
        elif odd < 0.20:
            extra = [f"i32.const {r.randint(1, 255)}", "i32.xor"]
        elif odd < 0.24:
            load, store = "i64.load8_u", "i64.store8"
        if step == 2 and cmp == "ne":
            cmp = "lt_u"
        lab = f"$l{self.nlab}"
        self.nlab += 1
        return (out + [f"loop {lab}"] + at(d) + at(s) + [f"{load} offset={os}"] + extra + [f"{store} offset={od}",
                f"local.get {i}", f"i32.const {step}", "i32.add", f"local.tee {i}"] + bound + [f"i32.{cmp}", f"br_if {lab}", "end"])

    def wide(self):
        """128-bit products as a compiler writes them: results through a stack
        slot, halves loaded back and added with their carries."""
        r = self.r
        at = [k for k, x in enumerate(self.f.locals) if x == "i32" and k not in self.busy]
        xs = [k for k, x in enumerate(self.f.locals) if x == "i64" and k not in self.busy]
        if not at or not xs:
            return self.assign(2)
        sp = r.choice(at)
        base = self.expr("i32", 1) + ["i32.const 32512", "i32.and"]
        if self.risky and r.random() < 0.15:      # below 2^32: some sums wrap, and those loads trap
            base = [f"i32.const {-8 * r.randint(1, 14)}"]
        out = base + [f"local.set {sp}"]
        spots = [8 * r.randrange(14) for _ in range(r.randint(1, 5))]

        def spot():
            return r.choice(spots) + r.choice((0, 0, 8, 8, 0, 8, 4))

        for _ in range(r.randint(2, 14)):
            k = r.random()
            x = r.choice(xs)
            self.charge(12)
            if k < 0.3:
                c = r.choice(spots)
                out += [f"local.get {sp}"] + ([f"i32.const {c}", "i32.add"] if c or r.random() < 0.3 else [])
                for half in range(4):
                    out += ["i64.const 0"] if half & 1 and r.random() < 0.75 else self.leaf("i64")
                out += ["call $__multi3"]
            elif k < 0.62:
                out += [f"local.get {x}", f"local.get {sp}", f"i64.load offset={spot()}"]
                out += [f"i64.{r.choice(('add', 'xor', 'mul', 'sub'))}", f"local.set {x}"]
            elif k < 0.7:
                st, t = r.choice((("i64.store", "i64"), ("i64.store", "i64"), ("i32.store", "i32"), ("i64.store8", "i64")))
                out += [f"local.get {sp}"] + self.leaf(t) + [f"{st} offset={spot()}"]
            elif k < 0.75:
                out += [f"local.get {sp}", "i32.const 8", "i32.add", f"local.set {sp}"]
            else:
                # t = a + b; x = y + (t < a) [+ z]
                t = r.choice(xs)
                a, y, z = self.leaf("i64"), self.leaf("i64"), self.leaf("i64")
                less = [f"local.get {t}"] + a + ["i64.lt_u"] if r.random() < 0.7 else a + [f"local.get {t}", "i64.gt_u"]
                out += a + self.leaf("i64") + ["i64.add", f"local.set {t}"]
                form = r.randrange(4)
                carry = less + ["i64.extend_i32_u"]
                out += (y + carry + ["i64.add"], carry + y + ["i64.add"], y + carry + ["i64.add"] + z + ["i64.add"],
                        y + z + ["i64.add"] + carry + ["i64.add"])[form]
                if r.random() < 0.3:
                    # nobody wants that sum, and one with a compare of its own comes right behind
                    out += ["drop"] + self.leaf("i64") + self.leaf("i64") + self.leaf("i64") + ["i64.lt_u", "i64.extend_i32_u", "i64.add"]
                out += [f"local.set {x}"]
        return out

    def slot(self):
        """The table's last slots, which hold LEAVES: one or more are written,
        or one is called and its result counted."""
        r = self.r
        self.charge(8)
        base, k = self.slots, r.random()
        at = lambda n=1: ([f"i32.const {base + r.randrange(SLOTS + 1 - n)}"] if n > 1 or r.random() < 0.6 else
                          self.expr("i32", 1) + [f"i32.const {SLOTS - 1}", "i32.and", f"i32.const {base}", "i32.add"])
        f = "ref.null func" if r.random() < 0.02 else "ref.func $leaf" + (r.choice("0123") if r.random() < 0.97 else "4")
        if k < 0.62:
            return (["global.get $chk"] + self.leaf("i64") + self.leaf("i32") + at()
                    + ["call_indirect (type $leaf)", "i64.add", "global.set $chk"])
        if k < 0.80:
            return at() + [f, "table.set 0"]
        n = r.randint(1, 4)
        if k < 0.86:
            return at(n) + at(n) + [f"i32.const {n}", "table.copy"]
        if k < 0.92:
            return at(n) + [f, f"i32.const {n}", "table.fill 0"]
        if k < 0.97:
            return at(n) + [f"i32.const {r.randrange(5 - n)}", f"i32.const {n}", "table.init 0 $leaves"]
        return [f, "i32.const 1", "table.grow 0", "drop"]

    def stmt(self, depth):
        r = self.r
        k = r.random()
        self.charge(2)
        if self.wides and r.random() < 0.3:
            return self.wide()
        if self.slots and r.random() < 0.12:
            return self.slot()
        if self.copies and r.random() < 0.15:
            return self.copyloop()
        if k < 0.42:
            return self.assign(r.randint(1, 4))
        if k < 0.50:
            return self.store(r.randint(1, 3))
        if k < 0.56:
            g = r.randrange(self.nglob)
            return self.expr(self.gty[g], 2) + [f"global.set {g}"]
        if k < 0.62:
            return self.shuffle()
        if k < 0.74 and depth < 4:
            return self.loop(depth)
        if k < 0.84 and depth < 5:
            c = self.cond(2)
            a = self.block(r.randint(1, 3), depth + 1)
            if r.random() < 0.5:
                return c + ["if"] + a + ["else"] + self.block(r.randint(1, 3), depth + 1) + ["end"]
            return c + ["if"] + a + ["end"]
        if k < 0.88 and self.brk:
            return self.cond(2) + [f"br_if {r.choice(self.brk)[0]}"]
        if k < 0.92 and depth < 4:
            n = r.randint(2, 4)
            labs = [f"$s{self.nlab}_{j}" for j in range(n)]
            self.nlab += 1
            t = r.choice(self.types)
            vals = r.random() < 0.4       # the table's branches carry a value
            kk = [q for q, x in enumerate(self.f.locals) if x == t and q not in self.busy]
            vals = vals and bool(kk)
            res = f" (result {t})" if vals else ""
            out = [f"block {x}{res}" for x in reversed(labs)]
            if vals:
                out += self.expr(t, 2)
            out += self.expr("i32", 2) + [f"i32.const {n + 1}", "i32.rem_u", "br_table " + " ".join(labs) + f" {labs[0]}"]
            for x in labs:
                out += ["end"]
                if vals:
                    out += [f"local.set {r.choice(kk)}"]
                out += self.assign(2)
                if vals and x != labs[-1]:
                    out += self.expr(t, 1)
            return out
        if k < 0.95:
            self.charge(80)
            n = ["i32.const 63", "i32.and"]
            if r.random() < 0.5:
                return self.addr(1) + self.addr(1) + self.expr("i32", 1) + n + ["memory.copy"]
            return self.addr(1) + self.expr("i32", 1) + self.expr("i32", 1) + n + ["memory.fill"]
        # an expression statement that leaves several values over calls
        t = r.choice(INTS)
        m = r.randint(2, 6)
        out = []
        for _ in range(m):
            out += self.expr(t, 2)
        out += [f"{t}.{r.choice(['add', 'xor', 'sub', 'mul'])}" for _ in range(m - 1)]
        ks = [q for q, x in enumerate(self.f.locals) if x == t and q not in self.busy]
        return out + ([f"local.set {r.choice(ks)}"] if ks else ["drop"])

    def coldcall(self):
        """A call on a path that ends in a trap, now and then taken: code the
        compiler lays out last and does not count among the function's calls."""
        q = self.q
        ks = [k for k, x in enumerate(self.f.locals) if x in INTS]
        if not ks:
            return []
        k = q.choice(ks)
        t = self.f.locals[k]
        m = q.choice((7, 63, 255, 1023))
        out = [f"local.get {k}", f"{t}.const {m}", f"{t}.and", f"{t}.const {q.randrange(m + 1)}", f"{t}.eq", "if"]
        for _ in range(q.choice((1, 1, 2))):
            g = q.choice(self.funcs)
            for j, t in enumerate(g.params):
                ls = [i for i, x in enumerate(self.f.locals) if x == t]
                out += ["i32.const 2"] if g.rec and j == 0 else [f"local.get {q.choice(ls)}"] if ls else self.const(t)
            out += ["i32.const " + str(g.idx), f"call_indirect (type $t{g.idx})"] if q.random() < 0.25 else [f"call $f{g.idx}"]
            out += ["drop"] * len(g.results)
        return out + ["unreachable", "end"]

    def block(self, n, depth):
        out = []
        for _ in range(n):
            if self.f.cost > self.budget:
                break
            out += self.stmt(depth)
            if self.cold and self.q.random() < 0.2:
                out += self.coldcall()
        return out

    # ── functions ───────────────────────────────────────────────
    def fold(self, t):
        """i64 bits of the value of type t on the stack."""
        if t == "i64":
            return []
        if t == "i32":
            return ["i64.extend_i32_s"]
        if t == "v128":
            return ["call $fold_v"]
        c = [f"call $canon_{t}"]
        return c + (["i32.reinterpret_f32", "i64.extend_i32_u"] if t == "f32" else ["i64.reinterpret_f64"])

    def func(self, idx):
        r = self.r
        leaf = r.random() < 0.3      # small, and nothing but its result comes out: often frameless
        np = r.choice([0, 1, 1, 2, 2, 3, 4, 5, 5, 6, 8])
        nr = r.choice([1] * 8 + [0, 2])
        f = Func(idx, [r.choice(self.types) for _ in range(np)], [r.choice(self.types) for _ in range(nr)])
        nl = r.choice([1, 2, 3, 4, 8]) if leaf else r.choice([1, 3, 6, 12, 20, 30])
        f.locals = f.params + [r.choice(self.types) for _ in range(nl)]
        f.rec = self.calls and not leaf and np > 0 and f.params[0] == "i32" and r.random() < 0.5
        self.f, self.mult, self.busy, self.brk, self.nlab = f, 4 if f.rec else 1, {0} if f.rec else set(), [], 0
        # calls on cold paths, in half of these functions no others
        self.cold = bool(self.funcs) and self.q.random() < 0.15
        calls, self.calls = self.calls, self.calls and not leaf and not (self.cold and not f.rec and self.q.random() < 0.5)
        body = self.block(r.randint(1, 3) if leaf else r.randint(1, 9 if nl > 6 else 5), 0)
        if f.rec:
            body += ["local.get 0", "i32.const 0", "i32.gt_s", "if"]
            body += ["local.get 0", "i32.const 1", "i32.sub"]
            for t in f.params[1:]:
                body += self.expr(t, 2)
            body += [f"call $f{idx}"]
            for t in reversed(f.results):
                ks = [q for q, x in enumerate(f.locals) if x == t and q != 0]
                body += [f"local.set {r.choice(ks)}"] if ks else ["drop"]
            body += ["end"] + self.block(r.randint(0, 3), 0)
        sig = "".join(f" (param {t})" for t in f.params) + "".join(f" (result {t})" for t in f.results)
        self.out.append(f"(type $t{idx} (func{sig}))")
        lines = [f"(func $f{idx} (type $t{idx})" + "".join(f" (local {t})" for t in f.locals[np:])
                 + (" (local $cv v128)" if self.vec else "")] + body
        # every local reaches a global, so no wrong value stays unseen
        if not leaf:
            lines += ["global.get $chk"]
            for k, t in enumerate(f.locals):
                lines += ["i64.const 6364136223846793005", "i64.mul", f"local.get {k}"] + self.fold(t) + ["i64.xor"]
            lines += ["global.set $chk"]
        for t in f.results:
            lines += self.expr(t, 3)
        lines += [")"]
        self.calls = calls
        self.out += lines
        self.funcs.append(f)

    def module(self):
        r = self.r
        nf = r.randint(2, 7)
        self.slots = nf + 1 if r.random() < 0.4 else 0
        for k in range(nf):
            self.func(k)
        main = ['(func (export "run") (result i64)']
        for g in self.funcs:
            for _ in range(2 if g.cost < 100_000 else 1):
                for k, t in enumerate(g.params):
                    main += ["i32.const 3"] if g.rec and k == 0 else self.const(t)
                main += [f"call $f{g.idx}"]
                for t in reversed(g.results):
                    main += self.fold(t) + ["global.get $chk", "i64.const 31", "i64.mul", "i64.add", "global.set $chk"]
        for k, t in enumerate(self.gty):
            main += [f"global.get {k}"] + self.fold(t) + ["global.get $chk", "i64.const 31", "i64.mul", "i64.add", "global.set $chk"]
        main += ["(local.set $p (i32.const 0))", "loop $m", "global.get $chk", "i64.const 1099511628211", "i64.mul",
                 "local.get $p", "i64.load", "i64.xor", "global.set $chk", "local.get $p", "i32.const 8", "i32.add",
                 "local.tee $p", f"i32.const {PAGE}", "i32.lt_u", "br_if $m", "end", "global.get $chk", ")"]
        main[0] += " (local $p i32)"
        r2 = random.Random(r.random())
        data = "".join(f"\\{r2.randrange(256):02x}" for _ in range(256))
        head = ["(module", "(memory 1)", f'(data (i32.const 0) "{data}")', f"(table {nf + 1 + SLOTS} funcref)",
                "(elem (i32.const 0) " + " ".join(f"$f{k}" for k in range(nf)) + ")"]
        if self.slots:
            head += LEAVES + [f"(elem (i32.const {nf + 1}) " + " ".join(f"$leaf{k % 4}" for k in range(SLOTS)) + ")"]
        head += [f"(global (mut {t}) ({t}.const {'i32x4 5 -6 7 ' if t == 'v128' else ''}{k + 3}))" for k, t in enumerate(self.gty)]
        head += ["(global $chk (mut i64) (i64.const 14695981039346656))"]
        for t in FLOATS:
            head += [f"(func $canon_{t} (param {t}) (result {t}) ({t}.const 7) (local.get 0) "
                     f"({t}.ne (local.get 0) (local.get 0)) select)"]
        if self.vec:
            head += ["(func $fold_v (param v128) (result i64) (i64x2.extract_lane 0 (local.get 0)) "
                     "(i64.const 6364136223846793005) i64.mul (i64x2.extract_lane 1 (local.get 0)) i64.xor)"]
        if self.wides:
            head += ["(func $__multi3 (param i32 i64 i64 i64 i64) " + r.choice(MULTI3) + ")"]
        return "\n".join(head + self.out + main + [")"])


# what the table's last slots hold, and the types of a call through them
SLOTS = 8
LEAVES = [
    "(type $leaf (func (param i64 i32) (result i64)))",
    "(func $leaf0 (type $leaf) (i64.add (local.get 0) (i64.extend_i32_s (local.get 1))))",
    "(func $leaf1 (type $leaf) (i64.xor (i64.mul (local.get 0) (i64.const 3)) (i64.extend_i32_u (local.get 1))))",
    "(func $leaf2 (type $leaf) (i64.load (i32.and (local.get 1) (i32.const 1023))))",
    "(func $leaf3 (type $leaf) (loop (local.set 0 (i64.rotl (local.get 0) (i64.const 7))) "
    "(br_if 0 (local.tee 1 (i32.and (i32.sub (local.get 1) (i32.const 1)) (i32.const 7))))) (local.get 0))",
    "(func $leaf4 (param i64) (result i64) (local.get 0))",
    "(elem $leaves func $leaf0 $leaf1 $leaf2 $leaf3 $leaf4)",
]

os.environ["NURL_NWASM_TIER"] = "0"  # code from the first call on, except where an engine says otherwise
ENGINES = (("rjit", {}), ("rjit-v3", {"NURL_CPU_V4": "0"}), ("rjit-nobmi", {"NURL_NWASM_BMI2": "0"}),
           ("mixed", {"NURL_NWASM_TIER": "2"}),
           ("tmpl", {"NURL_NWASM_RJIT": "0"}),
           ("tmpl-checks", {"NURL_NWASM_GUARD": "0"}), ("interp", {"NURL_NWASM_JIT": "0"}))


# the same trap in wasmtime's words and in nwasm's
WASMTIME_SAYS = {"wasm `unreachable` instruction executed": "unreachable",
                 "undefined element: out of bounds table access": "call_indirect: index out of range",
                 "uninitialized element": "call_indirect: null table element",
                 "indirect call type mismatch": "call_indirect: signature mismatch"}


def run(cmd, env=None):
    try:
        p = subprocess.run(cmd, env=dict(os.environ, **(env or {})), capture_output=True, text=True, timeout=20)
    except subprocess.TimeoutExpired:
        return "TIMEOUT", ""
    if p.returncode == 0:
        return "V:" + p.stdout.strip(), ""
    said = (p.stdout + p.stderr).strip()
    trap = p.returncode > 0 and re.search(r"^nwasm: trap: (.*)|^ *(?:\d+: )?wasm trap: (.*)", said, re.M)
    if not trap or "panic" in said:
        return f"CRASH({p.returncode})", said[-300:]
    kind = trap[1] or trap[2]
    if "memory" in kind and "out of bounds" in kind:     # the interpreter adds the address
        kind = "memory access out of bounds"
    return "T:" + WASMTIME_SAYS.get(kind, kind), said[-300:]


def one(seed, nwasm, work, keep):
    wat = Gen(seed).module()
    base = os.path.join(work, f"p{seed}")
    with open(base + ".wat", "w") as f:
        f.write(wat)
    p = subprocess.run(["wasm-tools", "parse", base + ".wat", "-o", base + ".wasm"], capture_output=True, text=True)
    p = p if p.returncode else subprocess.run(["wasm-tools", "validate", base + ".wasm"], capture_output=True, text=True)
    if p.returncode:
        return seed, "GENERATOR", p.stderr[:400]
    ref, rmsg = run(["wasmtime", "run", "-C", "cache=n", "--invoke", "run", base + ".wasm"])
    got = {n: run([nwasm, "run", "--invoke", "run", base + ".wasm"], e) for n, e in ENGINES}
    # a value or a trap from everyone, and the same one: five equal timeouts test nothing
    if ref[:2] not in ("V:", "T:") or any(v[0] != ref for v in got.values()):
        if keep:
            os.makedirs(keep, exist_ok=True)
            for x in (".wat", ".wasm"):
                os.replace(base + x, os.path.join(keep, f"p{seed}{x}"))
        return seed, "DIVERGE", f"ref={ref} {rmsg} " + " ".join(f"{n}={v[0]} {v[1]}" for n, v in got.items())
    for x in (".wat", ".wasm"):
        os.unlink(base + x)
    return seed, "ok", ref


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("nwasm")
    ap.add_argument("--n", type=int, default=400)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    ap.add_argument("--keep", help="directory for modules that diverge")
    ap.add_argument("--print", action="store_true", help="print the program of --seed and stop")
    a = ap.parse_args()
    if a.n < 1:
        ap.error("--n: at least one program")
    if a.print:
        print(Gen(a.seed).module())
        return 0
    nbad = ntrap = 0
    with tempfile.TemporaryDirectory() as work, ThreadPoolExecutor(a.jobs) as ex:
        for seed, st, msg in ex.map(lambda s: one(s, a.nwasm, work, a.keep), range(a.seed, a.seed + a.n)):
            if st == "ok":
                ntrap += msg.startswith("T:")
            else:
                nbad += 1
                print(f"{st} seed={seed} {msg}", flush=True)
    print(f"programs={a.n} value={a.n - ntrap - nbad} trap={ntrap} bad={nbad}")
    if nbad == 0:
        print("FUZZ-CLEAN")
    return 1 if nbad else 0


if __name__ == "__main__":
    sys.exit(main())
