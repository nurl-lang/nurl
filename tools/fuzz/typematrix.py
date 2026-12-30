#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""Every construct with a value of every type in every one of its places.

The invariant (AGORA-1379): what nurlc accepts, LLVM accepts. A type
confusion is a pair — this construct, that type — so the pairs are listed
and all of them are compiled, instead of hoping a random program holds the
one that breaks:

  * ONE: a construct with one place (`: i r $`, `( take_s $ )`,
    `?? $ { … }`), compiled with a value of each type;
  * DECLARED: a place of a declared type (a field, a parameter, a return)
    for every type, given a value of every type;
  * TWO: a construct with two places (`+ $ $`, `? c $ $`, `= m $`),
    compiled with every ordered pair of types;
  * OWN: a value in uses of its own type (stored, replaced, read back,
    handed over), nearly all valid: worth running (--run).

Each value comes in up to three FORMS, which nurlc lowers differently: a
parameter, a mutable local, and a call's result.

For every program:
  exit 0    llvm-as (which verifies) must accept the module, and with
            --backend clang must compile it: else `llvm: …`;
  exit > 0  stderr must hold a `file:line:col: error: …` whose line and
            column lie in the file, followed by the source line and a
            caret, and must not show the compiler's own spellings
            (`i8*`, `%r4`, `{ i1, … }`): else `diag: …`;
  a signal, a time-out, an empty stderr, an `internal error`: `crash: …`;
  with --cures, the program must compile (llvm-as included) once the code
            of the message's `Write '…'` stands in the value's place: else
            `cure: …`. The summary counts what that was asked of;
  with --run, what AddressSanitizer says of the program: `asan: …`.

    python3 tools/fuzz/typematrix.py                 # all of them
    python3 tools/fuzz/typematrix.py --only 'cast'   # contexts whose name matches
    python3 tools/fuzz/typematrix.py --shard 1/4 --backend
    python3 tools/fuzz/typematrix.py --only '^own ' --run    # and run them

