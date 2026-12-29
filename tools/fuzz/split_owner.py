#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""A struct that several names own field by field, handed on in every way.

After `: ~ E x g  = . x under ( mk )` the new field is `x`'s and the others are
still `g`'s. What takes the value on, by `x` or by a further name of it, has to get
a copy, and each name goes on to release its own (AGORA-1692, 2007, 2015). SOURCES
are the ways `x` comes to view a value, WRITES what is given to its fields, on which
runs, and USES what takes the value on. Each combination is a function, and once more
the body of a closure, and has to

  * run clean under ASan and LSan, and
  * print what it prints where `x` owns its value to begin with (`OWNED`), or
  * be refused, where REFUSED says so (a form in there that is taken is held to the
    first two).

usage: split_owner.py [--only REGEX] [--jobs N] [--keep DIR]
  --only REGEX   only the forms `source.write.use.where` it matches
  --keep DIR     leave the programs in DIR
environment: NURLC (default build/nurlc), CLANG (default clang)
exit status: the number of forms that fail, at most 255
"""
import argparse
import collections
import concurrent.futures
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
NURLC = os.environ.get("NURLC", os.path.join(ROOT, "build", "nurlc"))
CLANG = os.environ.get("CLANG", "clang")
LIMIT = 600

PRELUDE = """$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
: E { i size String under String other }
: W { E e i n }
: X { W w i m }
: | V { A E Nil }
@ mk → E { ^ @ E { 1 ( string_from `the first text, long enough for the heap` ) ( string_from `another text, long enough for the heap` ) } }
@ mkw → W { ^ @ W { ( mk ) 1 } }
@ same E e → E { ^ e }
@ keep ( Vec E ) v sink E e → v { ( vec_push [E] v e ) }
@ keepw ( Vec E ) v sink W w → v { ( vec_push [E] v . w e ) }
@ keepo ( Vec E ) v sink ?E w → v { ?? w { T e → ( vec_push [E] v e ) F → {} } }
@ show E e → v { ( nurl_print ( string_data . e under ) ) ( nurl_print ` | ` ) ( nurl_println ( string_data . e other ) ) }
@ showv ( Vec E ) v → v { : ~ i k 0 ~ < k ( vec_len [E] v ) { ( show ( vec_at [E] v k ) ) = k + k 1 } }
"""

OWNED = ": ~ E x ( mk ) #"
SOURCES = {
    "binding": ": E g ( mk ) : ~ E x g #",
    "literal": ": E g @ E { 1 ( string_from `the first text, long enough for the heap` ) ( string_from `another text, long enough for the heap` ) } : ~ E x g #",
    "element": ": ( Vec E ) h ( vec_new [E] ) ( vec_push [E] h ( mk ) ) : ~ E x ( vec_at [E] h 0 ) #",
    "payload": ": ( Vec E ) h ( vec_new [E] ) ( vec_push [E] h ( mk ) ) : ?E o ( vec_pop [E] h ) ?? o { T got → { : ~ E x got # } F → {} }",
    "field": ": W w @ W { ( mk ) 2 } : ~ E x . w e #",
    "cursor": ": E g ( mk ) : ~ E w g : ~ E x w #",
    "call": ": E g ( mk ) : ~ E x ( same g ) #",
    "join": ": E g ( mk ) : E h ( mk ) : ~ E x ? > ( vec_len [E] out ) 5 h g #",
    "param": ": ~ E x p #",
}
FIRST = "= . x under ( string_from `the first one changed, long enough for the heap` )"
SECOND = "= . x other ( string_from `the second one changed, long enough for the heap` )"
WRITES = {
    "first": FIRST,
    "second": SECOND,
    "both": FIRST + " " + SECOND,
    "sometimes": "? > ( string_len . x other ) 3 { %s } {}" % FIRST,
    "not-now": "? < ( string_len . x other ) 3 { %s } {}" % FIRST,
    "second-sometimes": "? > ( string_len . x under ) 3 { %s } {}" % SECOND,
    "second-not-now": "? < ( string_len . x under ) 3 { %s } {}" % SECOND,
    "loop": ": ~ i q 0 ~ < q 2 { %s = q + q 1 }" % FIRST,
}
# What takes `N`, a name of the value: x itself, y a name of x, z a name of y.
OF_NAME = {
    "sink": "( keep out N )",
    "literal": ": W l @ W { N 3 } ( keep out . l e )",
    "shown": ": W l @ W { N 3 } ( show . l e )",
    "option": ": ?E l @ ?E { T N } ?? l { T q → ( keep out q ) F → {} }",
    "option-arg": "( keepo out @ ?E { T N } )",
    "literal-arg": "( keepw out @ W { N 3 } )",
    "nested": ": X l @ X { @ W { N 3 } 4 } ( keep out . . l w e )",
    "enum": ": V l @ V { A N } ?? l { A q → ( keep out q ) Nil → {} }",
    "slice": ": [ E l [ E | N N ] ( keep out . l 1 )",
    "store": ": ~ W l ( mkw ) = . l e N ( keep out . l e )",
    "assign": ": ~ E l ( mk ) = l N ( keep out l )",
    "and-x": ": W l @ W { N 3 } ( keep out . l e ) ( keep out x )",
    "twice": ": W l @ W { N 3 } : W m @ W { N 3 } ( keep out . l e ) ( keep out . m e )",
    "arm": ": W l ? > ( vec_len [E] out ) 5 @ W { ( mk ) 3 } @ W { N 3 } ( keep out . l e )",
    "captured": ": ( @ v ) c \\ → v { ( keep out N ) } ( c )",
}
NAMES = {"x": "", "y": ": E y x ", "z": ": E y x : ~ E z y "}
USES = {n + "-" + u: (NAMES[n] + t).replace("N ", n + " ") for n in NAMES for u, t in OF_NAME.items()}
Y = ": W l @ W { y 3 } ( keep out . l e )"
CHANGED = "( string_from `changed later on, long enough for the heap` )"
USES.update({
    "first-later": ": E y x = . x under %s ( show x ) %s" % (CHANGED, Y),
    "second-later": ": E y x = . x other %s ( show x ) %s" % (CHANGED, Y),
    "own-field": ": ~ E y x = . y other %s %s" % (CHANGED, Y),
    "own-field-sink": ": ~ E y x = . y other %s ( keep out y )" % CHANGED,
    "back": ": E y x = x y ( keep out x )",
    "fresh": ": ~ E y x = y ( mk ) " + Y,
    "by-call": ": E y ( same x ) " + Y,
    "by-join": ": E y ? > ( vec_len [E] out ) 5 ( mk ) x " + Y,
    "in-loop": ": ~ i p 0 ~ < p 2 { : E y x %s = . x under %s = p + p 1 }" % (Y, CHANGED),
})
# What is handed back: the type, the literal around a name `N` of the value, and how to
# look at it.
OF_RETURN = {
    "ret": ("E", "N", "( show r )"),
    "ret-literal": ("W", "@ W { N 3 }", "( show . r e )"),
    "ret-option": ("?E", "@ ?E { T N }", "?? r { T e → ( show e ) F → {} }"),
    "ret-nested": ("X", "@ X { @ W { N 3 } 4 }", "( show . . r w e )"),
    "ret-enum": ("V", "@ V { A N }", "?? r { A e → ( show e ) Nil → {} }"),
}
RETURNS = {n + "-" + u: (ty, NAMES[n], v, look) for n in NAMES for u, (ty, v, look) in OF_RETURN.items()}


# The forms that read a name whose value went, or may have gone, to another: refused.
ALL = tuple(SOURCES)
BORROWED = ("element", "call", "param")
REFUSED = {
    "back": ALL, "y-store": ALL,
    "x-sink": BORROWED, "y-sink": BORROWED, "z-sink": BORROWED, "own-field-sink": BORROWED,
    "x-store": ("element", "payload", "field", "call", "join"), "z-store": ("element", "payload", "field", "call", "join"),
    "x-and-x": tuple(s for s in ALL if s != "field"), "z-and-x": tuple(s for s in ALL if s != "field"),
    "y-and-x": BORROWED + ("payload",),
    "x-assign": ("param",), "y-assign": ("param",), "z-assign": ("param",),
    "y-slice": ("payload",), "y-twice": ("payload",), "in-loop": ("payload",),
}


def refused(source, write, use, where):
    # (A name is not read after the field it views was replaced a second time.)
    if use == "first-later" and FIRST in WRITES[write] or use == "second-later" and SECOND in WRITES[write]:
        return True
    # (…nor a parameter's value stored where the closure that was lent it ends later.)
    if source == "param" and where == "closure" and use in ("x-store", "z-store"):
        return True
    return source in REFUSED.get(use, ())


def function(source, write, use, where, name):
    """One line: `@ name ( Vec E ) out → v`, which does it all. `p` is a value of its caller's."""
    body = OWNED if source == "owned" else SOURCES[source]
    if use in RETURNS:
        ty, named, value, look = RETURNS[use]
        body = body.replace("#", "%s %s^ %s" % (WRITES[write], named, value.replace("N", use[0])))
        if source == "payload":
            body += " ^ " + value.replace("N", "( mk )")
        if where == "closure":
            return "@ %s ( Vec E ) out → v { : E p ( mk ) : ( @ %s ) go \\ → %s { %s } : %s r ( go ) %s ( show p ) }\n" % (name, ty, ty, body, ty, look)
        return "@ %s_of ( Vec E ) out E p → %s { %s } @ %s ( Vec E ) out → v { : E p ( mk ) : %s r ( %s_of out p ) %s ( show p ) }\n" % (
            name, ty, body, name, ty, name, look)
    body = body.replace("#", WRITES[write] + " " + USES[use])
    if where == "closure":
        body = ": E p ( mk ) : ( @ v ) go \\ → v { %s } ( go )" % body
        return "@ %s ( Vec E ) out → v { %s ( show p ) }\n" % (name, body)
    return "@ %s_of ( Vec E ) out E p → v { %s } @ %s ( Vec E ) out → v { : E p ( mk ) ( %s_of out p ) ( show p ) }\n" % (name, body, name, name)


