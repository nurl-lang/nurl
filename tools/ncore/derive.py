# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""A library function's summary, from what the walk believes of it.

A function whose body uses raw memory has no body the checker can read.
Until its summary is declared in source (docs/adr/0004, D2), the answers
the fused walk already holds for it (`sum` lines of `nurlc --emit-core`)
are read into the checker's form here: the same trust the compiler places
in that function today, in the engine's words.

A declared summary wins where there is one: nurlc's own table (`prim` lines,
written against docs/MEMORY.md and the probes).  `compare()` says where the two
disagree.
"""

import os
import re

from ir import Types
from check import VIEW_TYPES, FnCheck

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")


def _idx(ws, key, n):
    return [int(w) for w in ws.get(key, "").split() if w.isdigit() and int(w) < n]


def _rows(ws, key):
    """The words of a `:`-headed answer (`:` alone: answered, none)."""
    v = ws.get(key, "")
    return v[1:].split() if v.startswith(":") else []


def _place(w, n):
    """`k`, `^k`, `%k` -> (k, path, kind): a parameter's storage, its
    elements' storage, a copy of the views it holds."""
    kind, path = "view", ()
    if w.startswith("^"):
        w, path = w[1:], ("*",)
    elif w.startswith("%"):
        w, kind = w[1:], "held"
    if not w.isdigit() or int(w) >= n:
        return None
    return int(w), path, kind


class _Types:
    """The questions of the checker that are on types alone."""
    dtor_parts, boxed, reaches_clo = FnCheck.dtor_parts, FnCheck.boxed, FnCheck.reaches_clo

    def __init__(self, prog):
        self.prog, self.T = prog, Types(prog)


# What a generic signature says (AGORA-2270).  A function that is generic in A has its A's from its
# arguments alone, and can do nothing with one but put it somewhere, hand it back, or hand it to a
# closure that takes one.  Where the body is raw memory, which nothing here reads, the signature
# says what may have become of a value.  nurlc reads the same off the text it keeps of a generic
# (__sig_flows); this reads the declaration in the source.

def _parse_type(ws, i):
    """The type at word `i`, past how a parameter of it is passed: a word, or a tuple of an
    operator and its parts; and where it ends."""
    if ws[i] in ("sink", "inout", "in"):
        i += 1
    w = ws[i]
    if w == "(":
        parts, i = [], i + 1
        while ws[i] != ")":
            p, i = _parse_type(ws, i)
            parts.append(p)
        return ("(", *parts), i + 1
    if w in ("?", "*"):
        p, i = _parse_type(ws, i + 1)
        return (w, p), i
    if w == "!":
        p, i = _parse_type(ws, i + 1)
        q, i = _parse_type(ws, i)
        return (w, p, q), i
    return w, i + 1