Findings are grouped by what was said with the names and numbers taken
out, and one program of each group is written to --out. Exit 1 on any.
FUZZ_SUMMARY=path.json writes the counts for tools/fuzz/report.py.
"""
import argparse
import collections
import concurrent.futures as cf
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# ── the program every case is written into ──────────────────────────

IMPORTS = {
    "string": "$ `stdlib/core/string.nu`",
    "vec": "$ `stdlib/core/vec.nu`",
    "rc": "$ `stdlib/std/rc.nu`",
}

# name -> its declaration; a program holds the ones it (or one it holds) names.
DECLS = collections.OrderedDict([
    ("Pt", ": Pt { i x i y }"),
    ("One", ": One { i x }"),
    ("Own", ": Own { String name i n }"),
    ("Color", ": | Color { Red Green Blue }"),
    ("Ev", ": | Ev { Click i i Named String Stop }"),
    ("Er", ": | Er { Bad i Worse }"),
    ("Pair2", ": Pair2 [A B] { A first B second }"),
    ("Speak", "% Speak [T] { @ speak T x → i }\n% Speak Pt { @ speak Pt p → i { ^ . p x } }"),
    ("side", "@ side → v { }"),
])


def prelude(text):
    text = text.replace("speak", "Speak")
    want = [k for k in DECLS if re.search(rf"\b{k}\b", text)]
    if "Speak" in want and "Pt" not in want:
        want.append("Pt")
    return [DECLS[k] for k in DECLS if k in want]


# type name -> (spelling, an expression that makes one, imports)
TYPES = collections.OrderedDict([
    ("i", ("i", "7", ())),
    ("u", ("u", "# u 7", ())),
    ("i8", ("i8", "# i8 7", ())),
    ("i32", ("i32", "# i32 7", ())),
    ("u16", ("u16", "# u16 7", ())),
    ("u64", ("u64", "# u64 7", ())),
    ("f", ("f", "1.5", ())),
    ("f32", ("f32", "# f32 1.5", ())),
    ("b", ("b", "T", ())),
    ("s", ("s", "`txt`", ())),
    ("v128", ("v128", "( nurl_v128_zero )", ())),
    ("Pt", ("Pt", "@ Pt { 1 2 }", ())),
    ("One", ("One", "@ One { 1 }", ())),
    ("Own", ("Own", "@ Own { ( string_from `a` ) 1 }", ("string",))),
    ("Color", ("Color", "@ Color { Red }", ())),
    ("Ev", ("Ev", "@ Ev { Click 1 2 }", ("string",))),
    ("opt_i", ("?i", "@ ?i { T 3 }", ())),
    ("opt_Str", ("?String", "@ ?String { T ( string_from `a` ) }", ("string",))),
    ("opt_Pt", ("?Pt", "@ ?Pt { T @ Pt { 1 2 } }", ())),
    ("res_i", ("!i Er", "@ !i Er { T 3 }", ())),
    ("res_Str", ("!String Er", "@ !String Er { T ( string_from `a` ) }", ("string",))),
    ("sl_i", ("[i", "[ i | 1 2 3 ]", ())),
    ("sl_Str", ("[String", "[ String | ( string_from `a` ) ]", ("string",))),
    ("String", ("String", "( string_from `a` )", ("string",))),
    ("Vec_i", ("( Vec i )", "( vec_new [i] )", ("vec",))),
    ("Vec_Str", ("( Vec String )", "( vec_new [String] )", ("vec", "string"))),
    ("Rc_i", ("( Rc i )", "( rc_new [i] 3 )", ("rc",))),
    ("P_is", ("( Pair2 i s )", "@ ( Pair2 i s ) { 1 `a` }", ())),
    ("fn_ii", ("( @ i i )", "\\ i q → i { ^ + q 1 }", ())),
    ("fn_v", ("( @ v )", "\\ → v { }", ())),
    ("dyn", ("%Speak", "( dyn Speak @ Pt { 1 2 } )", ())),
    ("ptr_i", ("*i", "# *i 0", ())),
    ("ptr_u", ("*u", "# *u 0", ())),
    ("ptr_Pt", ("*Pt", "# *Pt 0", ())),
])

# ── places ──────────────────────────────────────────────────────────
# `$` is the place, `$2` the second one. A context is statements of a
# function that returns i, unless it names its own function with RET.
# `{T}` in a DECLARED context runs over every type's spelling.

ONE = collections.OrderedDict([
    # bindings
    ("let-inferred", ": r $"),
    ("let-mut-inferred", ": ~ r $"),
    ("let-mut-then-use", ": ~ r $\n    : r2 r"),
    ("statement", "$"),
    # operators, the other operand an i
    ("not", ": r ! $"),
    ("complement", ": r ~ $"),
    ("shift-count", ": r << 1 $"),
    ("add-lit", ": r + $ 1"),
    ("add-lit-left", ": r + 1 $"),
    ("add-flit", ": r + $ 1.5"),
    ("eq-lit", ": r == $ 0"),
    ("eq-lit-left", ": r == 0 $"),
    ("mod-lit", ": r % $ 2"),
    ("div-zero", ": r / $ 0"),
    ("and-true", ": r & $ T"),
    ("and-true-left", ": r & T $"),
    ("andand", ": r && $ T"),
    ("oror-right", ": r || F $"),
    ("sizeof-let", ": r + Z i $"),
    # control flow
    ("if-cond", "? $ { ^ 1 } { ^ 2 }"),
    ("if-cond-value", ": r ? $ 1 2"),
    ("while-cond", "~ $ { break }"),
    ("foreach", "~ e $ { : e2 e }"),
    ("foreach-named", ": zz $\n    ~ e zz { : e2 e }"),
    ("then-only-value", ": r ? c0 $ { ^ 3 }"),
    ("block-value", ": r { : i q 1 $ }"),
    ("block-value-if", ": r ? c0 { $ } { $ }"),
    ("defer-body", "; { : r $ }"),
    ("loop-body", "~ F { : r $ }"),
    ("break-value", "~ T { ? c0 { break } { $ } }"),
    # matching
    ("match-wild", ": r ?? $ { _ → 1 }"),
    ("match-int", ": r ?? $ { 1 → 10 2 → 20 _ → 0 }"),
    ("match-str", ": r ?? $ { `a` → 10 _ → 0 }"),
    ("match-float", ": r ?? $ { 1.5 → 10 _ → 0 }"),
    ("match-opt", ": r ?? $ { T x → 1 F → 0 }"),
    ("match-opt-use", "?? $ { T x → { : y x } F → {} }"),
    ("match-res", ": r ?? $ { T x → 1 F e → 0 }"),
    ("match-res-use", "?? $ { T x → { : y x } F e → { : z e } }"),
    ("match-bool", ": r ?? $ { T → 1 F → 0 }"),
    ("match-color", ": r ?? $ { Red → 1 Green → 2 _ → 0 }"),
    ("match-orpat", ": r ?? $ { Red | Green → 1 Blue → 0 }"),
    ("match-ev", ": r ?? $ { Click a b → + a b Named s → 1 Stop → 0 }"),
    ("match-ev-guard", ": r ?? $ { Click a b ? > a b → a _ → 0 }"),
    ("match-opt-lit", ": r ?? $ { T 3 → 1 T x → 2 F → 0 }"),
    ("match-arm-value", ": r ?? c0 { T → $ F → $ }"),
    ("match-guard", ": r ?? 5 { 5 ? $ → 1 _ → 0 }"),
    # parts
    ("part-0", ": r . $ 0"),
    ("part-1", ": r . $ 1"),
    ("part-2", ": r . $ 2"),
    ("part-9", ": r . $ 9"),
    ("part-x", ": r . $ x"),
    ("part-nosuch", ": r . $ nosuch"),
    ("part-ptr", ": r . $ ptr"),
    ("part-length", ": r . $ length"),
    ("part-expr", ": r . $ + 0 1"),
    ("part-name-index", ": i ix 0\n    : r . $ ix"),
    ("part-of-part", ": r . . $ x x"),
    ("index-with", ": zz [ i | 1 2 ]\n    : r . zz $"),
    ("vec-index-with", ": zz ( vec_new [i] )\n    : r ( vec_get [i] zz $ )"),
    ("store-part-0", ": ~ zz $\n    = . zz 0 1"),
    ("store-part-x", ": ~ zz $\n    = . zz x 1"),
    ("store-part-index", ": ~ zz [ i | 1 2 ]\n    = . zz $ 1"),
    ("store-in-slice", ": ~ zz [ i | 1 2 ]\n    = . zz 0 $"),
    ("store-in-field", ": ~ Pt zz @ Pt { 1 2 }\n    = . zz x $"),
    ("store-in-own", ": ~ Own zz @ Own { ( string_from `q` ) 1 }\n    = . zz name $"),
    # literals
    ("agg-first", ": r @ Pt { $ 2 }"),
    ("agg-last", ": r @ Pt { 1 $ }"),
    ("agg-own", ": r @ Own { $ 1 }"),
    ("agg-enum", ": r @ Ev { Click 1 $ }"),
    ("agg-enum-own", ": r @ Ev { Named $ }"),
    ("agg-enum-head", ": r @ Ev { $ }"),
    ("agg-opt", ": r @ ?i { T $ }"),
    ("agg-opt-tag", ": r @ ?i { $ 1 }"),
    ("agg-opt-none", ": r @ ?i { F $ }"),
    ("agg-res-ok", ": r @ !i Er { T $ }"),
    ("agg-res-err", ": r @ !i Er { F $ }"),
    ("agg-generic", ": r @ ( Pair2 i s ) { 1 $ }"),
    ("agg-extra", ": r @ One { 1 $ }"),
    ("slice-lit", ": r [ i | 1 $ ]"),
    ("slice-lit-str", ": r [ String | $ ]"),
    ("slice-lit-pt", ": r [ Pt | $ $ ]"),
    # calls
    ("call-value", ": r ( $ )"),
    ("call-binding", ": zz $\n    : r ( zz )"),
    ("call-binding-1", ": zz $\n    : r ( zz 1 )"),
    ("arg-extra", "( side $ )"),
    ("arg-print", "( nurl_print $ )"),
    ("arg-generic", ": r ( idg [i] $ )"),
    ("arg-generic-pt", ": r ( idg [Pt] $ )"),
    ("arg-method", ": r ( speak $ )"),
    ("arg-dyn", ": r ( dyn Speak $ )"),
    ("arg-named", ": r ( dflt a: $ )"),
    ("arg-named-2", ": r ( dflt 1 b: $ )"),
    ("arg-vec-push", ": zz ( vec_new [i] )\n    ( vec_push [i] zz $ )"),
    ("arg-vec-self", "( vec_push [i] $ 1 )"),
    ("arg-vec-len", ": r ( vec_len [i] $ )"),
    ("arg-string", "( string_push_str $ `x` )"),
    ("arg-string-2", ": zz ( string_new )\n    ( string_push_str zz $ )"),
    ("closure-body", ": r \\ → i { ^ $ }"),
    ("closure-body-value", ": r \\ → i { $ }"),
    ("closure-capture", ": zz $\n    : r \\ → i { : q zz ^ 1 }"),
    ("closure-capture-use", ": zz $\n    : r \\ → i { ^ + zz 1 }"),
    ("try", ": r \\ $"),
    ("try-statement", "\\ $"),
    ("dyn-call", ": zz ( dyn Speak @ Pt { 1 2 } )\n    : r ( speak zz $ )"),
    ("select-chan", "?? { [i] $ → o { } _ → { } }"),
    ("assign-to", "= $ 1"),
    ("ret", "^ $"),
])

DECLARED = collections.OrderedDict([
    ("let", ": {T} r $"),
    ("let-mut", ": ~ {T} r $"),
    ("cast", ": r # {T} $"),
    ("cast-idx", ": r # {T} $ 0"),
    ("assign", "= m $"),
    ("arg", "( take m $ )"),
    ("arg-sink", "( eat $ )"),
    ("arg-inout", ": ~ zz $\n    ( edit zz )"),
    ("arg-inout-direct", "( edit $ )"),
    ("generic-arg", ": r ( idg [{G}] $ )"),
    ("slice-elem", ": r [ {T} | $ ]"),
    ("opt-payload", ": r @ ?{T} { T $ }"),
    ("res-payload", ": r @ !{T} Er { T $ }"),
    ("err-payload", ": r @ !i {T} { F $ }"),
    ("generic-field", ": r @ ( Pair2 {G} i ) { $ 1 }"),
    ("closure-ret", ": r \\ → {T} { ^ $ }"),
    ("closure-ret-value", ": r \\ → {T} { $ }"),
    ("closure-arg", ": f0 \\ {T} q → i { ^ 1 }\n    : r ( f0 $ )"),
    ("field-store", "= . hold h $"),
    ("field-literal", ": r @ Holder { $ 1 }"),
    ("enum-payload", ": r @ HoldE { Has $ }"),
    ("vec-push", ": zz ( vec_new [{G}] )\n    ( vec_push [{G}] zz $ )"),
    ("ret-typed", "RET {T}|^ $"),
    ("ret-typed-value", "RET {T}|$"),
    ("ret-opt", "RET ?{T}|^ $"),
    ("ret-if", "RET {T}|? c0 { ^ $ } { ^ $ }"),
    ("try-in-opt", "RET ?{T}|: r \\ $\n    ^ @ ?{T} { F }"),
    ("try-in-res", "RET !{T} Er|: r \\ $\n    ^ @ !{T} Er { F @ Er { Worse } }"),
    ("global", "TOP : {T} g_x $|: r g_x"),
    ("default", "TOP @ dd i a {T} b = $ → i { ^ a }|: r ( dd 1 )"),
])

# A place in uses of its own type: valid programs, nearly all of them, where
# the value sits in a container, is replaced, read back and handed over.
# What LLVM thinks of the code for a type the compiler accepts is asked here.
OWN = collections.OrderedDict([
    ("own slice-mut", ": i k 0\n    : ~ [{T} zz [ {T} | $ $ ]\n    = zz [ {T} | $ ]\n    : r . zz k"),
    ("own slice-store", ": ~ [{T} zz [ {T} | $ ]\n    = . zz 0 $\n    : r . zz 0"),
    ("own slice-sink", ": i k 0\n    : [{T} zz [ {T} | $ ]\n    ( eat . zz k )"),
    ("own slice-bound-sink", ": i k 0\n    : [{T} zz [ {T} | $ ]\n    : {T} e . zz k\n    ( eat e )"),
    ("own slice-each", "~ q [ {T} | $ $ ] { : r q }"),
    ("own slice-join", ": ~ [{T} zz [ {T} | $ ]\n    : ~ [{T} r ? c0 zz [ {T} | $ $ ]"),
    ("own slice-captured", ": ~ [{T} zz [ {T} | $ ]\n    : r \\ → v { = zz [ {T} | $ ] }\n    ( r )"),
    ("own opt-mut", ": ~ ?{T} zz @ ?{T} { T $ }\n    = zz @ ?{T} { F }\n    ? c0 { = zz @ ?{T} { T $ } } {}"),
    ("own opt-match", "?? @ ?{T} { T $ } { T q → { : r q } F → { } }"),
    ("own opt-match-value", ": r ?? @ ?{T} { T $ } { T q → q F → $ }"),
    ("own res-match", "?? @ !{T} Er { T $ } { T q → { : r q } F _ → { } }"),
    ("own if-assign", ": ~ {T} zz $\n    ? c0 { = zz $ } {}\n    : r zz"),
    ("own if-sink", ": ~ {T} zz ? c0 $ $\n    ( eat zz )"),
    ("own loop-assign", ": ~ {T} zz $\n    : ~ i n 0\n    ~ < n 2 { = zz $ = n + n 1 }"),
    ("own field-swap", ": Holder zz @ Holder { $ 1 }\n    = . hold h $\n    : r . hold h"),
    ("own holder-sink", ": Holder zz @ Holder { $ 1 }\n    : {T} e . zz h\n    ( take e $ )"),
    ("own holder-match", "?? @ HoldE { Has $ } { Has q → { : r q } Nope → { } }"),
    ("own captured", ": {T} zz $\n    : r \\ → v { ( take zz zz ) }\n    ( r )"),
    ("own captured-assign", ": ~ {T} zz $\n    : r \\ → v { = zz $ }\n    ( r )"),
    ("own closure-returns", ": r \\ → {T} { : {T} e $ ^ e }\n    : e2 ( r )"),
    ("own vec-pop", ": zz ( vec_new [{G}] )\n    ( vec_push [{G}] zz $ )\n    : r ( vec_pop [{G}] zz )"),
    ("own vec-get", ": i k 0\n    : zz ( vec_new [{G}] )\n    ( vec_push [{G}] zz $ )\n    ?? ( vec_get [{G}] zz k ) { T q → { : r q } F → { } }"),
    ("own generic-pair", ": zz @ ( Pair2 {G} {G} ) { $ $ }\n    : r . zz second"),
])

BINOPS = ["+", "-", "*", "/", "%", "<", ">", "==", "!=", "<=", ">=",
          "<<", ">>", "&", "|", "^^", "&&", "||"]

TWO = collections.OrderedDict(
    [("op " + op, ": r " + op + " $ $2") for op in BINOPS] + [
        ("if-join", ": r ? c0 $ $2"),
        ("if-join-block", ": r ? c0 { : i q 1 $ } { $2 }"),
        ("match-join", ": r ?? c0 { T → $ F → $2 }"),
        ("match-join-wild", ": r ?? 3 { 1 → $ _ → $2 }"),
        ("slice-lit-2", ": r [ i | $ $2 ]"),
        ("index", ": r . $ $2"),
        ("store-index", ": ~ zz $\n    = . zz 0 $2"),
        ("store-x", ": ~ zz $\n    = . zz x $2"),
        ("reassign-inferred", ": ~ zz $\n    = zz $2"),
        ("call-with", ": zz $\n    : r ( zz $2 )"),
        ("closure-two-rets", ": r \\ → i { ? c0 { ^ $ } {} ^ $2 }"),
    ])

FORMS = ("param", "local", "expr")


def generic_word(sp):
    """A type as a call's `[…]` argument: a slice has no spelling there."""
    return None if sp.startswith("[") or sp.startswith("!") else sp