def program(source, write, where, uses, out):
    """use -> `refused …`, `text …` or `FAIL …`."""
    got, todo = {}, []
    lines = {}
    for u in uses:
        lines[u] = function(source, write, u, where, "f_" + u.replace("-", "_"))
        todo.append(u)
    base = os.path.join(out, "%s.%s.%s" % (source, write, where))
    env = dict(os.environ, NURL_STDLIB=ROOT)
    while todo:
        first = PRELUDE.count("\n") + 1
        text = PRELUDE + "".join(lines[u] for u in todo) + "@ main → i {\n    : i only ? > ( nurl_argv_count ) 1 ( nurl_str_to_int ( nurl_argv_get 1 ) ) -1\n"
        for k, u in enumerate(todo):
            text += "    ? | < only 0 == only %d { ( nurl_println `== %s` ) : ( Vec E ) out ( vec_new [E] ) ( f_%s out ) ( showv out ) } {}\n" % (k, u, u.replace("-", "_"))
        text += "    ( nurl_println `== end` )\n    ^ 0\n}\n"
        with open(base + ".nu", "w") as f:
            f.write(text)
        with open(base + ".ll", "w") as f:
            c = subprocess.run([NURLC, "--sanitize-address", base + ".nu"], cwd=ROOT, stdout=f, stderr=subprocess.PIPE, text=True, env=env, timeout=LIMIT)
        if c.returncode == 0:
            break
        said = {}
        for m in re.finditer(r"\.nu:(\d+):\d+: error: (.*)", c.stderr):
            k = int(m.group(1)) - first
            if 0 <= k < len(todo):
                said.setdefault(todo[k], m.group(2))
        if not said:
            return dict(got, **{u: "FAIL the compiler said: " + c.stderr.strip()[:200].replace("\n", " ") for u in todo})
        got.update((u, "refused " + m) for u, m in said.items())
        todo = [u for u in todo if u not in said]
    if not todo:
        return got
    c = subprocess.run([CLANG, "-O0", "-fsanitize=address", "-Wno-override-module", base + ".ll", RUNTIME, "-lm", "-lpthread", "-ldl", "-o", base + ".x"],
                       capture_output=True, text=True, timeout=LIMIT)
    if c.returncode:
        return dict(got, **{u: "FAIL clang said: " + c.stderr[:200] for u in todo})
    env = dict(os.environ, LSAN_OPTIONS="use_stacks=0:use_registers=0", ASAN_OPTIONS="detect_leaks=1:detect_stack_use_after_return=1")

    def run(*args):
        return subprocess.run([base + ".x", *args], env=env, capture_output=True, text=True, errors="replace", timeout=LIMIT)
    r = run()
    if r.returncode == 0:
        parts = re.split(r"^== (.*)\n", r.stdout, flags=re.M)
        said = dict(zip(parts[1::2], parts[2::2]))
        got.update((u, "text " + said[u] if u in said and "end" in said else "FAIL it ran, and printed nothing of this form") for u in todo)
    else:
        # (Which of them: each alone. None, and they fail together: then all of them do.)
        def fault(r):
            m = re.search(r"ERROR: \w+Sanitizer: (detected memory leaks|[\w-]+)", r.stderr)
            return "FAIL " + (m.group(1) if m else "exit status %d" % r.returncode)
        whole = fault(r) + ", run after the others of its program"
        for k, u in enumerate(todo):
            r = run(str(k))
            got[u] = "text " + r.stdout.split("\n", 1)[1].replace("== end\n", "") if r.returncode == 0 and "\n== end\n" in r.stdout else fault(r)
        if all(got[u].startswith("text") for u in todo):
            got.update((u, whole) for u in todo)
    os.unlink(base + ".x")
    return got


