#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""64-bit variables that masks keep below 2^32, or only seem to, against a model.

nurlc makes a local of 64 bits one of 32 where nothing that is given to it can
be 2^32 or more (compiler/nurlc.nu, `__mask_lower`). A variable that it takes
for one and is none loses its high half without a word. So: random functions
over such variables, with loops, branches, loops left early, `inout` calls that
set anything, closures and arrays that read them, and stores of numbers of any
size and sign; each function's answers are worked out here, with Python's
integers, and compared with the program's at each optimisation level.

  tools/fuzz/mask_fuzz.py [PROGRAMS] [SEED]

  FUNCTIONS=40    functions in a program
  LEVELS="-O0 -O2"
  NURL=./nurl.sh  the driver that builds; a second one in OTHER is compared too
  NURLC=build/nurlc counts the variables made 32 bits wide
"""
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FULL = (1 << 64) - 1
LOW = 0xffffffff
STEPS = 4000  # of one function, for the model


class Left(Exception):
    """A loop is left."""


def wrap(ty, v):
    v &= FULL
    return v - (1 << 64) if ty == "i" and v >> 63 else v


class Fn:
    """One function: its text, and the model that runs the same tree."""

    def __init__(self, r, name):
        self.r, self.name, self.ty = r, name, r.choice(["i", "i", "u64"])
        self.vars = [f"v{k}" for k in range(r.randint(2, 5))]
        # (In most, a statement that lets a variable out of 32 bits is rare: one of
        # them is what tells a variable that fits from one that seems to.)
        self.wild = r.choice([0, 0.03, 0.03, 0.1, 1])
        self.counters = 0
        self.start = [self.number() for _ in self.vars]
        self.body = self.block(r.randint(2, 3), r.randint(2, 5))
        self.args = [self.number(True) for _ in range(3)]

    # ── what a value may be ──
    def number(self, wild=False):
        r = self.r
        near = [0, 1, 2, 0xffff, 0x7fffffff, 0x80000000, LOW, r.randrange(1 << 32), r.randrange(1 << 16)]
        far = [1 << 32, (1 << 33) - 1, (1 << 63) - 1, r.randrange(1 << 63), r.randrange(1 << 40)] + ([-1, -5, -(1 << 31), -(1 << 32)] if self.ty == "i" else [])
        return r.choice(far if r.random() < self.wild * (0.5 if wild else 0.12) + (0.04 if wild else 0) else near)

    def mask(self):
        r = self.r
        fits = [LOW] * 6 + [0x7fffffff, 0xffff, 0xff, 0xfffffffe, 0x80000000, r.randrange(1 << 32)]
        return r.choice([0x1ffffffff, 0xffffffff0000, 1 << 32] if r.random() < self.wild * 0.3 else fits)

    def expr(self, depth):
        r = self.r
        if depth <= 0 or r.random() < 0.22:
            return ("var", r.choice(self.vars)) if r.random() < 0.72 else ("num", self.number())
        k = r.random()
        if k < 0.34:
            return ("&", self.expr(depth - 1), ("num", self.mask()))
        if k < 0.74:
            return (r.choice(["+", "+", "-", "*", "*", "^^", "|", "&"]), self.expr(depth - 1), self.expr(depth - 1))
        if k < 0.86:
            return (r.choice([">>", ">>", "<<"]), self.expr(depth - 1), ("num", r.choice([0, 1, 4, 16, 31, 32, 33, r.randrange(64)])))
        if k < 0.94:
            return (r.choice(["/", "%"]), self.expr(depth - 1), ("num", r.choice([2, 3, 7, 1000, 0x10001, LOW])))
        return ("?", self.cond(), self.expr(depth - 1), self.expr(depth - 1))

    def cond(self):
        return (self.r.choice(["<", ">", "<=", ">=", "==", "!="]), self.expr(1), self.expr(1))

    def block(self, depth, n, loop=False):
        return [self.stmt(depth, loop) for _ in range(n)]

    def stmt(self, depth, loop):
        r = self.r
        v, k = r.choice(self.vars), r.random()
        if depth > 0 and k < 0.24:
            self.counters += 1
            return ("loop", f"k{self.counters}", r.choice([1, 2, 5, 17, 40]), self.block(depth - 1, r.randint(1, 4), True))
        if depth > 0 and k < 0.36:
            return ("if", self.cond(), self.block(depth - 1, r.randint(1, 2), loop), self.block(depth - 1, r.randint(0, 2), loop))
        if loop and k < 0.40:
            return ("leave", self.cond())
        if k < 0.62 and r.random() < self.wild:
            return r.choice([("far", v, self.number(True)), ("closure", v, self.expr(1)), ("array", v, r.choice(self.vars)), ("set", v, self.expr(2))])
        if k < 0.66:
            return ("set", v, ("num", self.number(True)))
        if k < 0.90:  # the shape the compiler looks for: a calculation, masked
            return ("set", v, ("&", self.expr(2), ("num", LOW if r.random() < 0.8 else self.mask())))
        # …and what keeps to it without a mask
        w = ("var", r.choice(self.vars))
        return ("set", v, r.choice([w, (">>", w, ("num", r.randrange(33))), ("^^", w, ("var", r.choice(self.vars))), ("|", w, ("num", self.number())), ("/", w, ("num", 3))]))

    # ── the program's text ──
    def num(self, n):
        return str(n) if self.ty == "i" else f"# u64 {n}"

    def text(self, e):
        if e[0] == "var":
            return e[1]
        if e[0] == "num":
            return self.num(e[1])
        if e[0] == "?":
            return f"? {self.text(e[1])} {self.text(e[2])} {self.text(e[3])}"
        if e[0] in (">>", "<<"):
            return f"{e[0]} {self.text(e[1])} {self.num(e[2][1])}"
        return f"{e[0]} {self.text(e[1])} {self.text(e[2])}"

    def lines(self, body, pad, out):
        ty = self.ty
        for s in body:
            if s[0] == "set":
                out.append(f"{pad}= {s[1]} {self.text(s[2])}")
            elif s[0] == "far":
                out.append(f"{pad}( far_{ty} {s[1]} {self.num(s[2])} )")
            elif s[0] == "closure":
                self.counters += 1
                out.append(f"{pad}: ( @ {ty} {ty} ) f{self.counters} \\ {ty} y → {ty} {{ ^ ^^ {s[1]} y }}")
                out.append(f"{pad}= {s[1]} ( f{self.counters} {self.text(s[2])} )")
            elif s[0] == "array":
                self.counters += 1
                out.append(f"{pad}: [{ty} a{self.counters} [{ty} | {s[1]} {s[2]}]")
                out.append(f"{pad}= {s[1]} + . a{self.counters} 0 . a{self.counters} 1")
            elif s[0] == "leave":
                out.append(f"{pad}? {self.text(s[1])} {{ break }} {{}}")
            elif s[0] == "if":
                out.append(f"{pad}? {self.text(s[1])} {{")
                self.lines(s[2], pad + "    ", out)
                out.append(f"{pad}}} {{")
                self.lines(s[3], pad + "    ", out)
                out.append(f"{pad}}}")
            else:
                out.append(f"{pad}: ~ i {s[1]} 0")
                out.append(f"{pad}~ < {s[1]} {s[2]} {{")
                out.append(f"{pad}    = {s[1]} + {s[1]} 1")
                self.lines(s[3], pad + "    ", out)
                out.append(f"{pad}}}")

    def source(self):
        out = [f"@ {self.name} {self.ty} arg → {self.ty} {{"]
        for v, n in zip(self.vars, self.start):
            out.append(f"    : ~ {self.ty} {v} {self.num(n)}")
        out.append(f"    = {self.vars[0]} & arg {self.num(LOW)}")
        self.lines(self.body, "    ", out)
        e = self.vars[0]
        for v in self.vars[1:]:
            e = f"^^ * {e} {self.num(1000003)} {v}"
        out += [f"    ^ {e}", "}"]
        return "\n".join(out)

    # ── the model ──
    def value(self, e, env):
        ty = self.ty
        if e[0] == "var":
            return env[e[1]]
        if e[0] == "num":
            return wrap(ty, e[1])
        if e[0] == "?":
            return self.value(e[2 if self.true(e[1], env) else 3], env)
        a, b = self.value(e[1], env), self.value(e[2], env)
        if e[0] == "/":
            v = abs(a) // b * (-1 if a < 0 else 1)
        elif e[0] == "%":
            v = abs(a) % b * (-1 if a < 0 else 1)
        else:
            v = {"+": lambda: a + b, "-": lambda: a - b, "*": lambda: a * b, "^^": lambda: a ^ b, "|": lambda: a | b,
                 "&": lambda: a & b, ">>": lambda: a >> b, "<<": lambda: a << b}[e[0]]()
        return wrap(ty, v)

    def true(self, c, env):
        a, b = self.value(c[1], env), self.value(c[2], env)
        return {"<": a < b, ">": a > b, "<=": a <= b, ">=": a >= b, "==": a == b, "!=": a != b}[c[0]]

    def run(self, body, env):
        for s in body:
            self.steps += 1
            if self.steps > STEPS:
                raise OverflowError
            if s[0] == "set":
                env[s[1]] = self.value(s[2], env)
            elif s[0] == "far":
                env[s[1]] = wrap(self.ty, env[s[1]] - s[2])
            elif s[0] == "closure":
                env[s[1]] = wrap(self.ty, env[s[1]] ^ self.value(s[2], env))
            elif s[0] == "array":
                env[s[1]] = wrap(self.ty, env[s[1]] + env[s[2]])
            elif s[0] == "leave":
                if self.true(s[1], env):
                    raise Left
            elif s[0] == "if":
                self.run(s[2 if self.true(s[1], env) else 3], env)
            else:
                try:
                    for _ in range(s[2]):
                        self.run(s[3], env)
                except Left:
                    pass

    def answer(self, arg):
        env, self.steps = {v: wrap(self.ty, n) for v, n in zip(self.vars, self.start)}, 0
        env[self.vars[0]] = wrap(self.ty, arg) & LOW
        self.run(self.body, env)
        e = env[self.vars[0]]
        for v in self.vars[1:]:
            e = wrap(self.ty, wrap(self.ty, e * 1000003) ^ env[v])
        return wrap("i", e)


def program(seed, count):
    r, fns, want = random.Random(seed), [], []
    while len(fns) < count:
        f = Fn(r, f"f{len(fns)}")
        try:
            answers = [f.answer(a) for a in f.args]
        except OverflowError:
            continue
        fns.append(f)
        want += answers
    text = ["$ `stdlib/core/io.nu`", "@ far_i inout i x i d → v { = x - x d }", "@ far_u64 inout u64 x u64 d → v { = x - x d }"]
    text += [f.source() for f in fns] + ["@ main → i {"]
    for f in fns:
        text += [f"    ( nurl_println_int # i ( {f.name} {f.num(a)} ) )" for a in f.args]
    return "\n".join(text + ["    ^ 0", "}"]) + "\n", want


def one(job):
    seed, count, levels, drivers, nurlc, work = job
    text, want = program(seed, count)
    path, wrong = os.path.join(work, f"m{seed}.nu"), []
    with open(path, "w") as f:
        f.write(text)
    ir = subprocess.run([nurlc, path], capture_output=True, env=dict(os.environ, NURL_STDLIB=ROOT)).stdout
    narrow = len(set(re.findall(rb"trunc i64 [^\n]*\n  store i32 %mw\d+, i32\* (%\w+)", ir)))
    for driver in drivers:
        for level in levels:
            binary = os.path.join(work, f"m{seed}")
            b = subprocess.run(["bash", driver, path, binary], capture_output=True, text=True, env=dict(os.environ, NURL_OPT=level))
            if not os.path.exists(binary):
                wrong.append(f"seed {seed} {driver} {level}: does not build: " + "\n".join(x for x in (b.stdout + b.stderr).split("\n") if "error" in x)[:400])
                break
            got = subprocess.run([binary], capture_output=True, text=True, timeout=60).stdout.split()
            os.unlink(binary)
            bad = [k for k, w in enumerate(want) if k >= len(got) or got[k] != str(w)]
            if bad:
                k = bad[0]
                wrong.append(f"seed {seed} {driver} {level}: f{k // 3}, call {k % 3}: {got[k] if k < len(got) else 'nothing'} for {want[k]}; {len(bad)} of {len(want)}")
    if not wrong:
        os.unlink(path)
    return narrow, wrong


def main():
    programs = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    first = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    count = int(os.environ.get("FUNCTIONS", "40"))
    levels = os.environ.get("LEVELS", "-O0 -O2").split()
    drivers = [os.environ.get("NURL", os.path.join(ROOT, "nurl.sh"))] + os.environ.get("OTHER", "").split()
    nurlc = os.environ.get("NURLC", os.path.join(ROOT, "build", "nurlc"))
    work = tempfile.mkdtemp(prefix="nurl-mask-fuzz.")
    narrow, wrong = 0, []
    with ThreadPoolExecutor(int(os.environ.get("JOBS", str(os.cpu_count() or 1)))) as pool:
        for n, w in pool.map(one, [(s, count, levels, drivers, nurlc, work) for s in range(first, first + programs)]):
            narrow += n
            for line in w:
                print(line, flush=True)
            wrong += w
    print(f"mask_fuzz: {programs} programs, {programs * count} functions, {narrow} variables made 32 bits wide, "
          f"{len(levels)} level(s), {len(drivers)} compiler(s): {len(wrong)} wrong")
    if wrong:
        print(f"the programs are in {work}")
        sys.exit(1)
    shutil.rmtree(work)


if __name__ == "__main__":
    main()