def build(name, body, holes, form, declared=None):
    """The program for one case; None when the case cannot be written."""
    imports, params, locals_, top = set(), [], [], []
    ret = "i"
    value_tail = False
    if body.startswith("RET "):
        ret, body = body[4:].split("|", 1)
        value_tail = "^" not in body  # the body's last value is the result
    if body.startswith("TOP "):
        t, body = body[4:].split("|", 1)
        top.append(t)
        form = "expr"
    use = {}
    for slot, ty in holes.items():
        sp, ex, im = TYPES[ty]
        imports.update(im)
        n = "h" + slot[1:]
        if form == "param":
            params.append(f"{sp} {n}")
            use[slot] = n
        elif form == "local":
            locals_.append(f": ~ {sp} {n} {ex}")
            use[slot] = n
        else:
            use[slot] = ex
    text = "\n    ".join([body])
    alltext = "\n".join(top + [text, ret])
    if declared:
        sp, ex, im = TYPES[declared]
        imports.update(im)
        if "{G}" in alltext and generic_word(sp) is None:
            return None
    helpers = []
    decl_sp = TYPES[declared][0] if declared else None

    def fill(t):
        if "$2" in t:
            t = t.replace("$2", use["$2"])
        t = t.replace("$", use.get("$", ""))
        if declared:
            t = t.replace("{T}", decl_sp).replace("{G}", decl_sp)
        return t

    text, ret = fill(text), fill(ret)
    top = [fill(t) for t in top]
    joined = "\n".join(top + [text])
    if declared:
        dex = TYPES[declared][1]
        if re.search(r"\bm\b", text):
            locals_.append(f": ~ {decl_sp} m {dex}")
        if "( take " in text:
            helpers.append(f"@ take {decl_sp} a {decl_sp} b → i {{ ^ 1 }}")
        if "( eat " in text:
            helpers.append(f"@ eat sink {decl_sp} a → i {{ ^ 1 }}")
        if "( edit " in text:
            helpers.append(f"@ edit inout {decl_sp} a → i {{ ^ 1 }}")
        if "Holder" in text or ". hold " in text:
            helpers.append(f": Holder {{ {decl_sp} h i n }}")
            if ". hold " in text:
                locals_.append(f": ~ Holder hold @ Holder {{ {dex} 1 }}")
        if "HoldE" in text:
            helpers.append(f": | HoldE {{ Has {decl_sp} Nope }}")
    if "( idg " in joined:
        helpers.append("@ idg [A] sink A a → A { ^ a }")
    if "( dflt " in joined:
        helpers.append("@ dflt i a i b = 2 → i { ^ + a b }")
    everything = "\n".join(helpers + top + [text] + locals_ + params + [ret])
    everything += " ".join(TYPES[t][1] for t in holes.values())
    pre = prelude(everything)
    everything += "\n".join(pre)
    if "vec_" in everything or "( Vec" in everything:
        imports.add("vec")
    if "string_" in everything or "String" in everything:
        imports.add("string")
    if "[i] $ →" in body:
        imports.add("chan")
    lines = [IMPORTS[k] for k in ("string", "vec", "rc") if k in imports]
    if "chan" in imports:
        lines.append("$ `stdlib/std/channel.nu`")
    lines += pre + helpers + top
    ptail = "" if ret != "i" or value_tail else "\n    ^ 0"
    if body.lstrip().startswith("^") or body.startswith("? $ { ^"):
        ptail = ""
    unsafe = "unsafe " if "*" in "".join(params + locals_ + [text, ret]) else ""
    psig = " ".join(["b c0"] + params)
    lines.append(f"{unsafe}@ probe {psig} → {ret} {{")
    for x in locals_:
        lines.append("    " + x)
    lines.append("    " + text + ptail)
    lines.append("}")
    # The probe has to be reached, or its code is never lowered.
    args = " ".join(["T"] + [TYPES[t][1] for _, t in holes.items()] if form == "param" else ["T"])
    munsafe = "unsafe " if "*" in ret or (form == "param" and "# *" in args) else ""
    lines.append(f"{munsafe}@ main → i {{")
    lines.append(f"    ( probe {args} )" if ret == "v" else f"    : pr ( probe {args} )")
    lines.append("    ^ 0")
    lines.append("}")
    return "\n".join(lines) + "\n", list(use.values())


