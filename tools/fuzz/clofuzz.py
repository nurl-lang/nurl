#!/usr/bin/env python3
"""Closures that hold closures, in places, through callees: does safe code that
nurlc accepts read freed memory?

ownmatrix.py makes no closure that holds another, so it says nothing of what a
closure does when it runs, or of whose drop runs when one is released, once the
closure is wrapped, kept in a field, a Vec or an option, or handed through a
function (AGORA-2254). This makes such programs at random: closures that grow a
Vec or replace an Rc's payload, closures whose capture has a `% Drop` that reads
a view or changes what is viewed, wrapped by others to any depth, run, given new
values and released in any order, with views of the same values read in between.

The oracle is AddressSanitizer: what nurlc accepts is built with NURL_SAN=1 and
run, and a report is a hole; a panic is none. With --base another toolchain's nurlc is asked too:
"newly accepted and wrong" is what a change broke, "newly refused and clean" is
a right program that a change refuses (clean in the one run it gets here, so
read it before you believe it).

    tools/fuzz/clofuzz.py [--count N] [--seed S] [--base REF|ROOT] [--keep DIR]

--base takes a commit, a branch or a tag, whose compiler is built first, or the
root of a checkout or an installed toolchain. Exit 1 when an accepted program is
wrong; with --base, when one is that the base refuses or has
right.
"""
import argparse, os, random, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

from ownmatrix import base_root

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))

PRELUDE = """$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }
@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }
@ grow ( Vec i ) x → v { : ~ i k 0 ~ < k 200 { ( vec_push [i] x k ) = k + k 1 } }

: Rd { ( Slice i ) vw }
% Drop Rd { @ drop Rd d → v { : i x ( first . d vw ) ? == x 12345 { ( nurl_println_int x ) } {} } }
: Wr { ( Rc ( Vec i ) ) r }
% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( mk 3 ) ) } }

: Hold { ( @ i ) f i n }
: Deep { Hold h i m }
// More places for a closure than the engine tells apart (CLO_PLACES).
: Nine { ( @ i ) a ( @ i ) b ( @ i ) c ( @ i ) d ( @ i ) e ( @ i ) f ( @ i ) g ( @ i ) h ( @ i ) k }
: Many { Nine a Nine b Nine c Nine d Nine e Nine f Nine g Nine h }
@ ps → ( @ i ) { ^ ( plain 1 ) }
@ nine sink ( @ i ) x → Nine { ^ @ Nine { ( ps ) ( ps ) ( ps ) x ( ps ) ( ps ) ( ps ) ( ps ) ( ps ) } }
@ many sink ( @ i ) x sink ( @ i ) y → Many { ^ @ Many { ( nine x ) ( nine ( ps ) ) ( nine ( ps ) ) ( nine ( ps ) ) ( nine ( ps ) ) ( nine ( ps ) ) ( nine ( ps ) ) ( nine y ) } }
@ ask_nine Nine n → i { : ( @ i ) g . n d ^ ( g ) }

@ pusher ( Vec i ) x → ( @ i ) { ^ \\ → i { ( grow x ) ^ 1 } }
@ setter ( Rc ( Vec i ) ) r → ( @ i ) { ^ \\ → i { ( rc_set [( Vec i )] r ( mk 4 ) ) ^ 2 } }
@ reader sink Rd x → ( @ i ) { ^ \\ → i { ^ ( first . x vw ) } }
@ writer sink Wr x → ( @ i ) { ^ \\ → i { ^ ( vec_len [i] ( rc_get [( Vec i )] . x r ) ) } }
@ plain i n → ( @ i ) { ^ \\ → i { ^ n } }
@ keep i n sink ( @ i ) b → ( @ i ) { ^ \\ → i { ^ + n ( b ) } }
@ lent i n ( @ i ) b → ( @ i ) { ^ \\ → i { ^ + n ( b ) } }
@ both sink ( @ i ) a sink ( @ i ) b → ( @ i ) { ^ \\ → i { ^ + ( a ) ( b ) } }
@ thrice sink ( @ i ) b → ( @ i ) { ^ ( keep 1 ( keep 2 ( keep 3 b ) ) ) }
@ hold sink ( @ i ) b → Hold { ^ @ Hold { b 1 } }
@ ask ( @ i ) b → i { ^ ( b ) }
@ eat sink ( @ i ) b → i { ^ ( b ) }
@ drop_it sink ( @ i ) b → v { : ( @ i ) c b }
@ ask_hold Hold h → i { : ( @ i ) g . h f ^ ( g ) }
@ of_hold Hold h → ( @ i ) { ^ \\ → i { ^ ( ask_hold h ) } }
@ again Hold h → Hold { ^ @ Hold { . h f 2 } }
@ refill inout Hold h sink ( @ i ) b → v { = . h f b }

"""