def main():
    global RUNTIME
    ap = argparse.ArgumentParser(usage=__doc__)
    ap.add_argument("--only", default="")
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    ap.add_argument("--keep")
    a = ap.parse_args()
    groups = collections.defaultdict(list)
    for s in SOURCES:
        for w in WRITES:
            for h in ("function", "closure"):
                for u in [*USES, *RETURNS]:
                    if re.search(a.only, "%s.%s.%s.%s" % (s, w, u, h)):
                        groups[s, w, h].append(u)
                        if u not in groups["owned", w, h]:
                            groups["owned", w, h].append(u)
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.realpath(a.keep or tmp)
        os.makedirs(out, exist_ok=True)
        RUNTIME = os.path.join(out, "runtime_san.o")
        subprocess.run([CLANG, "-c", "-O1", "-g", "-fsanitize=address", "-fno-omit-frame-pointer",
                        os.path.join(ROOT, "stdlib", "runtime.c"), "-o", RUNTIME], check=True, cwd=ROOT)
        with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
            jobs = {g: pool.submit(program, *g, us, out) for g, us in groups.items()}
            got = {(*g, u): v for g, j in jobs.items() for u, v in j.result().items()}
    count, bad = collections.Counter(), 0
    for (s, w, h, u), v in sorted(got.items()):
        if s == "owned" and not v.startswith("FAIL"):
            continue
        kind, wrong = v.split(" ", 1)[0], ""
        right = got["owned", w, h, u]
        if kind == "text":
            kind = "clean"
            if right.startswith("text") and v != right:
                wrong = "prints other texts than where x owns its value: %r, not %r" % (v[5:], right[5:])
        elif kind == "refused":
            if not refused(s, w, u, h):
                wrong = "newly refused: " + v[8:]
        else:
            wrong = v[5:]
        count["FAIL" if wrong else kind] += 1
        if wrong:
            bad += 1
            print("%s.%s.%s.%s: %s" % (s, w, u, h, wrong[:260]))
    # (Where the owned one is refused there is nothing to compare with.)
    lone = sum(1 for (s, w, h, u), v in got.items() if s != "owned" and v.startswith("text") and not got["owned", w, h, u].startswith("text"))
    print("split_owner: %d forms: %s (%d of them with no text to compare)" % (sum(1 for g in got if g[0] != "owned"), ", ".join("%d %s" % (n, k) for k, n in sorted(count.items())), lone))
    sys.exit(min(bad, 255))


if __name__ == "__main__":
    main()