def cases(only, forms):
    rx = re.compile(only) if only else None
    for name, body in ONE.items():
        if rx and not rx.search(name):
            continue
        for ty in TYPES:
            for form in forms:
                src = build(name, body, {"$": ty}, form)
                if src:
                    yield f"{name} {ty} {form}", *src
    for name, body in DECLARED.items():
        if rx and not rx.search(name):
            continue
        for d in TYPES:
            for ty in TYPES:
                for form in forms:
                    if body.startswith("TOP ") and form != "expr":
                        continue
                    src = build(name, body, {"$": ty}, form, d)
                    if src:
                        yield f"{name}<{d}> {ty} {form}", *src
    for name, body in OWN.items():
        if rx and not rx.search(name):
            continue
        for ty in TYPES:
            for form in forms:
                src = build(name, body, {"$": ty}, form, ty)
                if src:
                    yield f"{name} {ty} {form}", *src
    for name, body in TWO.items():
        if rx and not rx.search(name):
            continue
        for a in TYPES:
            for b in TYPES:
                for form in forms:
                    src = build(name, body, {"$": a, "$2": b}, form)
                    if src:
                        yield f"{name} {a} {b} {form}", *src


# ── the oracle ──────────────────────────────────────────────────────

ERR = re.compile(r"^(?P<file>[^\s:][^:]*):(?P<line>\d+):(?P<col>\d+): (?P<sev>error|warning): (?P<msg>.*)$")