class Gen:
    def __init__(self, r):
        self.r, self.n, self.out, self.scopes = r, 0, [], [[]]

    def name(self, p):
        self.n += 1
        return f"{p}{self.n}"

    def having(self, kind):
        return [v for s in self.scopes for v in s if v[1] == kind]

    def pick(self, kind):
        c = self.having(kind)
        return self.r.choice(c)[0] if c else None

    def put(self, text):
        self.out.append("    " * len(self.scopes) + text)

    def bind(self, name, kind):
        self.scopes[-1].append((name, kind))

    def view(self):
        return f"( slice_from_vec [i] {self.r.choice(self.having('vec'))[0]} )" if self.r.random() < .5 \
            else f"( slice_from_vec [i] ( rc_get [( Vec i )] {self.pick('rc')} ) )"

    def clo(self, d):
        r, x = self.r, self.r.random()
        if d <= 0 or x < .30:
            y = r.random()
            if y < .25: return f"( pusher {self.pick('vec')} )"
            if y < .50: return f"( setter {self.pick('rc')} )"
            if y < .68: return f"( reader @ Rd {{ {self.view()} }} )"
            if y < .84: return f"( writer @ Wr {{ {self.pick('rc')} }} )"
            if y < .90: return f"\\ → i {{ ( grow {self.pick('vec')} ) ^ 1 }}"
            return f"( plain {r.randint(1, 9)} )"
        if x < .55: return f"( keep {r.randint(1, 9)} {self.clo(d - 1)} )"
        if x < .65: return f"( both {self.clo(d - 1)} {self.clo(d - 1)} )"
        if x < .70: return f"( thrice {self.clo(d - 1)} )"
        if x < .74: return f"( of_hold @ Hold {{ {self.clo(d - 1)} 1 }} )"
        if x < .76: return f"( of_hold ( hold {self.clo(d - 1)} ) )"
        if x < .78: return f"( of_hold ( again @ Hold {{ {self.clo(d - 1)} 1 }} ) )"
        g = self.pick("clo")
        if g and x < .84: return f"( lent 1 {g} )"
        if g and x < .92: return f"\\ → i {{ ^ ( {g} ) }}"
        return f"( keep 1 {self.clo(d - 1)} )"

    def stmt(self, depth):
        r = self.r
        d = r.choice([0, 1, 1, 2, 3, 5, 9])
        kind = r.choices(["clo", "set", "hold", "sethold", "refill", "deep", "vec", "push", "opt", "view", "read",
                          "run", "ask", "eat", "drop", "runhold", "runvec", "runopt", "loop", "block", "wr", "end",
                          "many", "setmany", "runmany", "mutvec"],
                         [7, 4, 5, 4, 2, 2, 2, 4, 2, 9, 12, 10, 3, 3, 2, 5, 4, 2, 3, 3, 2, 2, 1, 2, 2, 2])[0]
        g, h, c, w = self.pick("clo"), self.pick("hold"), self.pick("vecs"), self.pick("view")
        if kind == "clo":
            e, n = self.clo(d), self.name("g")
            self.put(f": ~ ( @ i ) {n} {e}"); self.bind(n, "clo")
        elif kind == "set" and g: self.put(f"= {g} {self.clo(d)}")
        elif kind == "hold":
            e, n = self.clo(d), self.name("h")
            self.put(f": ~ Hold {n} " + (f"@ Hold {{ {e} 1 }}" if r.random() < .6 else f"( hold {e} )")); self.bind(n, "hold")
        elif kind == "sethold" and h: self.put(f"= . {h} f {self.clo(d)}")
        elif kind == "refill" and h: self.put(f"( refill {h} {self.clo(d)} )")
        elif kind == "deep":
            e, n = self.clo(d), self.name("d")
            self.put(f": Deep {n} @ Deep {{ @ Hold {{ {e} 1 }} 2 }}")
            if r.random() < .6: self.put(f"= s + s ( ask_hold . {n} h )")
        elif kind == "vec":
            n = self.name("c")
            self.put(f": ( Vec ( @ i ) ) {n} ( vec_new [( @ i )] )"); self.put(f"( vec_push [( @ i )] {n} {self.clo(d)} )"); self.bind(n, "vecs")
        elif kind == "push" and c: self.put(f"( vec_push [( @ i )] {c} {self.clo(d)} )")
        elif kind == "opt":
            e, n = self.clo(d), self.name("o")
            self.put(f": ?( @ i ) {n} @ ?( @ i ) {{ T {e} }}"); self.bind(n, "opt")
        elif kind == "view":
            e, n = self.view(), self.name("w")
            self.put(f": ( Slice i ) {n} {e}"); self.bind(n, "view")
        elif kind == "read" and w: self.put(f"= s + s ( first {w} )")
        elif kind == "run" and g: self.put(f"= s + s ( {g} )")
        elif kind == "ask": self.put(f"= s + s ( ask {g if g and r.random() < .6 else self.clo(d)} )")
        elif kind == "eat": self.put(f"= s + s ( eat {self.clo(d)} )")
        elif kind == "drop": self.put(f"( drop_it {self.clo(d)} )")
        elif kind == "runhold" and h: self.put(f"= s + s ( ask_hold {h} )")
        elif kind == "runvec" and c:
            n = self.name("x")
            self.put(f"~ {n} {c} {{ = s + s ( {n} ) }}")
        elif kind == "runopt" and self.pick("opt"):
            self.put(f"?? {self.pick('opt')} {{ T x → {{ = s + s ( x ) }} F → {{}} }}")
        elif kind == "loop" and g:
            n = self.name("k")
            self.put(f": ~ i {n} 0"); self.put(f"~ < {n} {r.choice([2, 5, 12])} {{ = {g} ( keep {n} {g} ) = {n} + {n} 1 }}")
        elif kind == "block" and depth < 2:
            self.put(r.choice(["? > s -1000000 {", "? == & s 1 0 {"])); self.scopes.append([])
            for _ in range(r.randint(2, 6)): self.stmt(depth + 1)
            self.scopes.pop(); self.put("} {}")
        elif kind == "many":
            e, f, n = self.clo(d), self.clo(0), self.name("m")
            self.put(f": ~ Many {n} ( many {e} {f} )"); self.bind(n, "many")
        elif kind == "setmany" and self.pick("many"): self.put(f"= . . {self.pick('many')} {r.choice('abh')} {r.choice('ade')} {self.clo(d)}")
        elif kind == "runmany" and self.pick("many"): self.put(f"= s + s ( ask_nine . {self.pick('many')} {r.choice('abh')} )")
        elif kind == "mutvec":
            # (a `: ~` binding is captured by pointer: the closure changes the name itself)
            n, k = self.name("y"), self.name("g")
            self.put(f": ~ ( Vec i ) {n} ( mk 6 )"); self.bind(n, "vec")
            e = f"\\ → i {{ = {n} ( mk 9 ) ^ 1 }}"
            for _ in range(r.choice([0, 1, 3, 8, 9])): e = f"( keep 1 {e} )"
            self.put(f": ~ ( @ i ) {k} {e}"); self.bind(k, "clo")
        elif kind == "wr":
            n = self.name("a")
            self.put(f": Wr {n} @ Wr {{ {self.pick('rc')} }}")
        elif kind == "end": self.put(r.choice([f"( grow {self.pick('vec')} )", f"( rc_set [( Vec i )] {self.pick('rc')} ( mk 5 ) )"]))

    def function(self, name):
        self.put(": ~ i s 0")
        for v in ("v", "u"):
            self.put(f": ( Vec i ) {v} ( mk 7 )"); self.bind(v, "vec")
        self.put(": ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 8 ) )"); self.bind("r", "rc")
        self.put(": ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )"); self.bind("q", "rc")
        for _ in range(self.r.randint(5, 16)): self.stmt(0)
        return f"@ {name} → i {{\n" + "\n".join(self.out) + "\n    ^ s\n}\n"