def signature(prog, name):
    """(type variables, parameter types, result type) of the generic function that `name` is an
    instance of, as it is declared; None where it is no generic."""
    if not prog.fn_tmpl.get(name):
        return None
    try:
        with open(os.path.join(ROOT, prog.fn_file[name]), encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        return None
    text = "\n".join(line.split("//")[0] for line in lines[prog.fns[name].line - 1:][:40])
    m = re.match(r"(?:\w+\s+)*@\s*([\w.]+)\s*\[([^]]*)\]", text)
    if m is None or m.group(1) != prog.fn_tmpl[name]:
        return None
    ws = re.findall(r"→|[()?*!{}]|@|\w+", text[m.end():])
    i, params = 0, []
    while ws[i] != "→":
        ty, i = _parse_type(ws, i)
        params.append(ty)
        i += 1  # (its name)
    return re.sub(r":\s*\w+", "", m.group(2)).split(), params, _parse_type(ws, i + 1)[0]


def _clo(ty):
    """The parts of a closure type, its result first, or ()."""
    return ty[2:] if isinstance(ty, tuple) and len(ty) > 1 and ty[0] == "(" and ty[1] == "@" else ()


def _has(ty, v):
    return ty == v or isinstance(ty, tuple) and any(_has(p, v) for p in ty[1:])


def _where(ty, v):
    """Where in a value of type `ty`, which has `v` in it, that is, as far as it is known."""
    if ty == v:
        return ()
    if ty[0] == "?" or ty[0] == "!" and _has(ty[1], v):
        return ("#T0",)
    return ("#F0",) if ty[0] == "!" else ("*",)


def sig_flows(prog, name, n, consumes, rholds, stores, cloargs):
    """What the signature says beside the walk's answers, added to those sets; and what its
    closures hand back: where in the result, by which, from where in that."""
    sig = signature(prog, name)
    backs = set()
    if sig is None or len(sig[1]) != n:
        return backs
    vs, ps, ret = sig
    for v in vs:
        for k, ty in enumerate(ps):
            clo = _clo(ty)
            if clo:
                if _has(ret, v) and _has(clo[0], v):
                    backs.add((_where(ret, v), k, ("->",) + _where(clo[0], v), "held"))
                continue
            if not _has(ty, v):
                continue
            if _has(ret, v):
                rholds.add(((), k, (), "held"))
            if k in consumes:
                # (one that it takes over went into another argument with a `v` in it)
                for h, hty in enumerate(ps):
                    if (h != k and h not in consumes and not _clo(hty) and hty != v and _has(hty, v)
                            and not any(s[0] == h and s[2] == k and s[4] == "value" for s in stores)):
                        stores.add((h, ("*",), k, (), "value") if ty == v else (h, (), k, (), "held"))
            # (a closure that takes one is run on those that the other arguments are or have)
            cloargs.update((p, i, k, _where(ty, v)) for p, fty in enumerate(ps)
                           for i, a in enumerate(_clo(fty)[1:]) if a == v)
    return backs


def derive(prog, fn, ws):
    """The checker's summary of `fn` (an FnIR: params, modes, ret, vars) from
    the walk's answers `ws` (key -> words)."""
    T = Types(prog)
    n = len(fn.params)
    pty = [fn.vars[v].ty for v in fn.params]
    scalar = lambda ty: ty is not None and T.is_scalar(ty)
    ret_scalar = fn.ret is None or T.is_scalar(fn.ret)
    ret_view = fn.ret is not None and fn.ret[0] in VIEW_TYPES

    sink, keeps = set(_idx(ws, "sink", n)), set(_idx(ws, "keeps", n))
    stored, hand = set(_idx(ws, "stores", n)), set(_idx(ws, "handkeeps", n))
    # (…and one kept in memory managed by hand whose type owns what it holds
    # is taken over at the call, as a `sink` is: __param_consumed, AGORA-1096)
    ohand = set(_idx(ws, "ohandkeeps", n))
    consumes = {k for k in sink | {k for k in keeps if k in stored or k not in hand or k in ohand} if not scalar(pty[k])}
    consumes |= {k for k, m in enumerate(fn.modes) if m == "sink"}

    reallocs, mutates = set(_idx(ws, "reallocs", n)), set(_idx(ws, "mutates", n))
    # (The walk says an effect of the parameter as a whole, whichever of its
    # buffers it is. A parameter that is a buffer's owner is that one. A
    # struct, an option or an enum has none of its own: it is each one it
    # holds that the function names - a raw function that grows `. r name`
    # says it grows `r`; AGORA-1559.)
    named = [w.split(".") for w in ws.get("pfields", "").split()]

    def names(k, p):
        mine = [w[1:] for w in named if w[0] == str(k)]
        return not mine or any(all(a == b for a, b in zip(w, p)) for w in mine)

    shared = getattr(prog, "shared", ())
    held = {k: T.buffers(pty[k], lambda p, k=k: names(k, p))
            for k in set(reallocs) | set(mutates) | set(_idx(ws, "ireallocs", n))}
    is_shared = lambda k, p: T.at(pty[k], p)[1:2] and T.at(pty[k], p)[0] == "named" and T.at(pty[k], p)[1] in shared
    owners = lambda k: {()} | {p for p in held[k] if p and not is_shared(k, p) and T.owns_block(T.at(pty[k], p))}
    effects = {(k, p, "realloc") for k in reallocs for p in owners(k)}
    # (its contents changed: what was lent out of an element ends - also
    # where its buffer may move too, which ends only the views of the
    # buffer, not the elements a lend handed out: an `lru_put` that evicts)
    effects |= {(k, p + ("*",), "replace") for k in mutates for p in owners(k)}
    effects |= {(k, p + ("*",), "realloc") for k in _idx(ws, "ireallocs", n) for p in owners(k)}
    # (…and a place that stands for all it holds, an enum met again inside
    # itself: anything in it may go)
    effects |= {(k, p, "drop") for k in set(reallocs) | set(mutates) | set(_idx(ws, "ireallocs", n))
                for p in held[k] if p and not T.owns_block(T.at(pty[k], p))}
    for w in ws.get("drops", "").split():
        k, _, rel = w.partition(".")
        if k.isdigit() and int(k) < n:
            effects.add((int(k), tuple(rel.split(".")) if rel else (), "drop"))
    for w in ws.get("replaces", "").split():
        k, _, f = w.partition(".")
        if k.isdigit() and int(k) < n:
            effects.add((int(k), (f,) if f else (), "replace"))
    # where a value the function keeps may end up: the arguments it changes
    changed = [k for k in range(n) if (k in reallocs or k in mutates or fn.modes[k] == "inout") and not scalar(pty[k])]

    lends, rholds, stores = set(), set(), set()
    for k, c in enumerate(ws.get("lkind", "")[:n]):
        if scalar(pty[k]) or (pty[k] is not None and pty[k][0] == "closure"):
            # (a closure has no part to lend)
            continue
        if c == "1":
            lends.add((k, (), "handle"))
        elif c == "2":
            lends.add((k, ("*",), "handle"))
    for k in _idx(ws, "retptr", n):
        if not scalar(pty[k]):
            lends.add((k, (), "view"))
    for w in _rows(ws, "rviews"):
        pl = _place(w, n)
        if pl is None:
            continue
        k, path, kind = pl
        if kind == "held":
            rholds.add(((), k, (), "held"))
        elif ret_view:
            lends.add((k, path, "view"))
        else:
            rholds.add(((), k, path, "view"))
    for w in _rows(ws, "vkeeps"):
        h, _, src = w.partition(">")
        pl = _place(src, n)
        if pl is None or not h.isdigit() or int(h) >= n:
            continue
        k, path, kind = pl
        if pty[k] is not None and pty[k][0] == "closure":
            # (a closure kept is a copy: the holder holds what it holds)
            kind = "held"
        stores.add((int(h), (), k, () if kind == "held" else path, kind))
    for k in _idx(ws, "vcopies", n):
        for h in changed:
            if h != k:
                stores.add((h, (), k, (), "held"))
        if not ret_scalar:
            rholds.add(((), k, (), "held"))
    for k in sorted((keeps | set(_idx(ws, "escapes", n))) - {k for k in range(n) if scalar(pty[k])}):
        dests = [h for h in changed if h != k]
        for h in dests:
            stores.add((h, ("*",), k, (), "value"))
        if not dests and not ret_scalar and not ret_view:
            rholds.add(((), k, (), "held"))

    # What no table says: a value made from an argument, or an argument the
    # function changes, holds what the arguments hold (formal/A2's
    # `heldOfArgs`, the answer for a callee with no walk of its own).
    only_run = set(_idx(ws, "invoke_only", n))
    rv_answered = ws.get("rviews", "").startswith(":")
    for k in range(n):
        if k in only_run and pty[k] is not None and pty[k][0] == "closure":
            # (a closure the function only runs is kept nowhere - but what
            # it hands back when it runs may be the result: `iter_find`
            # hands back an element its iterator produced, which holds
            # what the iterator's captures hold, agora #472)
            if not ret_scalar and (ret_view or T.view_capable(fn.ret)):
                rholds.add(((), k, (), "heldin"))
            continue
        if scalar(pty[k]):
            continue
        if not ret_scalar and not (rv_answered and pty[k] is not None and pty[k][0] in VIEW_TYPES):
            # (an argument that is itself a view - a raw string, a slice -
            # holds nothing but that view, and which of them the result
            # views the walk has answered: `rviews`)
            rholds.add(((), k, (), "held"))
        if not ws.get("vkeeps", "").startswith(":"):
            # (…unless the walk answered what it leaves in its arguments)
            for h in changed:
                if h != k:
                    stores.add((h, (), k, (), "held"))

    invokes = {k for k in range(n) if pty[k] is not None and pty[k][0] == "closure"}
    invokes |= {k for k in _idx(ws, "hrun", n)}

    if fn.ret == ("s",) and ws.get("ret_owned"):
        # the walk knows the result for a string of its own (`ret_owned`):
        # a fresh buffer, which holds nothing of the arguments
        rholds = set()
    cloargs = set()
    backs = sig_flows(prog, fn.name, n, consumes, rholds, stores, cloargs)
    if ret_scalar or not (T.view_capable(fn.ret) or _Types(prog).reaches_clo(fn.ret)):
        # (one whose type has nowhere to keep a view or a closure has none)
        backs = set()
    if ret_view:
        lends |= {(k, path, kind) for (_, k, path, kind) in backs}
    if not ret_scalar and not ret_view and not T.view_capable(fn.ret):
        # a result whose type has nowhere to keep a view or a borrowed
        # handle holds none, whatever the raw code's provenance reached
        lends = {l for l in lends if l[2] == "handle"}
        rholds = set()
    if not ret_view:
        rholds |= backs
    if ret_scalar:
        res = "none"
    elif lends:
        res = "lent"
    else:
        res = "own"
    # The parameters the walk says it changes only through a handle that
    # synchronises itself (`syncd`: a Locked, a store behind its own mutex,
    # read out of them - the thread rules' answer): no change to the value
    # itself, which an Arc may freeze, but a change inside those handles'
    # payloads - every share of one reaches it (`regions`). An Arc's
    # payload is frozen: none of it.
    regions = set()
    arcs = getattr(prog, "arcs", ())
    # (…and the payload of a shared handle a parameter holds is every
    # share's: an effect there is one on any payload of the type)
    syncd = set(_idx(ws, "syncd", n))
    # (…and an effect on the elements of a buffer reaches what a handle among
    # them shares, `( Vec ( Rc K ) )`: of the types the function, or a callee it
    # hands the parameter to, has in hand (`opens`), or of all where the walk
    # says the change was made through one, `ireallocs`. AGORA-1862)
    # (…and none of a payload that is numbers: no view is of a buffer in it)
    fixed = set(arcs) | set(getattr(prog, "thread_share", ()))
    fixed |= {ty for ty, e in (getattr(prog, "handle_elem", None) or {}).items()
              if T.is_scalar(e) or e[0] == "named" and T.all_scalar(e[1])}
    opens = set((ws.get("opens") or "").split())
    for ks, eff in ((mutates, "replace"), (_idx(ws, "ireallocs", n), "drop")):
        for k in ks:
            if k not in syncd:
                regions |= {(ty, (), eff) for p in owners(k) if pty[k] is not None and T.owns_block(T.at(pty[k], p))
                            for ty in T.shared_in(T.at(pty[k], p))
                            if ty not in fixed and (eff == "drop" or ty in opens)}
    for ks, eff in ((reallocs, "realloc"), (mutates, "replace"), (_idx(ws, "ireallocs", n), "realloc")):
        for k in ks:
            if k not in syncd:
                regions |= {(T.at(pty[k], p)[1], (), eff) for p in held[k] if p and is_shared(k, p)}
                # (…also of one in a place that stands for all it holds)
                regions |= {(ty, (), "drop" if eff == "realloc" else eff)
                            for p in held[k] if p and not is_shared(k, p) and not T.owns_block(T.at(pty[k], p))
                            for ty in T.shared_in(T.at(pty[k], p)) if ty not in fixed}
    for k in _idx(ws, "syncd", n):
        effects = {e for e in effects if e[0] != k}
        for ty in T.shared_in(pty[k]):
            if ty not in arcs:
                regions.add((ty, (), "realloc"))
    return {"modes": list(fn.modes), "res": res, "lends": sorted(lends), "rholds": sorted(rholds),
            "effects": sorted(effects), "stores": sorted(stores), "consumes": sorted(consumes),
            "elems": [], "detaches": [], "invokes": sorted(invokes), "cloargs": sorted(cloargs),
            "rets": sorted({b[1] for b in backs}), "shares": [],
            "regions": sorted(regions), "putback": sorted(_idx(ws, "putback", n)), "derived": True}


def extern(ws):
    """A function with no body in the program or the library (the runtime's,
    an extern): it keeps no argument and changes none the walk knows of;
    its result is the caller's own where the walk says so (`ret_owned`),
    and nothing to follow otherwise."""
    n = 16
    # (a foreign function writes through a pointer parameter it does not
    # declare `in`: `ffi_writes`)
    return {"modes": ["in"] * n, "res": "own" if ws.get("ret_owned") else "none", "lends": [], "rholds": [],
            "effects": [(k, (), "drop") for k in _idx(ws, "ffi_writes", n)], "stores": [],
            "consumes": sorted(_idx(ws, "sink", n)),
            "elems": [], "detaches": [], "invokes": [], "cloargs": [], "shares": [], "derived": True}


def walk_answers(prog, name):
    """The walk's answers for `name`: its own, and its template's where its
    own are silent (the walk keys some answers by either)."""
    ws = dict(prog.walk_sums.get(prog.fn_tmpl.get(name) or "", {}))
    ws.update(prog.walk_sums.get(name, {}))
    return ws


def compare(declared, derived):
    """Where a declared summary and the derived one differ: (key, declared
    only, derived only)."""
    out = []
    norm = lambda x: tuple(norm(i) for i in x) if isinstance(x, (list, tuple)) else x
    for key in ("res", "lends", "rholds", "effects", "stores", "consumes", "invokes"):
        a, b = declared.get(key, ()), derived.get(key, ())
        if key == "res":
            if a != b:
                out.append((key, a, b))
            continue
        sa, sb = set(map(norm, a)), set(map(norm, b))
        if sa != sb:
            out.append((key, sorted(sa - sb, key=repr), sorted(sb - sa, key=repr)))
    return out