# What only the compiler's own IR says. A diagnostic quoting the program's
# text may hold a `*`, so the pointer spelling asks for an LLVM word first.
LEAK = re.compile(
    r"\bi(?:1|8|16|32|64)\*|\{ i(?:1|8|64)[,* ]|\{ %|%r\d+|%[A-Z]\w*__|\bdouble\b(?! free| quote)|"
    r"\?\d\d\b|<\d+ x i\d+>|\bundef\b|\bzeroinitializer\b|%dyn\.|\b\w+__i64\b")


def judge_diag(stderr, path, src):
    lines = stderr.splitlines()
    text = src.split("\n")
    errs = [(k, ERR.match(l)) for k, l in enumerate(lines)]
    errs = [(k, m) for k, m in errs if m and m.group("sev") == "error"]
    if not errs:
        first = lines[0] if lines else "(nothing on stderr)"
        return "crash: exit without an error line: " + first[:160]
    for k, m in errs:
        msg = m.group("msg")
        if "internal error" in msg or "compiler bug" in msg:
            return "crash: " + msg[:200]
        # (…or what says why a program's own type cannot be named so)
        leak = None if "that spelling is the compiler's own" in msg or "the compiler writes '__'" in msg else LEAK.search(msg)
        # (…nor what the program itself says, `% Name` too)
        if leak and leak.group(0) not in src.replace("% ", "%"):
            return f"diag: shows '{leak.group(0)}': " + msg[:260]
        ln, col = int(m.group("line")), int(m.group("col"))
        if m.group("file") != path:
            continue
        if ln < 1 or ln > len(text) or col < 1 or col > len(text[ln - 1].encode()) + 1:
            return f"diag: position {ln}:{col} is not in the file: " + msg[:200]
        if k + 2 >= len(lines) or lines[k + 1] != text[ln - 1] or lines[k + 2].strip() != "^":
            return "diag: no source line and caret: " + msg[:200]
    return None