# ── closures that make closures (--made) ──
# What a closure hands back may be a closure, or a view; what runs that, or keeps it, may be the
# caller, a callee, another closure or a method of a trait object (AGORA-2270).
TY = {"V": "( Vec i )", "Q": "( Rc ( Vec i ) )", "L": "( Slice i )", "A": "( @ v ( Vec i ) )", "M": "( @ ( @ v ( Vec i ) ) i )",
      "D": "( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) )", "R": "( @ v ( @ v ( Vec i ) ) ( Vec i ) )", "S": "( @ ( Slice i ) ( Vec i ) )",
      "N": "( @ ( @ ( Slice i ) ( Vec i ) ) i )", "E": "( @ ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) i )",
      "P": "( @ ( @ ( @ v ( Vec i ) ) i ) ( @ ( @ v ( Vec i ) ) i ) )", "U": "( @ v ( @ v ( Vec i ) ) )", "X": "%Act", "Y": "%Mkr"}
KEYS = "\\ i k → i { ^ k } \\ i a i b → b { ^ == a b }"  # a map's hash and its equality
HELD = "AMSL"  # what containers hold: o an option, v a Vec, h a struct, r an Rc, m a HashMap
TY.update({k + e: f % TY[e] if "%" in f else f + e for e in HELD for k, f in
           {"o": "? %s", "v": "( Vec %s )", "h": "H", "r": "( Rc %s )", "m": "( HashMap i %s )"}.items()})