# The code a message says to write, and the import line it needs.
CURE = re.compile(r"Write '((?:[^'`]|`[^`]*`)+)'")
IMPORT = re.compile(r"add this line at the top of the file:  (\$ `[^`]+`)")


OPERATOR = re.compile(r"(?:[-+*/%<>&|]|<<|>>|<=|>=|==|!=|&&|\|\||\^\^) ")
UNARY = re.compile(r"[~!] ")


def cured(src, stderr, texts):
    """The programs a reader who follows the first message's `Write '…'`
    ends up with: the code put in the place of the value it is about."""
    lines = stderr.splitlines()
    hit = next((m for m in map(ERR.match, lines) if m and m.group("sev") == "error"), None)
    code = CURE.search(hit.group("msg")) if hit else None
    if not code or "…" in code.group(1):
        return []
    out, rows = [], src.split("\n")
    n = int(hit.group("line")) - 1
    imp = IMPORT.search(hit.group("msg"))
    # A default's is the parameter: `f b = 7.0`.
    if (par := re.match(r"\S+ (\w+) = ", code.group(1))) and n < len(rows):
        r = list(rows)
        for text in sorted(set(texts), key=len, reverse=True):
            r[n] = re.sub(r"\S+ " + par.group(1) + " = " + re.escape(text) + r"(?![\w.])", lambda m: code.group(1), rows[n])
            if r[n] != rows[n]:
                return ["\n".join(r)]
    # An operator's cure is the whole expression, operator and operands.
    # (The column counts bytes.)
    rest = rows[n].encode()[int(hit.group("col")) - 1:].decode("utf-8", "replace") if n < len(rows) else ""
    if (op := OPERATOR.match(rest)):
        # (Beside the value, a literal of the context: `+ 1.5 1`.)
        words = sorted(set(texts) | set(re.findall(r"Z \w+|[\w.]+", rest)), key=len, reverse=True)
        for a in words:
            for b in words:
                whole = f"{op.group(0)}{a} {b}"
                if re.match(re.escape(whole) + r"(?![\w.])", rest):
                    r = list(rows)
                    r[n] = rows[n][:len(rows[n]) - len(rest)] + code.group(1) + rest[len(whole):]
                    return [("" if not imp or imp.group(1) in rows else imp.group(1) + "\n") + "\n".join(r)]
    # (…of one operand, where the code is the operator's too: `~ # i x`.)
    if (op := UNARY.match(rest)) and code.group(1).startswith(op.group(0)):
        for a in sorted(set(texts), key=len, reverse=True):
            if re.match(re.escape(op.group(0) + a) + r"(?![\w.])", rest):
                r = list(rows)
                r[n] = rows[n][:len(rows[n]) - len(rest)] + code.group(1).replace("<value>", a) + rest[len(op.group(0) + a):]
                return [("" if not imp or imp.group(1) in rows else imp.group(1) + "\n") + "\n".join(r)]
    for text in sorted(set(texts), key=len, reverse=True):
        # `<value>` stands for a value too long to quote.
        new = code.group(1).replace("<value>", text)
        for m in re.finditer(r"(?<![\w])" + re.escape(text) + r"(?![\w])", rows[n]) if n < len(rows) else ():
            r = list(rows)
            r[n] = rows[n][:m.start()] + new + rows[n][m.end():]
            out.append(("" if not imp or imp.group(1) in rows else imp.group(1) + "\n") + "\n".join(r))
    return out


def fingerprint(verdict):
    v = re.sub(r"'[^']*'", "'…'", verdict)
    v = re.sub(r"`[^`]*`", "`…`", v)
    v = re.sub(r"%[\w.$-]+", "%…", v)
    v = re.sub(r"\d+", "N", v)
    return v[:170]