MADE = """$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }
@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }
@ grow ( Vec i ) x → v { : ~ i k 0 ~ < k 200 { ( vec_push [i] x k ) = k + k 1 } }
@ look ( Vec i ) x → v { ? == ( vec_len [i] x ) 12345 { ( nurl_println_int 1 ) } {} }
@ coin → b { ^ > ( nurl_argc ) 0 }
: Wr { ( Rc ( Vec i ) ) r }
% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( mk 3 ) ) } }
@ writer sink Wr x → ( @ v ( Vec i ) ) { ^ \\ ( Vec i ) p → v { ( look p ) ? == ( rc_strong [( Vec i )] . x r ) 9999 { ( nurl_println_int 1 ) } {} } }
% Act [T] { @ act T h ( Vec i ) x → v }
% Mkr [T] { @ mkr T h i n → ( @ v ( Vec i ) ) }
% Kpr [T] { @ kpr T h ( Vec ( @ v ( Vec i ) ) ) o sink ( @ v ( Vec i ) ) a b c → v }
: Kp { i n }
% Kpr Kp { @ kpr Kp h ( Vec ( @ v ( Vec i ) ) ) o sink ( @ v ( Vec i ) ) a b c → v { ? c { ( vec_push [( @ v ( Vec i ) )] o a ) } {} } }
@ one sink ( @ v ( Vec i ) ) a sink ( @ v ( Vec i ) ) b b c → ( @ v ( Vec i ) ) { ^ ? c { a } { b } }
""" + "".join(f": H{e} {{ {TY[e]} f i n }}\n" for e in HELD) + """
% Act HA { @ act HA h ( Vec i ) x → v { : ( @ v ( Vec i ) ) g . h f ( g x ) } }
% Act HM { @ act HM h ( Vec i ) x → v { : ( @ ( @ v ( Vec i ) ) i ) m . h f : ( @ v ( Vec i ) ) g ( m 3 ) ( g x ) } }
% Mkr HA { @ mkr HA h i n → ( @ v ( Vec i ) ) { ^ . h f } }
% Mkr HM { @ mkr HM h i n → ( @ v ( Vec i ) ) { : ( @ ( @ v ( Vec i ) ) i ) m . h f ^ ( m n ) } }

"""


class Made:
    """A function of random statements, and those that it calls: every term made by its type."""

    def __init__(self, r):
        self.r, self.n, self.fns = r, 0, []
        self.bud = r.choice([0, 1, 1, 1, 2])  # how many closures change what they are run on

    def name(self, p):
        self.n += 1
        return f"{p}{self.n}"

    def bind(self, t, x, env, out, mut=False):
        q = self.name(t[-1].lower() + "q" if len(t) > 1 else t.lower())
        out.append(f": {'~ ' if mut else ''}{TY[t]} {q} {x}")
        env.append((q, t, mut))
        return q

    def var(self, t, env):
        c = [n for n, k, _ in env if k == t]
        return self.r.choice(c[-4:]) if c else None

    def named(self, t, env, out, d):
        """A name of type `t`: what a call, a field or a match begins with has to be one."""
        v = self.var(t, env)
        return v if v and self.r.random() < .6 else self.bind(t, self.term(t, env, out, d + 1), env, out)

    def block(self, env, d, last=None):
        """The body of a closure: a few statements, and what it hands back."""
        env, out = list(env), []
        for _ in range(self.r.choice([0, 0, 1])): self.stmt(env, out, d + 1)
        x = self.term(last, env, out, d + 1) if last else None
        return "{ " + " ".join(out + ([f"^ {x}"] if last else [])) + " }"

    def plain(self, t, env, out):
        if t == "L":
            v = self.var("V", env) or self.bind("V", "( mk 5 )", env, out)
            return f"( slice_from_vec [i] {v} )"
        return {"A": "\\ ( Vec i ) p → v { ( look p ) }", "M": "\\ i n → ( @ v ( Vec i ) ) { ^ \\ ( Vec i ) p → v { ( look p ) } }",
                "S": "\\ ( Vec i ) p → ( Slice i ) { ^ ( slice_from_vec [i] p ) }"}.get(t)

    def term(self, t, env, out, d):
        r = self.r
        v = self.var(t, env)
        if v and (d > 4 or r.random() < .35): return v
        how = []
        if t == "V": return v or "( mk 5 )"
        if t == "Q": return v or "( rc_new [( Vec i )] ( mk 6 ) )"
        if len(t) > 1:
            k, e = t
            x = self.term(e, env, out, d + 1)
            if k == "o": return f"@ ? {TY[e]} {{ T {x} }}"
            if k == "h": return f"@ H{e} {{ {x} 1 }}"
            if k == "r": return f"( rc_new [{TY[e]}] {x} )"
            if k == "v":
                q = self.bind(t, f"( vec_new [{TY[e]}] )", env, out)
                out.append(f"( vec_push [{TY[e]}] {q} {x} )")
            if k == "m":
                q = self.bind(t, f"( map_new [i {TY[e]}] )", env, out)
                out.append(f"( map_set [i {TY[e]}] {q} 1 {x} {KEYS} )")
            return q
        if t in "XY":
            e = r.choice("AM")
            return f"( dyn {TY[t][1:]} @ H{e} {{ {self.term(e, env, out, d + 1)} 1 }} )"
        if d > 5: return self.plain(t, env, out) or self.lam(t, env, d)
        how += ["lam"] * (0 if t == "L" else 3) + ["fn"] * any(f[2] == t for f in self.fns)
        if t in HELD: how += ["of"] * 3 + ["join"]
        if t == "A": how += ["made", "deco", "mkr"] + ["drop"] * (self.bud > 0 and self.var("Q", env) is not None)
        if t in "SDM": how += ["made"]
        if t == "L": how += ["view", "seen", "seen"]
        w = r.choice(how)
        if w == "lam": return self.lam(t, env, d)
        if w == "fn": return self.call(r.choice([f for f in self.fns if f[2] == t]), env, out, d)
        if w == "made" and t == "M": return f"( {self.named('P', env, out, d)} {self.term('M', env, out, d + 1)} )"
        if w == "made": return f"( {self.named({'A': 'M', 'S': 'N', 'D': 'E'}[t], env, out, d)} {r.randint(1, 9)} )"
        if w == "drop":
            # (its environment replaces what an Rc holds when it goes)
            self.bud -= 1
            return f"( writer @ Wr {{ ( rc_clone [( Vec i )] {self.var('Q', env)} ) }} )"
        if w == "deco": return f"( {self.named('D', env, out, d)} {self.term('A', env, out, d + 1)} )"
        if w == "mkr": return f"( mkr {self.named('Y', env, out, d)} 2 )"
        if w == "view":
            q = self.var("Q", env) if r.random() < .5 else None
            return f"( slice_from_vec [i] ( rc_get [( Vec i )] {q} ) )" if q else f"( slice_from_vec [i] {self.named('V', env, out, d)} )"
        if w == "seen": return f"( {self.named('S', env, out, d)} {self.named('V', env, out, d)} )"
        if w == "join": return f"? ( coin ) {{ {self.term(t, list(env), out, d + 2)} }} {{ {self.term(t, list(env), out, d + 2)} }}"
        k = r.choice("ovhrm")
        c, other = self.named(k + t, env, out, d), self.var(t, env) or self.plain(t, env, out)
        if other is None or k == "h": return f". {c} f" if k == "h" else self.lam(t, env, d)
        if k == "r": return f"( rc_get [{TY[t]}] {c} )"
        got = {"o": c, "v": f"( vec_get [{TY[t]}] {c} 0 )", "m": f"( map_get [i {TY[t]}] {c} 1 {KEYS} )"}[k]
        y = self.name("y")
        return f"?? {got} {{ T {y} → {{ {y} }} F → {{ {other} }} }}"

    def lam(self, t, env, d):
        ps = {"A": "V", "M": "i", "D": "A", "R": "AV", "S": "V", "N": "i", "E": "i", "P": "M", "U": "A"}[t]
        names = [self.name("p") for _ in ps]
        env = env + [(n, p, False) for n, p in zip(names, ps) if p != "i"]
        back = {"M": "A", "D": "A", "S": "L", "N": "S", "E": "D", "P": "M"}.get(t)
        if t == "A" and self.r.random() < .7:
            bad = self.bud > 0 and self.r.random() < .6
            self.bud -= bad
            q = self.var("Q", env) if bad and self.r.random() < .3 else None
            body = f"{{ ( rc_set [( Vec i )] {q} ( mk 4 ) ) }}" if q else f"{{ ( {'grow' if bad else 'look'} {names[0]} ) }}"
        elif t == "S" and self.r.random() < .8: body = f"{{ ^ ( slice_from_vec [i] {names[0]} ) }}"
        else: body = self.block(env, d, back)
        if t == "R" and self.r.random() < .8: body = f"{{ ( {names[0]} {names[1]} ) }}"
        ret = TY[back] if back else "v"
        return "\\ " + "".join(f"{TY.get(p, p)} {n} " for n, p in zip(names, ps)) + f"→ {ret} {body}"

    def call(self, f, env, out, d):
        return f"( {f[0]} " + " ".join(self.term(t, env, out, d + 1) for t in f[1]) + " )"

    def stmt(self, env, out, d):
        r = self.r
        w = r.choice(["run"] * 4 + ["runner", "user", "act", "act", "kept", "one"] + ["fn"] * (3 * bool(self.fns)) + ["keep"] * 3 + ["let"] * 2 + ["new"])
        if w == "run": out.append(f"( {self.named('A', env, out, d)} {self.named('V', env, out, d)} )")
        elif w == "runner": out.append(f"( {self.named('R', env, out, d)} {self.term('A', env, out, d + 1)} {self.named('V', env, out, d)} )")
        elif w == "user": out.append(f"( {self.named('U', env, out, d)} {self.term('A', env, out, d + 1)} )")
        elif w == "kept":
            how = f"{self.named('vA', env, out, d)} {self.term('A', env, out, d + 1)} {r.choice('TF')}"
            out.append(f"( kpr ( dyn Kpr @ Kp {{ 1 }} ) {how} )")
        elif w == "one":
            how = f"{self.term('A', env, out, d + 1)} {self.term('A', env, out, d + 1)} {r.choice('TF')}"
            self.bind("A", f"( one {how} )", env, out)
        elif w == "act": out.append(f"( act {self.named('X', env, out, d)} {self.named('V', env, out, d)} )")
        elif w == "fn":
            f = r.choice(self.fns)
            x = self.call(f, env, out, d)
            if f[2] == "v": out.append(x)
            else: self.bind(f[2], x, env, out)
        elif w == "let":
            t = r.choice(["A", "M", "S", "L", "X", "Y"] + [k + e for k in "ovhrm" for e in HELD])
            self.bind(t, self.term(t, env, out, d), env, out, mut=t[0] != "v" and r.random() < .4)
        elif w == "keep":
            c = [x for x in env if len(x[1]) > 1 and x[1][0] in "vrm" or len(x[1]) > 1 and x[1][0] == "h" and x[2]]
            if not c: return
            n, (k, e), _ = r.choice(c)
            x = self.term(e, env, out, d + 1)
            out.append({"v": f"( vec_push [{TY[e]}] {n} {x} )", "r": f"( rc_set [{TY[e]}] {n} {x} )", "h": f"= . {n} f {x}",
                        "m": f"( map_set [i {TY[e]}] {n} 1 {x} {KEYS} )"}[k])
        elif w == "new":
            c = [x for x in env if x[2]]
            if c:
                n, t, _ = r.choice(c)
                out.append(f"= {n} {self.term(t, env, out, d + 1)}")

    def function(self, name):
        r, text = self.r, ""
        for i in range(r.randint(0, 3)):
            ts = [r.choice(["V", "V", "A", "A", "M", "M", "D", "D", "E", "P", "U", "R", "S", "L", "X", "Y", "Q"] + [k + e for k in "ovhr" for e in HELD]) for _ in range(r.randint(1, 3))]
            ps = [(self.name("a"), t, False) for t in ts]
            env, out, back = list(ps), [], r.choice(["v", "v", "A", "A", "M", "D", "S", "L", "oA", "vA", "hA", "hM"])
            for _ in range(r.choice([1, 1, 2])): self.stmt(env, out, 2)
            if back != "v": out.append(f"^ {self.term(back, env, out, 2)}")
            sink = lambda t: "sink " if t not in "VQL" and r.random() < .3 else ""
            text += f"@ {name}_{i} " + " ".join(f"{sink(t)}{TY[t]} {n}" for n, t, _ in ps) + f" → {TY.get(back, 'v')} {{\n    " + "\n    ".join(out) + "\n}\n"
            self.fns.append((f"{name}_{i}", ts, back))
        env, out = [], []
        self.bind("V", "( mk 1 )", env, out)
        self.bind("V", "( mk 2 )", env, out)
        self.bind("Q", "( rc_new [( Vec i )] ( mk 3 ) )", env, out)
        out.append(f": ( Slice i ) w1 ( slice_from_vec [i] {env[0][0]} )")
        out.append(f": ( Slice i ) w2 ( slice_from_vec [i] ( rc_get [( Vec i )] {env[2][0]} ) )")
        for _ in range(r.randint(1, 4)): self.stmt(env, out, 0)
        last = self.term("L", env, out, 4) if r.random() < .4 else r.choice(["w1", "w1", "w2"])
        if r.random() < .4:
            last = self.bind("L", last, env, out)
            self.stmt(env, out, 1)
        return text + f"@ {name} → i {{\n    " + "\n    ".join(out) + f"\n    ^ ( first {last} )\n}}\n"