class Oracle:
    def __init__(self, nurlc, work, backend, timeout, cures=False, sanitize=False):
        self.nurlc, self.work, self.backend, self.timeout = nurlc, work, backend, timeout
        self.cures, self.sanitize = cures, sanitize
        self.ran = []  # a mark for each program the sanitizer ran
        self.env = dict(os.environ, NURL_STDLIB=ROOT)

    def run(self, item):
        name, src, texts = item
        d = os.path.join(self.work, "w" + str(os.getpid()) + "_" + str(id(src)))
        os.makedirs(d, exist_ok=True)
        try:
            cure = None  # what came of the cure of the message looked at
            try:
                kind, verdict, detail = self.judge(d, src)
                # (`# T x 0` is written wrong twice for all but a closure.)
                if self.cures and kind == "reject" and not verdict and not name.startswith("cast-idx"):
                    cure, verdict = self.follow(d, src, texts)
            except subprocess.TimeoutExpired as e:
                kind, verdict, detail = "hang", f"crash: no answer in {self.timeout} s from {os.path.basename(e.cmd[0])}", ""
            return name, src, kind, verdict, detail, cure
        finally:
            shutil.rmtree(d, ignore_errors=True)

    def follow(self, d, src, texts, depth=0):
        """Does writing what the messages say to write mend the program?
        A program wrong in two places takes two of them. What came of it, and
        the finding:
          ""        the message names no code to write;
          "mended"  the program compiles, and llvm-as takes the module;
          "beside"  what is left was reported beside it from the start;
          "unused"  the value the code replaces was not found in the line;
          "left"    another error, or a module LLVM refuses: a finding."""
        def errors(text):
            with open(os.path.join(d, "a.nu"), "w") as f:
                f.write(text)
            ll = os.path.join(d, "c.ll")
            with open(ll, "wb") as out:
                r = subprocess.run([self.nurlc, "a.nu"], stdout=out, stderr=subprocess.PIPE,
                                   cwd=d, env=self.env, timeout=self.timeout)
            err = r.stderr.decode("utf-8", "replace")
            hit = next((m for m in map(ERR.match, err.splitlines()) if m and m.group("sev") == "error"), None)
            if r.returncode < 0:
                died.append(f"crash: nurlc died on signal {-r.returncode}")
            return r.returncode, err, hit, ll
        died = []
        first = errors(src)
        if died:
            return "", died[0]
        if first[2] is None and first[0] != 0:
            return "", f"crash: nurlc exit {first[0]} with no error line, where it had one the first time"
        code = CURE.search(first[2].group("msg")) if first[2] else None
        if not code or "…" in code.group(1):
            return "", None
        # What another declaration was refused for all along (the probe's
        # caller, by the probe's type) is not what the cure left.
        others = {m.group("msg") for m in map(ERR.match, first[1].splitlines())
                  if m and m.group("sev") == "error" and m.group("msg") != first[2].group("msg")}
        left = None
        for t in cured(src, first[1], texts):
            rc, err, hit, ll = errors(t)
            if died:
                return "left", died[0] + f", given '{code.group(1)}'"
            if rc == 0:
                line, _ = self.assembled(ll)
                if not line:
                    return "mended", None
                left = left or "llvm: " + line
                continue
            # The next mistake of the same program: another message, or the
            # same one further on.
            if depth < 3 and hit and CURE.search(hit.group("msg")):
                # (What the first cure wrote is a value of the program now.)
                then, bad = self.follow(d, t, [*texts, code.group(1)], depth + 1)
                if then and not bad and then != "unused":
                    return then, None
            if hit and hit.group("msg") in others:
                return "beside", None
            left = left or (hit.group("msg") if hit else "?")
        if not left:
            return "unused", None if depth == 0 else "cure: nothing to put it in"
        return "left", f"cure: '{code.group(1)}' leaves: {left[:260]}"

    def assembled(self, ll):
        """What llvm-as has against a module: its line, and the whole."""
        a = subprocess.run(["llvm-as", "-o", os.devnull, ll], capture_output=True, timeout=self.timeout)
        if a.returncode == 0:
            return None, ""
        e = a.stderr.decode("utf-8", "replace").strip().splitlines()
        line = next((x for x in e if "error:" in x or "Error" in x), e[0] if e else "?")
        return re.sub(r"^.*?\.ll:\d+:\d+: ", "", line)[:240], "\n".join(e[:4])

    def judge(self, d, src):
        with open(os.path.join(d, "a.nu"), "w") as f:
            f.write(src)
        ll = os.path.join(d, "a.ll")
        with open(ll, "wb") as out:
            r = subprocess.run([self.nurlc, "a.nu"], stdout=out, stderr=subprocess.PIPE,
                               cwd=d, env=self.env, timeout=self.timeout)
        err = r.stderr.decode("utf-8", "replace")
        if r.returncode < 0:
            return "crash", f"crash: nurlc died on signal {-r.returncode}", err
        if r.returncode != 0:
            first = next((m.group("msg") for m in map(ERR.match, err.splitlines())
                          if m and m.group("sev") == "error"), "")
            return "reject", judge_diag(err, "a.nu", src), first
        line, whole = self.assembled(ll)
        if line:
            return "accept", "llvm: " + line, whole
        if self.backend:
            c = subprocess.run(["clang", "-O1", "-c", "-Wno-override-module", ll, "-o",
                                os.path.join(d, "a.o")], capture_output=True, timeout=self.timeout)
            if c.returncode != 0:
                e = c.stderr.decode("utf-8", "replace").strip().splitlines()
                line = next((x for x in e if "error" in x), e[0] if e else "?")
                return "accept", "llvm: backend: " + line[:240], "\n".join(e[:4])
        return "accept", self.sanitized(d) if self.sanitize else None, ""

    def sanitized(self, d):
        """What AddressSanitizer says of the program when it runs."""
        exe = os.path.join(d, "a.x")
        # (a group of its own: what nurl.sh started ends with it)
        b = subprocess.Popen([os.path.join(ROOT, "nurl.sh"), os.path.join(d, "a.nu"), exe], stdout=subprocess.DEVNULL,
                             stderr=subprocess.PIPE, cwd=d, env=dict(self.env, NURL_SAN="1"), start_new_session=True)
        try:
            err = b.communicate(timeout=4 * self.timeout)[1]
        except subprocess.TimeoutExpired:
            os.killpg(b.pid, signal.SIGKILL)
            b.communicate()
            raise
        if b.returncode != 0:
            return "asan: does not build: " + err.decode("utf-8", "replace").strip()[-240:]
        self.ran.append(1)
        try:
            r = subprocess.run([exe], capture_output=True, cwd=d, timeout=self.timeout)
        except subprocess.TimeoutExpired:
            return "asan: the program did not end"
        # (…or a report cut short: its marker alone, as holes/check.sh reads it.)
        m = re.search(r"ERROR: (\w+: [a-zA-Z -]+)|runtime error: (.*)|(\w+Sanitizer:DEADLYSIGNAL)",
                      r.stderr.decode("utf-8", "replace"))
        return f"asan: {(m.group(1) or m.group(2) or m.group(3)).strip()}" if m else None


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--nurlc", default=os.path.join(ROOT, "build", "nurlc"))
    ap.add_argument("--only", help="regular expression on the context's name")
    ap.add_argument("--forms", default="param,expr", help="of " + ",".join(FORMS))
    ap.add_argument("--shard", default="1/1", help="K/N: every N-th case, from the K-th")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--timeout", type=int, default=30)
    ap.add_argument("--backend", action="store_true", help="clang -c each accepted module too")
    ap.add_argument("--run", action="store_true",
                    help="build each accepted program with AddressSanitizer (nurl.sh, build/nurlc) and run it")
    ap.add_argument("--kinds", default="llvm,crash,diag,cure,asan", help="findings that count")
    ap.add_argument("--cures", action="store_true",
                    help="write what each message says to write in the value's place: the program must then compile")
    ap.add_argument("--messages", help="write each distinct error message with a program that gets it")
    ap.add_argument("--all", help="write every finding as `case<TAB>verdict` to this file")
    ap.add_argument("--show", action="store_true", help="print one case's program and exit")
    ap.add_argument("--out", default=os.path.join(ROOT, "tools", "fuzz", "failures"))
    a = ap.parse_args()
    if not os.path.isfile(a.nurlc):
        print(f"typematrix: {a.nurlc} not built — run ./build.sh", file=sys.stderr)
        return 2
    if a.run and not os.path.samefile(a.nurlc, os.path.join(ROOT, "build", "nurlc")):
        print("typematrix: --run builds with nurl.sh, which takes build/nurlc", file=sys.stderr)
        return 2
    k, n = map(int, a.shard.split("/"))
    if not 1 <= k <= n:
        ap.error(f"--shard {a.shard}: K/N with 1 <= K <= N")
    todo = [c for j, c in enumerate(cases(a.only, a.forms.split(","))) if j % n == k - 1]
    if not todo:
        ap.error("no program selected: nothing would be checked")
    if a.show:
        print(todo[0][0] + "\n" + todo[0][1])
        return 0
    work = tempfile.mkdtemp(prefix="typematrix-")
    tally, cure = collections.Counter(), collections.Counter()
    groups = collections.OrderedDict()
    messages = collections.OrderedDict()
    try:
        nurlc = os.path.join(work, "nurlc")
        shutil.copy2(a.nurlc, nurlc)
        orc = Oracle(nurlc, work, a.backend, a.timeout, a.cures, a.run)
        with cf.ThreadPoolExecutor(a.jobs) as ex:
            for name, src, kind, verdict, detail, came in ex.map(orc.run, todo, chunksize=1):
                tally[kind] += 1
                if came is not None:
                    cure[came] += 1
                if kind == "reject" and detail:
                    messages.setdefault(fingerprint(detail), []).append((name, src, detail))
                if verdict and verdict.split(":")[0] in a.kinds.split(","):
                    groups.setdefault(fingerprint(verdict), []).append((name, src, verdict))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    # (A run's own names: another's findings stay what they were.)
    run = time.strftime("%y%m%d%H%M%S") + f"_{os.getpid()}"
    if groups:
        os.makedirs(a.out, exist_ok=True)
    total = 0
    for j, (fp, hits) in enumerate(sorted(groups.items(), key=lambda kv: (kv[0][:4], -len(kv[1])))):
        total += len(hits)
        name, src, verdict = min(hits, key=lambda h: len(h[1]))
        path = os.path.join(a.out, f"typematrix_{run}_{j:03d}.nu")
        with open(path, "w") as f:
            f.write(f"// {verdict.replace(chr(10), ' ')}\n// cases: {', '.join(h[0] for h in hits[:12])}\n{src}")
        print(f"{len(hits):6d}  {verdict}\n        e.g. {name}  ({path})")
    if a.all:
        with open(a.all, "w") as f:
            for fp, hits in groups.items():
                f.writelines(f"{h[0]}\t{h[2]}\n" for h in hits)
    if a.messages:
        with open(a.messages, "w") as f:
            for fp, hits in sorted(messages.items(), key=lambda kv: -len(kv[1])):
                name, src, detail = min(hits, key=lambda h: len(h[1]))
                f.write(f"=== {len(hits)} × {detail}\n--- {name}\n{src}\n")
    print(f"typematrix: {len(todo)} programs, {tally['accept']} accepted, {tally['reject']} rejected, "
          f"{len(groups)} kinds of finding in {total} programs")
    if a.cures:
        print(f"typematrix: cures: {cure['mended']} mended the program, {cure['beside']} their own error "
              f"(another declaration's is left), {cure['unused']} not tried (the value is not in the line), "
              f"{cure['left']} did not mend it; {cure['']} messages with no code to write")
    if os.environ.get("FUZZ_SUMMARY"):
        os.makedirs(os.path.dirname(os.path.abspath(os.environ["FUZZ_SUMMARY"])), exist_ok=True)
        with open(os.environ["FUZZ_SUMMARY"], "w") as f:
            json.dump({"family": "type-matrix", "shard": a.shard, "executions": len(todo), "pass": len(todo) - total,
                       "findings": total, "accepted": tally["accept"], "rejected": tally["reject"],
                       "cures": {k or "none": v for k, v in cure.items()} if a.cures else None,
                       "san_runs": len(orc.ran)}, f, indent=2)
    return 1 if groups else 0


if __name__ == "__main__":
    sys.exit(main())