def nurlc(root, path):
    exe = next(p for p in (root + "/build/nurlc", root + "/bin/nurlc") if os.access(p, os.X_OK))
    p = subprocess.run([exe, path], env=dict(os.environ, NURL_STDLIB=root), stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                       text=True, errors="replace", timeout=120)
    return p.returncode == 0, p.stderr


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--count", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--made", action="store_true", help="closures that make closures and views, and who runs or keeps those")
    ap.add_argument("--base", metavar="REF|ROOT", help="another compiler to compare with")
    ap.add_argument("--keep", help="directory for the programs that are wrong")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    a = ap.parse_args()
    gen, prelude = (Made, MADE) if a.made else (Gen, PRELUDE)
    work = tempfile.mkdtemp(prefix="clofuzz.")
    if a.base and os.path.isdir(a.base + "/stdlib"): a.base = os.path.abspath(a.base)
    elif a.base:
        a.base = base_root(a.base, work)
        # (what its nurl.sh asks for: the runtime, and that sqlite3 is in it)
        shutil.copy(work + "/rt.o", a.base + "/stdlib/runtime.o")
        open(a.base + "/stdlib/runtime.sqlite3", "w").close()
    # What every program begins with has to be accepted, or a run says nothing.
    for root in [ROOT] + ([a.base] if a.base else []):
        with open(work + "/prelude.nu", "w") as f: f.write(prelude + "@ main → i { ^ 0 }\n")
        ok, err = nurlc(root, work + "/prelude.nu")
        if not ok: sys.exit(f"clofuzz: {root} refuses what every program begins with:\n{err}")
    fns = {k: gen(random.Random(f"{a.seed}:{k}")).function(f"p{k}") for k in range(a.count)}
    ill = []

    def ask(k):
        path = f"{work}/p{k}.nu"
        with open(path, "w") as f: f.write(prelude + fns[k] + f"\n@ main → i {{ ( nurl_println_int ( p{k} ) ) ^ 0 }}\n")
        ok, err = nurlc(ROOT, path)
        if not ok and re.search(r"no type|is not declared|expected|cannot assign|unterminated|nothing in scope|internal error", err): ill.append((k, err.split("\n")[0]))
        return k, ok, nurlc(a.base, path)[0] if a.base else None

    with ThreadPoolExecutor(a.jobs) as ex: said = list(ex.map(ask, range(a.count)))
    here = {k for k, ok, _ in said if ok}
    base = {k for k, _, ok in said if ok} if a.base else None
    # (About half of them are accepted. Next to none is a fault of the generator or
    # of the compiler, and a run that ran nothing is not a clean one.)
    for who, got in [("this nurlc", here)] + ([("the base", base)] if a.base else []):
        if len(got) * 10 < a.count:
            sys.exit(f"clofuzz: {who} accepts {len(got)} of {a.count} programs, where about half are right"
                     + (f"; p{ill[0][0]}: {ill[0][1][:200]}" if ill else ""))

    # Built many at once by this nurlc, where it takes them; the rest by the base's.
    def batch(job):
        root, ks = job
        name = f"{work}/b{ks[0]}{'h' if root == ROOT else 'o'}"
        with open(name + ".nu", "w") as f:
            f.write(prelude + "".join(fns[k] for k in ks) + "\n$ `stdlib/ext/env.nu`\n@ main → i {\n    : i which ( nurl_str_to_int ( nurl_argv 1 ) )\n"
                    + "".join(f"    ? == which {k} {{ ( nurl_println_int ( p{k} ) ) }} {{}}\n" for k in ks) + "    ^ 0\n}\n")
        sh = root + "/nurl.sh"
        b = subprocess.run([sh, name + ".nu", name], env=dict(os.environ, NURL_SAN="1", NURL_STDLIB=root, NURL_CACHE="0"),
                           capture_output=True, text=True, errors="replace", cwd=work)
        if b.returncode: return [(k, "unbuilt: " + next((l for l in (b.stderr + b.stdout).split("\n") if "error" in l.lower()), (b.stderr + b.stdout)[-200:])) for k in ks]
        res = []
        for k in ks:
            try: p = subprocess.run([name, str(k)], capture_output=True, text=True, errors="replace", timeout=60)
            except subprocess.TimeoutExpired: res.append((k, "timeout")); continue
            m = re.search(r"ERROR: (\w+Sanitizer): ([\w-]+)", p.stderr)
            # (A panic is an end that the language defines: a closure that gave its
            # one capture away was run again. Nothing was read after its end.)
            fine = p.returncode == 0 or "nurl panic:" in p.stderr
            res.append((k, None if fine and not m else (m.group(1) + " " + m.group(2)) if m else f"rc {p.returncode}"))
        return res

    jobs = [(ROOT, sorted(here)[i:i + 40]) for i in range(0, len(here), 40)]
    only = sorted((base or set()) - here)
    if a.base: jobs += [(a.base, only[i:i + 40]) for i in range(0, len(only), 40)]

    def run(jobs):
        with ThreadPoolExecutor(a.jobs) as ex: how = dict(x for r in ex.map(batch, jobs) for x in r)
        unbuilt = sorted(k for k in how if (how[k] or "").startswith("unbuilt"))
        if unbuilt: sys.exit(f"clofuzz: {len(unbuilt)} programs did not build, such as p{unbuilt[0]}: {how[unbuilt[0]]}")
        return how

    how = run(jobs)
    wrong = [k for k in sorted(here) if how[k]]
    # What both accept and this one has wrong: has the base it right?
    shared = [k for k in wrong if base and k in base]
    there = run([(a.base, shared[i:i + 40]) for i in range(0, len(shared), 40)])
    fault = {k: "the base refuses it" if k not in base else "it runs clean with the base" for k in wrong if k not in base or not there[k]} \
        if base is not None else dict.fromkeys(wrong, "")
    print(f"clofuzz: {a.count} programs, seed {a.seed}: {len(here)} accepted, {len(wrong)} of them wrong")
    if base is not None: wrong.sort(key=lambda k: k not in fault)
    for k in wrong[:20]: print(f"  p{k}: {how[k]}" + (f"  ({fault[k]})" if fault.get(k) else ""))
    if ill: print(f"  {len(ill)} ill-formed (the generator's fault), such as p{ill[0][0]}: {ill[0][1][:200]}")
    if base is not None:
        new = [k for k in only if not how[k]]
        print(f"against the base: {len(base)} accepted there, {len(wrong) - len(fault)} wrong in both, "
              f"{sum(1 for k in wrong if k not in base)} newly accepted and wrong, "
              f"{sum(1 for k in fault if k in base)} right there and wrong here, {len(only) - len(new)} wrong there and refused now, "
              f"{len(new)} newly refused and clean in their one run")
        if new: print("  such as " + ", ".join(f"p{k}" for k in new[:12]))
    if a.keep:
        os.makedirs(a.keep, exist_ok=True)
        for k in wrong + ([k for k in only if not how[k]] if a.base else []):
            shutil.copy(f"{work}/p{k}.nu", f"{a.keep}/{a.seed}_{'wrong' if k in wrong else 'refused'}_p{k}.nu")
    shutil.rmtree(work)
    if a.base: subprocess.run(["git", "-C", ROOT, "worktree", "prune"])
    return 1 if fault else 0


if __name__ == "__main__":
    sys.exit(main())
