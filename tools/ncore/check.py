# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The one checker over the core IR (AGORA-441 prototype).

State per program point:
  vals[vid] = AV(own, loans, alias, held)
    own    'O' owner, 'P' parameter root, 'L' lent (owns nothing),
           'N' nothing to track (scalar, static string), 'M' moved,
           'X' maybe moved, 'U' not yet assigned, 'D' released
    loans  the loans this value needs valid (its handle / view of a place)
    alias  the places this value is a handle or view of
    held   (path, loan): the views stored inside the value, by where they
           sit in it (a field, '*' the elements, '#T0' a payload)
  dead   loans killed so far (a value needing one is dangling)

A loan is (place, kind): 'handle' (a copy of the place's handle) or 'view'
(a pointer into the place's own buffer).  An effect on a place kills loans by
formal/A2's Eff.kills, extended from bindings to places.

Function summaries are nurlc's declared ones (`prim` lines), inferred for program functions by a
fixpoint over the whole program: definition order plays no part."""
import itertools
import os
import re
import sys

# The declared summaries: nurlc's own table, as `--emit-core` prints it
# (fromnurlc.py's `prim` lines), set by check_program. AGORA-1046: no copy.
PRIMS = {}


# The runtime entries that may start a panic on this thread, as nurlc's
# rt_starts_panic table and __call_may_unwind have them (agora #382).
RT_PANICS = {"nurl_panic", "nurl_panic_index", "nurl_panic_index_u", "nurl_sendck_end", "nurl_mutex_lock",
             "nurl_mutex_unlock", "nurl_rwlock_rdlock", "nurl_rwlock_wrlock",
             "nurl_lk_enter", "nurl_lk_take", "nurl_lk_await"}


# A closure of body F at a place is held below the step `^b:F` there: its mark at `^f`, its
# captures at `^0`, `^1`, … - so what closures of two bodies hold is told apart where either
# may be.  `^g:F`: one that a closure at this place holds somewhere; `^w:F`: one that is
# somewhere in the value at this place (ep_fold, clos_widen).
AT, HELD_IN, AROUND = "^b:", "^g:", "^w:"


def is_in(e):
    """Is step `e` one into a closure?"""
    return e[:3] in (AT, HELD_IN, AROUND)


# Among the loans that ended: a closure of the caller's has run (FnCheck.invokes_add).
RAN = ("ran",)


class _Body:
    """The steps of a closure that are no capture: its mark, and the step into it."""

    def __contains__(self, e):
        return e == "^f" or is_in(e)


CLO_BODY = _Body()


def clo_step(hp, last=False):
    """The step of `hp` into the outermost closure on it, or - `last` - into the innermost;
    -1 where it goes into none."""
    at = [i for i, e in enumerate(hp) if is_in(str(e))]
    return at[-1 if last else 0] if at else -1


def flen(hp):
    """How many steps a path has: one into a closure is part of the one to it."""
    return sum(not is_in(str(e)) for e in hp)


def cut(hp, most):
    """The first `most` of those.  A step into a closure leads to something there: what is
    cut after it is at the closure's place."""
    hp = tuple(hp)
    if flen(hp) <= most:
        return hp
    while hp and (flen(hp) > most or is_in(str(hp[-1]))):
        hp = hp[:-1]
    return hp


def folded(e):
    """How a closure is held at the place of the one that step `e` goes into."""
    return AROUND if e.startswith(AROUND) else HELD_IN


def fold_onto(at, how, hp, inner, most):
    return cut(at + (how + hp[inner][3:],) + hp[inner + 1:], most)


def ep_fold(hp, most):
    """A held path no longer than `most`.  What is held further in is held at the prefix, as
    hsub reads it - but not a closure and what it holds: its captures are known by the place
    its body is at, so the two go together, to the place of the outermost closure on the way,
    or, where that one is too far in, to the prefix.  (nurlc's ep_fold)"""
    hp = tuple(hp)
    if flen(hp) <= most:
        return hp
    inner = clo_step(hp, True)
    if inner < 0 or flen(hp[:inner]) < most:
        return cut(hp, most)
    out = clo_step(hp)
    at = cut(hp[:out], most - 1)
    return fold_onto(at, folded(hp[out]) if len(at) == out else AROUND, hp, inner, most)


def sum_path_cut(p):
    """May a path a summary keeps (sum_held_path) have been longer?"""
    return flen(p) == (6 if clo_step(p) >= 0 else 3)


def sum_held_path(hp, l=None):
    """A held path as a summary keeps it: three steps, and where it goes through a closure
    six, for the closure's mark and for what it holds alike."""
    if isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and not (hp and hp[-1] in CLO_BODY):
        return cut(hp, 6)
    return ep_fold(hp, 6) if clo_step(hp) >= 0 else tuple(hp)[:3]


def idx_callee(name):
    """The library's element read whose second argument is the index,
    `vec_at` (nurlc's __core_idx_callee): its result is inside that one
    element (AGORA-1120, A2's `RhsT.atIdx`)."""
    return name == "vec_at" or name.startswith("vec_at__")


def ix_view_callee(name):
    """The calls that lend a view as A2's `RhsT.view` does (nurlc's
    __eng_ix_view_callee)."""
    return name in ("string_data", "string_bytes", "slice_from_vec") or name.startswith("slice_from_vec__")


def ix_edit_callee(name):
    """The calls that change their argument as A2's `Edit` does through a
    borrow: a push, a set, a truncation (nurlc's __eng_ix_edit_callee)."""
    return (name in ("string_push_str", "string_push", "string_clear", "string_truncate",
                     "vec_push", "vec_set", "vec_truncate", "vec_clear")
            or name.startswith(("vec_push__", "vec_set__", "vec_truncate__", "vec_clear__")))


def call_may_unwind(name):
    """May a call of `name` start a panic?  A function of the program or
    the library may; a runtime entry (`nurl_…`) only by nurlc's table."""
    if not name.startswith("nurl_"):
        return True
    if name.startswith(("nurl_vec_drop", "nurl_vec_clone", "nurl_closure_", "nurl_call", "nurl_cpu_launch")):
        return True
    if name in RT_PANICS or (name.startswith("nurl_cpu_") and name.endswith("_missing")):
        return True
    return any(w in name for w in ("fiber", "park", "yield", "sched", "async"))
from ir import SCALARS, Types, Var, is_slc


def extern_may_panic(name):
    """May a call of `name`, a function with no body nurlc lowered (the
    runtime's, or a foreign one: `strlen`), start a panic?  By its name, as
    nurlc's module pass answers it (rt_starts_panic, __mp_runtime_panics): a
    drop / clone walk or a closure entry runs code it is handed, a fiber
    switch other code."""
    if name.startswith(("nurl_vec_drop", "nurl_vec_clone", "nurl_closure_", "nurl_call_code", "nurl_cpu_launch")):
        return True
    if name in RT_PANICS or (name.startswith("nurl_cpu_") and name.endswith("_missing")):
        return True
    return any(w in name for w in ("fiber", "park", "yield", "sched", "async"))


def _calls_in(x, out):
    """The calls a statement list makes: `("call", name, …)` names, and
    None for a call through a closure value (`callind`)."""
    if isinstance(x, tuple):
        if x and x[0] == "call" and len(x) > 1 and isinstance(x[1], str):
            out.add(x[1])
        elif x and x[0] == "callind":
            out.add(None)
        for y in x:
            if isinstance(y, (tuple, list)):
                _calls_in(y, out)
    elif isinstance(x, list):
        for y in x:
            _calls_in(y, out)


def _dtor_fns(prog, ty, out, seen):
    """The destructors of the program's (`drop__T`) releasing a value of
    type `ty` runs: its own, and its fields', payloads' and type
    arguments. A closure's environment is no part of its type: releasing
    one runs what it took over, which no type here names - a call through
    a closure value, `None`, as nurlc's graph counts `nurl_closure_drop`
    (CodeRabbit on github#2189)."""
    if not isinstance(ty, tuple) or not ty or ty in seen:
        return
    if ty[0] == "closure":
        out.add(None)
        return
    seen.add(ty)
    if ty[0] == "named" and len(ty) > 1 and isinstance(ty[1], str):
        from ir import norm
        if f"drop__{ty[1]}" in prog.fns:
            out.add(f"drop__{ty[1]}")
        # (a handle's payload, `( Rc D )` as fromnurlc names it: released
        # by its last share, as dtor_parts walks it; CodeRabbit on github#2183)
        if ty[1] in getattr(prog, "handle_elem", {}):
            _dtor_fns(prog, prog.handle_elem[ty[1]], out, seen)
        for fty, _f in prog.structs.get(ty[1], ()):
            _dtor_fns(prog, norm(fty), out, seen)
        for _v, tys in getattr(prog, "enums", {}).get(ty[1], ()):
            for t in tys:
                _dtor_fns(prog, norm(t), out, seen)
    for y in ty:
        if isinstance(y, tuple):
            _dtor_fns(prog, y, out, seen)


def _release_calls(prog, fn, out):
    """A function releases its own bindings (a `drop`, a scope's end) and
    its `sink` parameters: each runs the destructors of the program's their
    types reach, calls the module's panic graph counts as nurlc's IR has
    them (CodeRabbit on github#2183). A borrowed parameter is released by
    no one here."""
    if not getattr(prog, "udrop_fns", None):
        return
    pmode = dict(zip(fn.params, fn.modes))
    # (A binding every exit hands back whole is released by no path of
    # this function: `@ id sink D d → D { ^ d }`. Only where each `ret`
    # returns it and the body ends in one, so none falls off; CodeRabbit
    # on github#2183.)
    rets = []
    _rets_in(fn.body, rets)
    whole = None
    last = fn.body[-1] if fn.body else None
    while isinstance(last, tuple) and last and last[0] == "scope" and last[1]:
        last = last[1][-1]
    if rets and isinstance(last, tuple) and last and last[0] == "ret":
        ops = {r[1] for r in rets}
        if len(ops) == 1:
            op = next(iter(ops))
            if isinstance(op, tuple) and len(op) == 3 and op[0] == "v" and not op[2]:
                whole = op[1]
    # (…and only where nothing gives it, or a part of it, a new value or
    # drops it: `= d e` releases the old `d` before `^ d`; CodeRabbit on
    # github#2183)
    if whole is not None and _released_in(fn.body, whole):
        whole = None
    seen = set()
    for vid, v in fn.vars.items():
        if (vid in pmode and pmode[vid] != "sink") or vid == whole:
            continue
        _dtor_fns(prog, getattr(v, "ty", None), out, seen)


def _released_in(x, vid):
    """Does a statement list give binding `vid`, or a part of it, a new
    value (`assign`), or drop it?"""
    if isinstance(x, tuple):
        if x and x[0] == "assign" and len(x) > 1 and isinstance(x[1], tuple) and x[1] and x[1][0] == vid:
            return True
        if x and x[0] == "drop" and len(x) > 1 and x[1] == vid:
            return True
        return any(_released_in(y, vid) for y in x if isinstance(y, (tuple, list)))
    if isinstance(x, list):
        return any(_released_in(y, vid) for y in x)
    return False


def _rets_in(x, out):
    """The `ret` statements of a statement list, however deep."""
    if isinstance(x, tuple):
        if x and x[0] == "ret":
            out.append(x)
            return
        for y in x:
            if isinstance(y, (tuple, list)):
                _rets_in(y, out)
    elif isinstance(x, list):
        for y in x:
            _rets_in(y, out)


def may_panic_fns(prog):
    """The functions of the program a call of which may start a panic, as
    nurlc's module pass finds them over its IR (__mp_compute): one that
    panics itself (a check written inline, `fn` flag bit 3), runs a closure
    value, calls what is no function of the program and may unwind
    (call_may_unwind), or calls one of these - to a fixpoint (agora #939)."""
    got = getattr(prog, "_may_panic", None)
    if got is not None:
        return got
    # (`calls_of`: every function nurlc lowered, the library's included, by
    # what its statements call - run.py's; else the program's own bodies)
    calls = getattr(prog, "calls_of", None)
    if calls is None:
        calls = {}
        for name, fn in prog.fns.items():
            cs = set()
            _calls_in(fn.body, cs)
            calls[name] = cs
    # (…and the destructors its releases run: no statement names them)
    prog.udrop_fns = any(n.startswith("drop__") for n in prog.fns)
    calls = {name: set(cs) for name, cs in calls.items()}
    for name, cs in calls.items():
        fn = prog.fns.get(name)
        if fn is not None:
            _release_calls(prog, fn, cs)
    # (a callee with no body anywhere is the runtime's or a foreign one:
    # extern_may_panic, as nurlc's __mp_runtime_panics answers it - unless
    # `calls_of` is the program's own bodies only, where it may be the library's)
    whole = getattr(prog, "calls_of", None) is not None
    out = set()
    for name, cs in calls.items():
        # (a `dyn` method's virtual callee runs an impl through the vtable:
        # it may, as call_may_panic says)
        virt = getattr(prog, "virt", {})
        if (getattr(prog, "fn_flags", {}).get(name, 0) & 8 or None in cs
                or any(c in virt or (c not in calls and (extern_may_panic(c) if whole else call_may_unwind(c)))
                       for c in cs if c is not None)):
            out.add(name)
    changed = True
    while changed:
        changed = False
        for name, cs in calls.items():
            if name not in out and any(c in out for c in cs if c is not None):
                out.add(name)
                changed = True
    prog._may_panic = out
    return out


def call_may_panic(prog, name):
    """May the call of `name` start a panic (a closure value's, `None`: it
    may)?  A `dyn` method's virtual callee (`prog.virt`) runs one of its
    impls through the vtable, as nurlc's module pass reads an indirect
    call: it may (CodeRabbit on github#2129)."""
    if name is None or name in getattr(prog, "virt", {}):
        return True
    whole = getattr(prog, "calls_of", None)
    if name not in (whole or prog.fns):
        return extern_may_panic(name) if whole is not None else call_may_unwind(name)
    return name in may_panic_fns(prog)

# NCORE_DERIVE=1: a library function's derived summary (derive.py) answers
# before its declared one - how far the walk's own answers carry.
DERIVE_FIRST = os.environ.get("NCORE_DERIVE") == "1"
PATH_MAX = 5
# The text a slice may be a view of (AGORA-2155): its place, the loan on it that
# every value made of a raw string holds, and what a summary says for it in the
# place of a parameter's number.
TEXT = -10 ** 7
TEXT_LOAN = ("text",)
TEXT_PARAM = 10 ** 6
# The parts of a value that a view may be are told apart up to this many (nurlc's
# VIEW_PLACES_MAX); past it a place ends in `~`: some part below, which one is
# not said (view_paths).
VIEW_PLACES_MAX = 1024
# …and those that a closure of unknown body may have lent, up to this many (nurlc's
# LENT_PLACES_MAX).
LENT_PLACES_MAX = 64
# (where in a value a loan is held is followed this deep: a loop that
# stores into a value what it already holds - `e.layers[*].qw` given what
# `e` holds - re-roots it under itself every round, and the paths would
# grow without end. Held deeper, it is held at the prefix: `hsub` reads
# an entry at an ancestor as held at every part below it.)
HELD_MAX = 8

# NCORE_TRACE=<binding>: say on stderr where an effect on it ends a loan.
TRACE = os.environ.get("NCORE_TRACE")


class CheckError(Exception):
    pass


def prefix(p, q):
    return len(p) <= len(q) and q[:len(p)] == p


def stale_of(l):
    """The capture by pointer whose value, as the closure was run with it,
    loan `l` stands for (kind "stale"): what another capture was given of it
    is this one's. -1: no such loan."""
    return -1 - l[1][0] if isinstance(l, tuple) and len(l) == 3 and l[2] == "stale" else -1


# The loans that are a `sink` parameter's stand-in for what its value views
# of its own parts (nurlc's LK_PSELF), and every loan made for one where the
# value goes: never a finding, never in a summary as a loan; where one
# reaches the result alive, the summary's `rmoves` says so. AGORA-869.
PSELF = set()


class LoanTable(dict):
    """loan id -> (place, kind), keeping PSELF up to date."""
    def __setitem__(self, k, v):
        if v[1] == "pself":
            PSELF.add(k)
        dict.__setitem__(self, k, v)


def ph_in_place(l):
    """The placeholder of what a parameter came with: the value holds those
    views where the parameter does - it is the parameter's value, or a copy
    of it."""
    return (isinstance(l, tuple) and len(l) == 3 and l[2] == "held" and isinstance(l[1], tuple)
            and l[1][0] < 0 and l[1][1] == ())


# The loans of the function being walked (FnCheck.check).
LOANS = [None]


def ph_moved(l, path=()):
    """A value that is not the parameter's, or a copy of it, and holds some of
    what its placeholder `l` stands for, holds another: what was read at
    `path` of the parameter's value holds some of what that part of it did,
    and a value put together, stored, or handed back by a call (path ()) some
    of all, `*`.  `l` itself if it is no placeholder.  (nurlc's ph_moved)"""
    if not ph_in_place(l):
        return l
    m = (l[0], (l[1][0], tuple(path[:PATH_MAX]) or WHOLE), l[2])
    if m not in LOANS[0]:
        LOANS[0][m] = (m[1], "held")
    return m


def ph_some(l):
    """…and, where `l` stands for a part already, for some of all just as well, and not where
    in the place that holds it.  (nurlc's ph_some)"""
    if (isinstance(l, tuple) and len(l) == 3 and l[2] == "held" and isinstance(l[1], tuple)
            and l[1][0] < 0 and l[1][1] != BY_CLO and not of_ret(l[1][1])):
        return ph_moved((l[0], (l[1][0], ()), l[2]), ANY_PART)
    return l


# The path that says so, of a loan and in a summary.  (`?` is the step of no place: `~`, some
# part of a type that has too many to tell apart, is one that an effect may be on.  nurlc's
# ee_some)
ANY_PART = ("?",)


def part_said(part):
    """…of what was read at `part`, as a summary keeps it: one further in than its three steps
    is in the part that those lead to, somewhere.  (nurlc's ph_part_said)"""
    return ANY_PART if len(part) > 3 else tuple(part)


def part_known(p):
    """The path `p` of a summary, where it names a part (ANY_PART): else the whole."""
    return () if tuple(p) == ANY_PART else tuple(p)


# …moved by a closure the function was handed: its callers know what that does
# (`cloargs`), and no store of the summary says it again.
BY_CLO = ("?", "*")
# …some of all that the parameter came with, each part where it was.  (No path of a value: `*`
# is an element.  nurlc's ph_whole)
WHOLE = ("?", "?")


# The step to what a closure hands back.  Of the placeholder of a parameter that is a closure it
# says: whatever closures are in the result of a run of it, which a caller alone knows, who knows
# the body.  Who runs them, or hands them on, runs parameter `k` + the number of parameters
# (clo_from_caller).  (nurlc's ee_ret)
RET = "->"


def of_ret(path):
    return bool(path) and path[0] == RET


def held_mixed(held, by=()):
    """What a value holds, once its parts were moved about in it: any of it
    anywhere.  (nurlc's held_mixed)"""
    return frozenset(((), ph_moved(l, by)) for _, l in held
                     if l not in PSELF and not (isinstance(l, tuple) and len(l) == 2 and l[0] == "clo"))


def held_stored(held, path, j, k, at):
    """What an argument that holds `held` holds at `path`, for `at`, the place
    in parameter `j` that the callee left holding it, out of its parameter
    `k`: a part said to hold what it held itself had its own parts moved
    about.  (nurlc's held_stored)"""
    of = hsub(held, part_known(path))
    return held_mixed(of) if j == k and tuple(at) == tuple(path) else of


def held_somewhere(held, clo):
    """What a part holds `held`, where it is not known in which of its own parts: any of it
    anywhere in it, and a closure with all that it holds somewhere in it - the part itself, if
    that is a closure (`clo`).  Which part of a parameter's value it was says nothing then:
    (ph_some).  (nurlc's held_somewhere)"""
    out = set()
    for hp, l in held:
        if l in PSELF:
            continue
        at = clo_step(hp)
        if at < 0:
            out.add(((), ph_some(l)))
        elif clo:
            out.add((hp[at:], l))
        else:
            out.add((fold_onto((), AROUND, hp, clo_step(hp, True), HELD_MAX), l))
    return frozenset(out)


def clos_somewhere(held):
    """`held` with each closure in it, and what that holds, somewhere in the whole value.
    (nurlc's clos_somewhere)"""
    return frozenset((hp, l) if clo_step(hp) < 0 else (fold_onto((), AROUND, tuple(hp), clo_step(hp, True), HELD_MAX), l)
                     for hp, l in held)


def held_moved(held):
    return frozenset((hp, ph_moved(l)) for hp, l in held)


def av_held_moved(av):
    return AV(av.own, av.loans, av.alias, held_moved(av.held), av.call) if av is not None and av.held else av


def hsub(held, path):
    """What a value holds at its sub-path `path`, re-rooted there."""
    out = set()
    n = len(path)
    for hp, l in held:
        if prefix(path, hp):
            out.add((hp[n:], ph_moved(l) if n else l))
        elif prefix(hp, path) and l not in PSELF:
            # (…a stand-in for what a whole value views of itself is none
            # of a part's)
            out.add(((), ph_moved(l, () if hp else path)))
        elif (0 <= (at := clo_step(hp)) < n and hp[:at] == tuple(path[:at])
              and not (hp[at].startswith(AT) and str(path[at]).startswith("^"))):
            # (…a closure, and what it holds, that is at a place around this part for any
            # part of it, or for anything that the closure there holds: ep_fold, clos_widen.
            # One at its own place has no parts but what it captured.)
            out.add((hp[at:], l))
    return frozenset(out)


# The keys of the loans made of another one, their second word: one that
# follows a moved value (FnCheck.went) or stands in for the other.
OF_LOAN = ("rr", "rh", "rb", "mo", "po", "stale", "jt", "ixshift", "ixrely")


def swap_av(av, sub):
    """`av` with each loan of `sub` it is or holds as `sub` has it."""
    if not (av.loans & sub.keys() or hloans(av.held) & sub.keys()):
        return av
    return AV(av.own, {sub.get(l, l) for l in av.loans}, av.alias,
              {(p, sub.get(l, l)) for p, l in av.held}, call=av.call)


def hroot(held, path):
    return frozenset((ep_fold(path + hp, HELD_MAX), l) for hp, l in held)


def captured_held(held):
    """What the captures of the closures in `held` hold: the entries below
    a capture's own (`^i`), re-rooted at the value, and what stands for a
    parameter's."""
    out = set()
    for hp, l in held:
        for i, e in enumerate(hp):
            if e.startswith("^") and e not in CLO_BODY and i < len(hp) - 1:
                out.add(((), l))
                break
        else:
            if isinstance(l, tuple) and len(l) == 3 and l[2] in ("held", "heldin"):
                out.add(((), l))
    return frozenset(out)


def hloans(held):
    return frozenset(l for _, l in held)


def hfrom(loans, path=()):
    return frozenset((path, l) for l in loans)


# (one loan is held in at most HELD_WIDEN places of a value; held in more,
# it is held at their longest common prefix. A value given, round after
# round, what holds what it holds - a model's buffers pushed into its own
# fields - re-roots its loans under every field, and the places multiply:
# 6 M of them in nurllama's loader. Held at a prefix, a loan is held at
# every place below it, which is what `hsub` reads.)
HELD_WIDEN = 8


# (a value with more entries than this is kept without what they say twice)
HELD_TIDY = 2


def held_tidy(held):
    """`held` without what it says twice.  Some of what a parameter came with
    (ph_moved), held at a path, may be in every part below it: `hsub` gives a
    part the same, so an entry for the part adds nothing.  Nor does an entry
    for one part of what the parameter came with where some of all of it is
    held (WHOLE).  (nurlc's held_tidy)"""
    if len(held) <= HELD_TIDY:
        return held

    def said(hp, l):
        if not (isinstance(l, tuple) and len(l) == 3 and l[2] == "held" and isinstance(l[1], tuple)
                and l[1][0] < 0 and l[1][1]):
            return False
        # (what a closure moved is said to no caller: neither one stands for
        # the other. Some of it somewhere stands for the others, and no other for that)
        alone = l[1][1] in (ANY_PART, BY_CLO)
        star = None if alone or l[1][1] == WHOLE else (l[0], (l[1][0], WHOLE), l[2])
        some = None if alone else (l[0], (l[1][0], ANY_PART), l[2])
        return ((hp, star) in held or (hp, some) in held
                or any((hp[:n], x) in held for x in (l, star, some) for n in range(len(hp))))

    out = frozenset(e for e in held if not said(*e))
    return held if len(out) == len(held) else out


# (the closures of a value are held in at most this many places)
CLO_PLACES = 64


def common(ps):
    lcp = ps[0]
    for p in ps[1:]:
        n = 0
        while n < len(lcp) and n < len(p) and lcp[n] == p[n]:
            n += 1
        lcp = lcp[:n]
    return lcp


def clos_widen(held):
    """`held` with the closures in it at no more than CLO_PLACES places: where there are
    more, those that other closures hold go to the outermost one's place, and if that is not
    enough, all of them to the one place around them - each with all that it holds, or its
    runs would not be known to change what it captured.  (nurlc's held_clos_widen)"""
    for inner in (True, False):
        places = {hp[:clo_step(hp, inner)] for hp, _ in held if clo_step(hp) >= 0}
        if len(places) <= CLO_PLACES:
            return held
        around = common(sorted(places))
        out = set()
        for hp, l in held:
            first, last = clo_step(hp), clo_step(hp, True)
            if first < 0 or inner and first == last:
                out.add((hp, l))
            else:
                out.add((fold_onto(hp[:first] if inner else around, folded(hp[first]) if inner else AROUND,
                                   hp, last, HELD_MAX), l))
        held = frozenset(out)
    return held


def widen_held(held):
    if len({hp for hp, _ in held}) <= HELD_WIDEN:
        return held
    held = clos_widen(held)
    by = {}
    for hp, l in held:
        if clo_step(hp) < 0:
            by.setdefault(l, []).append(hp)
    if all(len(ps) <= HELD_WIDEN for ps in by.values()):
        return held
    out = {(hp, l) for hp, l in held if clo_step(hp) >= 0}
    for l, ps in by.items():
        if len(ps) <= HELD_WIDEN:
            out |= {(hp, l) for hp in ps}
            continue
        out.add((common(ps), ph_some(l)))
    return frozenset(out)


class AV:
    __slots__ = ("own", "loans", "alias", "held", "call")

    def __init__(self, own, loans=frozenset(), alias=frozenset(), held=frozenset(), call=False):
        self.own, self.loans, self.alias, self.held = own, frozenset(loans), frozenset(alias), widen_held(held_tidy(frozenset(held)))
        # a lend a call handed back: a copy of the handle in its owner, not
        # the owner's part read in place
        self.call = call

    def key(self):
        return (self.own, self.loans, self.alias, self.held, self.call)

    def __repr__(self):
        return f"AV({self.own},{set(self.loans)},{set(self.alias)},{set(self.held)})"


NONE = AV("N")


def join_own(a, b):
    if a == b:
        return a
    s = {a, b}
    if "U" in s:
        return (s - {"U"}).pop()
    if "D" in s:
        # (ended on one path: nothing reads it again there - its scope is
        # over, and a `;` block armed there that reads it would have kept it)
        return (s - {"D"}).pop()
    if s <= {"O", "L", "N"}:
        return "O" if "O" in s else "L"   # an owner on one path: dropped by flag
    if s & {"M", "X"}:
        return "X"
    return "O" if "O" in s else a


class State:
    __slots__ = ("vals", "dead", "bottom", "defers", "gone", "pb", "pbd", "cop", "did", "left")

    def __init__(self, vals=None, dead=frozenset(), bottom=False, defers=(), gone=frozenset(), pb=frozenset(),
                 pbd=frozenset(), cop=frozenset(), did=frozenset(), left=frozenset()):
        self.vals = dict(vals or {})
        self.dead = frozenset(dead)
        self.bottom = bottom
        self.defers = tuple(defers)      # the `;` blocks armed so far, oldest first
        self.gone = frozenset(gone)      # (variable, path): a field taken out of its owner
        # (variable, line): a borrowed copy whose field's old value its reader
        # was handed - owed back to the slot it was read from (agora #870)
        self.pb = frozenset(pb)
        # the parameters written back into their slots on this path (a
        # function's `putback` answer: on every way out)
        self.pbd = frozenset(pbd)
        # (variable, path): a part of a `: ~` struct cursor given a value
        # that owns memory through the cursor - it is the cursor's copy's
        # own, released where the cursor is given a new value or its scope
        # ends (the walk's BCK_MAYBE_OWNED)
        self.cop = frozenset(cop)
        # (variable, path): …on every path here: that part is not the one the
        # variable was a second name of
        self.did = frozenset(did)
        # (loan, closure parameter, i, j, path): that closure has run, and may
        # have left its argument `i` holding a view of what is at `path` in its
        # argument `j` (opaque_lends)
        self.left = frozenset(left)

    def copy(self):
        return State(self.vals, self.dead, self.bottom, self.defers, self.gone, self.pb, self.pbd, self.cop, self.did,
                     self.left)

    def become(self, other):
        own = other.copy()
        for k in self.__slots__:
            setattr(self, k, getattr(own, k))

    def key(self):
        return (self.bottom, self.dead, self.defers, self.gone, self.pb, self.pbd, self.cop, self.did, self.left,
                tuple(sorted(((k, v.key()) for k, v in self.vals.items()), key=repr)))


def held_new(a, b):
    """Of `b`, what a round of a loop holds, all that is new to its head's
    `a`: not a loan the head holds at a place above, which is to hold it at
    every place below (widen_held). Given those back, a head that had
    widened them would go to and fro between the two and never settle
    (nurlc's held_new, AGORA-1548)."""
    at = {}
    for hp, l in a:
        at.setdefault(l, []).append(hp)
    return frozenset((hp, l) for hp, l in b
                     if (hp, l) in a or not (any(prefix(p, hp) for p in at.get(l, ())) or held_folded(a, hp, l)))


def held_folded(held, hp, l):
    """Does `held` have `l` of the closure it is of in `hp` at a place around that closure's
    own (ep_fold)?  (nurlc's __held_folded)"""
    inner = clo_step(hp, True)
    return inner >= 0 and any((hp[:i] + (how + hp[inner][3:],) + hp[inner + 1:], l) in held
                              for i in range(inner + 1) for how in (HELD_IN, AROUND))


def did_both(a, b):
    """The parts two paths both gave a value of their own (State.did): one
    inside a part the other gave whole was given on both."""
    if not a or not b:
        return frozenset()

    def within(x, y):
        return any(d[0] == x[0] and prefix(d[1], x[1]) for d in y)
    return frozenset({x for x in a if within(x, b)} | {x for x in b if within(x, a)})


def join(a, b, fc=None, head=False):
    """`fc` (the function's checker): a loan ended on one path only stays
    ended, but a value that differs between the paths holds, from the path
    where the loan is alive, its twin (FnCheck.jt_av; nurlc's
    st_join_into, AGORA-869). `head`: `a` is what holds at a loop's head, `b`
    what a round of it leaves (held_new)."""
    if a.bottom:
        return b.copy()
    if b.bottom:
        return a.copy()
    onlya = onlyb = frozenset()
    if fc is not None and a.dead != b.dead:
        onlya = fc.jt_cands(a.dead - b.dead)
        onlyb = fc.jt_cands(b.dead - a.dead)
    vals = {}
    for k in set(a.vals) | set(b.vals):
        x, y = a.vals.get(k), b.vals.get(k)
        if x is not None and y is not None and x.key() == y.key():
            vals[k] = x
            continue
        if fc is not None:
            x = fc.jt_av(x, onlyb)
            y = fc.jt_av(y, onlya)
        if x is None or y is None:
            vals[k] = x or y
            continue
        vals[k] = AV(join_own(x.own, y.own), x.loans | y.loans, x.alias | y.alias,
                     x.held | (held_new(x.held, y.held) if head else y.held), x.call or y.call)
    # a block armed on one path may run: it is checked as if it does
    defers = a.defers + tuple(d for d in b.defers if d not in a.defers)
    loose = fc.join_loose(a, b) if fc is not None else frozenset()
    return State(vals, a.dead | b.dead | loose, defers=defers, gone=a.gone | b.gone, pb=a.pb | b.pb, pbd=a.pbd & b.pbd,
                 cop=a.cop | b.cop, did=did_both(a.did, b.did), left=a.left | b.left)


VIEW_TYPES = ("s", "slice")


NO_END = object()   # (end_log: the loan had no record)


# Why a loan ended, by the effect that ended it (check_live's findings).
ENDED_WHY = {
    "realloc": "its buffer may have moved or been freed",
    "drop": "what it holds may have been dropped or replaced",
    "replace": "it was released, moved away or given a new value",
    "take": "it was moved out of where it lived",
    "permute": "its elements were moved between slots",
}


class FnCheck:
    """One function's abstract run, under the current summaries."""

    def __init__(self, prog, fn, summaries, final):
        self.prog = prog
        self.fn = fn
        self.T = Types(prog)
        self.summ = summaries
        self.final = final
        self.errors = []
        self.loans = LoanTable()  # loan id -> (place, kind)
        self.deep = {}           # loan id -> what the cut of its place left out (cut_tails, AGORA-1122)
        # AGORA-1120: loan id -> (pos, n): the loan lies inside element n of
        # the Vec or slice whose element step is at position pos of its
        # place's path (nurlc's g_el_idx); an effect inside another element
        # by its index leaves it (kills), one that may move the elements
        # between slots makes it a loan at any element (ix_shift)
        self.loan_ix = {}
        # AGORA-1156: loans of a Vec's elements an element of that same Vec
        # holds (nurlc's g_el_sib), and the loans a move made in the
        # current statement, of a moved value's own parts where it went
        # (g_rr_now)
        self.el_sib = set()
        self.rr_now = set()
        self.eff_ix = None       # the element index of the place the next effect is made on (alias forwarding)
        self.eff_seen = set()  # the places the current effect was made at
        self.kill_ix = None      # ...of the effect `kills` is asked about
        self.kill_spared = False  # `kills` left a loan by its element index
        self.loan_rely = set()   # loans an effect inside another element left by index: A2 typed them `.innerAt n`, which a realloc ends
        self.eff_edit = False    # the effects of a call that changes its argument as A2's `Edit` does are applied
        self.ended = {}          # loan id -> (line, effect): where and why it ended last (nurlc's g_el_end)
        self.ek_line = None      # the line what an effect ends is recorded at, when not its own (nurlc's g_ek_line)
        self.end_log = []        # each write to self.ended: (loan id, what it held before) - an arm no path leaves undoes its own (nurlc's g_el_undo)
        self.pidx = {vid: i for i, vid in enumerate(fn.params)}
        # What a parameter's value holds is the caller's to say. One loan
        # stands for it (kind `held`), on a place of its own that nothing in
        # this frame changes; the summary hands it on by the parameter's
        # number, and each call puts what its argument holds in its place.
        self.hvid = {}
        for i, vid in enumerate(fn.params):
            h = -1 - vid
            if h not in fn.vars:
                fn.vars[h] = Var(h, f"what {fn.vars[vid].name} holds", None, "param", fn.vars[vid].line, 0)
            self.hvid[h] = i
        # The text a slice may be a view of, whichever it is: a place of its
        # own, which nothing changes and which outlives the frame. A value
        # made of a raw string holds a loan on it (kind `text`), and a write
        # that reaches one is refused: a text is read-only (AGORA-2155).
        fn.vars[TEXT] = Var(TEXT, "a text", ("s",), "global", 0, 0)
        self.loans[TEXT_LOAN] = ((TEXT, ()), "text")
        self.s_effects = set()
        # AGORA-1121: what an `inout` parameter or a capture by pointer holds
        # of the parameters where the body may unwind - a `recover` caller
        # reads it after the unwind, as after a normal exit (nurlc's
        # g_s_unw_stores): it goes into the summary's `stores`
        self.s_unw_stores = set()
        self.s_gives = set()     # (capture by pointer, 0): its entry value given away; (…, 1): gone where the body may unwind; (…, 2), (`inout` parameter, 3): a part of it may be taken out, may_empty
        self.s_unw_sclos = set()  # ...and the closure bodies it holds there (CodeRabbit on github#2569)
        self.s_consumes = set()
        self.s_twice = set()     # parameters a returned literal names more than once
        self.call_twice = {}     # a call's result: the parameters of this function its callee names twice
        self.in_defer = False
        self.s_elems = set()
        self.rets = []
        self.exits = []
        self.loop_stack = []     # per loop being run: the states its `break`s carry, those its `continue`s carry, how many scopes are open around it
        self.scopes = []         # the statement lists of the scopes being run, outermost first
        self.end_loops = []      # per loop being run: the log's length when its round began, the records its `break`s and its `continue`s carry
        self.defer_bodies = []
        self.tails_memo = {}
        self.agg_lends = {}      # a literal temporary -> the bindings it shows and has not taken
        self.lit_params = {}     # a literal temporary -> the parameters it names whole
        self.lit_twice = {}      # …and those it names more than once (nurlc's twicelit: a part)
        self.lit_mixed = {}      # a literal temporary -> it holds a value of its own beside them
        self.temp_fresh = {}
        self.call_lent = {}      # a call's temporary -> the arguments it may hand back whole
        self.call_lent_only = {} # …and that it lends nothing else (one argument, whole)
        self.bind_lent = {}      # a `:` binding of such a call that lends on every run -> what it hands back whole
        self.cap_loans = set()   # the loans that are a closure's own handle of a binding it captured
        self.box_ty = {}  # a trait object made here -> the type in its box, where nothing else can be there (nurlc's g_fx_box)
        self.frame_drops = set()  # by-value parameters a closure that stays in the frame may take over: released at the exit where it did not run (nurlc's FX_FRAME_DROPS, AGORA-1575)
        self.rh_now = set()      # the views a move made in this statement, of a moved value's buffer where that went (rehome_views; nurlc's g_rh_now)
        self.dep_loans = set()   # what a taken-over capture borrows: the closure depends on it, a part taken ends it (agora #887)
        self.blk_parts = {}      # a value block's temporary -> the parts of the block's own locals it was given a copy of
        self.lit_boxed = set()   # …of those, the ones a variant's box holds it in
        self.lit_beside = set()  # …and the ones that hold a value of their own beside it (AGORA-2005)
        self.arm_lends = set()   # the loans of a local that an arm of a call's argument lent, the call's result being that lend
        self.lit_nocopy = {}     # a literal temporary -> its field that borrows a value with no copy
        self.lit_joined = set()  # joins' temporaries that an arm gave a literal of lit_nocopy (AGORA-1861)
        self.lit_lendcopy = set()  # literal temporaries around a part of a parameter that can be copied
        self.call_by_fn = {}     # a call's temporary -> the callee is a function of the program
        self.vcopy_temps = set() # temporaries that are a copy of an owned raw string binding's view
        self.view_src = {}       # a binding read out of a field of another -> that binding
        self.read_of = {}        # a `:` binding that names a part of another -> that binding, and the part
        self.slot_vars = set()   # payload bindings of a library getter's option: a container's slot
        self.block_tail = {}     # a value block's temporary: the variable its tail names
        self.join_direct = set() # the bindings of a join, or of a block that ends in one (not in a name): make_closure
        self.join_bound = set()  # the `:` bindings of a join: what an arm selected of an owner by name is theirs
        self.join_lent = set()   # …and the `: ~` ones, which borrow it
        self.called = set()  # the bindings and temporaries that hold a call's result
        self.call_mixed = set()  # the temporaries of calls whose result is the caller's own on some calls
        self.ret_fresh = False   # some return hands back a value of the function's own that holds something
        self.temp_none = {}      # a literal temporary -> it is an option's `None`
        self.turned = set()      # the `: ~` bindings an `=` gave a borrow since they were bound
        self.call_given = set()  # the variables given, under any name, the result of a call that may lend it
        self.var_fresh = set()   # the variables given a value of their own that is no `None`
        self.join_ty = {}        # a join's untyped temporary -> the type of a `% Drop` value an arm gave it
        self.ret_watch = None    # the binding a return handed back, while its `;` blocks run
        self.defer_vars = {}     # a `;` block -> the variables its body names
        self.defer_before = {}   # a `;` block -> the variables bound when it was armed
        self.fe_walking = []     # the elements of the `~ x xs` loops a round of is being walked
        self.defer_fe = {}       # a `;` block -> those elements when it was armed
        self.fe_outside = frozenset()   # …while that block runs
        self.ret_changed = False
        self.walking = set()
        self.kept = []           # the loans of the values that a statement keeps aside while others run inside it (nurlc's ip_keep)
        # (the call being applied: its consumed arguments that held views
        # of their own parts, (argument, binding, those loans), and where
        # its result holds each whole, (argument, path): call_mo)
        self.call_mo, self.call_mo_at = [], []
        # (the binding the last move moved, until an effect on it, and the
        # loans that had ended before that move: rehome_views)
        self.mo_pre = None
        self.take_pre = None
        self.moved_from = None   # the last value moved that holds views of its own parts     # the loans of the loops being walked: their containers' buffers     # a temporary -> its value is what a call made and handed over
        self.s_invokes = set()
        self.io_took = {}  # a `: ~` copy -> the local whose value a call here made it the owner of
        # the run under way (run_begin): the places whose closures ran in it, each with what
        # it held, what each closure that ran holds, the loans that had ended before it, and
        # whether it was refused
        self.rc = None
        # what the value handed back holds, while the frame's own are released at the way out
        self.ret_held = frozenset()
        self.ret_var = None
        self.s_after = set()     # the parameters it reads after a closure of its caller's has run
        self.s_knot, self.s_given = set(), set()  # the parameters in its knot, and its own closures there
        self.s_releases = set()  # the closure-holding parameters whose closures it may release
        self.s_catches = set()   # the closure parameters run where a panic in them is caught
        self.s_detaches = set()
        self.s_shares = set()   # parameters handed to a callee that shares them across threads
        self.s_stale = set()     # (capture, path): read before the body gave it a value
        self.s_credits = set()   # parameters the body's first statement gives a value that views nothing
        self.cur_line = fn.line
        body = fn.body
        while body and body[0][0] == "scope":
            body = body[0][1]
        self.first_stmt = body[0] if body else None
        # the temporaries of value blocks: made empty and given the block's
        # tail in the same run of statements (a join's is given its value
        # inside the arms)
        self.block_temps = set()
        self.read_clos = set()
        self.views_memo = {}
        self.copy_of = {}     # a copy of a struct of views (or an option of one) -> the variable it was copied of
        self.fe_vars = set()     # the element bindings of `~ x xs` loops
        # a `~` loop that moves its element out takes over what it iterates
        # (MEMORY.md §7.6, AGORA-1073): the elements a consuming callee took,
        # whole or a part; the container place each such loop took over; and
        # the places of the loops whose last round is being walked, which no
        # statement of the body may read
        self.fe_moved = set()
        self.fe_taken = {}
        self.fe_reading = []
        self.cursor_slots = set()  # the `: ~ s` bindings born from a view
        self.own_slots = set()     # the `: ~ s` bindings born owning: a literal, a fresh value
        # the temporaries of a join or a block given, on some path, a second name
        # of a raw string: a view, which selects no owner (FX_VIA_NAME, AGORA-1771)
        self.via_name = set()
        self.payload_bound = set()  # the bindings a `??` arm binds to a payload
        # the `: T x` bindings of a part of a value read in place, `. o 1`, and
        # their second names (FX_PART_NAME, AGORA-1496)
        self.part_names = set()
        self.num_names, self.own_names = set(), set()
        self.asg_part = set()    # bindings an `=` gave a part of what another value keeps (AGORA-1508)
        self.enum_lent = set()  # …those that are a program enum's payload, lent to the arm
        self.chain_scopes = None    # while the `;` chain runs: its blocks' scopes (their bindings outlive them)
        self.chain_kept = []

        def blocks(stmts):
            nones = {s[1] for s in stmts if s[0] == "let" and s[2] is None}
            for s in stmts:
                if s[0] == "assign" and not s[1][1] and s[1][0] in nones:
                    self.block_temps.add(s[1][0])
                for part in s[1:]:
                    if isinstance(part, list):
                        if part and isinstance(part[0], tuple) and part[0] and isinstance(part[0][0], str) and len(part[0]) == 2 and isinstance(part[0][1], list):
                            for _, arm in part:      # a match's arms
                                blocks(arm)
                        else:
                            blocks(part)
        blocks(fn.body)
        # Every statement's place in the function's text, in the order
        # codegen generates them; and which readers codegen links to which
        # variables, at the first statement that links them (`links`,
        # handover, agora #881, #886).
        self.order = {}
        self.links = {}
        self.cur_at = -1
        # A join's temporary (bound empty, given each arm's value) and a
        # binding given one whole - nurlc keeps an owner flag for it (the
        # engine's FX_JOIN_TEMP / FX_JOIN_VAR, eng_kept_lend; agora #887)
        self.join_temps = set()
        self.pay_arms = set()  # joins' values, and bindings of them, that an arm gave one of tmp_pays by its name
        self.tmp_pays = set()  # payloads with no copy of a program enum that a match keeps in a temporary
        self.pay_names = set()  # second names, `: ?H w a`, of one of tmp_pays (AGORA-1904)
        self.join_vars = set()
        # A binding (`: T e`, not `: ~`) given a call's temporary whole, or
        # such a binding whole: nurlc keeps the call's per-call answer for it
        # (the engine's FX_CALL_TEMP / FX_CALL_BIND; agora #902)
        self.call_temps = set()
        self.call_binds = set()

        def joins(stmts):
            for s in stmts:
                if s[0] == "let" and s[2] is None and self.fn.vars[s[1]].kind == "temp":
                    self.join_temps.add(s[1])
                for part in s[1:]:
                    if isinstance(part, list):
                        if part and isinstance(part[0], tuple) and part[0] and isinstance(part[0][0], str) and len(part[0]) == 2 and isinstance(part[0][1], list):
                            for _, arm in part:
                                joins(arm)
                        else:
                            joins(part)

        def join_vars(stmts):
            for s in stmts:
                if (s[0] == "let" and s[2] is not None and s[2][0] == "use" and s[2][1][0] == "v" and not s[2][1][2]
                        and s[2][1][1] in self.join_temps and s[2][1][1] not in self.block_temps
                        and self.fn.vars[s[1]].kind == "local" and not self.fn.vars[s[1]].mut):
                    self.join_vars.add(s[1])
                for part in s[1:]:
                    if isinstance(part, list):
                        if part and isinstance(part[0], tuple) and part[0] and isinstance(part[0][0], str) and len(part[0]) == 2 and isinstance(part[0][1], list):
                            for _, arm in part:
                                join_vars(arm)
                        else:
                            join_vars(part)
        joins(fn.body)
        join_vars(fn.body)

        def call_binds(stmts):
            for s in stmts:
                if s[0] == "let" and s[2] is not None:
                    v = self.fn.vars[s[1]]
                    if s[2][0] == "call" and v.kind == "temp":
                        self.call_temps.add(s[1])
                    elif (s[2][0] == "use" and s[2][1][0] == "v" and not s[2][1][2] and v.kind == "local"
                          and not v.mut and (s[2][1][1] in self.call_temps or s[2][1][1] in self.call_binds)):
                        self.call_binds.add(s[1])
                for part in s[1:]:
                    if isinstance(part, list):
                        if part and isinstance(part[0], tuple) and part[0] and isinstance(part[0][0], str) and len(part[0]) == 2 and isinstance(part[0][1], list):
                            for _, arm in part:
                                call_binds(arm)
                        else:
                            call_binds(part)
        call_binds(fn.body)



        def order(stmts):
            for s in stmts:
                self.order[id(s)] = len(self.order)
                for part in s[1:]:
                    if isinstance(part, list):
                        if part and isinstance(part[0], tuple) and part[0] and isinstance(part[0][0], str) and len(part[0]) == 2 and isinstance(part[0][1], list):
                            for _, arm in part:
                                order(arm)
                        else:
                            order(part)
        order(fn.body)
        # the literals the function hands back as they are (`^ @ W { … }`),
        # and the literals nested in one (`@ Json { JStr . r str }`): their
        # fields move out of what they name (h264)
        self.ret_aggs = set()
        aggs = {}

        def rets(stmts):
            for s in stmts:
                if s[0] == "let" and s[2] is not None and s[2][0] == "agg":
                    aggs[s[1]] = s[2]
                elif s[0] == "ret" and s[1] is not None and s[1][0] == "v" and not s[1][2]:
                    self.ret_aggs.add(s[1][1])
                for part in s[1:]:
                    if isinstance(part, list):
                        if part and isinstance(part[0], tuple) and part[0] and isinstance(part[0][0], str) and len(part[0]) == 2 and isinstance(part[0][1], list):
                            for _, arm in part:
                                rets(arm)
                        else:
                            rets(part)
        rets(fn.body)
        self.ret_temps = set(self.ret_aggs)
        work = [v for v in self.ret_aggs if v in aggs]
        self.ret_aggs = set(work)
        while work:
            for op in aggs[work.pop()][3]:
                if op[0] == "v" and not op[2] and op[1] in aggs and op[1] not in self.ret_aggs:
                    self.ret_aggs.add(op[1])
                    work.append(op[1])
        self.stale_caps = set()  # this closure body's captures taken by pointer
        self.s_cloargs = set()
        self.rets_depth = 0  # the rets_of under way, one in the other
        self.handed = None  # …what closures run now hand on to which (handed_on)
        self.s_retparams = set()
        self.s_regions = set()
        self.s_cloends = set()
        self.told = False     # …one this function was handed: its callers know it
        self.opaque = False   # the effect applied is of a closure whose body nothing here knows
        self.s_deep = set()      # (parameter, path, handle type, path below its `*`): the summary's `deep`
        self.s_selfholds = set()
        # (per return, where the result holds each `sink` parameter's value
        # whole, (where + 1, parameter), or (0, parameter): the summary's
        # `rmoves`; the return being made, (where, parameter); the `sink`
        # parameters given a stand-in at entry, parameter -> its loan)
        self.s_rmoves, self.ret_pself, self.pself_of = set(), set(), {}
        self.ncap = getattr(fn, "ncap", 0)

    # -- names / errors -----------------------------------------------------
    def err(self, line, msg):
        if self.final:
            self.errors.append((self.fn.name, line, msg))

    def cg_takes(self, name, k):
        """Does codegen hand callee `name`'s parameter `k` the caller's own
        raw string, emptying the binding it came from? A parameter it
        compiled as taken over: the `sink=` answer of its `sum` line (nurlc's
        g_fn_sink, the argtransfer constant). A closure's body is called
        through its value: no argtransfer there."""
        if name.startswith("__closure_"):
            return False
        ws = getattr(self.prog, "walk_sums", {}).get(name, {})
        return str(k) in re.findall(r"\d+", ws.get("sink", ""))

    def vname(self, vid):
        return self.fn.vars[vid].name

    def pname(self, place):
        vid, path = place
        out = self.vname(vid)
        for p in path:
            out += "[*]" if p == "*" else (p if p.startswith("#") else "." + p)
        return out

    # -- types of places ----------------------------------------------------------
    def ty_of_place(self, place):
        vid, path = place
        return self.ty_at(self.fn.vars[vid].ty, path)

    def ty_at(self, ty, path):
        return self.T.at(ty, path)

    def names_kept(self, st, vid):
        """Is `vid` another name of what a container keeps: a binding that is
        neither a getter's payload (its slot is emptied through it) nor a
        copy of what a call lent, nor read out of one?"""
        if self.fn.vars[vid].kind != "local" or vid in self.slot_vars or st.vals.get(vid) is None or st.vals[vid].call:
            return False
        src = st.vals.get(self.view_src[vid]) if vid in self.view_src else None
        return not (src is not None and src.own == "L" and src.call)

    def kept_element(self, place, named):
        """Is `place` an element of a slice, or a part of one? With `named`:
        of any container, or the payload of an enum of the program's, which
        an arm is lent?"""
        vid, path = place
        for k, e in enumerate(path):
            if named and e.startswith("#"):
                ty = self.ty_at(self.fn.vars[vid].ty, tuple(path[:k]))
                if ty is not None and ty[0] == "named":
                    return True
            if e == "*":
                if named:
                    return True
                ty = self.ty_at(self.fn.vars[vid].ty, tuple(path[:k]))
                if is_slc(ty):
                    return True
        return False

    def store_tshared(self, ty, path, tshare):
        """Is a value stored at `path` below a value of type `ty` where
        another thread may take it out: a step of the path, or where it
        ends, a handle two threads may share, or - below where the path
        ends, or past a step it cannot type - a value that holds one?
        nurlc's eng_store_tshared."""
        cur = ty
        for k in range(len(path)):
            if cur[0] == "named" and cur[1] in tshare:
                return True
            nx = self.ty_at(ty, path[:k + 1])
            if nx is None:
                break
            cur = nx
        if cur[0] == "named" and cur[1] in tshare:
            return True
        return bool(self.T.shared_in(cur) & set(tshare))

    def holds_views(self, ty):
        if ty is None:
            return True
        e = self.T.elem(ty)
        if e is None:
            return False
        return e[0] in VIEW_TYPES or (not self.T.is_scalar(e) and not self.T.owning(e))

    def holds_views_deep(self, ty):
        """Does a value of type `ty` hold a view at any depth of Vecs inside
        Vecs (A2's `Ty.holdsView`; holds_views looks one level down)?
        nurlc's et_holds_views_deep."""
        for _ in range(16):
            if self.holds_views(ty):
                return True
            e = self.T.elem(ty)
            if e is None or e[0] not in ("vec", "String"):
                return False
            ty = e
        return True

    # -- loans ----------------------------------------------------------------
    def call_lent_of(self, av, v):
        """Does `av` hold what a call lent out of `v`?"""
        return any(l in self.loans and isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l"
                   and self.loans[l][0][0] == v for l in av.loans)

    def loan(self, st, site, place, kind, xdt=frozenset(), exact=True, ix=None):
        # (a place is followed PATH_MAX steps deep: a walk down a recursive
        # value - a cursor repointed at its own payload's payload - names
        # the place that deep and stops)
        # (`xdt`: what the cut of the place `place` was made from left out,
        # or what a callee's summary says of its lend. `exact`: `place` is
        # the place itself, not a path below one cut already. A place cut
        # here keeps what this cut leaves out, and an anchor of its own
        # unless `xdt` has one - a summary's, its lend's real end. Loans on
        # one cut place that keep different deep tails are different loans.
        # AGORA-1122)
        dt = frozenset(xdt or ())
        if "~" in place[1]:
            # (…of some part, which one is not known: cut there, and what is
            # at its real end not known either)
            place, dt, exact = (place[0], place[1][:place[1].index("~")]), dt | {(None, (), None)}, False
        if len(place[1]) > PATH_MAX:
            if exact:
                anch = [d[2] for d in dt if d[0] is None]
                end = anch[-1] if anch else (self.ty_of_place(place) if place[0] in self.fn.vars else None)
                dt = dt | self.cut_tails(place, PATH_MAX, end)
                if not anch:
                    dt = dt | {(None, (), end)}
            place = (place[0], place[1][:PATH_MAX])
        if ix is not None and ix[0] >= len(place[1]):
            ix = None
        lid = (site, place, kind) if not dt else (site, place, kind, dt)
        if ix is not None:
            lid = lid + (("ix",) + tuple(ix),)
            self.loan_ix[lid] = tuple(ix)
        self.add_deep(lid, dt)
        self.loans[lid] = (place, kind)
        if lid in st.dead:
            # made again at the same site in a later round of a loop
            self.revive(st, lid)
        return lid

    def revive(self, st, lid):
        """Loan `lid`, ended, live again: made anew in a later round of a
        loop, or taken over by a loan's holders (swap_loan). Whatever still
        holds the old one holds a dead stand-in instead, ended where `lid`
        did. A holder never takes an ended loan as a live one."""
        stale = ("stale", lid)
        for vid, av in list(st.vals.items()):
            st.vals[vid] = swap_av(av, {lid: stale})
        st.dead = (st.dead - {lid}) | {stale}
        self.loans[stale] = self.loans[lid]
        self.add_deep(stale, self.deep.get(lid, frozenset()))
        if lid in self.loan_ix:
            self.loan_ix[stale] = self.loan_ix[lid]
        # (with no record, the stand-in's earlier one is cleared)
        self.end_set(stale, self.ended.get(lid))

    # -- the loans of a value that moves
    # A move moves a value's handles and none of the blocks they own: what
    # the value holds of its own parts, and what others hold of a part whose
    # block goes along, is from the move on a loan of the same block, where
    # the value went. Such a loan is made under what the loan it follows was
    # first made as (origin) and where the value went, never under that loan
    # itself: a value given its own old value round after round of a loop
    # would hold a new loan each round, and the head would never settle
    # (AGORA-1568; nurlc's el_origin, el_went, loans_arrive).
    @staticmethod
    def origin(l):
        while isinstance(l, tuple) and l and l[0] in OF_LOAN:
            l = l[1]
        return l

    def went(self, tag, l, at, rest):
        """Loan `l`, of the part `rest` of a value that moved, where the value
        is now: the part `rest` of `at`. `tag`: what kind of move made it. A
        place cut here keeps what the cut leaves out, as `loan` does."""
        kind = self.loans[l][1]
        at = (at[0], tuple(at[1]))
        full = (at[0], at[1] + tuple(rest))
        place = (full[0], full[1][:PATH_MAX])
        dt = self.deep.get(l) or frozenset()
        if len(full[1]) > PATH_MAX:
            anch = [d[2] for d in dt if d[0] is None]
            end = anch[-1] if anch else self.ty_of_place(full)
            dt = dt | self.cut_tails(full, PATH_MAX, end)
            if not anch:
                dt = dt | {(None, (), end)}
        nl = (tag, self.origin(l), at, place, kind)
        self.loans[nl] = (place, kind)
        self.add_deep(nl, dt)
        return nl

    def arrive(self, st, sub, pre=frozenset(), avs=()):
        """The loans of `sub` (old -> new, `went`) are live where the value
        went. One an earlier round of a loop made, and ended, is made live
        again as `loan` makes one (revive), and the values `avs`, on their
        way to a binding, hold its stand-in where they held it, too. A
        `sink` parameter's stand-in that had ended by `pre` is ended there
        too."""
        avs = list(avs)
        gone = {nl for l, nl in sub.items() if l in PSELF and l in pre}
        for l, nl in sub.items():
            if not (l in PSELF and l in pre) and nl in st.dead:
                self.revive(st, nl)
                avs = [swap_av(av, {nl: ("stale", nl)}) for av in avs]
        if gone:
            st.dead = frozenset(st.dead) | gone
        return avs

    def end_set(self, l, rec):
        """Loan `l` ended where and why `rec` says (None: no record), the
        write logged (end_undo)."""
        self.end_log.append((l, self.ended.get(l, NO_END)))
        if rec is None:
            self.ended.pop(l, None)
        else:
            self.ended[l] = rec

    def end_undo(self, mark):
        """The writes to self.ended since `mark` are undone, newest first."""
        log = self.end_log
        while len(log) > mark:
            l, was = log.pop()
            if was is NO_END:
                self.ended.pop(l, None)
            else:
                self.ended[l] = was

    def end_round(self, carry):
        """A round of a loop begins: the records its `continue`s carried
        round from the last round are what holds at the head again
        (end_exit, end_apply)."""
        self.end_loops.append((len(self.end_log), [], []))
        self.end_apply(carry)

    def end_exit(self, i):
        """A `break` (i 1) or a `continue` (i 2) leaves the path: where each
        loan written since the round began ended, as the path has it, goes
        where the path goes - after the loop, or the next round's head - and
        not to what follows the join this path is an arm of (run_arm)."""
        if not self.end_loops:
            return
        e = self.end_loops[-1]
        e[i].append({l: self.ended.get(l) for l, _ in self.end_log[e[0]:]})

    def end_apply(self, ds):
        for d in ds:
            for l, rec in d.items():
                self.end_set(l, rec)

    def run_arm(self, st, body):
        """An arm of a join (a branch, a loop's body) run from `st`. One
        that leaves no path open - each returns, stops, breaks out or goes
        round again - reaches nothing after the join: where it ended a loan
        is no fact about a later read, and its records are undone (the join
        drops its state, not what the side table says). A `break` and a
        `continue` carry theirs on (end_exit)."""
        mark = len(self.end_log)
        out = self.run(st, body)
        if out.bottom:
            self.end_undo(mark)
        return out

    def alias_ix(self, av, a):
        """The element index of the place `a` a value names, read off the
        value's own loans on it: None unless all of them have the same."""
        if not self.loan_ix:
            return None
        out = None
        for l in av.loans:
            if l in self.loans and self.loans[l][1] not in ("clo",) and self.loans[l][0] == a:
                ix = self.loan_ix.get(l)
                if ix is None or (out is not None and out != ix):
                    return None
                out = ix
        return out

    @staticmethod
    def ix_apart(a, pp, b, qp):
        """An effect at `pp` inside element index `a` and a loan at `qp`
        inside element index `b`: two different elements of one Vec or
        slice (A2's `Eff.kills (.dropInAt i) false (.innerAt j)`, i != j)?"""
        pos = a[0]
        if pos != b[0] or a[1] == b[1] or len(pp) <= pos or len(qp) <= pos:
            return False
        return tuple(pp[:pos + 1]) == tuple(qp[:pos + 1])

    def ix_shift(self, st, vid, path, eff, eix, line):
        """AGORA-1120: `eff` on `path` of `vid` may move the elements of a
        Vec or slice between slots: a loan inside one of them by its index
        is a loan inside any from here (the same loan, its index forgotten)."""
        for l in [l for l in self.loan_ix if l in self.loans and l not in st.dead]:
            q = self.loans[l][0]
            if q[0] != vid:
                continue
            pos = self.loan_ix[l][0]
            lim = pos + 1 if eff == "permute" else pos
            if len(path) > lim or not prefix(tuple(path), tuple(q[1])):
                continue
            if eix is not None and self.ix_apart(eix, path, self.loan_ix[l], q[1]):
                continue
            if l in self.loan_rely:
                # (kept past a change inside another element by its index:
                # A2's `.innerAt n`, which this ends)
                st.dead = st.dead | {l}
                self.end_set(l, (self.ek_line or line, eff))
                continue
            # (...else a borrow A2 may type `.inner` from the start)
            l2 = ("ixshift", l)
            self.loans[l2] = self.loans[l]
            self.add_deep(l2, self.deep.get(l, frozenset()))
            self.swap_loan(st, l, l2)

    def into_heap(self, pl):
        """Whether a view of place `pl` points into a heap block its binding
        owns: the buffer of a Vec, String or Box part or a handle's payload,
        an element (a `*`) of one, or a part of such an element, each `*`
        stepping into a block of the part before it, not through a slice or
        a pointer (nurlc's pl_into_heap)."""
        path = tuple(pl[1])
        star = False
        for i, e in enumerate(path):
            if e == "*":
                if not self.owns_block(self.ty_of_place((pl[0], path[:i]))):
                    return False
                star = True
        # (a part of such an element, `a[*].f`: inside the block too)
        if star:
            return True
        return self.owns_block(self.ty_of_place((pl[0], path)))

    def owns_block(self, ty):
        return self.T.owns_block(ty)

    def ret_part_moves(self, st, op):
        """Is `op` a part of a local this function owns (a field, a payload;
        no element) of a type that owns what it holds: one a return, or a
        literal handed back, moves out of its slot? (nurlc's ret_part_moves)"""
        if op[0] != "v" or not op[2] or "*" in tuple(op[2]):
            return False
        if self.fn.vars[op[1]].kind == "param":
            return False
        v = st.vals.get(op[1])
        if v is None or v.own != "O":
            return False
        ty = self.ty_of_place((op[1], tuple(op[2])))
        return ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES

    def part_own_loan(self, st, l, part):
        """A live loan of part `part`'s own heap blocks (or of a handle below
        it) (nurlc's reroot_part / part_selfholds test)."""
        if l not in self.loans or l in PSELF or l in st.dead:
            return False
        (v, p), kind = self.loans[l]
        pv, pp = part[1], tuple(part[2])
        return v == pv and tuple(p)[:len(pp)] == pp and (kind != "view" or self.into_heap((v, p)))

    def reroot_part(self, st, held, part, dest, fp):
        """`held`, what part `part` of a binding holds, moved out whole to
        `fp` of `dest`: its live loans of the part's own heap blocks are
        loans of the same blocks where it went (nurlc's reroot_part)."""
        np = len(part[2])
        sub = {l: self.went("rr", l, (dest, fp), self.loans[l][0][1][np:])
               for l in hloans(held) if self.part_own_loan(st, l, part)}
        self.rr_now |= set(sub.values())
        self.arrive(st, sub)
        return {(hp, sub.get(l, l)) for hp, l in held}

    def shared_star(self, ty, path, frm):
        """Does `path`, past its first `frm` elements, enter the payload of a
        shared handle reached from a value of type `ty`? (nurlc's
        ep_shared_star)"""
        shared = getattr(self.prog, "shared", None)
        if not shared:
            return False
        path = tuple(path)
        root = ty
        for i, e in enumerate(path):
            if ty is None:
                break
            if i >= frm and e == "*" and ty[0] == "named" and ty[1] in shared:
                return True
            ty = self.ty_at(root, path[:i + 1])
        return False

    def reroot_shared(self, st, held, part, dest, fp):
        """`held`, what a copy of `part` made at `fp` of `dest` holds: a copy
        shares the handles it copies, not their payloads, so a live view
        into a shared handle's payload below the part is a view of the
        payload the copy's own share reaches - the copy's from here on. A
        view of the part's own heap blocks outside such a payload stays the
        part's (nurlc's reroot_shared, AGORA-869)."""
        np = len(part[2])
        pv, pp = part[1], tuple(part[2])
        rt = self.fn.vars[pv].ty
        shared = getattr(self.prog, "shared", None) or ()
        sub = {}
        for l in hloans(held):
            if l in self.loans and l not in PSELF and l not in st.dead:
                (v, p), kind = self.loans[l]
                p = tuple(p)
                if v == pv and p[:np] == pp:
                    qt = self.ty_at(rt, p) if rt is not None else None
                    if self.shared_star(rt, p, np) or (kind == "view" and qt is not None and qt[0] == "named" and qt[1] in shared):
                        sub[l] = self.went("rr", l, (dest, fp), p[np:])
        self.rr_now |= set(sub.values())
        self.arrive(st, sub)
        return {(hp, sub.get(l, l)) for hp, l in held}

    def part_move_reroot(self, st, av, rv, vid):
        """`: g . o f` / `= g . o f`: a field of an owned local read into a
        binding the local is released before moves out of it (codegen's
        mem_udrop_field_move zeroes the field): what the field holds of its
        own heap blocks is the binding's from here on (nurlc's
        part_move_reroot, AGORA-869). A literal's field read off a local is a
        copy: codegen clones it, and its views stay the local's."""
        if av is None or not av.held or rv is None or rv[0] != "use":
            return av
        if self.fn.vars[vid].kind != "local":
            return av
        op = rv[1]
        if not self.ret_part_moves(st, op):
            return av
        path = tuple(op[2])
        if len(path) != 1 or path[0].startswith("#"):
            return av
        if self.fn.vars[op[1]].depth <= self.fn.vars[vid].depth:
            return av
        return AV(av.own, av.loans, av.alias, frozenset(self.reroot_part(st, av.held, op, vid, ())), av.call)

    def part_selfholds(self, st, held, part):
        """`held`, what part `part` handed back holds: its live loans of its
        own heap blocks go to the caller's result (selfholds); the rest
        stays (nurlc's part_selfholds)."""
        np = len(part[2])
        out = set()
        for hp, l in held:
            if self.part_own_loan(st, l, part):
                (v, p), kind = self.loans[l]
                self.s_selfholds.add((sum_held_path(hp), tuple(p)[np:][:PATH_MAX], kind))
            else:
                out.add((hp, l))
        return out

    def jt_cands(self, dead):
        """The view and handle loans of `dead` a join may give a twin: not a
        twin itself (a loop's rounds make no chain of them)."""
        return frozenset(l for l in dead if l in self.loans and self.loans[l][1] in ("view", "handle")
                         and not (isinstance(l, tuple) and l and l[0] == "jt"))

    def twin(self, l):
        """`l`'s twin: a loan of the same place, kind, deep tails and
        element, that every effect ending `l` ends, alive where `l` ended
        (nurlc's el_twin)."""
        t = ("jt", l)
        if t not in self.loans:
            self.loans[t] = self.loans[l]
            self.add_deep(t, self.deep.get(l, frozenset()))
            if l in self.loan_ix:
                self.loan_ix[t] = self.loan_ix[l]
            if l in self.loan_rely:
                self.loan_rely.add(t)
        if l in self.cap_loans or l in self.dep_loans:
            self.cap_loans.add(t)
        if l in self.walking:
            self.walking.add(t)
        return t

    def jt_av(self, av, cands):
        """`av`, a value of one path of a join, with each loan of `cands` -
        ended on the other path only - held as its twin (nurlc's jt_av)."""
        if av is None or not cands or not (av.loans & cands or hloans(av.held) & cands):
            return av
        return AV(av.own, {self.twin(l) if l in cands else l for l in av.loans}, av.alias,
                  {(hp, self.twin(l) if l in cands else l) for hp, l in av.held}, av.call)

    def swap_loan(self, st, l, l2):
        """Every value that is loan `l` or holds it is or holds `l2` instead,
        `l2` live: one that ended - made under the same key in an earlier
        round of a loop, and ended there - is made live again first."""
        if l2 in st.dead:
            self.revive(st, l2)
        for v, av in list(st.vals.items()):
            st.vals[v] = swap_av(av, {l: l2})
        if l in self.cap_loans:
            self.cap_loans.add(l2)
        if l in self.walking:
            self.walking.add(l2)

    def kills(self, eff, p, lid):
        (q, k) = self.loans[lid]
        if k == "pself":
            # (a stand-in ends as a view of the whole value would)
            k = "view"
        if (self.kill_ix is not None and q[0] == p[0] and lid in self.loan_ix
                and self.ix_apart(self.kill_ix, p[1], self.loan_ix[lid], q[1])):
            # (AGORA-1120: an effect inside one element by its index ends
            # nothing inside another element by its index)
            self.kill_spared = True
            return False
        keff = self.eff_at(eff, self.ty_of_place(p)) if eff == "drop" else eff
        if q[0] == p[0] and self.kills_paths(keff, p, p[1], q, q[1], k, *self.loan_cut(lid)):
            return True
        if (eff == "take" and (lid in self.cap_loans or lid in self.dep_loans) and q[0] == p[0]
                and prefix(q[1], p[1]) and k != "ref"):
            # (a closure that captured the value around the part taken may
            # read that part when it runs)
            return True
        # A shared payload - what every copy of an Rc / Arc / Shared handle
        # reaches - is one place per handle type: which handles are copies
        # of one another is not known here (docs/adr/0004, D3), so an
        # effect inside a payload of that type ends what was lent out of
        # any payload of it.
        ps = self.shared_tails(p)
        if not ps:
            return False
        for (ty, qtail) in self.shared_tails(q):
            for (pty, ptail) in ps:
                if ty == pty and self.kills_paths(keff, p, ptail, q, qtail, k, *self.loan_cut(lid)):
                    return True
        # (…and the payloads below the loan's place its cut left out, AGORA-1122)
        for (ty, qtail, qend) in self.deep.get(lid, ()):
            for (pty, ptail) in ps:
                # (a path kept cut: its end's type is not known)
                if ty is not None and ty == pty and self.kills_paths(keff, p, ptail, q, qtail, k, None if len(qtail) >= PATH_MAX else qend):
                    return True
        return False

    def eff_kept(self, rt, path, eff):
        """What a summary says of effect `eff` at `path` in a value of type
        `rt`: the path it keeps, and the effect.  Kept are the first three
        elements, the fields and payloads that follow them, one element of a
        container (`*`), and the fields and payloads after that; a part a
        value holds in itself is only so deep, save in a type that holds
        itself: past the third step the path ends before a type comes again,
        and at the third where one has.  An effect cut short is of something below what is kept: a buffer that moves is a
        drop there (nurlc's eff_keep, eff_cut; AGORA-1559)."""
        path = tuple(path)

        def again(k):
            # (is the type of the place `k` steps down one the path has been
            # in before - or not known, which it may be?)
            t = self.T.at(rt, path[:k])
            return t is None or t[0] == "named" and any(self.T.at(rt, path[:j]) == t for j in range(k))

        # (the element is kept whatever its type: a change to what a container
        # holds is no change of the container)
        keep, star = 3, False
        on = len(path) > 3 and rt is not None and not again(2) and not again(3)
        while keep < len(path):
            if path[keep] == "*":
                if star:
                    break
                star, keep = True, keep + 1
                on = on and not again(keep)
            elif on and not path[keep].startswith("^") and not again(keep + 1):
                keep += 1
            else:
                break
        return path[:keep], "drop" if eff == "realloc" and keep < len(path) else eff

    def left_ended(self, st):
        """What a closure this function was handed may have left a view of has
        ended: the summary's `cloends` says so (nurlc's __eng_left_ended)."""
        gone = {x for x in st.left if x[0] in st.dead}
        if gone:
            st.left = st.left - gone
            self.s_cloends |= {x[1:] + (1 if self.told else 0,) for x in gone}

    def region_effect(self, st, ty, tail, eff):
        """An effect at `tail` inside some payload of shared handle type
        `ty`: ends what was lent out of any payload of that type."""
        pay = self.T.elem(("named", ty))
        self.s_regions.add((ty,) + self.eff_kept(pay, tail, eff))
        keff = self.eff_at(eff, self.T.at(pay, tail))
        killed = set()
        for lid in self.loans:
            if lid in st.dead:
                continue
            (q, k) = self.loans[lid]
            for (qty, qtail) in self.shared_tails(q):
                if qty == ty and self.kills_paths(keff, None, tail, q, qtail, k, *self.loan_cut(lid)):
                    killed.add(lid)
                    break
            else:
                # (…and the payloads its cut left out, AGORA-1122)
                for (qty, qtail, qend) in self.deep.get(lid, ()):
                    if qty is not None and qty == ty and self.kills_paths(keff, None, tail, q, qtail, k, None if len(qtail) >= PATH_MAX else qend):
                        killed.add(lid)
                        break
        if killed:
            st.dead = st.dead | killed
            for l in killed:
                self.end_set(l, None)
            self.left_ended(st)

    def shared_tails(self, place):
        """(handle type, path below its payload) for every shared handle the
        place reaches through."""
        memo = self.tails_memo
        if place in memo:
            return memo[place]
        out = []
        shared = getattr(self.prog, "shared", None)
        if shared:
            out = self.tails_of(self.fn.vars[place[0]].ty, tuple(place[1]))
        memo[place] = out
        return out

    def lock_below(self, place, start):
        """Is `place` in what a lock of the library's guards, through its handle (a Locked, an
        RwLocked) that is at least `start` steps in?  (nurlc's __lock_below)"""
        path = tuple(place[1])
        return any(path[i] == "*" and (ty := self.ty_of_place((place[0], path[:i]))) is not None and ty[0] == "named"
                   and ty[1] in getattr(self.prog, "locks", ()) for i in range(start, len(path)))

    def lock_let_go(self, st, av, line):
        """A call's result `av` that views what a lock guards: the call let go of the lock, and any
        thread may change that now.  The views end here.  (nurlc's __lock_let_go)"""
        for l in sorted((l for l in av.loans | hloans(av.held) if l in self.loans), key=repr):
            place, kind = self.loans[l][:2]
            if kind in ("view", "handle") and self.lock_below(place, 0):
                self.effect(st, place, "drop", line)

    def tails_of(self, ty, path):
        """…that `path` reaches through in a value of type `ty`.  Through a trait object, those of
        each type that it may box.  (nurlc's __tails_of)"""
        out, root = [], ty
        for i, e in enumerate(path):
            if ty is None:
                break
            if e == "*" and ty[0] == "named" and ty[1] in self.prog.shared:
                out.append((ty[1], path[i + 1:]))
            if e == "*" and ty[0] == "named" and str(ty[1]).startswith("dyn."):
                return out + [x for u in (self.boxed(ty) if path[i + 1:] else ()) for x in self.tails_of(u, path[i + 1:])]
            ty = self.ty_at(root, path[:i + 1])
        return out

    # -- what a cut place leaves out (AGORA-1122) ----------------------------
    # A loan's place is cut PATH_MAX deep (a summary's three). What the loan
    # views or holds is still below the cut, and if that is inside a shared
    # payload, the cut place says nothing of it: shared_tails finds no
    # payload in a path that stops above it. So a loan whose place was cut
    # keeps what the cut left out - each payload the full path goes into
    # below the cut, as (handle type, path below its `*`, cut PATH_MAX
    # deep): its deep tails. A change through the loan is made in those
    # payloads too, and a change in one of them ends the loan.
    def cut_tails_t(self, ty, path, n, end):
        """The deep tails of `path` (into a value of type `ty`) below its
        first `n` elements: (handle type, path below its `*`, the type at
        the path's end) for each shared handle whose `*` is element `n` or
        deeper. `end` is None where it is not known (a place cut already):
        a path further below is typed from it."""
        out = set()
        shared = getattr(self.prog, "shared", None)
        path = tuple(path)
        if not shared or len(path) <= n or "*" not in path[n:]:
            return frozenset()
        root = ty
        for i, e in enumerate(path):
            if ty is None:
                break
            if i >= n and e == "*" and ty[0] == "named" and ty[1] in shared:
                out.add((ty[1], path[i + 1:][:PATH_MAX], end))
            ty = self.ty_at(root, path[:i + 1])
        return frozenset(out)

    def cut_tails(self, place, n, end):
        """…of a place, `end` the type at its real end (None: not known).
        An anchor `(None, (), end)` is no payload: only that type, kept where
        a place was cut, so a path below the cut place is typed from it."""
        if len(place[1]) <= n:
            return frozenset()
        rt = self.fn.vars[place[0]].ty if place[0] in self.fn.vars else None
        return self.cut_tails_t(rt, place[1], n, end)

    def add_deep(self, lid, dt):
        if dt:
            self.deep[lid] = self.deep.get(lid, frozenset()) | frozenset(dt)

    def deep_ext(self, dt, rest):
        """Deep tails `dt` with `rest` below each, and the payloads `rest`
        itself goes into, typed from the place's own type."""
        rest = tuple(rest)
        if not dt or not rest:
            return frozenset(dt or ())
        out = set()
        for (name, below, end) in dt:
            nend = None if end is None else self.ty_at(end, rest)
            out.add((name, () if name is None else (tuple(below) + rest)[:PATH_MAX], nend))
            if end is not None:
                out |= self.cut_tails_t(end, rest, 0, nend)
        return frozenset(out)

    def av_deep_at(self, av, place):
        """The deep tails of the loans of `av` on the alias `place` (its loan
        is on the place cut: loan())."""
        if not self.deep:
            return frozenset()
        pc = (place[0], tuple(place[1])[:PATH_MAX])
        out = frozenset()
        for l in av.loans:
            if l in self.loans and self.loans[l][0] == pc:
                out |= self.deep.get(l, frozenset())
        return out

    def loan_al(self, st, site, av, a, path, kind, sm=None, k=None, ix=None):
        """A loan on `path` below the alias `a` of `av`: with what the cut of
        that alias left out, and what a call's summary `sm` says its loan on
        parameter `k` at `path` may be on below its cut."""
        adt = self.deep_ext(self.av_deep_at(av, a), path)
        xdt = adt | (self.sm_deep_at(sm, k, path) if sm is not None else frozenset())
        # (exact unless the alias was cut: a summary's anchor says only where
        # the lend really ends)
        return self.loan(st, site, (a[0], tuple(a[1]) + tuple(path)), kind, xdt,
                         not any(d[0] is None for d in adt), ix=ix)

    def sm_deep_at(self, sm, k, path):
        """What summary `sm` says a loan it keeps on parameter `k` at `path`
        may be on below its cut: deep tails (`deep`, AGORA-1122)."""
        path = tuple(path)
        out = set()
        for (j, p, name, b, end) in sm.get("deep", ()):
            if j == k and tuple(p) == path:
                out.add((name, tuple(b), end))
        return frozenset(out)

    def effect_deep(self, st, dt, rest, eff, line, place):
        """A change made through a place whose cut left out `dt` (`rest`
        below it): made in each of those payloads too."""
        if not dt or eff == "end":
            return
        arcs = getattr(self.prog, "arcs", ())
        for (name, below, _end) in self.deep_ext(dt, rest):
            if name is None:
                continue
            self.region_effect(st, name, below, eff)
            if name in arcs:
                self.err(line, f"what an Arc shares, below {self.pname(place)}, is changed here")

    def eff_at(self, eff, ty):
        """Effect `eff` on a place of type `ty`, as kills_paths asks it: a
        drop of what is no container (a struct a callee releases a part of,
        or changes further in than its summary says) may be one of anything
        the place holds (nurlc's eff_at)."""
        return "below" if eff == "drop" and not self.T.owns_block(ty) else eff

    def loan_cut(self, lid):
        """(the type at the real end of loan `lid`, whether its place was cut
        short of that): kills_paths' last two."""
        dt = self.deep.get(lid)
        if not dt:
            return False, False
        ends = [d[2] for d in dt if d[0] is None]
        return (ends[0] if ends else None), True

    def kills_paths(self, eff, p, pp, q, qp, k, qty=False, cut=False):
        # (`qty`: the type at the loan's place, where it is not q's - a
        # deep tail's, AGORA-1122. `cut`: the loan's place is cut short, by
        # PATH_MAX or a summary's three steps: the loan is of something
        # below it, and of which part is not known, so a change anywhere
        # inside may be one to it or around it, AGORA-1559)
        if k in ("share", "held", "heldin", "stale") or eff == "permute":
            return False
        if (eff in ("replace", "drop", "take") and k in ("handle", "view") and p is not None
                and (self.owns_nothing(p) or eff == "replace" and (self.ty_of_place(p) or ("",))[0] == "slice")):
            # (a value that owns nothing - numbers, and views of what others
            # own - releases nothing when it is given a new value: what was
            # lent through it is where it was. `= r next` over a reader of
            # a model's bytes leaves a slice read out of it good)
            return False
        if cut and eff != "end" and k in ("handle", "view") and prefix(qp, pp):
            return eff != "realloc" or k == "view" or self.holds_views(qty)
        if eff == "take":
            # a part moved out of where it lived: what was lent out of that
            # part ends, a handle of the value around it does not
            return k != "ref" and prefix(pp, qp)
        if k == "ref" or eff == "end":
            # a pointer to the binding itself: good while the binding is,
            # whatever value it is given - and only that ends with it
            return k == "ref" and eff == "end" and prefix(pp, qp)
        if pp == qp:
            if eff == "replace" or k == "view":
                return True
            return self.holds_views((self.ty_of_place(q) if qty is False else qty))
        if prefix(pp, qp):           # the effect is on an ancestor of the loan's place
            rest = qp[len(pp):]
            if eff in ("replace", "below"):
                return True
            if eff == "drop":
                return any(r == "*" or r.startswith("#") for r in rest)
            return False
        if prefix(qp, pp):           # the effect is inside the loan's place
            rest = pp[len(qp):]
            if k == "handle" and self.holds_views((self.ty_of_place(q) if qty is False else qty)):
                return True
            if k == "view" and eff in ("realloc", "replace", "drop", "below"):
                # (a view of a struct, an option or a result is a view of
                # something inside it - a summary's place cut short: a
                # buffer that moves or goes in there may be the one it
                # views, agora #411)
                qt = (self.ty_of_place(q) if qty is False else qty)
                # (a deep tail whose place's type is not known may be any)
                if (qty is None) or (qt is not None and qt[0] in ("named", "opt", "res")):
                    return True
            if k == "handle" and eff == "replace" and "*" not in rest and not (p is not None and self.scalar_place(p)):
                # (a number given a new value releases nothing: a copy of
                # the handles around it stays good)
                return True
            return False
        return False

    def all_loans(self, st):
        live = set()
        for v in st.vals.values():
            live |= v.loans | hloans(v.held)
        return live

    def settle(self, st):
        """A loan that ended and that nothing holds any more is no fact about
        a later round or a later use of its site, nor about what another path
        holds: it leaves the ended ones where its statement does.  (A join
        that met it here gave its twin to what holds it on the other path;
        one that met the twin itself would have that end too.  What a closure
        left in a parameter, the caller holds.  nurlc's ip_settle.)"""
        if st.dead and not st.bottom:
            st.dead = st.dead & self.all_loans(st).union(self.walking, {x[0] for x in st.left}, {RAN},
                                                        {x for x in st.dead if x[0] == "loose"}, *self.kept)

    def effect(self, st, place, eff, line, depth=0, weak=False, here=False):
        """`weak`: the effect may not have happened (a callee that gives its
        `inout` parameter a new value on some of its paths only): what was
        lent out of the place ends all the same, what the place holds it
        may still hold."""
        vid, path = place
        eix, self.eff_ix = self.eff_ix, None
        if "~" in path:
            self.err(line, f"a write through a view that may be any one of more than {VIEW_PLACES_MAX} parts of {self.pname((vid, path[:path.index('~')]))}")
            return
        if depth == 0:
            self.eff_seen = set()
        av = st.vals.get(vid)
        if av is None:
            return
        if eff != "end" and "*" in path and (TEXT_LOAN in av.loans or self.holds_text(av.held, tuple(path))):
            self.err(line, f"a write to a text through {self.pname((vid, tuple(path)))}: a text is read-only")
            return
        if depth:
            # (names that name each other could make a path longer with every
            # step: far out one is cut as a loan's place is)
            if depth > 8:
                path = path[:PATH_MAX]
                place, eix = (vid, path), None
            # the effect goes on from a binding to what the binding may name:
            # a place is reached through each of the names that lead there,
            # and the change is one
            if eix is None:
                if (vid, tuple(path), weak) in self.eff_seen:
                    return
                self.eff_seen.add((vid, tuple(path), weak))
        if vid == self.ret_watch and eff != "end":
            self.ret_changed = True
        if av.own == "L" and eff != "end" and not here:
            # (an option made at a call around a lend - a callee's result
            # handed to an option parameter, wrapped in its `T` - names the
            # payload's value: inside its `T` is inside what it names,
            # AGORA-877)
            vty = self.fn.vars[vid].ty if vid in self.fn.vars else None
            unwrap = bool(path) and path[0] == "#T0" and vty is not None and vty[0] == "opt"
            for a in self.value_aliases(vid, av.alias):
                aty = self.ty_of_place(a) if unwrap else None
                ap = tuple(path)[1:] if unwrap and aty is not None and aty[0] != "opt" else tuple(path)
                self.eff_ix = self.alias_ix(av, a) if self.eff_edit else None
                self.effect(st, (a[0], tuple(a[1]) + ap), eff, line, depth + 1, weak)
                # (…and in the payloads below the alias its cut left out, AGORA-1122)
                self.effect_deep(st, self.av_deep_at(av, a), ap, eff, line, a)
            return
        if (av.own == "O" and eff != "end" and (av.alias or av.loans)
                and not (eff in ("replace", "take") and self.part_own(vid, path))):
            # a binding that owns its value on some paths and is a second
            # name of another value on the others (a `: ~` binding given a
            # field in one arm, a join of a fresh value and a field, a
            # binding of a call's result that is its own on some calls
            # only): what is done to its contents is done to what it may
            # name too - not its own release, its being given a new value
            # or moved out whole, nor a field of a `: ~` binding given one
            for a in self.value_aliases(vid, av.alias):
                if a[0] != vid:
                    self.effect(st, (a[0], a[1] + path), eff, line, depth + 1, weak)
                    self.effect_deep(st, self.av_deep_at(av, a), path, eff, line, a)
            # (…and what it holds a handle of without naming it: a value that
            # moved here, or that a store handed over, reads on its other
            # runs what it read before. A field given a new value there is
            # the copy's own; what is done behind a pointer is done to both)
            if "*" in path or eff not in ("replace", "take"):
                for a in self.lent_handles(vid, av):
                    self.effect(st, (a[0], a[1] + path), eff, line, depth + 1, weak)
        shown = self.agg_lends.get(vid)
        if shown and path and path[0] in shown and eff != "end":
            # a field of a literal temporary that shows a binding: what is
            # done to it is done to the binding
            self.effect(st, (shown[path[0]], path[1:]), eff, line, depth + 1)
        if path and eff != "end" and av.held:
            # inside a part of the value that is a view - a slice field over
            # another binding's buffer (`= . x w ( slice_from_vec … )`, then
            # `( slice_put . x w 0 … )`): what is done there is done to what
            # the view points into, as for a binding that is a view
            self.effect_in_views(st, vid, av.held, path, eff, line, depth, weak)
        if eff in ("realloc", "drop", "permute") and av.held and not (av.own == "L" and not path):
            # a part of the value that is a copy of another place's String or
            # Vec handle (what a callee stored there): the copy shares that
            # place's control block, so a change to the buffer through it is
            # a change to that place's buffer too
            for hp, l in av.held:
                if path[:len(hp)] == hp and "*" not in hp and l in self.loans and self.loans[l][1] == "handle":
                    hty = self.ty_of_place((vid, hp))
                    q = self.loans[l][0]
                    if hty is not None and hty[0] in ("String", "vec") and q[0] >= 0 and q[0] != vid and q[0] in st.vals:
                        self.effect(st, (q[0], (q[1] + path[len(hp):])[:PATH_MAX]), eff, line, depth + 1, weak)
                        self.effect_deep(st, self.deep.get(l), path[len(hp):], eff, line, q)
        if self.opaque and eff != "end" and any(ty in getattr(self.prog, "arcs", ()) for ty, _ in self.shared_tails(place)):
            # (what a closure nobody knows may do it may not do to what an
            # Arc shares: nothing changes that, and what is lent out of it
            # stays, AGORA-1768)
            return
        if vid in self.pidx and eff != "end" and not self.lock_below(place, 0):
            # (Nor is a change of what a lock guards one that a caller can see: no view of that
            # leaves the run that holds the lock, lock_let_go.)
            self.s_effects.add((self.pidx[vid],) + self.eff_kept(self.fn.vars[vid].ty, path, eff))
        if eff != "end":
            # an effect inside a shared payload is one on that handle type's
            # payload, whichever handle it was reached through: the callers'
            # too (the summary's `regions`)
            arcs = getattr(self.prog, "arcs", ())
            for (ty, tail) in self.shared_tails(place):
                locked = self.lock_below(place, len(path) - len(tail))
                if not locked:
                    self.s_regions.add((ty,) + self.eff_kept(self.T.elem(("named", ty)), tail, eff))
                if ty in arcs and not locked:
                    # every thread holding a copy of the Arc reads its
                    # payload: nothing changes it in place (MEMORY.md §6.5)
                    self.err(line, f"{self.pname(place)} is inside what an Arc shares, and is changed here")
        self.kill_ix = eix
        killed = set()
        spared = []
        for l in list(self.loans):
            if l in st.dead:
                continue
            self.kill_spared = False
            if self.kills(eff, place, l):
                killed.add(l)
            elif self.kill_spared and l not in self.loan_rely:
                spared.append(l)
        self.kill_spared = False
        self.kill_ix = None
        for l in spared:
            # (a loan an effect inside another element left by its index is
            # a borrow A2 types `.innerAt n`, which a later realloc ends)
            l2 = ("ixrely", l)
            self.loans[l2] = self.loans[l]
            self.add_deep(l2, self.deep.get(l, frozenset()))
            self.loan_ix[l2] = self.loan_ix[l]
            self.loan_rely.add(l2)
            self.swap_loan(st, l, l2)
        if eff == "permute":
            # (elements moved between slots: a loop walking them is upset)
            killed = {l for l in self.walking if l in self.loans and l not in st.dead
                      and self.loans[l][0][0] == vid and prefix(self.loans[l][0][1], path)}
        if killed:
            if TRACE and self.final and self.vname(vid) == TRACE:
                print(f"trace: {self.fn.name}:{line}: {eff} on {self.pname(place)} ends {len(killed)} loan(s)", file=sys.stderr)
            st.dead = st.dead | killed
            for l in killed:
                self.end_set(l, (self.ek_line or line, eff))
            self.left_ended(st)
        if self.loan_ix and eff in ("realloc", "permute"):
            self.ix_shift(st, vid, path, eff, eix, line)
        # what the place held is gone with what the effect released
        # (read again: swap_loan and revive above may have given the place's
        # own holdings new loan ids, which the value read before them lacks)
        av = st.vals.get(vid, av)
        if eff in ("drop", "replace", "take") and av.held and not weak:
            keep = set()
            for hp, l in av.held:
                gone = (eff in ("replace", "take") and prefix(path, hp)) or \
                    (eff == "drop" and prefix(path, hp) and len(hp) > len(path))
                # (…but a drop, and a new value or a take through `*`, are of
                # some elements and may leave the others (vec_remove,
                # vec_pop, vec_truncate, vec_set): what an element left holds
                # of another value it still holds, and so does a view of a
                # sibling's parts (el_sib), ended. Only an element's view of
                # its own parts goes - AGORA-1156)
                if gone and (eff == "drop" or "*" in tuple(path)):
                    q = self.loans.get(l) if l not in PSELF else None
                    gone = q is not None and q[0][0] == vid and l not in self.el_sib
                if gone:
                    continue
                keep.add((hp, l))
            st.vals[vid] = AV(av.own, av.loans, av.alias, keep)

    def changed_in_views(self, sm, k, vid, path, av):
        """The places a call changes through the view parts of its argument
        `k` (`vid` at `path`, its value `av`): an effect of the callee's at a
        path inside a part that is a view is at what that view points into."""
        out = set()
        for (j, p, eff) in sm["effects"]:
            # (`permute` is not mapped: a sort moves the elements' handles in
            # their slots, but a view of an element's own buffer stays valid,
            # and a view into the sorted buffer sees the same storage)
            if j != k or eff not in ("realloc", "drop", "replace", "take"):
                continue
            p = tuple(p)
            if eff == "replace" and "*" in p and self.scalar_place((vid, (tuple(path) + p)[:PATH_MAX])):
                # (a number written into a buffer's element ends nothing
                # another argument views: the `changed` row's exemption)
                continue
            for hp, l in av.held:
                if (hp and len(hp) < len(p) and p[:len(hp)] == hp and l in self.loans
                        and self.loans[l][1] == "view"):
                    hty = self.ty_of_place((vid, (tuple(path) + hp)[:PATH_MAX]))
                    if hty is not None and hty[0] in VIEW_TYPES:
                        q = self.loans[l][0]
                        if q[0] >= 0:
                            out.add((q[0], (tuple(q[1]) + p[len(hp):])[:PATH_MAX]))
            out |= self.caller_places(vid, av.held, tuple(path) + p)
        return out

    @staticmethod
    def holds_text(held, path):
        """Is what lies at `path` of a value that holds `held` in a text?"""
        return any(l == TEXT_LOAN and path[:len(hp)] == hp and "*" in path[len(hp):] for hp, l in held)

    def texts_of(self, op, av):
        """Is what a call views of its argument `op` (`av`) a text: a raw
        string, or a literal (a number is viewed by nobody)?"""
        if op[0] != "v":
            return av.own == "N"
        ty = self.ty_of_place((op[1], op[2]))
        return ty is not None and ty[0] == "s"

    def text_at(self, dest, dpath):
        """Has a result kept at `dpath` of `dest` room for a view that is no
        raw string itself?"""
        ty = self.ty_of_place((dest, tuple(dpath))) if dest is not None else None
        return ty is not None and ty[0] != "s"

    def effect_in_views(self, st, vid, held, path, eff, line, depth=0, weak=False, base=()):
        """An effect at `path` inside a part of `vid`'s value that is a view
        (`held`: what the value holds, `(part, loan)`): it is done to what the
        view points into. `base`: the field path of `vid` the value is, when
        it is a field's (agora #949)."""
        if depth == 0:
            self.eff_seen = set()
        for hp, l in held:
            if (hp and len(hp) < len(path) and path[:len(hp)] == hp and l in self.loans
                    and self.loans[l][1] == "view"):
                hty = self.ty_of_place((vid, tuple(base) + tuple(hp)))
                if hty is not None and hty[0] in VIEW_TYPES:
                    q = self.loans[l][0]
                    if q[0] >= 0 and q[0] in st.vals:
                        self.effect(st, (q[0], (q[1] + path[len(hp):])[:PATH_MAX]), eff, line, depth + 1, weak)
                        # (…and in the payloads below the view's place its cut
                        # left out, AGORA-1122)
                        self.effect_deep(st, self.deep.get(l), path[len(hp):], eff, line, q)
        for q in self.caller_places(vid, held, tuple(base) + tuple(path)):
            self.effect(st, q, eff, line, depth + 1, weak)

    def value_aliases(self, vid, alias):
        """The places of `alias` that are the borrowed value itself: a call
        that lends a view of `x.g[*].data` lends handles of `x.g` and of
        `x.g[*]` around it too, and those are not the view's storage - what
        is done inside the view is done inside `x.g[*].data` only. If no
        place is, every place may be."""
        if len(alias) < 2:
            return alias
        vty = self.fn.vars[vid].ty
        if vty is None:
            return alias
        out = [a for a in alias if self.is_value_place(vty, a)]
        return out or alias

    def is_value_place(self, vty, place, wrapped=False):
        """Can `place` be a value of type `vty` itself - its type is `vty`
        (for a view: its element type is the view's), or is not known?
        `wrapped`: an option or a result around such a value is one too."""
        pty = self.ty_of_place(place)
        if vty is None or pty is None or pty == vty:
            return True
        if wrapped and pty[0] in ("opt", "res") and vty in pty[1:]:
            # (an option or a result around the value: a payload's payload
            # is handed out with its option, agora #175)
            return True
        if vty[0] in VIEW_TYPES or pty[0] in VIEW_TYPES:
            e = self.elem_norm(vty)
            return e is not None and e == self.elem_norm(pty)
        return False

    def rawown(self, vid):
        """Is `vid` a raw string binding whose string codegen owns on every
        run (CORE_VF_RAWOWN), not as a call says per run?"""
        v = self.fn.vars[vid]
        return v.kind == "local" and getattr(v, "kept", False)

    def raw_mixed(self, rv):
        """Is `rv` the value of a temporary a call may hand over as its
        caller's own on some runs?"""
        return rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and rv[1][1] in self.call_mixed

    def raw_told(self, st, av, dest):
        """A raw string under a second name, handed back (`dest` None) or
        given by `=` to the raw string binding `dest`: codegen tells by the
        buffer which owner's it is. The caller takes it from that owner, and
        a binding of an outer block a copy (MEMORY.md §1, AGORA-1500). Of a
        value block's own bindings, the string its value may be outlives the
        block (`dest`: the block's temporary)."""
        block = dest is not None and dest in self.block_temps
        if dest is not None and not block and dest not in self.cursor_slots:
            return av
        parts = {self.loans[l][0][0] for l in av.loans if l in self.loans and self.loans[l][0][1]}
        mine = {l for l in av.loans if l in self.loans and self.loans[l][0][0] not in parts
                and (self.fn.vars[self.loans[l][0][0]].kind == "local" or dest is None and self.sink_text(self.loans[l][0][0]))
                and self.fn.vars[self.loans[l][0][0]].ty == ("s",)
                and (dest is None or self.fn.vars[self.loans[l][0][0]].blk == dest if block or dest is None
                     else self.fn.vars[self.loans[l][0][0]].depth > self.fn.vars[dest].depth)}
        if not mine:
            return av
        roots = {self.loans[l][0][0] for l in mine}
        rest = av.loans - mine
        return AV(av.own if block and rest else "O", rest, {a for a in av.alias if a[0] not in roots}, av.held, av.call)

    def text_of_local(self, st, av):
        """Is `av` - what a call lent - the text of a String (or of a raw
        string) a local of this function holds: every place the call itself
        lent out of is one, of a local that owns its value (on the paths
        that made it, at least) - not a view of a loop's element, nor an
        arm's payload (agora #679: the option goes with the `??`)?"""
        mine = [l for l in av.loans if l in self.loans and isinstance(l[0], tuple)
                and len(l[0]) == 3 and l[0][1] == "l"]
        if not mine:
            mine = [l for l in av.loans if l in self.loans]
            if len(mine) != len(av.loans):
                return False
        return all((self.fn.vars[self.loans[l][0][0]].kind == "local" or self.sink_text(self.loans[l][0][0]))
                   and self.loans[l][0][0] not in self.payload_bound
                   and st.vals.get(self.loans[l][0][0]) is not None
                   and st.vals[self.loans[l][0][0]].own == "O" and "*" not in self.loans[l][0][1]
                   and self.ty_of_place(self.loans[l][0]) in (("String",), ("s",)) for l in mine)

    def owns_nothing(self, place):
        """Does the place hold a value that releases nothing when it goes - a
        number, or a struct of numbers and views (nurlc's type table: no
        drop)?"""
        ty = self.ty_of_place(place)
        return ty is not None and (ty[0] in SCALARS or (ty[0] == "named" and ty[1] in getattr(self.prog, "nodrop", ())))

    def holds_its_source(self, av):
        """Does the payload `av` hold a view of itself, where it sits in its
        option?"""
        return any(l in self.loans and any(self.loans[l][0][0] == a[0] and prefix(a[1], self.loans[l][0][1])
                                           for a in av.alias)
                   for l in hloans(av.held))

    def store_target(self, st, vid, base=()):
        """The place a store into `vid` (at `base`) lands in: a `: ~` cursor's
        own target where it is one (a lend of a single place), else `vid`'s.
        What is rebased there - a moved payload's views of itself - ends
        when that place changes, not only the cursor (agora #840)."""
        av = st.vals.get(vid)
        if av is not None and av.own == "L" and len(av.alias) == 1:
            (a, p), = av.alias
            if "*" not in p:
                return a, tuple(p) + tuple(base)
        return vid, tuple(base)

    def held_of_own(self, st, av, vid, base=()):
        """What the payload `av`, taken out of its option into `vid` (at
        `base` inside it), holds: its views of the payload itself are views
        of `vid`'s parts from here on (they move with it, `reroot`). One that
        had ended before the payload was taken (take_pre) stays ended."""
        pre = st.dead if self.take_pre is None else self.take_pre
        sub = {}
        for l in hloans(av.held):
            # (a `sink` parameter's stand-in stays as it is: the payload
            # taken out is a part, no whole value the caller's views go with)
            if l in self.loans and l not in PSELF and l not in pre:
                q, qp = self.loans[l][0]
                for a in av.alias:
                    if q == a[0] and prefix(a[1], qp):
                        sub[l] = self.went("rb", l, (vid, base), qp[len(a[1]):])
                        break
        self.rr_now |= set(sub.values())
        self.arrive(st, sub)
        return frozenset((hp, sub.get(l, l)) for hp, l in av.held)

    def own_payload(self, st, av):
        """Is `av` - not a call's lend - the payload of an option or a result
        that locals of this function own (`?? tr { T t → … }`)?"""
        return (av is not None and not av.call and bool(av.alias)
                and all(a[1] and "*" not in a[1] and a[1][-1].startswith("#")
                        and self.fn.vars[a[0]].kind == "local"
                        and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                        and (self.ty_of_place((a[0], a[1][:-1])) or ("?",))[0] in ("opt", "res")
                        for a in av.alias))

    def ill_typed(self, place):
        """Does the place's path take a step its type has no part for (a
        variant's payload of a Vec, a field of a number) - a place no value
        has?"""
        vid, path = place
        ty = self.fn.vars[vid].ty
        structs = self.prog.structs
        for e in path:
            if ty is None:
                return False
            k = ty[0]
            if e.startswith("#"):
                # (a payload: of an enum, an option, a result, a bool only)
                if k in ("vec", "slice", "box", "String", "s") or k in SCALARS and k != "b" \
                        or (k == "named" and ty[1] in structs) \
                        or (k == "named" and ty[1] in getattr(self.prog, "handle_elem", ()) and ty[1] not in self.prog.enums):
                    # (a library handle is no enum either: a HashMap, a Dict)
                    return True
            elif e != "*":
                # (a field: of a struct only)
                if k in ("vec", "slice", "box", "String", "s", "opt", "res") or k in SCALARS:
                    return True
            ty = self.ty_at(ty, (e,))
        return False

    def scalar_place(self, place):
        """Is the place known to hold a number (no handle, no view)?"""
        ty = self.ty_of_place(place)
        return ty is not None and ty[0] in SCALARS

    def elem_norm(self, ty):
        """The element type of `ty` for value_aliases: every number is one."""
        e = ("u",) if ty[0] == "s" else self.T.elem(ty)
        return ("num",) if e is not None and e[0] in SCALARS else e

    def held_at_part(self, held, name, k, path, j, dpath):
        """What `held` - what argument `k` of a call to `name` holds at its part `path` - is
        for the part `dpath` of its result, or of its argument `j`, that the callee says holds
        it.  The two are of one type: then it is held in the same parts of both.  Else the
        callee put there some part of a part, or some whole around it, and where in it what is
        held, is not known.  (nurlc's held_at_part)"""
        # (…nor one of memory managed by hand, whose summary names no part. One that is declared
        # says it as it is.)
        sm = self.summary(name)
        fn = self.prog.fns.get(name) if "releases" in sm else self.prog.derived_fn(name) if sm.get("derived") else None
        if not held or fn is None or k >= len(fn.params) or (j is not None and j >= len(fn.params)):
            return held
        dst = self.T.at(fn.ret if j is None else fn.vars[fn.params[j]].ty, tuple(dpath))
        # (…nor where the place was cut, which may be around the one that holds it)
        if tuple(path) != ANY_PART and not sum_path_cut(dpath):
            src = self.T.at(fn.vars[fn.params[k]].ty, tuple(path))
            if src is None or dst is None or src == dst:
                return held
        return held_somewhere(held, dst is not None and dst[0] == "closure")

    def held_of_copy(self, held, name):
        """What a copy of an argument holds, one with `held`, made by
        function `name`.  A literal in a call's argument shows the callee the
        bindings it names and leaves them their owners' (its `lit` handle
        loans): a copy the callee keeps has copies of those, and holds only
        the views they hold, which are in `held` too.  Such a loan goes where
        the part has a copy, or nothing to release (its words are copied); a
        raw string's or a view's is its address, still the binding's.  Only a body the checker walked says that what it
        keeps is a copy (AGORA-1798)."""
        if not held or name not in self.summ:
            return held
        out = set(held)
        for hp, ln in held:
            if not (isinstance(ln, tuple) and len(ln) == 3 and isinstance(ln[0], tuple)
                    and ln[0] and ln[0][-1] == "lit" and ln[2] == "handle"):
                continue
            ty = self.ty_of_place(ln[1])
            if self.T.nodrop(ty) or (
                    ty is not None and self.T.owning(ty) and self.T.copyable(ty) and ty[0] not in VIEW_TYPES
                    and ty[0] not in ("s", "closure")):
                out.discard((hp, ln))
        return out

    def lit_places(self, av, path):
        # The places a change at `path` inside value `av` reaches through the
        # bindings a literal took in (its `lit` handle loans, held at the
        # field each binding went to): the binding's own place, the rest of
        # the path below it.
        out = []
        for hp, ln in av.held:
            if not (isinstance(ln, tuple) and len(ln) == 3 and isinstance(ln[0], tuple)
                    and ln[0] and ln[0][-1] == "lit" and ln[2] == "handle"):
                continue
            hp = tuple(hp)
            if tuple(path[:len(hp)]) != hp:
                continue
            tv, tp = ln[1]
            out.append((tv, tuple(tp) + tuple(path[len(hp):])))
        return out

    def part_own(self, vid, path):
        """Binding `vid` owns its value on some runs and reads another's on
        the others: is the part at `path` its own on every run, given a new
        value or moved out?  The whole is, and so is a field of a `: ~`
        binding: it holds a copy of the handles it reads, and what is stored
        into that copy is the copy's."""
        v = self.fn.vars[vid]
        return not path or (v.kind == "local" and v.mut and "*" not in path)

    def lent_handles(self, vid, av):
        """The places `vid` holds a handle of without naming them (its
        aliases): what it may be, where it owns nothing. A loan's place is
        cut at PATH_MAX, and what lies below the cut has no type to tell it
        by."""
        ps = {self.loans[l][0] for l in av.loans if l in self.loans and self.loans[l][1] == "handle"} - set(av.alias)
        return [a for a in sorted(ps, key=repr) if a[0] != vid and a[0] in self.fn.vars
                and (len(a[1]) >= PATH_MAX or self.is_value_place(self.fn.vars[vid].ty, a))]

    def would_kill(self, st, place, eff, loans, depth=0, seen=None):
        """The `loans` that `eff` on `place` would end.  Asked of a place once,
        however many names lead there (by a shorter way it may lead further)."""
        vid, path = place
        av = st.vals.get(vid)
        seen = {} if seen is None else seen
        # (`~`, some part of a value, which one is not known: the effect
        # itself is refused)
        if av is None or depth > 8 or seen.get(place, 9) <= depth or "~" in path:
            return set()
        seen[place] = depth
        if av.own == "L":
            out = set()
            for a in av.alias:
                out |= self.would_kill(st, (a[0], a[1] + path), eff, loans, depth + 1, seen)
            return out
        also = set()
        swap = eff in ("replace", "take")
        if av.own == "O" and (av.alias or av.loans) and not (swap and self.part_own(vid, path)):
            # (what it reads where it owns nothing: as in `effect`)
            more = [a for a in self.value_aliases(vid, av.alias) if a[0] != vid]
            if not swap or "*" in path:
                more += self.lent_handles(vid, av)
            for a in more:
                also |= self.would_kill(st, (a[0], a[1] + path), eff, loans, depth + 1, seen)
        return also | {l for l in loans if l not in st.dead and l not in PSELF and l in self.loans and self.kills(eff, place, l)}

    # -- reads ------------------------------------------------------------------
    def check_live(self, st, av, line, what, held=False):
        dead = ((av.loans | (hloans(av.held) if held else frozenset())) & st.dead) - PSELF
        if dead:
            lid = sorted(dead, key=repr)[0]
            place, kind = self.loans[lid]
            end = self.ended.get(lid)
            if end is None:
                self.err(line, f"{what} uses a {kind} of {self.pname(place)}, which was changed or released")
            else:
                # (where and why it ended, as nurlc's eng_ended_msg says it -
                # by the effect alone: the reference keeps no more)
                self.err(line, f"{what} uses a {kind} of {self.pname(place)}, which ended at line {end[0]} — "
                               f"{ENDED_WHY.get(end[1], 'it went out of scope')}")
            return False
        return True

    def view_paths(self, ty, want, depth=PATH_MAX):
        """The parts of a value of type `ty` that are of the slice type
        `want` (None: of any), as paths, within `depth` steps. Where a
        struct, an enum or a result has more than VIEW_PLACES_MAX of them
        (five enums of 16 variants, one in the other, have a million) it is
        one path, `~`: some part of it."""
        if ty is None or self.T.is_scalar(ty):
            return ()
        if ty[0] == "slice" and (want is None or ty[1] == want[1]):
            return ((),)
        if not depth:
            return ()
        key = (ty, want, depth)
        if key not in self.views_memo and self.view_count(ty, want, depth) > VIEW_PLACES_MAX and self.view_split(ty):
            self.views_memo[key] = (("~",),)
        if key not in self.views_memo:
            self.views_memo[key] = tuple(step + p for step, t in self.dtor_parts(ty)
                                         for p in self.view_paths(t, want, depth - 1))
        return self.views_memo[key]

    def view_split(self, ty):
        """Are the parts of a `ty` several: a struct's, an enum's, a result's?"""
        return ty[0] == "res" or ty[0] == "named" and (ty[1] in self.prog.structs or ty[1] in getattr(self.prog, "enums", ()))

    def view_count(self, ty, want, depth):
        """How many view_paths there are: VIEW_PLACES_MAX + 1 for more."""
        if ty is None or self.T.is_scalar(ty):
            return 0
        if ty[0] == "slice" and (want is None or ty[1] == want[1]):
            return 1
        if not depth:
            return 0
        key = (ty, want, depth, "n")
        if key not in self.views_memo:
            n = 0
            for _, t in self.dtor_parts(ty):
                n = min(n + self.view_count(t, want, depth - 1), VIEW_PLACES_MAX + 1)
            self.views_memo[key] = n
        return self.views_memo[key]

    @staticmethod
    def cut_view(path):
        """A place's path, cut PATH_MAX deep: a `~` stays its end."""
        return path[:PATH_MAX - 1] + ("~",) if "~" in path[PATH_MAX - 1:] else path[:PATH_MAX]

    def caller_views(self, held_here, ty, known=(), path=()):
        """The places a view of type `ty` that a value holds (`held_here`) may
        be, of the views a parameter came with (its placeholder, the caller's
        to say): what is done through it is done there, by which the callers
        find what it views.  `known`: the places it was read at or in, with
        `path` below them, where the value is that parameter's, or a copy of
        it (ph_in_place); else every part of the parameter that is of the
        type.  Raw text has none: nothing safe writes through it.  (nurlc's
        caller_views)"""
        out = set()
        if ty is None or ty[0] != "slice":
            return out
        for hp, l in held_here:
            if l not in self.loans or self.loans[l][1] not in ("held", "heldin") or self.loans[l][0][0] >= 0:
                continue
            v = -1 - self.loans[l][0][0]
            at = {(v, (tuple(a[1]) + tuple(path))[:PATH_MAX]) for a in known
                  if v in (a[0], self.copy_of.get(a[0]))} if not hp and ph_in_place(l) else ()
            if not at:
                p = self.loans[l][0][1]
                of = self.view_paths(self.ty_of_place((v, p)), ty) if p else ()
                out |= {(v, self.cut_view(p + q)) for q in of} or {(v, q) for q in self.view_paths(self.ty_of_place((v, ())), ty)}
            for a in at:
                # (…or holds it: what a call hands back out of an argument)
                aty = self.ty_of_place(a)
                out |= {a} if aty is None else {(v, self.cut_view(a[1] + p)) for p in self.view_paths(aty, ty)}
        return out

    def behind_view(self, av, op, path, kind):
        """The places that `path` below an argument `av`, the operand `op`, is
        of, where the path goes through a slice the argument holds: a slice is
        a view, so what lies behind it is inside what it views, not inside the
        argument.  So is a view (`kind`) made of a slice that the path ends at,
        where the argument is of views and numbers alone (AGORA-2086).  Empty:
        the path goes through none, or nothing says what it views.  (nurlc's
        behind_view)"""
        path = tuple(path)
        t = self.ty_of_place((op[1], tuple(op[2]))) if op[0] == "v" else None
        n = self.view_step(t, path)
        if not n and path and kind == "view" and t is not None and self.T.nodrop(t):
            ty = self.T.at(t, path)
            if ty is not None and ty[0] == "slice":
                n = len(path)
        if not n:
            return set()
        part = hsub(av.held, path[:n])
        of = set(self.view_value(part).alias) | self.caller_views(part, self.T.at(t, path[:n]), av.alias, path[:n])
        return {(q[0], (tuple(q[1]) + path[n:])[:PATH_MAX]) for q in of}

    def view_step(self, t, path):
        """The first step count of `path` below a value of type `t` that is a
        slice with a step behind it, 0: none."""
        for n in range(1, len(path) if t is not None else 0):
            ty = self.T.at(t, path[:n])
            if ty is None:
                break
            if ty[0] == "slice":
                return n
        return 0

    def caller_places(self, vid, held, path):
        """The places in a parameter that `path` below the variable `vid` is
        of, where it goes through a slice that came with that parameter
        (`held`: what the value holds): what is done there is the callers' to
        know.  (nurlc's caller_places)"""
        path = tuple(path)
        t = self.fn.vars[vid].ty if vid in self.fn.vars else None
        n = self.view_step(t, path)
        if not n:
            return set()
        of = self.caller_views(hsub(held, path[:n]), self.T.at(t, path[:n]), {(vid, path[:n])})
        # (not the place itself: a parameter's own is said by the effect on it)
        return {(q[0], (tuple(q[1]) + path[n:])[:PATH_MAX]) for q in of if q != (vid, path[:n])}

    def view_through(self, v, held_here, ty, known=(), path=()):
        """...and a view-typed value `v` read there, a second name of them
        too."""
        at = self.caller_views(held_here, ty, known, path) if v.own == "L" else ()
        return AV("L", v.loans, set(v.alias) | at, v.held, v.call) if at else v

    def view_value(self, held_here):
        """A view-typed value read out of where it is held: its loans are the
        loans held there, and it views their places."""
        loans = hloans(held_here) - PSELF
        if not loans:
            return NONE
        alias = {self.loans[l][0] for l in loans if l in self.loans and self.loans[l][1] not in ("held", "heldin", "stale")}
        return AV("L", loans, alias, frozenset())

    def lit_opened(self, st, vid, line):
        """The literal temporary `vid` is read where it stands, by a part of it
        (`. @ B { k 1 } n`) or matched: codegen gives it an owner, or releases
        what the read leaves, so it has taken what it names, as a literal bound
        to a name has.  A value it only borrows, of a type with no copy, it
        cannot take."""
        if self.fn.vars[vid].kind != "temp" or st.vals.get(vid) is None:
            return
        if vid in self.lit_nocopy:
            self.err(line, f"field {self.lit_nocopy.pop(vid)}: a borrowed value would have to be copied here, "
                           f"and it cannot be copied")
        if self.agg_lends.get(vid):
            av = self.move_out(st, vid, line)
            st.vals[vid] = AV("O", av.loans, av.alias, av.held)

    def joined_args(self, st, ops, line):
        """…and so has a join's value that an arm gave such a literal,
        `( f ? c @ B { p 1 } ( mk ) )`, for a callee that only reads it as
        well: one flag says of the whole value that the join made it.  (A
        literal no join was given is lent to the callee.)"""
        for op in ops:
            if op[0] == "v" and not op[2] and op[1] in self.lit_joined:
                self.lit_opened(st, op[1], line)

    def read(self, st, op, line, site, what="value"):
        if op[0] == "c":
            return NONE
        _, vid, path = op
        if path:
            self.lit_opened(st, vid, line)
        av = st.vals.get(vid)
        if av is None:
            return NONE
        name = self.vname(vid)
        if av.own in ("M", "X"):
            self.err(line, f"{name} is used after it was moved")
            return NONE
        if av.own == "D":
            self.err(line, f"{name} is used after it was released")
            return NONE
        for cv, cp in self.fe_reading:
            # (what a loop that moves its elements out took over: only the
            # loop looks at it while it runs, AGORA-1073)
            if cv == vid and (prefix(cp, path) or prefix(path, cp)):
                self.err(line, f"{self.pname((cv, cp))} is read inside the loop that moves its elements out")
                return NONE
        if av.own == "U":
            return NONE
        self.read_after(st, av, vid)
        if vid in self.stale_caps and av.held:
            # (a by-pointer capture read before the body gave that part a
            # value: it reads what the binding held when the closure runs)
            for hp, l in av.held:
                if (stale_of(l) == vid
                        and (prefix(path, hp) or prefix(hp, path))):
                    self.s_stale.add((self.pidx[vid], hp[:3]))
        self.check_live(st, av, line, name)
        if av.held and not path:
            # a value that holds a view - one stored into it, or captured by
            # it - is read whole: what the view points into must still be
            # there (MEMORY.md §2.10)
            self.check_live(st, av, line, name, held=True)
        if st.gone:
            for (gv, gp) in st.gone:
                if gv == vid and (prefix(gp, path) or prefix(path, gp)):
                    self.err(line, f"{self.pname((vid, gp))} is used after it was taken out of {name}")
                    return NONE
        ty = self.ty_of_place((vid, path))
        if ty is not None and self.T.is_scalar(ty):
            if path:
                self.check_live(st, AV("N", held=hsub(av.held, path)), line, name, held=True)
            return NONE
        sub = hsub(av.held, path) if path else av.held
        if path and sub:
            # (…and a part of it that holds a view, the same)
            self.check_live(st, AV("N", held=sub), line, self.pname((vid, path)), held=True)
        if av.own in ("O", "P"):
            if not path:
                if (av.own == "P" and ty is not None and ty[0] in VIEW_TYPES
                        and self.fn.modes[self.pidx[vid]] != "sink"):
                    # a raw string or slice parameter is a view the caller
                    # lent: read, it is that view, never an owner to move
                    return AV("L", {self.loan(st, site, (vid, ()), "view")}, {(vid, ())}, av.held)
                return AV(av.own, av.loans, {(vid, ())}, av.held)
            if ty is not None and ty[0] in VIEW_TYPES:
                v = self.view_value(sub)
                self.check_live(st, v, line, self.pname((vid, path)))
                return self.view_through(v, sub, ty, {(vid, tuple(path))})
            lid = self.loan(st, site, (vid, path), "handle")
            return AV("L", {lid}, {(vid, path)}, sub)
        if av.own == "L":
            mine = self.own_part_loans(st, site, vid, path) if st.cop else frozenset()
            if mine and not path:
                av = AV("L", av.loans | mine, av.alias, av.held, av.call)
            if not path:
                # (a second name of the places it was made of: it holds the
                # views they hold too, one stored into them through another
                # name; AGORA-1560. Not the handles: one the place holds was
                # left there when a part went to another name through this
                # one, which holds what it was given since. Nor the views in
                # a part this name was given anew on every path here,
                # `= . k v fresh`: State.did)
                held = set(av.held)
                # (one that ended itself is said above, once)
                for a in av.alias if not (av.loans & st.dead) - PSELF else ():
                    tav = st.vals.get(a[0])
                    if tav is not None and tav.held:
                        hs = {(hp, l) for hp, l in hsub(tav.held, a[1]) if l in self.loans and self.loans[l][1] == "view"
                              and not any(d[0] == vid and prefix(d[1], hp) for d in st.did)}
                        if hs:
                            self.check_live(st, AV("N", held=hs), line, self.pname(a), held=True)
                            held |= hs
                return av if held == set(av.held) else AV("L", av.loans, av.alias, frozenset(held), av.call)
            if ty is not None and ty[0] in VIEW_TYPES and sub:
                v = self.view_value(sub)
                self.check_live(st, v, line, self.pname((vid, path)))
                through = set(v.alias) | self.caller_views(sub, ty, av.alias, path)
                return AV("L", v.loans | av.loans, through, frozenset())
            alias = {(a[0], a[1] + path) for a in av.alias}
            loans = set(av.loans) | mine
            owned = mine and any(v == vid and prefix(p, tuple(path)) for v, p in st.did) and any(
                v == vid and prefix(p, tuple(path)) for v, p in st.cop)
            held = set(sub)
            for a0 in av.alias:
                a = (a0[0], a0[1] + path)
                # (Not out of what it is a second name of, a part that is its
                # own on every path here.)
                if not owned and not self.of_own_part_alone(st, av, a):
                    loans.add(self.loan_al(st, site, av, a0, path, "handle"))
                # (…and what that part of the value it is a second name of
                # holds - a view pushed in through another name of it: read,
                # what the view points into must still be there, agora #292)
                tav = st.vals.get(a[0])
                if tav is not None and tav.held:
                    hs = hsub(tav.held, a[1])
                    if hs:
                        self.check_live(st, AV("N", held=hs), line, self.pname(a), held=True)
                        held |= hs
            return AV("L", loans, alias, frozenset(held))
        return av

    def own_part_loans(self, st, site, vid, path):
        """What is read out of the struct cursor `vid`, at `path`, has the
        parts there that the cursor was given of its own (`st.cop`) out of
        the cursor itself, not out of what it is a second name of: `: ~ W y x
         = . y g ( mk )  : W z y`. The next store into one of them releases
        it under `z` (nurlc's __eng_own_parts, AGORA-1925)."""
        path = tuple(path)
        return frozenset(self.loan(st, site, (vid, path if prefix(p, path) else p), "handle")
                         for v, p in st.cop if v == vid and (prefix(p, path) or prefix(path, p)))

    @staticmethod
    def did_home(st, went):
        """The parts `went` of struct cursors, their own, are their owner's
        now: the cursor is a second name of them again (nurlc's
        __st_did_home)."""
        if st.did and went:
            st.did = frozenset(d for d in st.did if not any(
                w == d[0] and (prefix(p, d[1]) or prefix(d[1], p)) for w, p in went))

    def cop_home(self, st, rest):
        """...and no copy's own any more: `rest` is what is left."""
        self.did_home(st, st.cop - rest)
        st.cop = rest

    def old_parts_go(self, st, vid, went, line):
        """The parts `went` of struct cursors over the owner `vid`, their own,
        are given to it: the ones it had there are released, and what reads
        them ends. (What reads the cursor's part reads it on: the owner has
        it now. nurlc's __eng_old_parts_go.)"""
        for c, p in sorted(went):
            # (such a reader has the cursor's own loans beside that of the
            # part; what else it may hold, a join's other arm `. x g`, reads
            # what the owner had: that ends)
            spare = set(st.vals[c].loans) if c in st.vals else set()
            ends = {x for x, (q, k) in self.loans.items() if q[0] == vid and prefix(tuple(p), tuple(q[1]))
                    and x not in st.dead and x not in spare and k in ("handle", "view", "pself")}
            if ends:
                st.dead = frozenset(st.dead) | ends
                for x in ends:
                    self.end_set(x, (line, "replace"))
                self.left_ended(st)

    def parts_home(self, st, vid, src, line):
        """The owner `vid` is given back its own value by `src`, a struct
        cursor over it that was given parts of its own (`st.cop`), or what a
        call or a join lends of one: codegen gives it those parts too, or a
        copy of the whole. It views none of them in the cursor. (Where the
        cursor is named here, the parts are the owner's from now on; nurlc's
        __eng_parts_home.)"""
        def over(w):
            av = st.vals.get(w)
            return w != vid and av is not None and av.own == "L" and set(av.alias) == {(vid, ())}

        if self.fn.vars[src].kind != "temp":
            if over(src):
                self.old_parts_go(st, vid, {x for x in st.cop if x[0] == src}, line)
                self.cop_home(st, frozenset(x for x in st.cop if x[0] != src))
            return
        av = st.vals.get(src)
        if av is not None:
            home = {x for x in av.loans if x in self.loans and over(self.loans[x][0][0]) and self.of_own_part(st, x)}
            self.old_parts_go(st, vid, {self.loans[x][0] for x in home}, line)
            self.did_home(st, {self.loans[x][0] for x in home})
            st.vals[src] = AV(av.own, frozenset(av.loans) - home, av.alias, av.held, av.call)

    def own_part_handover(self, st, vid, path, dead0):
        """The part of its own that the struct cursor `vid` had at `path` is
        replaced: what reads it takes it over, or borrows it from what does,
        as where the struct owns its part (nurlc's
        __eng_own_part_handover)."""
        at = {(vid, path), (vid, path + ("#T0",)), (vid, path + ("#F0",))}
        asked = []
        for r, av in list(st.vals.items()):
            if r == vid or av.own not in ("L", "O") or self.fn.vars[r].kind == "temp":
                continue
            here = {self.loans[x][0] for x in av.loans if x in self.loans} & at
            if here - set(av.alias):
                st.vals[r] = AV(av.own, av.loans, frozenset(av.alias) | here, av.held, av.call)
                asked.append(r)
        if not asked:
            return
        self.handover(st, (vid, path), dead0)
        for r in asked:
            av = st.vals[r]
            if any(a[0] == vid for a in av.alias):
                st.vals[r] = AV(av.own, av.loans, frozenset(a for a in av.alias if a[0] != vid), av.held, av.call)

    def of_own_part_alone(self, st, av, pl):
        """Is the value `av`, a second name of the place `pl`, read out of a
        struct cursor's own part alone there - `( id . y g )`, `: W c y …
        . c g`, y given its `g` on every path?  Then it reads nothing that the
        owner has at `pl`: no loan of it is of another read, as a join's other
        arm `. x g` has.  (nurlc's __eng_of_own_part_alone.)"""
        if not st.cop:
            return False
        own, found = set(), False
        for l in av.loans:
            if l not in self.loans or not self.of_own_part(st, l):
                continue
            c, cp = self.loans[l][0]
            cav = st.vals.get(c)
            for a in cav.alias if cav is not None and cav.own == "L" else ():
                if a[0] != pl[0] or not prefix(a[1], pl[1]):
                    continue
                rel = tuple(pl[1][len(a[1]):])
                if (prefix(cp, rel) and any(v == c and prefix(p, rel) for v, p in st.did)
                        and any(v == c and prefix(p, rel) for v, p in st.cop)):
                    own |= set(cav.loans)
                    found = True
        return found and not any(
            l in self.loans and self.loans[l][0][0] == pl[0] and l not in own
            and (prefix(self.loans[l][0][1], pl[1]) or prefix(pl[1], self.loans[l][0][1])) for l in av.loans)

    def of_own_part(self, st, lid):
        """Is loan `lid` one of a part a cursor has of its own?"""
        w, q = self.loans[lid][0]
        return any(v == w and (prefix(p, q) or prefix(q, p)) for v, p in st.cop)

    def fresh_string_kept(self, st, op, cur, line, where):
        """A fresh raw string - the result of a call that hands its string
        over - kept by a value (a field, an element) is owned by nothing: a
        raw string in a value is a view (MEMORY.md §2.13)."""
        v = self.fn.vars[op[1]]
        if (v.kind == "temp" and v.ty is not None and v.ty[0] == "s" and cur.own == "O" and not op[2]
                and not cur.held and self.temp_fresh.get(op[1])):
            self.err(line, f"a fresh string handed to {where} is owned by nothing")
        elif (v.kind == "temp" and v.ty is not None and v.ty[0] == "s" and cur.own == "L" and not op[2]
              and op[1] in self.call_mixed):
            # (…and one a call may hand over fresh on some calls, a lend on
            # the rest: on those it is owned by nothing either)
            self.err(line, f"the string handed to {where} may be a fresh one, owned by nothing")

    def own_views_leave(self, st, av):
        """The value just moved, `av`, is handed back: its views of its own
        parts leave with it.  They are no views of this frame's values, and
        the caller's result holds them: `selfholds`."""
        own = self.moved_from[1]
        for hp, l in av.held:
            if l in own and l in PSELF:
                # (a `sink` parameter's value whole there, untouched: `rmoves`)
                if l not in st.dead:
                    self.ret_pself.add((tuple(self.loans[l][0][1]), self.pidx_of_pself(l)))
            elif l in own:
                self.s_selfholds.add((sum_held_path(hp), self.loans[l][0][1][:PATH_MAX], self.loans[l][1]))
        self.moved_from = None
        return AV(av.own, av.loans, av.alias, {(hp, l) for hp, l in av.held if l not in own}, av.call)

    def reroot(self, st, av, dest, base=()):
        """The value just moved into `dest` (at path `base`) holds views of
        its own parts: they are views of `dest`'s parts now."""
        mf, self.moved_from = self.moved_from, None
        if not mf:
            return av
        src, own = mf
        sub = {l: self.went("rr", l, (dest, base), self.loans[l][0][1]) for l in own}
        self.rr_now |= set(sub.values())
        av, = self.arrive(st, sub, st.dead, [av])
        return AV(av.own, av.loans, av.alias, {(hp, sub.get(l, l)) for hp, l in av.held}, av.call)

    def rebase_self(self, st, held, tmp, tag, dest):
        """The payload `tag` of the temporary `tmp`, taken out of it into
        `dest`: what it holds of itself (a tokenizer's piece table viewing
        its own buffer, `selfholds`) is held of `dest` from here on - the
        temporary is released with its statement, the payload is not. One
        that had ended stays ended."""
        sub = {l: self.went("rb", l, (dest, ()), self.loans[l][0][1][1:]) for l in hloans(held)
               if l in self.loans and l not in PSELF and l not in st.dead
               and self.loans[l][0][0] == tmp and self.loans[l][0][1][:1] == (tag,)}
        self.rr_now |= set(sub.values())
        self.arrive(st, sub)
        return frozenset((hp, sub.get(l, l)) for hp, l in held)

    def lent_part(self, av):
        """A part read out of a value that holds it as a lend - a field the
        value was given a handle copy for - is that lend, not an owner."""
        # (what a parameter holds, `held`, is held somewhere inside: it does
        # not make the part a lend)
        # (…nor a `sink` parameter's stand-in, PSELF)
        own = {l for hp, l in av.held if not hp and l in self.loans and self.loans[l][1] not in ("held", "heldin", "stale", "pself")}
        if not own:
            return av
        alias = {self.loans[l][0] for l in own}
        return AV("L", av.loans | own, av.alias | alias, {(hp, l) for hp, l in av.held if hp or l not in own}, True)

    def local_depth(self, av):
        d = 0
        for lid in av.loans | hloans(av.held):
            if lid not in self.loans or self.loans[lid][1] in ("share", "pself"):
                # (a share of a handle is a handle of its own on the one
                # payload: it borrows no binding; nor does a `sink`
                # parameter's stand-in, which is never a finding)
                continue
            place = self.loans[lid][0]
            d = max(d, self.end_depth(place[0]))
        for a in av.alias:
            d = max(d, self.end_depth(a[0]))
        return d

    def sink_text(self, vid):
        """Is `vid` a raw string this function takes over, `sink s x`? It is
        the frame's own then, as a local's is: released on the way out unless
        it is handed on, so another name of it is a view that ends with the
        frame (AGORA-1771)."""
        return (vid in self.pidx and self.pidx[vid] >= self.ncap and self.fn.modes[self.pidx[vid]] == "sink"
                and self.fn.vars[vid].ty == ("s",))

    def end_depth(self, vid):
        """The depth `vid` ends at: a local's, or the body's for a raw string
        taken over; 0 for what outlives the frame."""
        v = self.fn.vars[vid]
        if v.kind != "param":
            return v.depth
        return max(v.depth, 1) if self.sink_text(vid) else 0

    def inout_empties(self, vid):
        """Is `vid` an `inout` parameter whose place in the caller codegen
        empties where the function hands its value on (`__nurl_zero_if`,
        nurlc's __place_empties)?"""
        ty = self.fn.vars[vid].ty
        if vid not in self.pidx or self.fn.modes[self.pidx[vid]] != "inout" or ty is None:
            return False
        if ty[0] in VIEW_TYPES:
            return False
        # (an owner of a buffer or of a control block has an empty value,
        # whatever it holds)
        handle = ty[0] in ("vec", "box") or (ty[0] == "named" and ty[1] in getattr(self.prog, "handle_elem", {}))
        return self.T.copyable(ty) or (self.T.owning(ty) and (handle or (ty[0] in ("opt", "res") and self.T.has_empty(ty))))

    def maybe_lent(self, st, vid, always=False):
        """Does `vid`, a binding of a value with no copy, hold on some paths
        what another value still owns a part of - a field, an element, a
        payload - given it by `=` there (`: ~ D w ( mk )  ? c { = w . h d }
        {}`)? Its drop flag tells at run time, and a value that copies goes
        on as a copy where it is lent; one that does not can only be read or
        handed back, which answers per call (AGORA-1508). `always`: or,
        for a closure that holds the binding by pointer and gives its value
        away where it runs, on every path, and of a whole value too, which
        nothing hands over through the closure's pointer (AGORA-1507)."""
        v, av = self.fn.vars[vid], st.vals.get(vid)
        if av is None or av.own not in "OL" or v.kind != "local" or v.ty is None or v.ty[0] in VIEW_TYPES:
            return False
        if av.own == "L" and not always and all(a[1] for a in av.alias):
            # (a borrow on every path is its own rule's: what takes it takes
            # the value it names over, or is refused. Here a second name of
            # a whole value, `: ~ D w w2`, that is a part's on some paths)
            return False
        if not (av.loans or av.alias) or not self.T.owns_handle(v.ty) or self.T.copyable(v.ty):
            return False
        # (a parameter keeps the value a binding holds whole, unless it is a
        # `sink`; what names one local was given its value where it was
        # bound - codegen moves the drop flag -, what a join chose was not,
        # and nothing moves it out of a payload an arm borrows)
        lent = lambda p: (p[1] and (always or not self.arm_payload(st, vid, p))) or (always and (
            self.fn.modes[self.pidx[p[0]]] != "sink" if p[0] in self.pidx
            else av.own == "O" or len(av.alias) > 1 or p[0] in self.enum_lent))
        return (any(lent(a) for a in av.alias)
                or any(l in self.loans and self.loans[l][1] == "handle" and lent(self.loans[l][0]) for l in av.loans))

    def call_lent_whole(self, st, vid):
        """Does `vid`, of a type with no copy, hold on some runs what a call
        lent of a parameter?  (nurlc's __eng_call_lent_whole, AGORA-2071)"""
        av, ty = st.vals.get(vid), self.fn.vars[vid].ty
        return (av is not None and av.own == "O" and ty is not None and not self.T.copyable(ty)
                and any(l in self.loans and self.loans[l][1] == "handle" and isinstance(l[0], tuple)
                        and len(l[0]) == 3 and l[0][1] == "l" and self.loans[l][0][0] in self.pidx for l in av.loans))

    def temp_lent(self, st, vid):
        """Does the temporary `vid`, a call's result or a join's value of a
        type with no copy, hold on some runs what a binding still owns? (A
        payload a `??` arm took out of an option goes on with the option, and a
        `sink` parameter that an arm names is this function's to give.)"""
        av = st.vals.get(vid)
        if av is None or av.own not in "OL" or (av.own == "O" and vid not in self.join_temps):
            return False
        lent = lambda p: (self.fn.vars[p[0]].kind != "temp" and not self.sink_pay(st, p)
                          and not (p[1] and self.arm_payload(st, vid, p)))
        return (any(lent(a) for a in av.alias)
                or any(l in self.loans and self.loans[l][1] == "handle" and lent(self.loans[l][0]) for l in av.loans))

    def names_payload(self, st, vid):
        """Is `vid` a `: ~` name of one whole payload, of an option or a result
        that a local owns outright?"""
        av = st.vals.get(vid)
        if (av is None or not self.nc_name(vid) or av.own != "L" or av.call or len(av.alias) != 1
                or len(av.loans) != 1):
            return False
        (a,) = av.alias
        root = st.vals.get(a[0])
        return bool(a[1] and self.arm_payload(st, vid, a) and self.fn.vars[a[0]].kind == "local"
                    and root is not None and root.own == "O" and not root.loans)

    def arm_payload(self, st, vid, place):
        """Is `place` the payload of an option or a result this function has,
        which the binding `vid` was bound to where a `??` arm took it out? It
        goes on by that name, and its option goes with it (part_lent)."""
        root = st.vals.get(place[0])
        if vid in self.asg_part or root is None or root.own not in ("O", "P"):
            return False
        for n in range(len(place[1])):
            parent = self.ty_of_place((place[0], tuple(place[1][:n])))
            if not place[1][n].startswith("#") or parent is None or parent[0] not in ("opt", "res"):
                return False
        return True

    def num_name(self, vid):
        """Does `vid` name a payload that was read by its number, `: String a
        . o 1`, on every path that gave it one?  Codegen hands a copy of such a
        payload on, by whatever name, and the option keeps its own: it empties
        an option only where a match named the payload."""
        return vid in self.num_names and vid not in self.own_names

    def env_takes(self, st, vid):
        """The owners whose value goes with `vid`, lent one that has a copy, into
        the environment of a closure that gives it away: a local, or a `sink`
        parameter, that `vid` names whole or whose payload of an option or a
        result it names.  Codegen copies what is a part of anything else, and
        an `in` or an `inout` parameter's."""
        av = st.vals.get(vid)
        if av is None or av.own != "L" or av.call:
            return frozenset()
        return frozenset(
            a for a in av.alias
            if st.vals.get(a[0]) is not None and st.vals[a[0]].own in ("O", "P")
            and not (a[1] and self.num_name(vid))
            and (a[0] not in self.pidx
                 or self.pidx[a[0]] >= self.ncap and self.fn.modes[self.pidx[a[0]]] == "sink")
            and all(e.startswith("#") and (self.ty_of_place((a[0], tuple(a[1][:n]))) or ("?",))[0] in ("opt", "res")
                    for n, e in enumerate(a[1])))

    def param_given(self, st, vid, what=0):
        """Parameter `vid` gives away the value it had on entry: the function
        takes that over. A closure's capture held by pointer may be given
        another before the body ends, so what its binding is left with is read
        off the states at the exits; that it gave away the one it was run with
        - some part of it, not given a new value first (`stale`) - is kept
        beside it (`gives`, AGORA-1507).  (`what` 2: it hands a part of it to
        a function that may take out what that owns, may_empty: a name that
        only lends the value has to own it first.)"""
        if vid in self.stale_caps:
            # (what it holds may be another capture's by now, `= t a`)
            for _, l in st.vals[vid].held:
                if stale_of(l) >= 0:
                    self.s_gives.add((self.pidx[stale_of(l)], what))
        else:
            self.s_consumes.add(self.pidx[vid])

    def part_lent_gone(self, st, vid, line):
        """A binding gives its value up that is its own on some runs and a part
        lent under a `: ~` name on the others (part_lent)."""
        if self.av_part_lent(st.vals[vid]):
            self.err(line, f"{self.fn.vars[vid].name}: a borrowed value would have to be copied here, "
                           f"and it cannot be copied")

    def join_given(self, vid, rv):
        """Binding `vid` is given `rv`: a join's value - a `:` one owns what an
        arm selected, a `: ~` one borrows it - or that of a binding of one.
        (Where an arm names a binding that borrows a value with no copy, what
        the join is bound to borrows it as well.)"""
        v = self.fn.vars[vid]
        if (self.tmp_pays and rv is not None and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and not v.mut
                and (rv[1][1] in self.tmp_pays or rv[1][1] in self.pay_names)
                and (v.kind == "local" or vid in self.block_temps)):
            self.pay_names.add(vid)
        if self.tmp_pays and rv is not None and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and (
                rv[1][1] in self.pay_arms or rv[1][1] in self.tmp_pays and vid in self.join_temps):
            self.pay_arms.add(vid)
        if vid in self.join_temps and rv is not None and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]:
            s = self.fn.vars[rv[1][1]]
            if rv[1][1] in self.join_lent and s.ty is not None and not self.T.copyable(s.ty):
                self.join_lent.add(vid)
                return
        if v.kind != "local" and vid not in self.block_temps or rv is None or rv[0] != "use" or rv[1][0] != "v" or rv[1][2]:
            return
        src = rv[1][1]
        if src in self.join_temps:
            (self.join_lent if v.mut else self.join_bound).add(vid)
            if src in self.join_lent:
                self.join_lent.add(vid)
        elif src in self.join_bound:
            self.join_bound.add(vid)
        elif src in self.join_lent:
            self.join_lent.add(vid)

    def picks(self, st, vid, av):
        """The bindings that the arms of `vid` name, the value `av` of a `?` or
        a `??` (or of a block that ends in one): a set of places, an arm's own
        arms' among them."""
        if self.fn.vars[vid].kind != "temp" or av is None or av.call:
            return set()
        if not (vid in self.join_bound or vid in self.join_lent
                or vid in self.join_temps and vid not in self.block_temps):
            return set()
        out = set()
        for a in av.alias:
            if self.fn.vars[a[0]].kind != "temp":
                out.add(a)
            elif a[0] != vid:
                out |= self.picks(st, a[0], st.vals.get(a[0]))
        # (…or, beside an arm that made its value, what it holds a handle of)
        return out | {self.loans[l][0] for l in av.loans
                      if l in self.loans and self.loans[l][1] == "handle"
                      and self.fn.vars[self.loans[l][0][0]].kind != "temp"
                      and not (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l")}

    def selected(self, av):
        """The owners `av`, a join's value, is on some runs: named by an arm,
        whole.  (By its aliases, or by what it holds a handle of: a `: ~`
        binding names the fields alone.  Not what a call lent.)"""
        own = {a for a in av.alias if not a[1]}
        return sorted(own | {self.loans[l][0] for l in av.loans
                             if l in self.loans and self.loans[l][1] == "handle" and not self.loans[l][0][1]
                             and not (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l")})

    def pays_go(self, st, vid, line):
        """`vid`, a join's value or a binding of one, ends here or goes to
        another holder.  An arm that names a payload with no copy of a match's
        temporary takes it out of there, so on those runs the payload's name
        ends with it (AGORA-1871)."""
        av = st.vals.get(vid)
        if vid not in self.pay_arms or av is None or av.own not in ("O", "L", "X"):
            return
        for a in self.selected(av):
            x = a[0]
            if (x != vid and x in self.tmp_pays and x in st.vals and st.vals[x].own == "O"
                    # (…where no binding given the join's value holds it on)
                    and not any(b != vid and w.own in ("O", "L") and b in self.pay_arms
                                and (b in self.join_bound or b in self.join_lent)
                                and a in self.selected(w) for b, w in st.vals.items() if w is not None)):
                self.effect(st, a, "replace", line)
                st.vals[x] = AV("X")

    def sink_pay(self, st, pl, takes=False):
        """Is `pl` a `sink` parameter that this function still has, named
        whole, or the payload of an option or a result that one is?  An arm
        that names it moves it, whatever the scopes: codegen takes the
        parameter's value along.  (`takes`: the payload of one it only reads
        as well.  Handed on, that is taken out of the parameter, and the
        function takes the parameter over.)"""
        x, path = pl
        o = st.vals.get(x)
        if x not in self.pidx or self.fn.vars[x].kind != "param" or o is None or o.own != "P":
            return False
        mode = self.fn.modes[self.pidx[x]]
        if mode != "sink" and not (takes and mode == "in" and path):
            return False
        for k, e in enumerate(path):
            pt = self.ty_of_place((x, tuple(path[:k])))
            if e not in ("#T0", "#F0") or pt is None or pt[0] not in ("opt", "res"):
                return False
        return True

    def arms_go(self, st, av, line, what):
        """The bindings that arms of `av`, a join handed back, name whole go
        with it: this function's `sink` parameters that one selected are moved
        (which: the answer), and one that borrows a local on some runs, `: ~ T
        e ? c m ( mk )`, cannot be handed back where it has no copy."""
        went = set()
        for a in sorted(av.alias):
            x = a[0]
            if a[1] or self.fn.vars[x].kind == "param" or st.vals.get(x) is None or st.vals[x].own != "O":
                continue
            if self.fn.vars[x].kind == "temp":
                # (an arm that is a join itself)
                if a not in st.vals[x].alias:
                    went |= self.arms_go(st, st.vals[x], line, what)
                continue
            if self.join_lends(st, x, 1):
                self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
            went |= self.owners_given(st, x, line, True)
        return went

    def takes_pay(self, vid):
        """A `: ~` binding of a join, of a type with no copy: codegen moves a
        payload that an arm took out of a parameter into it."""
        ty = self.fn.vars[vid].ty
        return vid in self.join_lent and ty is not None and not self.T.copyable(ty)

    def sinks_go(self, st, av, line, takes=False):
        """`av`, a join's value about to be handed on, takes what it is on
        some runs of this function's `sink` parameters with it (sink_pay).
        Answers which places went."""
        out = {a for a in av.alias if self.sink_pay(st, a, takes)} | {
            self.loans[l][0] for l in av.loans
            if l in self.loans and self.loans[l][1] == "handle"
            and not (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l")
            and self.sink_pay(st, self.loans[l][0], takes)}
        if self.av_part_lent(av):
            # (…but no part it only lends, `: ~ X b . o 1`: move_out refuses it)
            out = {a for a in out if not a[1]}
        for a in sorted(out):
            if not a[1]:
                self.effect(st, a, "replace", line)
                st.vals[a[0]] = AV("X")
            else:
                self.take_payload(st, AV("L", (), {a}, av.held), line)
        return out

    def nc_name(self, vid):
        """Is `vid` a `: ~` local of a type with no copy?"""
        return self.fn.vars[vid].mut and self.nc_local(vid)

    def nc_local(self, vid):
        """…or any local of one: `: H z a` of such an `a` holds what `a` did."""
        v = self.fn.vars[vid]
        return (v.kind == "local" and v.ty is not None and v.ty[0] not in VIEW_TYPES
                and self.T.owning(v.ty) and not self.T.copyable(v.ty))

    def kept_pay(self, st, vid):
        """Does `vid` hold, under any name, a payload with no copy of an enum
        that a match keeps in a temporary, or a part of one?  The temporary
        releases the payload with the enum.  A return, an `=` and a join's arm
        take it out of there; a callee or a literal that is given it by a name
        does not."""
        if not self.tmp_pays:
            return False
        kept = self.tmp_pays | self.pay_names
        av = st.vals.get(vid)
        return vid in kept or av is not None and av.own == "L" and any(a[0] in kept for a in av.alias)

    def kept_pay_err(self, line, vid, by):
        self.err(line, f"{self.vname(vid)} is a payload of the value the match keeps and releases after, "
                       f"and {by} takes it over; it cannot be copied")

    def param_names(self, st, vid, av, is_ret=False):
        """The parameters whose value the local `vid`, a name of a type with no
        copy that owns what it holds, `av`, on other runs, stands for:
        `: ~ H v ( mk )  ? c { = v p } {}`, or a join that names one.  (Handed
        back, `is_ret`, what a join names is lent to the caller, but for an
        `inout` one.)"""
        if av is None or not av.alias or not self.nc_local(vid) or vid in self.join_lent or vid in self.call_binds or av.call:
            return frozenset()
        lent_back = is_ret and vid in self.join_bound
        # (…or the payload of its option or result, `?? o { T p → { : ~ X b p
        # ? c { = b ( mk ) } {} ( vec_push [X] v b ) } … }`, AGORA-2113)
        def stands(a):
            mode = self.fn.modes[self.pidx[a[0]]]
            if a[1]:
                # (…of an `inout` one too, which is then given a value again;
                # not one read by its number, which its option keeps: part_lent)
                return (not is_ret and mode in ("in", "inout") and not self.av_part_lent(av)
                        and self.wrapped((a[0], a[1])))
            return not lent_back or mode == "inout"
        return frozenset(a for a in av.alias
                         if a[0] in self.fn.vars and self.fn.vars[a[0]].kind == "param"
                         and self.pidx.get(a[0], -1) >= self.ncap
                         and a[0] in st.vals and st.vals[a[0]].own == "P" and stands(a))

    def wrapped(self, a):
        """Is place `a` a payload of an option or a result, at any depth (the
        engine's __ep_wrapped)?  Not one of an enum, which keeps it."""
        def opt(path):
            ty = self.ty_of_place((a[0], tuple(path)))
            return ty is not None and ty[0] in ("opt", "res")
        return all(e.startswith("#") and opt(a[1][:i]) for i, e in enumerate(a[1]))

    def params_given(self, st, vid, av, line, is_ret=False):
        """…which such a name, taken over, takes with it: this function takes
        the parameter over, and it is moved on some paths."""
        names = self.param_names(st, vid, av, is_ret)
        for a in sorted(names):
            if a[1]:
                # (a payload leaves its option, as it does by its own name)
                self.take_payload(st, AV("L", (), {a}, frozenset()), line)
                continue
            if self.inout_empties(a[0]):
                # (an `inout` one is given an empty place: take_payload)
                st.gone = st.gone | {(a[0], ())}
            else:
                self.param_given(st, a[0])
            self.effect(st, a, "replace", line)
            st.vals[a[0]] = AV("X")
        if names:
            st.vals[vid] = self.without(st.vals[vid], names)

    def owners_given(self, st, vid, line, is_ret=False):
        """Binding `vid`, about to be handed on, is one of a join: on the runs
        it holds what an arm selected of an owner by name, that value goes
        with it, as it does where the join is handed on itself - the owner is
        moved on some paths.  (A `: ~` binding borrows a local, and gives a
        copy; a `sink` parameter goes with it all the same, sinks_go.  A field
        an arm selected is copied there.)  What takes the value over borrows
        nothing of them.  Answers which owners went, theirs in turn
        included.  (…and so it does with a `: ~` name of a value with no
        copy, given another on some runs: on the others it goes on with the
        one it is a name of.)"""
        pays = self.pays_given(st, vid, line)
        av = st.vals.get(vid)
        bound = vid in self.join_bound or self.nc_local(vid)
        if av is None or av.own != "O" or not bound and vid not in self.join_lent:
            return pays
        self.params_given(st, vid, av, line, is_ret)
        gone = set()
        for a in self.selected(av) if bound else ():
            o = st.vals.get(a[0])
            if o is not None and a[0] != vid and self.fn.vars[a[0]].kind == "local" and o.own == "O":
                gone.add(a)
        sinks = self.sinks_go(st, av, line, self.takes_pay(vid))
        for a in sorted(gone):
            if self.join_lends(st, a[0]):
                self.err(line, f"{self.vname(a[0])} borrows its value on some paths, and it cannot be copied")
            gone |= self.owners_given(st, a[0], line, is_ret)
            self.effect(st, a, "replace", line)
            st.vals[a[0]] = AV("X")
        gone |= sinks
        if gone:
            st.vals[vid] = self.without(av, gone)
        return gone | pays

    def pays_given(self, st, vid, line):
        """…and on the runs a `: ~` binding holds the payload of an option or a
        result this function has to give, `: ~ String b ( mk )  ?? o { T a → {
        ? c { = b a } {} … } … }`, that goes with it: codegen takes it out of
        the option where the two are one value, for a type with a copy too.
        Answers which payloads went.  (AGORA-1949)"""
        av = st.vals.get(vid)
        v = self.fn.vars[vid]
        if (av is None or av.own != "O" or not av.loans or v.kind != "local" or not v.mut
                or v.ty is None or not self.T.copyable(v.ty) or self.num_name(vid)):
            return set()
        out = {self.loans[l][0] for l in av.loans
               if l in self.loans and self.loans[l][1] == "handle" and l not in st.dead
               and not (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l")
               and self.loans[l][0][1] and all(e.startswith("#") for e in self.loans[l][0][1])
               and (self.own_payload(st, AV("L", (), {self.loans[l][0]})) or self.sink_pay(st, self.loans[l][0], False))}
        for a in sorted(out):
            self.take_payload(st, AV("L", (), {a}, av.held), line)
        if out:
            st.vals[vid] = self.without(av, out)
        return out

    def without(self, av, gone):
        """`av` borrowing nothing of the owners `gone`: it holds their value."""
        loans = {l for l in av.loans if l not in self.loans or self.loans[l][0] not in gone}
        return AV(av.own if loans else "O", loans, set(av.alias) - gone, av.held, av.call)

    def stands_for(self, st, rv, vid, path):
        """The local that owns the value `rv` names under another name - a
        cursor over it, `: ~ T e m`, or a value block whose tail it is - where
        an assignment to `vid`+`path` takes that value over: a field owns what
        it is given, and so does a binding that outlives the owner; what a
        block hands on moves, as its tail named alone would."""
        if rv[0] != "use" or rv[1][0] != "v" or rv[1][2] or self.fn.vars[vid].kind == "temp":
            return None
        e = rv[1][1]
        ev, av = self.fn.vars[e], st.vals.get(e)
        block = e in self.block_temps
        if (av is None or av.own != "L" or av.call or len(av.alias) != 1 or e in self.join_lent
                # (…or any name of a value with no copy: one that lends it is
                # moved with it)
                or not (block or ev.kind == "local" and (ev.mut or self.nc_local(e)))):
            return None
        (x, xp), = av.alias
        xv, xs = self.fn.vars[x], st.vals.get(x)
        # (…a `sink` parameter's too, where the type has no copy, and an option
        # or a result of any: `= z { a }` moves that as `= z a` does)
        sunk = (x in self.pidx and self.fn.modes[self.pidx[x]] == "sink" and xv.ty is not None
                and (not self.T.copyable(xv.ty) or xv.ty[0] in ("opt", "res")))
        if (xp or x in (e, vid) or xv.kind != "local" and not sunk or xs is None
                or xs.own != ("P" if sunk else "O") or xs.loans
                or xv.ty is None or xv.ty != ev.ty or xv.ty[0] in VIEW_TYPES or xv.ty[0] == "closure"
                or not self.T.owns_handle(xv.ty)):
            return None
        # (…but a field is given a copy of what a call lent, `= m ( id a )
        # = . y f m`: `a` keeps its value, and a copy that views its own part
        # views a's still)
        if path and self.gives_copy(e, av, (x, ())):
            return None
        # (…and one with no copy moves whatever outlives what)
        outlives = xv.depth > self.fn.vars[vid].depth or not self.T.copyable(xv.ty)
        if block:
            # (a field is given a copy of what a block names)
            return x if not path and (self.block_tail.get(e) == x or outlives) else None
        return x if path or outlives else None

    def selected_go(self, st, av, vid, depth, line, dty=None):
        """What `av`, a value of `vid`, is on some runs goes to a holder that
        lives in a scope at `depth`: an owner it is a second name of there -
        one an arm selected, or a call handed back whole - that ends before
        is moved.  (Not what a `: ~` binding of a join borrows: a value that
        copies is copied there.  `dty`: the holder's type, if known.  A raw
        string or a slice is a second name of an owner of its own kind only:
        of any other, a String, it is a view.)"""
        if vid in self.join_lent:
            return av
        own = not av.call or vid is None or self.T.copyable(self.fn.vars[vid].ty)
        sel = {a for a in self.selected(av) if own} | {
            self.loans[l][0] for l in av.loans
            # (a call's lend of a value with no copy is not taken over)
            if l in self.loans and self.loans[l][1] == "handle" and not self.loans[l][0][1]
            and self.T.copyable(self.fn.vars[self.loans[l][0][0]].ty)}
        if dty is not None and dty[0] in VIEW_TYPES:
            sel = {a for a in sel if (self.ty_of_place(a) or ("?",))[0] == dty[0]}
        sel = sorted(a for a in sel if a[0] != vid)
        whole = av.own == "L" and len(sel) == 1 and not av.call
        gone = set()
        for a in sel:
            v, o = self.fn.vars[a[0]], st.vals.get(a[0])
            if o is not None and o.own == "O" and v.kind == "local" and v.depth > depth:
                gone |= {a} | self.owners_given(st, a[0], line)
                self.effect(st, a, "replace", line)
                st.vals[a[0]] = AV("M" if whole else "X")
        return self.without(av, gone) if gone else av

    def call_lends(self, vid, av):
        """Is `vid`, holding `av`, a binding of what a call lends on some runs
        only, of a type with no copy?  Kept, it would be its owner's too.
        (Or a call's temporary: a result over a join that lends on some runs,
        `( same ? c . w f ( mk ) )`, is that lend there, and so is a `: ~`
        name given one.)"""
        ty, var = self.fn.vars[vid].ty, self.fn.vars[vid]
        temp = (var.kind == "temp" and vid not in self.join_temps or var.kind == "local" and var.mut) and any(
            l in self.loans and self.loans[l][1] == "handle" and isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l"
            for l in av.loans)
        return (av.own == "O" and bool(av.loans) and (av.call or vid in self.call_binds or temp) and ty is not None
                and ty[0] not in VIEW_TYPES and self.T.owns_handle(ty) and not self.T.copyable(ty))

    def join_lends(self, st, vid, how=0):
        """Is `vid` a binding of a join that borrows on some runs what cannot
        be copied - a `: ~` one what an arm selected, any what a call on an arm
        lent, or a part that its owner still holds (a field, an element)?
        Handed on there, it would give away its owner's.  (`how` 1, handed
        back: what the caller lent is a lend, which the result answers for per
        call, so there only a local an arm selected counts.  What a call or a
        field lent of a local is no value to hand back anyhow.  2, stored or
        kept by a callee: a parameter that an arm names whole counts, too,
        which a `sink` takes over.  3, given to a `sink`: as 2, but an `inout`
        parameter's value goes there, its place left empty.  4, read for a
        part: as 3, but a local's value goes with the binding.)"""
        av, ty = st.vals.get(vid), self.fn.vars[vid].ty
        if (av is None or av.own != "O" or ty is None or ty[0] in VIEW_TYPES or not self.T.owns_handle(ty)
                or self.T.copyable(ty)):
            return False
        mut = vid in self.join_lent
        if (mut or how >= 2 and vid in self.join_bound) and any(
                a[0] != vid and (mut and how != 4 if self.fn.vars[a[0]].kind == "local" else
                                 how != 1 and a[0] in st.vals and st.vals[a[0]].own == "P" and not self.sink_pay(st, a)
                                 and not (how >= 3 and self.inout_empties(a[0])))
                for a in self.selected(av)):
            return True
        return how != 1 and (vid in self.join_lent or vid in self.join_bound) and any(
            l in self.loans and self.loans[l][1] == "handle" and self.loans[l][0][0] != vid
            and (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l"
                 or self.loans[l][0][1] and l not in st.dead and not self.sink_pay(st, self.loans[l][0], vid in self.join_lent)) for l in av.loans)

    def lent_given(self, st, places, line, dest=None, i=0):
        """The owners `places` names whole are handed on through a second
        name: one that borrows on some runs what cannot be copied, by a join or
        a call, is not (an error; the answer is True, for the conditions it
        stands in).  (`dest`: field `i` of a literal is given it.  One that is
        only read by the call it is an argument of takes nothing: lit_nocopy
        says so to whatever does take what a call lends on some runs.)"""
        for a in sorted(places):
            if a[1] or a[0] not in self.fn.vars:
                continue
            runs = a[0] in st.vals and (
                self.call_lends(a[0], st.vals[a[0]]) if dest is None
                else self.own_on_some_runs(st.vals[a[0]], self.fn.vars[a[0]].ty, into_literal=True))
            if runs and dest is not None and dest not in self.ret_aggs:
                self.lit_nocopy[dest] = i + 1
                runs = False
            if self.join_lends(st, a[0]) or runs:
                self.err(line, f"{self.vname(a[0])} borrows its value on some paths, and it cannot be copied")
        return True

    def sel_taken(self, st, vid, line, io=False):
        """A join's temporary `vid`, of a type with no copy, goes to what will
        own its value - a literal's field, a store, a callee that releases or
        keeps it: as a `:` binding of the join handed on there does.  The
        owners its arms name whole go with it, each on the runs its arm did.
        Answers whether an arm lends it what cannot be given.  (`io`: to a
        `sink`, which is given an `inout` parameter's value too, its place
        left empty.)"""
        ty, av = self.fn.vars[vid].ty, st.vals.get(vid)
        if (self.fn.vars[vid].kind != "temp" or vid not in self.join_temps or ty is None or av is None
                or self.T.copyable(ty) or ty[0] in VIEW_TYPES):
            return False
        self.join_bound.add(vid)

        def whole_local(a):
            return not a[1] and self.fn.vars[a[0]].kind == "local" and a[0] in st.vals and st.vals[a[0]].own == "O"

        if (av.own == "L" and not av.call and av.alias and all(whole_local(a) for a in av.alias)
                and all(l in self.loans and self.loans[l][1] == "handle" and whole_local(self.loans[l][0]) for l in av.loans)):
            # (every arm selects a local that owns its value)
            st.vals[vid] = AV("O", av.loans, av.alias, av.held)
        if self.join_lends(st, vid, 3 if io else 2):
            return True
        if io:
            # (the `inout` parameters that arms name whole give their value
            # away, on the runs their arm did, as one handed over by name does:
            # its place in the caller is empty until it is given a value again)
            for a in sorted(st.vals[vid].alias):
                if (not a[1] and self.fn.vars[a[0]].kind == "param" and self.pidx.get(a[0], -1) >= self.ncap
                        and a[0] in st.vals and st.vals[a[0]].own == "P" and self.inout_empties(a[0])):
                    self.s_effects.add((self.pidx[a[0]], (), "replace"))
                    self.effect(st, a, "replace", line)
                    st.gone = st.gone | {a}
        self.owners_given(st, vid, line)
        return False

    def give(self, st, vid, line):
        """Binding `vid` goes to what takes it over, with what it selected."""
        if self.join_lends(st, vid):
            self.err(line, f"{self.vname(vid)} borrows its value on some paths, and it cannot be copied")
        self.owners_given(st, vid, line)
        self.pays_go(st, vid, line)
        return self.move_out(st, vid, line)

    def move_out(self, st, vid, line):
        if getattr(self.fn.vars[vid], "iocap", False):
            # (a capture of an `inout` parameter is handed on as a copy)
            return AV("O", held=st.vals[vid].held)
        self.part_lent_gone(st, vid, line)
        src = st.vals[vid]
        named = self.agg_lends.pop(vid, None)
        if named:
            # the literal is taken: the bindings it showed move into it
            gone = set()
            moved = {}
            ext = set()
            for fname, b in named.items():
                cur = st.vals.get(b)
                # (…handed back too, where it is its own on other runs,
                # AGORA-1804)
                if (vid not in self.ret_aggs or cur is not None and cur.own == "O") and self.maybe_lent(st, b):
                    self.err(line, f"field {fname}: a borrowed value would have to be copied here, "
                                   f"and it cannot be copied")
                if cur is not None and (cur.own == "O" or (cur.own == "P" and b in self.pidx)):
                    self.part_lent_gone(st, b, line)
                    # (a literal has no flag for one field: it would own on
                    # every run what a call lent it on some, AGORA-1774)
                    # (…nor what an arm lent out of a parameter this function
                    # does not own, as the join itself named there is refused)
                    if vid not in self.ret_aggs and self.kept_pay(st, b):
                        self.kept_pay_err(line, b, "this literal")
                    agglend = getattr(self.fn.vars[vid], "agglend", False)
                    if self.join_lends(st, b, 0 if agglend else 3) or (
                            not agglend and self.own_on_some_runs(cur, self.fn.vars[b].ty, into_literal=True)):
                        self.err(line, f"{self.vname(b)} borrows its value on some paths, and it cannot be copied")
                    if vid not in self.ret_aggs and self.call_lends(b, cur):
                        self.err(line, f"{self.vname(b)} borrows its value on some paths, and it cannot be copied")
                    self.owners_given(st, b, line)
                    cur = st.vals[b]
                    # (a binding that is a call's lend on some calls goes in as
                    # that lend there: the field holds what it borrows, #679 -
                    # in a literal handed back, or nested in one, which keeps
                    # its fields as lent where codegen says it did
                    # (CORE_VF_AGGLEND), and of a type that cannot be copied.
                    # Anywhere else the literal is given a copy where the
                    # binding lent - nurlc's gen_agg_lit, `cloneif` on the
                    # field's lent flag - and holds only what the copy views.)
                    if cur.own == "O" and self.ho_on(cur):
                        cur = self.ho_goes(st, b, line)
                    if cur.loans:
                        fty = self.ty_at(self.fn.vars[vid].ty, (fname,))
                        if (vid in self.ret_aggs and getattr(self.fn.vars[vid], "agglend", False)
                                or fty is None or not self.T.copyable(fty)):
                            ext |= {((fname,), l) for l in cur.loans}
                    gone |= {l for hp, l in src.held if l in self.loans and self.loans[l] == ((b, ()), "handle")}
                    # (what the binding holds of its own parts goes with it:
                    # held of the field it moved into, as `reroot` does)
                    sub = {l: self.went("rr", l, (vid, (fname,)), self.loans[l][0][1]) for l in hloans(src.held)
                           if l in self.loans and l not in gone and l not in moved and self.loans[l][0][0] == b}
                    self.arrive(st, sub, st.dead)
                    moved.update(sub)
                    # (its own: not what the literal's other fields view of
                    # it, a view another binding may hold too, re-homed)
                    bown = {l for hp, l in cur.held if l in self.loans and self.loans[l][0][0] == b}
                    bpre = st.dead
                    self.effect(st, (b, ()), "replace", line)
                    self.mo_pre = (b, bpre, bown)
                    st.vals[b] = AV("M")
                    # (a view of its buffer is a view of the field's now)
                    self.rehome_views(st, b, (vid, (fname,)))
            src = st.vals[vid]
            src = AV(src.own, src.loans, src.alias,
                     {(hp, moved.get(l, l)) for hp, l in src.held if l not in gone} | ext, src.call)
            st.vals[vid] = src
            # (one binding that viewed another is a field that views a field)
            self.self_views_order(st, vid, src.held, own=True)
        if src.own == "P":
            self.param_given(st, vid)
        # (what the value holds of its own parts - an index field viewing
        # its arena field - goes with it: those loans are re-rooted at its
        # new holder, reroot)
        own = {l for hp, l in src.held if l in self.loans and self.loans[l][0][0] == vid}
        dead0 = st.dead
        self.effect(st, (vid, ()), "replace", line)
        # (…as loans of its own, made here: the loans it held of itself are
        # held by other values too - a view copied out of a field that views
        # another field - and those end with the move, as every view of the
        # moved value does. Only the value that goes on holds its own parts -
        # AGORA-869)
        # (alive from the move on, whatever an earlier round of a loop did to
        # the ones it made here: arrive)
        sub = {l: self.went("mo", l, (vid, ()), self.loans[l][0][1]) for l in own}
        nown = set(sub.values())
        self.arrive(st, sub, dead0)
        nheld = {(hp, sub.get(l, l)) for hp, l in src.held}
        self.mo_pre = (vid, dead0, own)
        st.vals[vid] = AV("M")
        self.moved_from = (vid, nown) if own else None
        # (a value that is a call's lend on some paths stays one)
        # (…and one that is a parameter's on some stays that one's, by its
        # next name: params_given)
        return AV("O", src.loans, self.param_names(st, vid, src), frozenset(nheld) if own else src.held, src.call and bool(src.loans))

    def place_stays(self, place, blk, depth):
        """Is `place` still there once the scope a value leaves has ended,
        for `blk`, a temporary declared at `depth`?"""
        v = self.fn.vars[place[0]]
        return v.kind == "param" or (v.depth <= depth and v.blk != blk)

    def refers_to_block(self, av, blk):
        for lid in av.loans:
            if lid in self.loans and self.fn.vars[self.loans[lid][0][0]].blk == blk:
                return True
        return any(self.fn.vars[a[0]].blk == blk for a in av.alias)

    def boxed_over_params(self, av):
        """Is `av`, a literal with a variant's box, a lend of nothing but
        parameters named whole?"""
        return av.own == "L" and bool(av.alias) and all(not a[1] and a[0] in self.pidx for a in av.alias)

    def boxed_goes(self, st, vid, av, line):
        """The literal `vid`, `av`, leaves the function: the parameters in
        its box are taken over with it, and it owns them."""
        mine = {l for l in av.loans | hloans(av.held)
                if self.loans.get(l, (None,))[0] in av.alias and self.loans[l][1] == "handle"}
        self.take_payload(st, av, line)
        st.vals[vid] = AV("O", (), (), {(hp, l) for hp, l in av.held if l not in mine})
        return st.vals[vid]

    def transfer(self, st, op, line, site, dest_depth, dest_ty, what, copy_ok=False, is_ret=False,
                 lend_owner=lambda vid: False, dest_vid=None, named=False, stored=False, keep_lend=False,
                 cursor=False):
        """A value handed to a new holder (a let, `=`, a return, a field): an
        owner moves; a lend is copied with its loans, or - where it would
        outlive a local it borrows from - deep-copied (a join's value, a
        return) or refused."""
        av = self.read(st, op, line, site, what)
        if stored and not is_ret and op[0] == "v" and not op[2]:
            if self.sel_taken(st, op[1], line):
                self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                return st.vals[op[1]]
            av = st.vals[op[1]]
        # (a join's temporary given it - `^ ?? o { T s → @ W { s } … }` -
        # carries it on as it is: what takes the join decides)
        to_temp = dest_vid is not None and self.fn.vars[dest_vid].kind == "temp"
        if (op[0] == "v" and not op[2] and op[1] in self.lit_lendcopy and not is_ret and av.own == "L"
                and to_temp):
            self.lit_lendcopy.add(dest_vid)
        elif op[0] == "v" and not op[2] and op[1] in self.lit_lendcopy and not is_ret and av.own == "L":
            # (taken by something other than a return: the copy is made)
            av = AV("O", (), (), av.held)
            st.vals[op[1]] = av
        if (to_temp and op[0] == "v" and not op[2] and op[1] in self.lit_boxed and dest_vid in self.ret_temps
                and self.boxed_over_params(av)):
            # (…handed back out of a value block or a join's arm, `^ { @ U {
            # One p } }`: a variant's box is the result's own, and p goes in
            # it there, as it does in `^ @ U { One p }`, AGORA-1805)
            av = self.boxed_goes(st, op[1], av, line)
        elif op[0] == "v" and not op[2] and op[1] in self.lit_nocopy and not is_ret and to_temp:
            self.lit_nocopy[dest_vid] = self.lit_nocopy[op[1]]
            if op[1] in self.lit_boxed:
                self.lit_boxed.add(dest_vid)
            if op[1] in self.lit_joined or dest_vid in self.join_temps and dest_vid not in self.block_temps:
                self.lit_joined.add(dest_vid)
        elif op[0] == "v" and not op[2] and op[1] in self.lit_nocopy and not is_ret:
            self.err(line, f"field {self.lit_nocopy[op[1]]}: a borrowed value would have to be copied here, "
                           f"and it cannot be copied")
        if (to_temp and op[0] == "v" and not op[2] and av.own == "L" and self.fn.vars[op[1]].ty == ("s",)
                and (self.fn.vars[op[1]].kind == "local" or op[1] in self.via_name)):
            self.via_name.add(dest_vid)
        if op[0] == "v" and op[2] and av.own == "L" and "*" not in op[2]:
            root = st.vals.get(op[1])
            pty = self.ty_of_place((op[1], op[2]))
            if (root is not None and root.own == "O" and self.fn.vars[op[1]].kind == "temp"
                    and pty is not None and pty[0] not in VIEW_TYPES
                    and (self.T.owning(pty) or pty[0] == "closure")
                    and (pty[0] == "closure" or self.T.copyable(pty)
                         or not getattr(self.fn.vars[op[1]], "kept", False))):
                # a field read off a temporary leaves it: whatever takes the
                # read owns it, and the temporary's rest is released where
                # its statement ends (MEMORY.md §7.5 table, h323). Not one
                # with no copy where codegen keeps the temporary to the end
                # of the scope (a struct with a destructor of its own, which
                # runs on the whole value, or a field that may view another):
                # a lend of the temporary (AGORA-1475)
                mine = {l for l in av.loans if self.loans.get(l, (None,))[0] == (op[1], op[2])}
                av = AV("O", av.loans - mine, (), av.held)
        if stored and op[0] == "v" and not op[2] and av.own == "O" and self.ho_on(av) and self.fn.vars[op[1]].kind == "local":
            av = self.ho_goes(st, op[1], line)
        if stored and not is_ret and op[0] == "v" and not op[2] and av.own == "L" and op[1] in self.read_clos:
            # (a closure read for a field that stands before one that runs
            # statements: the literal owns a copy of it, as of one that is
            # stored by its name)
            av = AV("O", (), (), self.closure_owned(av.held))
            st.vals[op[1]] = av
        if op[0] == "v" and not op[2] and av.own in ("O", "P"):
            vid = op[1]
            src = st.vals[vid]
            vty = self.fn.vars[vid].ty
            raw = vty is not None and vty[0] in VIEW_TYPES
            to_view = dest_ty is not None and dest_ty[0] == "s" and vty is not None and vty[0] != "s"
            dv = self.fn.vars[dest_vid] if dest_vid is not None else None
            if self.T.nodrop(vty) and (src.own == "P" or (
                    # (…or a binding of one, given another name or read where it
                    # stands for an argument or a field, `let t use w`: `t`
                    # holds what `w` does there. AGORA-1926, 1929)
                    dv is not None and dest_vid not in self.join_temps
                    and self.fn.vars[vid].kind != "temp" and not is_ret and not stored)):
                # a parameter with nothing to release (a struct of views and
                # numbers, an option of one): its new holder is given a copy
                # of its words, which holds the views it holds and nothing of the
                # parameter itself (MEMORY.md §2.13)
                av = AV("O" if src.held else "N", (), (), src.held)
                if dest_vid is not None:
                    self.copy_of[dest_vid] = self.copy_of.get(vid, vid)
            elif to_view:
                av = AV("L", {self.loan(st, site, (vid, ()), "view")}, {(vid, ())}, frozenset())
            elif (src.own == "O" and dv is not None and dv.kind == "temp" and dest_vid not in self.join_temps
                  and self.fn.vars[vid].kind != "temp" and not is_ret and not stored and self.T.wraps_text(vty)):
                # (…read there too, an option of a raw string views what the
                # binding's does: a string of its own cannot be stored in one.
                # AGORA-1926)
                av = AV("L", src.loans, {(vid, ())}, src.held)
            elif (dv is not None and dv.kind == "temp" and dest_vid not in self.join_temps and vty is not None
                  and vty[0] == "closure" and self.fn.vars[vid].kind != "temp" and not is_ret and not stored):
                # (…and a closure is lent out of its binding)
                self.read_clos.add(dest_vid)
                av = AV("L", {self.loan(st, site, (vid, ()), "view")} | set(src.loans), {(vid, ())}, src.held)
            elif (src.own == "O" and vty is not None and vty[0] == "s" and self.fn.vars[vid].kind != "temp"
                  and dv is not None and dv.mut and dv.kind == "local" and not is_ret
                  # (a slot born from a view is a cursor: given a cursor
                  # that owns its value on some paths only, it is pointed
                  # at it. A slot born owning takes a copy of whatever it
                  # is given, and any slot one of an owned binding.)
                  and (self.rawown(vid) or not src.loans or dest_vid not in self.cursor_slots)):
                # `: ~ s y x`, x an owned raw string: a slot of its own is
                # given a copy of the text where x owns it on every run
                # (MEMORY.md §7.6, owned string slots), and views it where a
                # call says per run whose it is: an owner that borrows x
                own_slot = self.rawown(vid) or dest_vid in self.own_slots
                av = AV("O", () if own_slot else {self.loan(st, site, (vid, ()), "view")} | set(src.loans), (),
                        frozenset() if own_slot else src.held)
            elif (src.own == "O" and not src.loans and vty is not None and vty[0] == "s"
                  and (self.fn.vars[vid].kind == "local" or self.sink_text(vid)) and dv is not None and dv.kind == "temp"
                  and dest_vid in self.join_temps and dest_vid not in self.block_temps and not is_ret and not stored
                  and self.fn.vars[vid].depth <= dv.depth):
                # (AGORA-1926: a temporary that only reads the binding, for an
                # argument, is a view of it)
                # a join whose arm is an owned raw string of a binding that
                # lives on hands the join a copy of its text where that owns
                # it on every run (MEMORY.md §7.6, owned string slots), and a
                # view of it otherwise
                av = AV("O", () if self.rawown(vid) else {self.loan(st, site, (vid, ()), "view")}, (), frozenset())
            elif (stored and vty is not None and vty[0] == "closure" and self.fn.vars[vid].kind != "temp"
                  and not is_ret):
                # a closure binding (or parameter) stored into a literal:
                # the literal owns a copy of it (MEMORY.md §7.5, agora #173)
                av = AV("O", (), (), self.closure_owned(src.held))
            elif (src.own == "P" and vid in self.pidx and self.fn.modes[self.pidx[vid]] == "sink"
                  and not is_ret and not raw and not lend_owner(vid)):
                # a `sink` parameter is the function's own: handed to a new
                # holder, it moves there
                av = self.move_out(st, vid, line)
            elif (src.own == "P" and getattr(self.fn.vars[vid], "byref", False) and vid in self.pidx
                  and self.pidx[vid] < self.ncap and dv is not None and dv.kind != "temp" and not raw and not stored
                  and vty is not None and vty[0] != "closure" and self.T.owning(vty) and not is_ret
                  and not lend_owner(vid)):
                # a capture taken by pointer is the frame's binding itself,
                # reached with its drop flag: handed by name to another
                # binding it moves, as it does in its own frame (agora #634)
                av = self.move_out(st, vid, line)
            elif (src.own == "P" and stored and vid in self.pidx and self.pidx[vid] < self.ncap
                  and not getattr(self.fn.vars[vid], "byref", False) and not raw and vty is not None
                  and vty[0] != "closure" and self.T.owning(vty) and not self.T.copyable(vty)):
                # a capture with no copy, stored into a literal by the
                # closure's body: it moves out of the closure, which may run
                # once (run again, it panics; MEMORY.md §7.5, h222)
                av = self.move_out(st, vid, line)
            elif src.own == "P" or (self.fn.vars[vid].kind != "temp" and (
                    # (an owned slice moves its buffer to whatever is given
                    # it, as any owner does: MEMORY.md §2.1, §2.2)
                    (raw and not is_ret and vty[0] != "slice"
                     # (a join's temporary given an arm's own raw string
                     # takes it: the arm's binding ends before the join does)
                     and not (dv is not None and dv.kind == "temp" and not lend_owner(vid)
                              and self.fn.vars[vid].depth > dv.depth))
                    or lend_owner(vid))):
                # a parameter is lent to its new name (the caller owns it); an
                # owned raw string or slice is viewed, not moved
                # (…and one that is a view on some paths is that view there)
                # (…and what an owner borrows on some runs is borrowed through
                # its new name there)
                more = src.loans if src.own == "O" else frozenset()
                av = AV("L", {self.loan(st, site, (vid, ()), "view" if raw else "handle")} | set(more),
                        {(vid, ())}, src.held)
            else:
                if ((stored or is_ret and self.fn.vars[vid].kind != "temp" or named and dest_vid is None) and self.join_lends(st, vid, 1 if is_ret else 2)
                        or (stored or named and dest_vid is None and self.fn.vars[vid].kind != "temp") and not is_ret
                        and self.call_lends(vid, src)):
                    self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                    return av
                if stored and not is_ret and self.maybe_lent(st, vid):
                    self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                # (a second name given on to another by `:` or `=` is one more
                # name: what owns the value keeps it)
                if (stored or named and (vid in self.join_bound or vid in self.join_lent)) and dest_ty is not None:
                    self.owners_given(st, vid, line, is_ret)
                # (what an arm of the join handed back names goes with it, a
                # binding with what that selected)
                went = self.arms_go(st, src, line, what) if is_ret and self.fn.vars[vid].kind == "temp" else set()
                av = self.without(self.move_out(st, vid, line), went)
                if is_ret and self.moved_from:
                    av = self.own_views_leave(st, av)
        if (op[0] == "v" and not op[2] and av.own == "L" and op[1] in self.call_mixed
                and self.fn.vars[op[1]].kind == "temp"):
            # a call's result that is the caller's own on some calls: what it
            # views of its own parts on those is its new holder's
            mine = {l for hp, l in av.held if l in self.loans and self.loans[l][0][0] == op[1]}
            if mine:
                self.moved_from = (op[1], mine)
                if is_ret:
                    av = self.own_views_leave(st, av)
        if (is_ret and av.own == "L" and av.call and dest_ty == ("s",) and op[0] == "v" and not op[2]
                and self.fn.vars[op[1]].kind == "temp" and av.loans
                and self.text_of_local(st, av)):
            # the text of a local String (or of an owned raw string) - a
            # local's field too, whatever the local borrows -, as a call
            # handed it back: the caller is given a copy of it, its own
            # (MEMORY.md §7.6)
            return AV("O")
        if av.held and is_ret:
            av = self.closure_takes_over(st, av, line, op[0] == "v" and self.fn.vars[op[1]].kind == "temp")
        if (av.held and is_ret and op[0] == "v" and self.fn.vars[op[1]].kind == "temp"
                and self.local_depth(AV("N", held=av.held)) > dest_depth):
            # a closure literal handed back as it is takes over what it
            # captured (§7.5); a binding of one - handed back by name, or
            # assigned to a binding that outlives its captures - holds only
            # copies of their handles (MEMORY.md §2.11, h310)
            av = AV(av.own, av.loans, av.alias,
                    self.closure_owned(av.held, ret=True, itself=dest_ty is not None and dest_ty[0] == "closure"), av.call)
        if (dest_vid in self.own_slots and (av.loans and av.own in ("L", "O") or av.own == "N") and not is_ret
                and not stored and dest_ty == ("s",)):
            # a string binding that owns its value from birth takes its own
            # copy of any value that is not fresh: it holds no view of where
            # the value came from (MEMORY.md §7.6, owned string slots)
            return AV("O")
        own_block = dest_vid is not None and self.refers_to_block(av, dest_vid)
        if dest_ty == ("s",) and av.loans and not stored and (is_ret or dest_vid is not None):
            av = self.raw_told(st, av, None if is_ret else dest_vid)
            own_block = dest_vid is not None and self.refers_to_block(av, dest_vid)
        if is_ret and av.own == "L" and av.alias and op[0] == "v" and not op[2]:
            # what a `?` / `??` or a value block selected among this
            # frame's owners goes to the caller with the return: the one
            # selected moves out (MEMORY.md §2.2); a parameter it may be
            # instead is lent, as before
            # (a view handed back - `s`, a slice - selects an owner only
            # where the owner is itself one: an owned raw string, an owned
            # slice. A view of a String's buffer owns nothing.)
            viewish = dest_ty is not None and dest_ty[0] in VIEW_TYPES
            # (nor is a FIELD of one, of a type with a copy: the local is
            # dropped, fields and all, and the caller gets a copy)
            copied = dest_ty is not None and not viewish and self.T.copyable(dest_ty)
            mine = [a for a in av.alias if (st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                                            and not (a[1] and copied)
                                            and op[1] not in self.vcopy_temps and op[1] not in self.via_name
                                            and (self.fn.vars[a[0]].kind != "param" or self.sink_text(a[0])) and "*" not in a[1]
                                            and (not viewish or ((self.ty_of_place(a) or ("?",))[0] == dest_ty[0]
                                                                 and self.named_directly(av, a)))
                                            # (with a call's lend on another arm: only an owner
                                            # the join names itself, and no call lends out of;
                                            # AGORA-869)
                                            and (not av.call or (self.named_directly(av, a)
                                                                 and not self.call_lent_of(av, a[0]))))]
            if (mine and self.fn.vars[op[1]].kind == "temp" and any(a[1] for a in mine)
                    and dest_ty is not None and dest_ty[0] not in VIEW_TYPES and self.T.owning(dest_ty)
                    and not self.T.copyable(dest_ty)):
                # (…a FIELD of one is no owner it selects: the local is
                # dropped, fields and all, on the way out - the field is
                # copied for the caller, and this one has no copy; agora #180)
                self.err(line, f"{what}: hands back a field of a local, which is released on the way out, "
                               f"and the field cannot be copied")
                return av
            if mine and self.fn.vars[op[1]].kind == "temp":
                gone, lent, lent_of, went = set(), frozenset(), frozenset(), set()
                for a in mine:
                    gone |= {l for l in av.loans if self.loans.get(l, (None,))[0][0:1] == (a[0],)}
                    if not a[1] and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O":
                        # (…with what one that owns its value on some runs
                        # borrows on the others: `^ { e }` hands that back as
                        # `^ e` does)
                        if self.join_lends(st, a[0], 1):
                            self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                        went |= self.owners_given(st, a[0], line, is_ret)
                        am = self.move_out(st, a[0], line)
                        # (not the payload a `??` arm bound of an option that is
                        # this function's own: the arm that selects it takes it
                        # out there, `^ ? c a y`, and what it borrows is of the
                        # arms that do not)
                        if not (a[0] in self.payload_bound and not self.fn.vars[a[0]].mut
                                and all(self.owned_outright(st, self.loans[l][0][0]) for l in am.loans if l in self.loans)):
                            lent |= am.loans
                            lent_of |= am.alias if am.loans else frozenset()
                    self.effect(st, a, "replace", line)
                    if not a[1]:
                        st.vals[a[0]] = AV("M" if len(av.alias) == 1 else "X")
                rest = av.loans - gone
                av = self.without(AV("L", rest | lent, (av.alias - set(mine)) | lent_of, av.held, av.call), went)
                if not av.loans or lent:
                    av = AV("O", av.loans, av.alias, av.held, av.call)
        # (a value that is its own on some paths and a lend on others - a
        # join of a fresh value and a borrowed one - is copied on the paths
        # that lend it, where its new holder outlives what it borrows)
        mixed = av.own == "O" and av.loans
        if (named and dest_vid is not None and not is_ret and not to_temp and not keep_lend and (av.own == "L" or mixed)
                and self.local_depth(AV("L", av.loans, av.alias)) > dest_depth):
            # (no copy is made of what an owner here gives up: one an arm
            # selected ends before the new holder does, and hands its value on)
            av = self.selected_go(st, av, op[1] if op[0] == "v" else None, dest_depth, line, dest_ty)
            mixed = av.own == "O" and av.loans
        if (av.own == "L" or mixed) and (own_block or self.local_depth(AV("L", av.loans, av.alias)) > dest_depth):
            # (a value nurlc hands over as it is - with its owner flag, no
            # copy made - stays the lend it is on the paths it lends: its use
            # after what it borrows ended is the error, kept_lend. What it
            # holds is still checked below: a pointer into the frame is
            # refused where it is stored.)
            if keep_lend and not own_block:
                # (…but given to a holder that outlives what it borrows - an
                # `inout` parameter, an outer binding - a join's binding is
                # copied in on the runs it lends (mem_dyn_lend_copy_in), and
                # one with no copy is refused there: AGORA-953's guard,
                # AGORA-877)
                if (not is_ret and dest_ty is not None and self.T.owning(dest_ty) and not self.T.copyable(dest_ty)
                        and any(l in self.loans and self.loans[l][1] == "handle" and self.loans[l][0][0] >= 0
                                and self.loans[l][0][1]
                                and self.fn.vars[self.loans[l][0][0]].kind == "local" for l in av.loans)):
                    self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                    return av
            elif copy_ok and dest_ty is not None and self.T.copyable(dest_ty) and not self.T.is_scalar(dest_ty):
                # (the copy is made for what ends here: on the paths that
                # lend it what lives on, a join's temporary - `? c { : T z …
                # ? n z x } y` - is still a lend of that, and the owner of
                # its value on the others. What a call lent is copied
                # whole: it does not say which of its arguments it lent.)
                if own_block and to_temp and not is_ret and av.own == "L":
                    # (…for a call it is an argument of, which is lent the part)
                    self.blk_parts.setdefault(dest_vid, set()).update(
                        self.loans[l][0] for l in av.loans if l in self.loans and self.loans[l][1] == "handle"
                        and self.loans[l][0][1] and self.fn.vars.get(self.loans[l][0][0]) is not None
                        and getattr(self.fn.vars[self.loans[l][0][0]], "blk", None) == dest_vid)
                stay = {l for l in av.loans if l in self.loans
                        and self.place_stays(self.loans[l][0], dest_vid, dest_depth)} if to_temp and not is_ret and not av.call else ()
                av = AV("O", stay, {a for a in av.alias if self.place_stays(a, dest_vid, dest_depth)} if stay else (),
                        av.held)
            elif own_block and mixed and dest_ty is not None and self.T.owning(dest_ty):
                # a value block's join that is fresh on one arm and a local
                # of the block on another: the local ends with the block,
                # so its arm is copied - and this value has no copy
                # (MEMORY.md §7.6, agora #188)
                self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                return av
            elif own_block:
                return av
            elif copy_ok and not is_ret and not named:
                # a join's or block's value that cannot be copied stays a
                # lend: if what it borrows ends first, its use is the error
                return av
            elif cursor and named and not is_ret and av.own == "L" and dest_vid is not None:
                # …and so does a `: ~` cursor re-pointed at a lend: it borrows
                # whatever it is pointed at now, and its use after that ended
                # is the error, as A1's `assign` then `kill` (formal/RULES.md's
                # "a holder given a view of an inner block's local, used there")
                return av
            elif mixed and not (is_ret and any(
                    l in self.loans and isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l"
                    and self.fn.vars[self.loans[l][0][0]].kind == "local" for l in av.loans)):
                if is_ret and st.defers and dest_ty is not None and self.T.owning(dest_ty):
                    # (the local a join selected is not moved out from under
                    # a `;` block that may still release it: its arm is a
                    # lend, copied - and this value has no copy; agora #186)
                    self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
                elif (dest_ty is not None and self.T.owning(dest_ty) and not self.T.copyable(dest_ty)
                      and any(l in self.loans and self.loans[l][0][1]
                              and self.fn.vars[self.loans[l][0][0]].kind == "local" for l in av.loans)):
                    # (an arm that hands out a FIELD of a local - not the
                    # local itself, which the join moves - is a lend of it,
                    # copied at the return: and this value has no copy;
                    # agora #178)
                    self.err(line, f"{what}: a borrowed value would have to be copied here, and it cannot be copied")
            else:
                # (…a return of what a call lent out of a local of this
                # frame, on the paths that did not make a value of their
                # own, included: the local is released on the way out)
                self.err(line, f"{what}: a view of a value released before its holder escapes")
        if av.held and self.local_depth(AV("N", held=av.held)) > dest_depth and copy_ok and dest_ty is not None:
            # a part the value holds as a lend of something that ends before
            # its new holder - a payload a callee lent, a field read into a
            # literal - is copied where it can be (MEMORY.md §7.6, "borrowed
            # values are copied into owners")
            keep = set()
            for hp, l in av.held:
                if l in self.loans and self.loans[l][1] == "handle":
                    v = self.fn.vars[self.loans[l][0][0]]
                    pty = self.ty_at(dest_ty, hp)
                    if (v.kind != "param" and v.depth > dest_depth and pty is not None
                            and pty[0] not in VIEW_TYPES and self.T.copyable(pty)):
                        continue
                keep.add((hp, l))
            av = AV(av.own, av.loans, av.alias, keep, av.call)
        if is_ret and av.held and self.ret_part_moves(st, op):
            # (…a part of a local handed back moves out with the return:
            # what it holds of its own heap blocks leaves with it, and the
            # caller's result holds it, as for a whole binding - AGORA-869)
            av = AV(av.own, av.loans, av.alias, self.part_selfholds(st, av.held, op), av.call)
        if av.held and self.local_depth(AV("N", held=av.held)) > dest_depth and not (copy_ok and not is_ret and not named):
            # (a binding given a value that views a shorter-lived one is
            # refused where it is USED after that one ended, or where it
            # leaves the function holding it: a view it is pointed away
            # from in time does no harm. A pointer into the frame is
            # refused where it is stored: MEMORY.md §2.7.)
            refs = frozenset((hp, l) for hp, l in av.held if l in self.loans and self.loans[l][1] == "ref")
            # (…and so is a view given to a value whose destructor may read
            # it: an unwind may run that destructor at any point after,
            # MEMORY.md §2.14)
            udrop = (dest_ty is not None and dest_ty[0] == "named"
                     and dest_ty[1] in getattr(self.prog, "udrop", ()))
            if is_ret or not named or udrop or (refs and self.local_depth(AV("N", held=refs)) > dest_depth):
                self.err(line, f"{what}: holds a view of a value released before it")
        return av

    # -- calls -----------------------------------------------------------------
    def summary(self, name):
        if name in self.summ:
            # (a library function with no raw memory is checked as the
            # program's own (AGORA-1114), but one whose summary is declared
            # answers its callers by that declaration, as nurlc's engine
            # does (g_fc_decl): the declaration says what the walk of its
            # body cannot - what a `vec_at` lends of the elements' buffers)
            f = getattr(self.prog, "fn_file", {}).get(name)
            if f is not None and (f.startswith("stdlib/") or "/stdlib/" in f):
                if PRIMS.get(name) is not None:
                    return PRIMS[name]
                tmpl = getattr(self.prog, "fn_tmpl", {}).get(name)
                if tmpl and PRIMS.get(tmpl) is not None:
                    return PRIMS[tmpl]
            return self.summ[name]
        derived = getattr(self.prog, "derived", None)
        if derived is not None and DERIVE_FIRST and derived(name) is not None:
            return derived(name)
        if PRIMS.get(name) is not None:
            return PRIMS[name]
        # a `dyn` method's virtual callee may run any impl of the method
        impls = getattr(self.prog, "virt", {}).get(name)
        if impls:
            out = None
            pb = None
            owns = False
            for m in impls:
                sm = self.summ.get(m)
                if sm is None:
                    # (one whose summary is not here guarantees no write-back)
                    pb = set()
                    continue
                sm = boxed_facts(sm)
                out = sm if out is None else merge_summary(out, sm)
                owns = owns or sm["res"] == "own"
                # (a write-back is a guarantee: every implementation's, or
                # none - agora #870)
                pb = set(sm.get("putback", ())) if pb is None else pb & set(sm.get("putback", ()))
            if out is not None:
                out = dict(out)
                out["putback"] = sorted(pb or ())
                # (one lends what it hands back and another makes it: whose it is
                # differs by the object. AGORA-2198)
                if owns and out["res"] == "lent" and not out.get("mixed"):
                    out["mixed"] = [1]
                return out
        # a generic's instance answers as its template does
        tmpl = getattr(self.prog, "fn_tmpl", {}).get(name)
        if tmpl and PRIMS.get(tmpl) is not None:
            return PRIMS[tmpl]
        # a library function with no declared summary: what the walk
        # believes of it (derive.py)
        if derived is not None and derived(name) is not None:
            return derived(name)
        from ir import Unsupported
        raise Unsupported(f"no summary for {tmpl or name}")

    def releases_in(self, sm, k, op):
        """Does the callee give argument `k` (the operand `op`), or a part of
        it, a new value that releases the old one - a place that may hold a
        handle? A new number releases nothing, and a new element of a
        buffer is the buffer's: every copy of the handle sees it."""
        for (j, p, eff) in sm["effects"]:
            if j != k or eff != "replace" or "*" in p:
                continue
            ty = self.ty_at(self.ty_of_place((op[1], op[2])) if op[0] == "v" else None, p)
            if ty is None or ty[0] not in SCALARS:
                return True
        return False

    def may_empty(self, sm, k, op):
        """`op` is handed `inout` to a raw function that the walk's tables
        answer for: may what it owns be taken out of it, another value coming
        in - mem_replace - which no table says?  Or to a function that hands
        it on to one."""
        if not sm.get("derived") and (k, 3) not in map(tuple, sm.get("gives", ())):
            return False
        ty = self.ty_of_place((op[1], op[2]))
        return ty is not None and ty[0] not in VIEW_TYPES and self.T.owning(ty)

    def apply_call(self, st, rv, line, dest_vid=None):
        """A call - and whether it moved a `~` loop's element out: one whose
        binding is moved by it, or a part of which it took (AGORA-1073)."""
        if self.fe_walking:
            # (the element, or a part of it, handed to a parameter that takes
            # it: taken out of its slot where its type owns a handle - any
            # other value is handed over as a copy, MEMORY.md §7.6)
            _, name, ops, _site = rv
            sm = self.summary(name)
            for k in sm["consumes"]:
                # (…not an element of a slice the loop's element holds: the
                # slice keeps it, and the callee is given a copy)
                if (k < len(ops) and ops[k][0] == "v" and ops[k][1] in self.fe_walking
                        and not self.kept_element((ops[k][1], tuple(ops[k][2])), False)):
                    ty = self.ty_of_place((ops[k][1], tuple(ops[k][2])))
                    if ty is not None and self.T.owns_handle(ty):
                        if name == "dyn" and self.T.copyable(ty):
                            # (a borrowed value boxed: the box is given a
                            # copy, and the element stays - apply_call0)
                            continue
                        self.fe_note_moved(ops[k][1], line)
                        self.fe_part_viewed(st, ops[k][1], tuple(ops[k][2]), line)
        out = self.apply_call0(st, rv, line, dest_vid)
        # (...and what the callee may have stored into them before it
        # unwound: its summary's stores, applied - AGORA-1121)
        name = rv[1]
        if not getattr(st, "bottom", False) and call_may_panic(self.prog, name):
            self.unw_note(st)
            # (...and a view the call itself ended, before it may have
            # unwound - CodeRabbit on github#2569)
            ops = rv[2]
            sm = self.summary(name)
            for vid, k in self.pidx.items():
                if self.fn.modes[k] != "inout" and not (
                        self.fn.modes[k] == "cap" and getattr(self.fn.vars[vid], "byref", False)):
                    continue
                if any(op == ("v", vid, ()) and i in sm.get("credits", ()) for i, op in enumerate(ops)):
                    continue
                self.unw_ended(st, vid, name, line)
        return out

    def unw_ended(self, st, vid, name, line):
        """AGORA-1121: may storage the caller holds (`vid`) hold, where the
        call of `name` may unwind, a view of a parameter's value that ended
        in this frame? Refused: the `recover` caller would read the old
        buffer, as at a normal exit. Asked before the call and after it."""
        av = st.vals.get(vid)
        if av is None or not call_may_panic(self.prog, None if name == "the closure" else name):
            return False
        ended = [l for _, l in av.held if l in self.loans and l in st.dead and self.loans[l][1] not in ("share", "pself")
                 and self.loans[l][0][0] >= 0 and self.fn.vars[self.loans[l][0][0]].kind == "param"]
        if not ended:
            return False
        self.err(line, f"{self.vname(vid)} is the caller's and holds a view of "
                       f"{self.pname(self.loans[ended[0]][0])}, which ended, while {name} runs, "
                       f"which may unwind")
        return True

    def lib_callee(self, name):
        """A function the standard library defines: no body here, or one in
        a file of the library's (nurlc's __eng_lib_callee)."""
        f = getattr(self.prog, "fn_file", {}).get(name)
        return f is None or f.startswith("stdlib/") or "/stdlib/" in f

    def unw_note(self, st):
        """AGORA-1121: where the body may unwind, what each `inout`
        parameter and each capture by pointer holds of the parameters (a
        part viewing another part of itself too) goes into the summary's
        `stores`, as at a normal exit."""
        for vid, j in self.pidx.items():
            if self.fn.modes[j] != "inout" and not (
                    self.fn.modes[j] == "cap" and getattr(self.fn.vars[vid], "byref", False)):
                continue
            av = st.vals.get(vid)
            if av is None:
                continue
            if vid in self.stale_caps and av.own in ("M", "X"):
                self.s_gives.add((j, 1))
            for hp, lid in av.held:
                if lid in st.dead:
                    continue
                if isinstance(lid, tuple) and len(lid) == 2 and lid[0] == "clo":
                    self.s_unw_sclos.add((j, sum_held_path(hp, lid), lid[1]))
                    continue
                pl = self.param_loan(lid)
                if pl and not (pl[2] in ("held", "heldin") and pl[0] == j
                               and not self.moved_in(vid, hp, lid, pl)):
                    self.s_unw_stores.add((j, sum_held_path(hp)) + self.store_said(j, lid, pl))

    def fe_part_viewed(self, st, x, path, line):
        """Part `path` of a walked loop's element `x` is taken out of it: the
        loop releases what is left of the element at the end of the round,
        and a destructor there may not read a view of the part that went
        (MEMORY.md §2.14; nurlc's fe_part_viewed)."""
        av, ty = st.vals.get(x), self.fn.vars[x].ty
        if not path or av is None or not self.T.has_udrop(ty):
            return
        for hp, l in av.held:
            if l not in self.loans or prefix(path, hp):
                continue
            pv, pq = self.loans[l][0]
            if not any(a[0] == pv and prefix(tuple(a[1]) + path, tuple(pq)) for a in av.alias):
                continue
            for m in range(len(hp) + 1):
                dt = self.ty_at(ty, tuple(hp[:m]))
                if (dt is not None and dt[0] == "named" and f"drop__{dt[1]}" in self.prog.fns
                        and self.dtor_names(dt[1], hp[:m], hp)):
                    self.err(line, f"{self.vname(x)}'s part {'/'.join(path)} is taken out, and what is left of the "
                                   f"element is released with a view of it that a destructor reads")
                    return

    def fe_note_moved(self, x, line):
        """The loop of element `x` moves it out, or a part of it: refused
        unless the loop took its container over (AGORA-1073)."""
        self.fe_moved.add(x)
        if x not in self.fe_taken:
            self.err(line, f"{self.vname(x)} is a loop's element, moved out of a container "
                           f"the loop did not take over")

    def apply_call0(self, st, rv, line, dest_vid=None):
        """A call; and after it, a `: ~` copy of a local that owns a struct
        or an enum outright, handed `inout` to a callee that gives it or a
        part of it a new value, is that value's owner: the local it copied
        is moved (MEMORY.md §2.4, agora #135). A copy of a handle (a String,
        a Vec) is a cursor and stays one."""
        _, name, ops, site = rv
        sm = self.summary(name)
        if ops and "__dyn__" in name and 0 in sm.get("consumes", ()):
            # (a call through a trait object only lends the receiver: the
            # object still owns the value and releases it - h111)
            self.err(line, f"an impl of {name} keeps its receiver, but a call through a trait object only lends it")
        takes = self.inout_lent(st, sm, 0, ops, name, line)
        mo0 = (self.call_mo, self.call_mo_at)
        self.call_mo, self.call_mo_at = [], []
        out = self.call_mo_fix(st, self.apply_call_(st, rv, line, dest_vid), dest_vid, line)
        self.lock_let_go(st, out, line)
        self.call_mo, self.call_mo_at = mo0
        self.inout_taken(st, takes)
        return out

    def block_named(self, st, op, src):
        """Is `op` a name, by a block as well, `: String z { p }`, of a whole
        local or `sink` parameter?  Codegen moves that by it.  (A join's is given a copy, and so
        is a `: ~` one's.)"""
        if op[0] != "v" or op[2] or len(src.alias) != 1:
            return False
        e, ((x, xp),) = op[1], src.alias
        v, xs = self.fn.vars[e], st.vals.get(x)
        return (v.kind == "local" and not v.mut and e not in self.turned and e not in self.call_given
                and e not in self.join_direct and not xp and xs is not None
                and (xs.own == "O" and self.fn.vars[x].kind == "local"
                     or xs.own == "P" and self.pidx.get(x, -1) >= self.ncap and self.fn.modes[self.pidx[x]] == "sink"))

    def takeover_source(self, st, vid, clo=False):
        """The local or `sink` parameter that `vid` - a `: ~` copy of a struct or
        an enum, no handle - copied whole and still borrows, where that
        binding owns its value outright; None otherwise.  (`clo`: a closure's,
        which takes a parameter's value as well through a `:` name: given away
        so, the function takes the parameter over, as where it hands the name
        on itself.  Not what the closure holds by pointer, AGORA-1507.)"""
        # (or where a call made the copy the owner on another path, a loop's
        # earlier round or an arm: the copy there and the local moved, and
        # taken over again both agree - AGORA-1228)
        v, av = self.fn.vars[vid], st.vals.get(vid)
        again = av is not None and av.own == "O" and vid in self.io_took
        if (av is None or not (av.own == "L" or again) or av.call or len(av.alias) != 1 or not av.loans
                # (…a `:` name of a `: ~` one too, `: ~ H v a  : H z v`: a
                # closure takes it)
                or v.kind != "local" or not (v.mut or self.nc_local(vid)) or v.ty is None or v.ty[0] != "named"
                or v.ty[1] in self.prog.handle_elem or not self.T.owning(v.ty)
                # (…nor a plain struct, which has a copy: its drop stays with
                # the local, AGORA-1772)
                or self.T.copyable(v.ty)):
            return None
        (src, spath), = av.alias
        cur = st.vals.get(src)
        sink = src in self.pidx and (self.fn.modes[self.pidx[src]] == "sink"
                                     or clo and not v.mut and self.fn.modes[self.pidx[src]] == "in"
                                     and self.pidx[src] >= self.ncap)
        if (spath or cur is None or cur.loans or cur.own != ("X" if again else "P" if sink else "O")
                or again and (self.io_took[vid] != src or not av.loans.isdisjoint(st.dead))
                # (…nor a payload an arm borrows: the enum it came out of
                # releases it)
                or not (sink or (src not in self.pidx and self.fn.vars[src].kind == "local" and src not in self.enum_lent))
                # (one loan for each place that gave it the value: `? c { = v a } {}`)
                or any(self.loans.get(l) != ((src, ()), "handle") for l in av.loans)):
            return None
        return src

    def inout_lent(self, st, sm, base, ops, who, line):
        """The operands `ops` handed to `who`, the parameters of `sm` from `base`
        on. A `: ~` copy of a local that owns a struct or an enum outright,
        handed `inout` to a body that gives it or a part of it a new value,
        takes that value over: the pairs (copy, local), for inout_taken. An
        `inout` argument whose binding does not own its value otherwise - a
        `: ~` copy of another binding or of a parameter, a field read, what a
        call lends; on any path - may not go there: the callee releases the old
        value, which its owner still holds (MEMORY.md §2.4, agora #135)."""
        takes = []
        modes = sm["modes"][base:]
        for k, op in enumerate(ops):
            if op is None or op[0] != "v" or k >= len(modes) or modes[k] != "inout":
                continue
            ends = self.releases_in(sm, base + k, op)
            if not ends and not self.may_empty(sm, base + k, op):
                continue
            if op[1] in self.stale_caps:
                # (a binding a closure's body reached by pointer: that body
                # says so to whoever makes the closure, `gives`)
                self.param_given(st, op[1], 0 if ends else 2)
                continue
            if not ends and op[1] in self.pidx and self.fn.modes[self.pidx[op[1]]] == "inout":
                # (...and of a parameter handed on, this function's callers
                # are told)
                self.s_gives.add((self.pidx[op[1]], 3))
                continue
            src = self.takeover_source(st, op[1])
            if src is not None:
                takes.append((op[1], src))
        for k, op in enumerate(ops):
            if (op is None or op[0] != "v" or k >= len(modes) or modes[k] != "inout" or op[1] in self.pidx
                    or any(vid == op[1] for vid, _ in takes)
                    or not (self.releases_in(sm, base + k, op)
                            or self.may_empty(sm, base + k, op) and self.nc_local(op[1]))):
                continue
            av = st.vals.get(op[1])
            if av is None or av.own not in ("L", "O"):
                continue
            lent = [l for l in av.loans if l in self.loans and l not in st.dead and self.loans[l][1] == "handle"]
            if lent:
                self.err(line, f"{self.vname(op[1])} does not own its value: it borrows it from "
                               f"{self.pname(self.loans[lent[0]][0])}, and {who} gives what it is handed "
                               f"`inout` a new value")
        return takes

    def inout_taken(self, st, takes):
        """...after the call: each such copy owns the value, and the local it
        copied is moved."""
        for vid, src in takes:
            av, cur = st.vals.get(vid), st.vals.get(src)
            if st.bottom or av is None or cur is None or cur.own not in ("O", "P", "X"):
                continue
            st.vals[vid] = AV("O", (), (), set(av.held) | set(cur.held))
            st.vals[src] = AV("M")
            self.io_took[vid] = src
            self.rehome_views(st, src, (vid, ()))

    def pidx_of_pself(self, l):
        """The `sink` parameter a stand-in (PSELF) - or a loan made for one
        where its value went - stands for."""
        while isinstance(l, tuple) and len(l) > 1:
            if isinstance(l[0], tuple) and len(l[0]) == 2 and l[0][0] == "pself":
                return self.pidx.get(l[0][1])
            l = l[1]
        return None

    def rmoves_ret(self, st, av):
        """A return is made with value `av` (None: the function falls off its
        end): for `rmoves`, where its value holds each `sink` parameter's
        value whole, untouched since the call (its stand-in alive there,
        ret_pself), (("at", where), k); or else whether the parameter still
        holds its value untouched (its stand-in alive in it), to be released
        whole at the function's exit, with nothing of it in the result - no
        stand-in of it, nothing the parameter held: (("exit",), k); (0, k)
        where neither, one such return enough for the summary to say
        nothing of k. (Released anywhere before the exit, the callee may
        still read a view it copied out of the value - one of the caller's
        views of its own parts - after: that is no release this says.)"""
        for k, psl in self.pself_of.items():
            ats = [p for (p, kk) in self.ret_pself if kk == k]
            code = 0
            if av is not None and len(ats) == 1:
                code = ("at", ats[0])
            elif av is not None and not ats and self.rmoves_exit(st, av, k, psl):
                code = ("exit",)
            self.s_rmoves.add((code, k))
        self.ret_pself = set()

    def rmoves_exit(self, st, av, k, psl):
        vid = self.fn.params[k]
        pv = st.vals.get(vid)
        if pv is None or psl in st.dead or psl not in hloans(pv.held):
            return False
        for l in av.loans | hloans(av.held):
            if l in PSELF and self.pidx_of_pself(l) == k:
                return False
            if l in self.loans and self.loans[l][0][0] in (vid, -1 - vid):
                return False
        return not any(a[0] == vid for a in av.alias)

    def rmoves(self, sm, k, strict=False):
        """Where the callee hands back its `sink` parameter `k`'s value
        whole, nothing of it changed since the call (`rmoves`): the one path
        in its result where the returns that hand it back hold it, every
        other return releasing it whole at the callee's exit with nothing of
        it in the result; None none."""
        at = None
        for (c, kk) in sm.get("rmoves", ()):
            if kk != k:
                continue
            if c == 0 or (strict and c[0] == "exit"):
                return None
            if c[0] == "at":
                if at is not None and at != tuple(c[1]):
                    return None
                at = tuple(c[1])
        return at

    def declared(self, name):
        """Is `name`'s summary one declared for a core library function?"""
        sm = self.summary(name)
        tmpl = getattr(self.prog, "fn_tmpl", {}).get(name)
        return name not in self.summ and sm is not None and (sm is PRIMS.get(name) or (tmpl is not None and sm is PRIMS.get(tmpl)))

    def keeps_whole(self, sm, k, dest, aty):
        """Where in its result does the callee keep argument `k` whole: the
        one place its result holds what the argument held at its root that
        has the argument's type, where it changes nothing of the argument
        and stores it nowhere else; None none."""
        ats = [tuple(dp) for (dp, kk, path, kind) in sm["rholds"] if kk == k and not path and kind == "held"]
        hit = [d for d in ats if self.ty_of_place((dest, d)) == aty]
        if len(ats) != 1 or not hit:
            return None
        if any(e[0] == k for e in sm["effects"]) or any(x[2] == k for x in sm.get("stores", ())):
            return None
        return hit[0]

    def call_mo_fix(self, st, av, dest, line):
        """The arguments the call just applied took that held views of their
        own parts (call_mo): where its result holds one whole, at one path
        (call_mo_at), those views go on with it and are views of the
        result's parts there, of `dest`; anywhere else they end with the
        move, as every view of a moved owner does (A2). AGORA-869."""
        if not self.call_mo or av is None:
            return av
        for (k, ov, own, skip) in self.call_mo:
            ps = [(p, kall) for (kk, p, kall) in self.call_mo_at if kk == k]
            goes = len(ps) == 1 and dest is not None
            if goes:
                went = (dest, tuple(ps[0][0]))
                # (a stand-in that ended is ended there too)
                sub = {l: self.went("rr", l, went, self.loans[l][0][1]) for l in own}
                av, = self.arrive(st, sub, st.dead, [av])
            # (…and what else held them - a view copied out of the value and
            # stored elsewhere by the callee - holds them ended: only the
            # value that went on holds its own parts, as at a move)
            for l in own:
                if l not in st.dead:
                    st.dead = st.dead | {l}
                    self.end_set(l, (line, "replace"))
            if goes:
                av = swap_av(av, sub)
                # (…and the views other values held of it that were views
                # when it moved go on as views of that part of the result:
                # re-homed there, as at a move into a binding, rehome_views)
                sub = self.rehome_plan(st, ov, went, skip, own, [av]) if ps[0][1] else {}
                if sub:
                    av, = self.arrive(st, sub, avs=[av])
                    self.rehome_apply(st, ov, went, sub)
                    av = self.rehome_av(av, ov, went, sub) or av
        return av

    def apply_call_(self, st, rv, line, dest_vid=None):
        _, name, ops, site = rv
        sm = self.summary(name)
        pbk = {0} if name == "mem_put_back" else set(sm.get("putback", ()))
        if pbk:
            # a copy written back into its slot (`mem_put_back`, or a callee
            # that does it for this argument on every way out): a parameter
            # handed there is written back on this path - this function's
            # own `putback` answer, which holds on every way out (pbd) -
            # and, not inside a `;` block that may run on some paths only,
            # what its field's reader was handed is that reader's alone
            # (agora #870)
            back = {ops[k][1] for k in pbk if k < len(ops) and ops[k][0] == "v" and not ops[k][2]}
            if not self.in_defer:
                # (a `;` block may run on some paths only: no credit)
                st.pbd = st.pbd | {self.pidx[b] for b in back if b in self.pidx}
            if st.pb and not self.in_defer:
                for (pv, _, pp) in sorted(p for p in st.pb if p[0] in back):
                    cv = st.vals.get(pv)
                    rd = {frozenset({(pv, pp)})}
                    if cv is not None:
                        rd.add(frozenset((a, tuple(ap) + tuple(pp)) for a, ap in cv.alias))
                    first = None
                    for ow in sorted(st.vals):
                        ov = st.vals[ow]
                        if ow == pv or ov is None or ov.own != "L" or self.read_of.get(ow) != (pv, tuple(pp)) or ov.alias not in rd:
                            continue
                        if first is None:
                            # (the first reader owns the old value outright:
                            # the slot has the copy's new one now)
                            first = ow
                            al = ov.alias
                            def into_slot(ln_, al=al):
                                tg = self.loans.get(ln_, (None,))[0]
                                return tg is not None and any(tg[0] == a and prefix(tuple(tg[1]), tuple(ap)) for a, ap in al)
                            st.vals[ow] = AV("O", frozenset(x for x in ov.loans if not into_slot(x)), frozenset(), ov.held)
                        else:
                            # (a later reader borrows from the first, as at a
                            # hand-over - one value has one owner)
                            at = (first, ())
                            st.vals[ow] = AV("L", frozenset({self.loan(st, ("ho", ow, first), at, "handle")}),
                                             frozenset({at}), ov.held)
                st.pb = frozenset(p for p in st.pb if p[0] not in back)
            if st.cop and not self.in_defer:
                # (a copy written back into its slot: what it was given
                # through itself is the slot's now, not the copy's)
                self.cop_home(st, frozenset(p for p in st.cop if p[0] not in back))
        if name in self.prog.fns or call_may_unwind(name):
            self.unwind_check(st, ops, line, name, sm)
        avs = []
        for i, op in enumerate(ops):
            av = self.read(st, op, line, (site, i), f"argument {i + 1} of {name}")
            if i in sm["elems"] and av.own != "N":
                self.check_live(st, av, line, f"argument {i + 1} of {name}", held=True)
                for a in av.alias:
                    if a[0] in self.pidx:
                        self.s_elems.add(self.pidx[a[0]])
            avs.append(av)
        self.args_released(st, sm, ops, avs, line, name)
        # a call may not change what another of its arguments views (A2: a
        # call's arguments are frozen for its duration)
        # (an argument the call stores by value where it replaces is read -
        # copied, or taken out of the old value - before the old value goes:
        # a lend of the element given back to the same element)
        stored_back = {(j, src) for (j, dp, src, pth, kind) in sm["stores"] if kind == "value"}
        for (k, path, eff) in sm["effects"]:
            if k >= len(ops) or ops[k][0] != "v":
                continue
            place = (ops[k][1], ops[k][2] + tuple(path))
            for m, av in enumerate(avs):
                if eff == "replace" and (k, m) in stored_back:
                    continue
                # (…nor an argument the call writes back into the slot it was
                # read from (`putback`): a copy written back over what it
                # views is the point of the call - agora #870)
                if m in sm.get("putback", ()) and eff == "replace" and "*" in tuple(path):
                    # (only the write-back's own store into an element)
                    continue
                # (…nor an argument the callee takes over and hands back whole
                # in its result, nothing of it changed: what it views of its
                # own parts goes there with it - `rmoves`, call_mo_fix; the
                # move is all the whole-value change is - AGORA-869)
                if (m == k and eff == "replace" and not tuple(path) and name in self.summ
                        and self.rmoves(sm, k) is not None):
                    continue
                if m != k and any(self.would_kill(st, pl, eff, av.loans | hloans(av.held))
                                  for pl in [place] + (self.lit_places(avs[k], tuple(path)) if k < len(avs) else [])):
                    # (…a literal's field that took a binding in is that
                    # binding: another argument viewing the binding views
                    # what the call changes there)
                    self.err(line, f"{name}: argument {m + 1} views what the call changes through argument {k + 1}")
                elif m == k and any(self.would_kill(st, pl, eff, hloans(
                        # (…save a view held inside the part a library
                        # function replaces or releases, which goes with it:
                        # it reads nothing of the old part after - `rc_set`
                        # over a payload whose field views a sibling field,
                        # `btree_set` over the entries of a tree whose values
                        # each view their own buffer; AGORA-869, AGORA-1490)
                        {(hp, l) for hp, l in av.held if not prefix(tuple(path), hp)}
                        if (self.declared(name) or self.lib_callee(name)) and eff in ("replace", "drop", "take") else av.held))
                                    for pl in [place] + self.lit_places(av, tuple(path))):
                    # A2: an argument is frozen for the call - a part of it may
                    # not view what the call changes in another part
                    # (…a literal's field that took a binding in is that
                    # binding: what the call changes there is what the
                    # literal's views of the binding view - `( use @ S { sv b
                    # } )`, `( eat @ P { o 0 } )` with o viewing its own buf;
                    # A2.CallT.not_self_view, agora #563)
                    self.err(line, f"{name}: a part of argument {k + 1} views what the call changes in it")
        # a closure that changes what it captured is a second route to it: it
        # may not meet another argument that reaches that capture (§2.4, §2.11)
        inv = sm.get("invokes")
        for k, av in enumerate(avs):
            for place, eff in self.closure_capture_effects(av):
                for m, other in enumerate(avs):
                    if m == k:
                        continue
                    reach = any(a[0] == place[0] and (prefix(a[1], place[1]) or prefix(place[1], a[1]))
                                for a in other.alias)
                    reach = reach or (ops[m][0] == "v" and ops[m][1] == place[0]
                                      and (prefix(ops[m][2], place[1]) or prefix(place[1], ops[m][2])))
                    if reach or self.would_kill(st, place, eff, other.loans | hloans(other.held)):
                        self.err(line, f"{name}: the closure in argument {k + 1} changes "
                                       f"{self.pname(place)}, which argument {m + 1} also reaches")
                    elif ((inv is None or k in inv) and ops[m][0] == "v" and eff in ("realloc", "drop", "replace")
                          and {t for t, _ in self.shared_tails(place)}
                          & (self.T.shared_in(self.ty_of_place((ops[m][1], ops[m][2])))
                             # (…or the argument is a lend out of such a
                             # payload: `( rc_get r )` beside a closure that
                             # grows it through another share)
                             | {t for a in other.alias for t, _ in self.shared_tails(a)})):
                        # the callee runs it, and it changes the payload of
                        # a shared handle another argument may be a handle
                        # on: what the callee views through that argument
                        # ends under it (MEMORY.md §2.2, §2.11, agora #736)
                        self.err(line, f"{name}: the closure in argument {k + 1} changes "
                                       f"{self.pname(place)}, and argument {m + 1} may be another handle on it")
        # a closure several threads may run at once changes nothing it
        # captured (MEMORY.md §6.5)
        for k in sm.get("shares", ()):
            # (…and a parameter of this function handed to it, whole or
            # inside the value: this function shares it - its callers ask
            # the same of the closures they hand it)
            if k < len(avs):
                self.s_shares |= self.param_roots(avs[k], ops[k] if k < len(ops) else None)
            if k < len(avs) and self.closure_capture_effects(avs[k]):
                self.err(line, f"{name}: the closure in argument {k + 1} changes what it captured, "
                               f"and several threads may run it at once")
        # an `inout` argument is the callee's alone for the call: no other
        # argument is the same binding, a part of it, or a lend of it
        # (MEMORY.md §2.4)
        # (a change inside a shared handle's payload is a change to the one
        # object every share reaches, not to this argument: `regions`)
        # (…nor is a number written into a buffer's element: it ends nothing
        # another argument views, every holder of the buffer sees it)
        ch_eff = {(k, tuple(p)) for (k, p, eff) in sm["effects"] if eff in ("realloc", "drop", "replace", "take")
                  and not (k < len(ops) and ops[k][0] == "v" and self.shared_tails((ops[k][1], ops[k][2] + tuple(p))))
                  and not (eff == "replace" and "*" in p and k < len(ops) and ops[k][0] == "v"
                           and self.scalar_place((ops[k][1], (ops[k][2] + tuple(p))[:PATH_MAX])))}
        changed = {k for k, p in ch_eff}
        for k, mode in enumerate(sm["modes"][:len(ops)]):
            # (…nor is one the callee changes without saying `inout`: the
            # buffer it moves is the other argument's too. An `inout` one it
            # gives no new value that releases or moves anything - it only
            # reads it, or writes numbers into it - ends nothing another
            # argument views: `__tpl_seg_eq inout r … nm`, nm read out of r)
            if k not in changed or ops[k][0] != "v":
                continue
            if mode != "inout" and k in sm.get("putback", ()):
                # (a copy written back into its slot is not changed by the
                # call: it is stored as it is - agora #870)
                continue
            _, vid, path = ops[k]
            kpaths = {p for j, p in ch_eff if j == k}
            by_value = {src for (j, dp, src, pth, kind) in sm["stores"] if kind == "value" and j == k}
            for m, op in enumerate(ops):
                if m == k or (mode != "inout" and m in by_value):
                    # (an argument the callee keeps by value is read - copied
                    # or taken - before it changes the other)
                    continue
                if mode != "inout" and m in sm.get("putback", ()) and self.only_elem_replace(sm, k):
                    # (…or writes back into the slot it was read from - the
                    # copy over what it views is the point - where all the
                    # call changes of the other is an element's value,
                    # agora #870)
                    continue
                if op[0] == "v":
                    oty = self.ty_of_place((op[1], op[2]))
                    if oty is not None and self.T.is_scalar(oty):
                        # (a number read out of it is a copy made before the call)
                        continue
                # (the changed argument is its place and what it is a
                # cursor or a lend of: `( walk t cur )`, cur a `: ~` cursor
                # of t, grows the buffer t is - agora #589)
                roots = {(vid, tuple(path))} | {(a[0], tuple(a[1])) for a in avs[k].alias}
                mine = ({(op[1], tuple(op[2]))} if op[0] == "v" else set()) | {(a[0], tuple(a[1])) for a in avs[m].alias}
                # (…where the call changes it: a part of it the call gives
                # no new value, and moves or releases nothing in or above,
                # read for the call beside it - `( mv m . m x )`, the callee
                # writing only `. m tag` - is ended by nothing the call does,
                # as the caller's own loans of that part are not: the
                # effects, by path, MEMORY.md §2.4)
                at = [(r[0], (tuple(r[1]) + tuple(p))[:PATH_MAX]) for r in roots for p in kpaths]
                same = any(r[0] == q[0] and (prefix(q[1], r[1]) or prefix(r[1], q[1])) for r in at for q in mine)
                lend = False
                if same or lend:
                    self.err(line, f"{name}: argument {k + 1} is handed over to be changed (`inout`), "
                                   f"and argument {m + 1} reaches it too")
                    break
                # (…or what the call changes inside a part of it that is a
                # view - a grow through an element of one of the slices a
                # `Vec` of slices holds - is what argument m reaches: the
                # change is to what that view points into, agora #933)
                thru = self.changed_in_views(sm, k, vid, path, avs[k])
                # (…what argument m reaches is also what the views and handles
                # its value holds point into: a slice in a field of a struct
                # passed beside the changed argument)
                reach = mine | {tuple(self.loans[l][0][:2]) for hp, l in avs[m].held
                                if l in self.loans and self.loans[l][1] in ("view", "handle")
                                and self.loans[l][0][0] >= 0}
                hit = next((q for q in thru for r in reach
                            if r[0] == q[0] and (prefix(q[1], r[1]) or prefix(r[1], q[1]))), None)
                if hit is not None:
                    self.err(line, f"{name}: argument {k + 1} holds a view of {self.pname(hit)}, which the call "
                                   f"may change, and argument {m + 1} reaches it too")
                    break
        # an `inout` argument beside a closure argument that captured it: the
        # callee can reach one value under two names (MEMORY.md §2.4)
        for k, mode in enumerate(sm["modes"][:len(ops)]):
            if mode != "inout" or ops[k][0] != "v":
                continue
            roots = {(ops[k][1], tuple(ops[k][2]))} | {(a[0], tuple(a[1])) for a in avs[k].alias}
            hit = None
            for m, av in enumerate(avs):
                if m == k or hit is not None:
                    continue
                for base, _ in self.closures_in(av):
                    n = len(base)
                    for hp, l in av.held:
                        if (hp[:n] == base and len(hp) == n + 1 and hp[n].startswith("^") and hp[n] not in CLO_BODY
                                and l in self.loans):
                            q = self.loans[l][0]
                            if any(r[0] == q[0] and (prefix(q[1], r[1]) or prefix(r[1], q[1])) for r in roots):
                                hit = m
            if hit is not None:
                self.err(line, f"{name}: argument {k + 1} is handed over to be changed (`inout`), "
                               f"and the closure in argument {hit + 1} captured it too")
        for k, op in enumerate(ops):
            # (a later reader of a replaced field: on the runs it reads a
            # binding that took the old value, it is a second name of that
            # binding's value. A `sink` that releases it would release the
            # owner's; one that keeps it takes the owner over through it, as
            # below, where it borrows on every run. Its value, that is: a
            # view of it kept leaves the value, and the owner, where they are)
            if op[0] != "v" or op[2] or self.fn.vars[op[1]].kind != "local" or not self.ho_on(avs[k]):
                continue
            kept = any(r[1] == k for r in sm.get("rholds", ())) or any(x[2] == k for x in sm.get("stores", ()))
            if k < len(sm["modes"]) and sm["modes"][k] == "sink" and not kept:
                if avs[k].own == "O" or any(a[1] for a in avs[k].alias):
                    self.err(line, f"{name} takes {self.vname(op[1])}, which is a borrow of another binding's value")
            elif avs[k].own == "O" and (k in sm["consumes"] or any(x[2] == k and not x[3] and x[4] == "value"
                                                                   for x in sm.get("stores", ()))):
                avs[k] = self.ho_goes(st, op[1], line)
        for k, op in enumerate(ops):
            if op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "temp" and (
                    k in sm["consumes"] or any(x[2] == k and not x[3] and x[4] == "value" for x in sm.get("stores", ()))):
                if (self.sel_taken(st, op[1], line, k < len(sm["modes"]) and sm["modes"][k] == "sink")
                        or op[1] not in self.join_temps and self.call_lends(op[1], st.vals[op[1]])):
                    self.err(line, f"{name} takes a borrowed value that cannot be copied")
                if op[1] in self.join_temps:
                    avs[k] = st.vals[op[1]]
            elif (op[0] == "v" and not op[2] and self.blk_parts.get(op[1]) and st.vals[op[1]].own == "O"
                  and not st.vals[op[1]].loans):
                # a value block's temporary, its value a part of a local of the
                # block, is an argument the callee only reads: no copy is made
                # for it, the callee is lent the part, and so is whoever is
                # handed it back (AGORA-1641)
                parts = sorted(self.blk_parts[op[1]])
                avs[k] = st.vals[op[1]] = AV("L", {self.loan(st, ("blk", op[1], j), pl, "handle") for j, pl in enumerate(parts)},
                                             set(parts), st.vals[op[1]].held)
            if (self.tmp_pays and op[0] == "v" and not op[2] and (
                    k in sm["consumes"] or any(x[2] == k and not x[3] and x[4] == "value" for x in sm.get("stores", ())))
                    and self.kept_pay(st, op[1])):
                self.kept_pay_err(line, op[1], name)
        self.joined_args(st, ops, line)
        # consumed arguments
        copied = set()
        # (…and the ones moved into it here: what they held is in `avs`; what
        # each came out as, with the views of its own parts, for a store below)
        cmoved = {}
        for k in sm["consumes"]:
            if k >= len(ops):
                continue
            op = ops[k]
            # a binding taken into a literal argument, beside another
            # argument that views it: `( use2 @ S { b 0 } sv )`, as `( use3
            # b sv )` is - inside the call the two are unrelated names
            # (agora #926)
            if op[0] == "v" and self.fn.vars[op[1]].kind == "temp":
                for m, av in enumerate(avs):
                    if m == k:
                        continue
                    hit = self.views_into(av, self.handle_places(avs[k]))
                    if hit is not None:
                        self.err(line, f"{name} takes {self.vname(hit)} in argument {k + 1} "
                                       f"while argument {m + 1} views it")
                        break
            if (avs[k].own == "O" and avs[k].loans and op[0] == "v"
                    and (avs[k].call or (op[1] in st.vals and st.vals[op[1]].call) or op[1] in self.call_binds
                         or self.call_lends(op[1], avs[k]) or self.join_lends(st, op[1]))
                    and (self.join_lends(st, op[1]) or (k < len(sm["modes"]) and sm["modes"][k] == "sink")
                         or any(r[1] == k for r in sm.get("rholds", ()))
                         or any(x[2] == k for x in sm.get("stores", ())))):
                # a binding of what a call lends on some runs only, handed to
                # a callee that takes it: on the runs the call lent, it is a
                # copy of a handle its owner keeps, and a value with no copy
                # cannot stand in - refused as for one the call always lends
                # (the engine's FX_CALL_BIND rule, agora #902)
                # (one with a copy is copied there, the binding's lent bit:
                # a `sink` releases the copy and the owner its value, so it
                # is handed to a `sink` as a value it owns is, AGORA-869)
                ty = self.ty_of_place((op[1], op[2]))
                if (ty is not None and ty[0] not in VIEW_TYPES and self.T.owns_handle(ty)
                        and not self.T.copyable(ty)):
                    self.err(line, f"{name} takes a borrowed value that cannot be copied")
            if op[0] == "v" and not op[2]:
                for m, av in enumerate(avs):
                    if m != k and (any(a[0] == op[1] for a in av.alias) or
                                   any(self.loans.get(l, ((None,), None))[0][0] == op[1] for l in av.loans)):
                        self.err(line, f"{name} takes {self.vname(op[1])} while argument {m + 1} still reads it")
                cur = st.vals.get(op[1])
                cv = self.fn.vars[op[1]]
                if cur and cur.own in ("O", "P") and cv.kind != "temp" and cv.ty is not None and cv.ty[0] == "closure":
                    # a closure binding handed to a keeper: the keeper has a
                    # copy, the binding keeps its own (MEMORY.md §7.5)
                    copied.add(k)
                    continue
                if (cur and cur.own in ("O", "P") and cv.kind != "temp" and cv.ty is not None
                        and (cv.ty[0] == "s" or cv.ty == ("opt", ("s",)))
                        and not (cv.ty[0] == "s" and self.cg_takes(name, k))):
                    # a raw string in a binding that owns it, or a parameter's
                    # (or an option of one): a keeper copies it, the binding keeps its buffer
                    # (MEMORY.md §7.6) - but a parameter codegen hands it
                    # over to takes the binding's own buffer and empties the
                    # binding: it moves, as any owner handed to a `sink` (an
                    # option's raw string is a view of one something else
                    # owns, §2.13: codegen copies the option, the binding
                    # keeps it)
                    copied.add(k)
                    continue
                if (cur and cur.own == "P" and op[1] in self.pidx and self.fn.modes[self.pidx[op[1]]] == "inout"
                        and self.inout_empties(op[1]) and not self.T.is_scalar(cv.ty)):
                    # an `inout` parameter handed whole to a consumer goes
                    # with it: codegen hands the value over and leaves the
                    # caller's slot empty (a null handle, an option's `F`:
                    # __nurl_zero_if, __place_empties) -
                    # taken out of the caller's binding until it is given a
                    # value again; a caller reading it after the call reads
                    # the empty slot (h977-h983, AGORA-877; it was a copy,
                    # agora #776). What the caller lent out of it ends.
                    self.s_effects.add((self.pidx[op[1]], (), "replace"))
                    self.effect(st, (op[1], ()), "replace", line)
                    st.gone = st.gone | {(op[1], ())}
                    continue
                if (cur and cur.own == "P" and op[1] in self.pidx and self.fn.modes[self.pidx[op[1]]] == "in"
                        and name == "dyn" and cv.ty is not None and self.T.copyable(cv.ty)):
                    # `dyn Trait p`, p a parameter the caller keeps: the box
                    # is given a copy, where one can be made (MEMORY.md §1,
                    # trait objects own their value)
                    copied.add(k)
                    continue
                if (cur and cur.own == "P" and op[1] in self.pidx and self.pidx[op[1]] < self.ncap
                        and (getattr(cv, "iocap", False) or not getattr(cv, "byref", False)) and cv.ty is not None
                        and self.T.copyable(cv.ty) and not self.T.is_scalar(cv.ty)
                        and (getattr(cv, "iocap", False) or k < len(sm["modes"]) and sm["modes"][k] == "in")):
                    # a closure's capture that has a copy, handed to a
                    # function that keeps its `in` parameter: it is given a
                    # copy, and the closure keeps its own (MEMORY.md §7.5,
                    # agora #796). (A `sink` takes the capture itself - save
                    # an `inout` parameter's of the function that made the
                    # closure, which stays the caller's: a copy too,
                    # AGORA-1526.)
                    copied.add(k)
                    continue
                if cur and cur.own in ("O", "P"):
                    if cur.own == "O" and op[1] in self.join_temps:
                        st.vals[op[1]] = self.without(cur, self.sinks_go(st, cur, line))
                    if cur.own == "O" and cur.alias and self.fn.vars[op[1]].kind == "temp":
                        # (a join's temporary that owns its value on some paths
                        # and selects owners on the others: the consumer takes
                        # what it selects there, as a binding of it does - a
                        # local is moved; an `inout` parameter, the caller's
                        # binding, is given a new value by the call - §2.2)
                        for a in cur.alias:
                            if a[1]:
                                continue
                            av_a = st.vals.get(a[0])
                            if av_a is None:
                                continue
                            if (a[0] in self.pidx and av_a.own == "P"
                                    and self.fn.modes[self.pidx[a[0]]] == "inout"):
                                self.s_effects.add((self.pidx[a[0]], (), "replace"))
                                # (…and its value is gone with the consumer, as
                                # one handed over by name is - not where a
                                # block arm lends it, nurlc's CORE_VF_ARMLENT)
                                if self.inout_empties(a[0]) and not self.fn.vars[op[1]].aggcopy:
                                    st.gone = st.gone | {(a[0], ())}
                            elif (self.fn.vars[a[0]].kind == "local" and av_a.own == "O"
                                  and self.fn.vars[a[0]].depth >= self.fn.vars[op[1]].depth):
                                self.give(st, a[0], line)
                                self.effect(st, (a[0], ()), "replace", line)
                                st.vals[a[0]] = AV("X")
                    if self.maybe_lent(st, op[1]):
                        self.err(line, f"{name} takes {self.vname(op[1])}, which is a borrow on some paths")
                    moved = self.give(st, op[1], line)
                    # (what the value holds of its own parts goes into the
                    # call with it: re-rooted at the result where the callee
                    # hands it back whole, ended elsewhere - call_mo, A2,
                    # AGORA-869)
                    # (…and so do the views other values hold of it that
                    # were views when it moved: re-homed at that path where
                    # the callee holds it there on every return - copies of
                    # its views of its own parts too, which view what goes
                    # on there untouched)
                    mown = self.moved_from[1] if self.moved_from else set()
                    cmoved[k] = (moved, self.moved_from)
                    if self.mo_pre is not None and self.mo_pre[0] == op[1]:
                        self.call_mo.append((k, op[1], mown, self.mo_pre[1] | mown))
                    self.moved_from = None
                    # (what the callee keeps of it is what the value holds
                    # now that it is taken)
                    avs[k] = AV(avs[k].own, avs[k].loans, avs[k].alias, moved.held, avs[k].call)
                    continue
            if avs[k].own == "L" and op[0] == "v" and not op[2] and op[1] in self.lit_lendcopy:
                # (a literal around a part of a parameter, handed to a
                # consumer: the copy is made for it)
                copied.add(k)
                continue
            if (avs[k].own == "L" and not avs[k].call and op[0] == "v" and not op[2] and op[1] in self.block_temps
                    and avs[k].alias):
                # a value block whose tail names a binding of an outer scope
                # or a field of one only lends it: a consumer is given a
                # copy, and the binding keeps its value (MEMORY.md §2.12,
                # agora #555)
                ty = self.fn.vars[op[1]].ty
                if ty is not None and ty[0] not in VIEW_TYPES and self.T.owning(ty) and not self.T.copyable(ty):
                    self.err(line, f"{name} takes a borrowed value that cannot be copied")
                if sm["modes"][k] == "sink" and len(avs[k].alias) == 1:
                    # (an `inout` parameter named so is handed over, as by
                    # its name)
                    ((pv, pp),) = avs[k].alias
                    if (not pp and pv in self.pidx and self.fn.modes[self.pidx[pv]] == "inout"
                            and st.vals.get(pv) is not None and st.vals[pv].own == "P" and self.inout_empties(pv)):
                        self.s_effects.add((self.pidx[pv], (), "replace"))
                        self.effect(st, (pv, ()), "replace", line)
                        st.gone = st.gone | {(pv, ())}
                copied.add(k)
                continue
            if (avs[k].own == "L" and not avs[k].call and op[0] == "v"
                    and (op[1] not in self.fe_vars or self.kept_element((op[1], tuple(op[2])), False))
                    and avs[k].alias
                    and all(self.kept_element(a, self.names_kept(st, op[1])) for a in avs[k].alias)):
                # an element of a slice, or a part of one, and another name
                # of any container's element (the loop's own name, or a
                # getter's payload, is where it is taken out of its slot):
                # the container keeps it and releases it, and a callee that
                # takes it is handed a copy (MEMORY.md §7.6; nurlc's
                # eng_of_kept_elements)
                ty = self.ty_of_place((op[1], op[2]))
                if ty is not None and self.T.owns_handle(ty):
                    if not self.T.copyable(ty):
                        self.err(line, f"{name} takes a borrowed value that cannot be copied")
                    copied.add(k)
                    continue
            if avs[k].own == "L" and op[0] == "v" and not op[2] and self.maybe_lent(st, op[1]):
                self.err(line, f"{name} takes {self.vname(op[1])}, which is a borrow on some paths")
            if avs[k].own == "L" and name == "dyn" and op[0] == "v":
                ty = self.ty_of_place((op[1], op[2]))
                if ty is not None and self.T.copyable(ty):
                    # (a borrowed value boxed: the box is given a copy)
                    copied.add(k)
                    continue
            if avs[k].own == "L":
                ty = self.ty_of_place((op[1], op[2])) if op[0] == "v" else None
                if ty is not None and self.T.owns_handle(ty):
                    # a part read in place out of its owner is taken out of
                    # it; any other borrowed value is handed over as a copy
                    # (MEMORY.md §7.6: an owner moves, a borrow is copied)
                    if avs[k].call:
                        # what a call lent is a copy of a handle its owner
                        # keeps: a temporary is handed over as a copy of the
                        # value, a binding of it is not the binding's to give
                        if self.fn.vars[op[1]].kind != "temp" or op[2]:
                            self.err(line, f"{name} takes {self.pname((op[1], op[2]))}, which is a borrow")
                        elif not self.T.copyable(ty):
                            self.err(line, f"{name} takes a borrowed value that cannot be copied")
                        else:
                            # (a copy of the temporary: nothing is taken out
                            # of what it was read from - the destructor check)
                            copied.add(k)
                    elif (not op[2] and self.fn.vars[op[1]].kind == "local" and avs[k].alias
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"
                          # (a `sink` that keeps the value - in its result,
                          # in another argument - takes the owner over
                          # through the name, as a keeper does; one that
                          # releases it would release the owner's)
                          and not any(r[1] == k for r in sm.get("rholds", ()))
                          and not any(x[2] == k for x in sm.get("stores", ()))
                          # (a value with a destructor of its own under
                          # another name is that value: agora #768)
                          and not (ty[0] == "named" and ("drop__" + ty[1]) in getattr(self.prog, "fn_flags", ())
                                   and not self.fn.vars[op[1]].mut)
                          and all(not a[1] and st.vals.get(a[0]) is not None
                                  and ((a[0] in self.pidx and st.vals[a[0]].own == "P"
                                        and self.fn.modes[self.pidx[a[0]]] == "in")
                                       or (st.vals[a[0]].own == "O" and self.fn.vars[op[1]].mut)
                                       # (…or a later reader of a replaced field, a
                                       # borrow of the first reader: agora #387)
                                       or self.ho_on(avs[k], a))
                                  for a in avs[k].alias)):
                        # a second name of a parameter the caller keeps, or
                        # a `: ~` cursor of a binding: a borrow, not this
                        # name's to hand to a `sink` (a callee that merely
                        # keeps it takes the owner over through it instead)
                        self.err(line, f"{name} takes {self.vname(op[1])}, which is a borrow of another binding's value")
                    elif (not op[2] and op[1] in self.fe_vars and not self.T.copyable(ty)
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"):
                        # a loop's element that cannot be copied stays in
                        # the container that keeps it: `vec_pop`,
                        # `vec_remove` hand one over (agora #669)
                        self.err(line, f"{name} takes a loop element that cannot be copied")
                    elif (op[2] and self.fn.vars[op[1]].kind == "local" and st.vals.get(op[1]) is not None
                          and st.vals[op[1]].own == "L" and st.vals[op[1]].call
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"):
                        # a field of a binding of what a call lent (a copy
                        # of an element `vec_at` lends): the binding is a
                        # borrow, and its field is not its to hand to a
                        # `sink` (MEMORY.md §2.10, agora #680)
                        self.err(line, f"{name} takes a field of {self.vname(op[1])}, which is a borrow")
                    elif (op[2] and self.fn.vars[op[1]].kind == "local" and st.vals.get(op[1]) is not None
                          and st.vals[op[1]].own == "O"
                          and any(l in self.loans and self.loans[l][1] == "handle" for l in st.vals[op[1]].loans)
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"):
                        # (…and of one that is a lend on some paths or calls
                        # only - a call's result that is its own per call: on
                        # those, the field is another's)
                        self.err(line, f"{name} takes a field of {self.vname(op[1])}, which is a borrow on some paths")
                    elif (not op[2] and op[1] in self.slot_vars and avs[k].own == "L"
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"
                          and not any(r[1] == k for r in sm.get("rholds", ()))
                          and not any(x[2] == k for x in sm.get("stores", ()))):
                        # the payload of what a library getter lent (`vec_get`,
                        # `lru_get`) handed to a callee that releases it: the
                        # container still holds it and releases it again - a
                        # borrow (a callee that keeps it is handed a copy,
                        # h299). Only a `~` loop's element is taken out of
                        # its slot (MEMORY.md §7.6)
                        self.err(line, f"{name} takes {self.vname(op[1])}, the payload of what a getter lent, which is a borrow")
                    elif (not op[2] and op[1] in self.view_src and k < len(sm["modes"]) and sm["modes"][k] == "sink"
                          and st.vals.get(self.view_src[op[1]]) is not None
                          and st.vals[self.view_src[op[1]]].own == "L" and st.vals[self.view_src[op[1]]].call
                          and not any(r[1] == k for r in sm.get("rholds", ()))
                          and not any(x[2] == k for x in sm.get("stores", ()))):
                        # (…a binding read out of a field of a binding of
                        # what a call lent - a `vec_at` copy: that binding is
                        # a borrow, and its field is not its to hand over)
                        self.err(line, f"{name} takes {self.vname(op[1])}, a field of "
                                       f"{self.vname(self.view_src[op[1]])}, which is a borrow")
                    elif (not op[2] and k < len(sm["modes"]) and sm["modes"][k] == "sink"
                          and self.field_viewer(st, op[1])
                          and all(st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                                  and self.fn.vars[a[0]].kind == "local" and self.share_handle_at(a)
                                  for a in st.vals[op[1]].alias)):
                        # a binding read out of a library handle field, handed
                        # to a `sink`: the handle there goes with it - its
                        # owner is moved (nurlc: "taking over a binding read
                        # out of its field")
                        for a in st.vals[op[1]].alias:
                            self.give(st, a[0], line)
                    elif (k < len(sm["modes"]) and sm["modes"][k] == "sink" and self.field_viewer(st, op[1])
                          and (op[2] or any(st.vals.get(a[0]) is not None and st.vals[a[0]].own == "L"
                                            and (st.vals[a[0]].call or self.field_viewer(st, a[0]))
                                            for a in st.vals[op[1]].alias))
                          and not any(r[1] == k for r in sm.get("rholds", ()))
                          and not any(x[2] == k for x in sm.get("stores", ()))):
                        # a binding read out of a field (`: Q e . r q`) is a
                        # copy of it: a field of it handed to a callee that
                        # releases it is emptied in the copy only, and the
                        # owner releases it again - nor is the viewer, whole,
                        # its to hand over where what it views is a borrow
                        # itself (a field of a `vec_at` copy)
                        self.err(line, f"{name} takes {self.pname((op[1], op[2]))}, read out of a field, which is a borrow")
                    elif (op[2] and op[1] in self.pidx and self.pidx[op[1]] < self.ncap
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"):
                        # a field of a capture the closure holds by value:
                        # the body's copy, made at each call - the binding
                        # outside still holds the field, and releases it
                        # again (nurlc's `pendfc` row). Held by reference,
                        # that binding may itself be a borrow, which the body
                        # cannot tell: codegen leaves the field where it is
                        # there too (AGORA-1948)
                        how = "reference" if getattr(self.fn.vars[op[1]], "byref", False) else "value"
                        self.err(line, f"{name} takes a field of {self.vname(op[1])}, a capture this closure holds by {how}")
                    elif (op[1] in self.fe_outside
                          and k < len(sm["modes"]) and sm["modes"][k] == "sink"):
                        # a loop's element, or a field of it, in a `;` block
                        # armed in a round, which runs once, outside every
                        # round: the element is a view of the container's
                        # there, not its to hand to a `sink`, as a `vec_at`
                        # copy's is not (agora #672)
                        self.err(line, f"{name} takes {self.pname((op[1], op[2]))}, a loop's element read outside its round, which is a borrow")
                    elif (self.T.copyable(ty) and avs[k].alias and not self.cg_takes(name, k)
                          and all(a[1] and a[0] in self.pidx
                                  and (self.fn.modes[self.pidx[a[0]]] == "inout" or "*" in a[1])
                                  for a in avs[k].alias)
                          and (any(r[1] == k for r in sm.get("rholds", ()))
                               or any(x[2] == k for x in sm.get("stores", ())))):
                        # a part of an `inout` parameter - or of an element
                        # of any parameter's container - is the caller's,
                        # who goes on holding the whole: handed to a callee
                        # that keeps it (in its result, in another argument),
                        # it is copied - taken out, it would leave the
                        # caller's value with a hole. (One that releases it, or
                        # that codegen hands it over to, `cg_takes`, takes it:
                        # a change to the caller's binding.)
                        copied.add(k)
                    elif not self.take_payload(st, avs[k], line, direct=bool(op[2])) and not self.T.copyable(ty):
                        self.err(line, f"{name} takes a borrowed value that cannot be copied")
                elif ty is not None and ty[0] == "closure":
                    # a borrowed closure handed to a keeper is copied: what
                    # the callee does to its own copy is not done to the
                    # caller's (MEMORY.md §7.5)
                    copied.add(k)
        # a variant's literal over an `in` parameter with no copy,
        # `( keep @ U { One p } )`, which the callee hands back: the box is
        # the literal's own and goes with the result, so p goes in it, as in
        # `^ @ U { One p }` (AGORA-1805, AGORA-1831)
        # (Not one that hands back a view of the literal, or a part of it: p
        # stays the parameter it is then, AGORA-1880)
        # (And any literal that holds a value of its own beside p, `( keep @ B
        # { p ( mk ) } )`: what the call hands back is dropped whole,
        # AGORA-2005)
        for k in sorted({x[0] for x in sm["lends"] if not x[1] and x[2] == "handle"}):
            if (k < len(ops) and k not in sm["consumes"] and ops[k][0] == "v" and not ops[k][2]
                    and (ops[k][1] in self.lit_boxed or ops[k][1] in self.lit_beside)
                    and self.boxed_over_params(avs[k])):
                avs[k] = self.boxed_goes(st, ops[k][1], avs[k], line)
        # a field a `sink` takes out of a struct whose `% Drop` reads it: the
        # destructor runs at the struct's end and reads the emptied field
        # (agora #929) - any struct along the path, `o.inner.buf` read by
        # Outer's; not a number, which is copied, nor a field copied for a
        # callee that keeps it (`copied`); and inside `drop__T` only its own
        # receiver may be taken apart, not another value of T
        for k in sm["consumes"]:
            if k >= len(ops) or k in copied:
                continue
            op = ops[k]
            # (a consumed argument, whatever its declared mode: an `in`
            # parameter the callee hands on to a sink is consumed too)
            if op[0] != "v":
                continue
            # (the field path itself, or - a binding handed over whole - the
            # field paths it aliases, `: b . h buf` then `( take b )`)
            places = [(op[1], tuple(op[2]))] if op[2] else [
                (a[0], tuple(a[1])) for a in avs[k].alias if a[1] and a[0] >= 0 and "*" not in a[1]]
            hit = False
            for (pv, pp) in places:
                fty = self.ty_of_place((pv, pp))
                # (a number, a raw string or a slice view is copied, not taken)
                if fty is not None and (self.T.is_scalar(fty) or fty[0] in VIEW_TYPES):
                    continue
                for i in range(len(pp)):
                    oty = self.ty_of_place((pv, pp[:i]))
                    if oty is None or oty[0] != "named":
                        continue
                    if self.fn.name in ("drop__" + oty[1], oty[1] + "_drop") and pv == 0 and i == 0:
                        continue
                    rd = self.drop_reads(oty[1])
                    if pp[i] in rd or "*" in rd:
                        self.err(line, f"{name} takes field {'.'.join(map(str, pp[i:]))} of a {oty[1]}, "
                                       f"whose destructor reads it")
                        hit = True
                        break
                if hit:
                    break
        # (views into the heap block of an element the call takes out:
        # found before its effects end them, AGORA-869)
        tkv = self.take_views(st, name, sm, ops, dest_vid)
        # effects
        for (k, path, eff) in sm["effects"]:
            if path and path[0] == "#T0" and k < len(ops) and ops[k][0] == "v":
                # (an argument that is no option, handed to an option
                # parameter - wrapped in its `T` at the call: what is done to
                # the payload is done to it, AGORA-877)
                # (…not a result: its own `#T0` is its success payload, and a
                # change there is no change to the whole value)
                aty = self.ty_of_place((ops[k][1], tuple(ops[k][2])))
                if aty is not None and aty[0] not in ("opt", "res"):
                    path = tuple(path)[1:]
            if k in copied and path:
                # (what a callee does inside a copy that shares nothing with
                # the value - no payload of a shared handle, no view - is not
                # done to the value)
                cty = self.ty_of_place((ops[k][1], tuple(ops[k][2])))
                if cty is not None and not self.T.shared_in(cty) and not self.T.view_capable(cty):
                    continue
            if k < len(ops) and ops[k][0] == "v" and not (k in copied and not path):
                # (a parameter the callee gives a new value on some paths
                # only may go back holding what it held: `keeps`)
                self.eff_edit = bool(self.loan_ix) and ix_edit_callee(name) and self.lib_callee(name)
                self.effect(st, (ops[k][1], ops[k][2] + tuple(path)), eff, line,
                            weak=eff == "replace" and not path and k in sm.get("keeps", ()))
                self.eff_edit = False
                if ((eff == "drop" or eff == "replace" and path and path[-1] == "*")
                        and "releases" not in sm):
                    # (a library function that drops or replaces elements runs the destructor
                    # of each: what it does is done here, agora #712)
                    dpl = (ops[k][1], (tuple(ops[k][2]) + tuple(path))[:PATH_MAX])
                    dty = self.ty_of_place(dpl)
                    hd = st.vals[dpl[0]].held if st.vals.get(dpl[0]) is not None else ()
                    if self.reaches_dtor(dty) or self.closures_in(AV("N", held=hd)) or self.released_from_caller(hsub(hd, dpl[1]), dty):
                        self.run_dtor(st, dpl, dty, line)
                cur = st.vals.get(ops[k][1])
                # (…a field of a binding the callee took, `( f . h vs )` with f
                # `sink`, as much as a binding: agora #949)
                took = (cur is not None and cur.own == "M") if not ops[k][2] else k in sm.get("consumes", ())
                if path and took and avs[k].held:
                    # (an argument the callee took: what it does inside a part
                    # of it that is a view - a grow through an element of one
                    # of the slices a `Vec` of slices holds - is done to what
                    # that view points into, which the caller still has;
                    # agora #933)
                    self.effect_in_views(st, ops[k][1], avs[k].held, tuple(path), eff, line,
                                         base=tuple(ops[k][2]))
                if (eff == "replace" and not path and not ops[k][2] and k < len(sm["modes"])
                        and sm["modes"][k] == "inout"):
                    # (a binding an `inout` callee may give a value of its
                    # own: what it hands over counts every value it was
                    # ever given, MEMORY.md §7.6 "Call results")
                    self.var_fresh.add(ops[k][1])
        if tkv:
            self.take_views_on(st, tkv, dest_vid, avs)
        for (k, path) in sm.get("gone", ()):
            if k < len(ops) and ops[k][0] == "v":
                self.part_gone(st, (ops[k][1], ops[k][2] + tuple(path)))
        # what the callee may do inside a shared payload, whichever handle it
        # reaches it through
        for (ty, tail, eff) in sm.get("regions", ()):
            self.region_effect(st, ty, tuple(tail), eff)
        # a closure another thread runs takes what it captured with it
        # (…and a closure stored into what two threads may share - a
        # channel, a thread-shared handle's payload - may be run by the
        # other one: it takes its captures with it as one a thread is
        # spawned on does, MEMORY.md §6.5, h340)
        tshare = getattr(self.prog, "thread_share", ())
        dets = set(sm.get("detaches", ()))
        for (j, dpath, k, path, kind) in sm["stores"]:
            if (kind in ("value", "handle") and j < len(ops) and k < len(avs) and ops[j][0] == "v"
                    and self.closures_in(avs[k])):
                jty = self.ty_of_place((ops[j][1], ops[j][2]))
                if jty is not None and self.store_tshared(jty, tuple(dpath), tshare):
                    dets.add(k)
        for (j, dpath, k, path, kind) in sm["stores"]:
            # (a value stored into what two threads may share - `chan_send`'s,
            # into a channel - goes to whichever thread takes it out: a view
            # in it may not point into this side's storage, as a spawned
            # closure's may not; agora #812)
            # (…a `held` store too: a wrapper that sends its parameter on
            # summarises it so - CodeRabbit on github#1942)
            if kind in ("value", "held") and j < len(ops) and k < len(avs) and ops[j][0] == "v":
                jty = self.ty_of_place((ops[j][1], ops[j][2]))
                if jty is not None and self.store_tshared(jty, tuple(dpath), tshare):
                    # (…a binding of its own the call moved whole takes its
                    # views of its own heap blocks with it - nurlc's
                    # av_view_loan_not, AGORA-869 - and so does a call's
                    # result stored whole)
                    # (the stores below move it: not an owned raw string or
                    # a closure, which are copied)
                    kv = self.fn.vars[ops[k][1]] if ops[k][0] == "v" else None
                    own = (ops[k][1] if kind == "value" and kv is not None and not ops[k][2]
                           and avs[k].own == "O" and kv.ty is not None
                           and kv.ty[0] not in ("s", "closure") else None)
                    vl = [l for l in avs[k].loans | hloans(avs[k].held)
                          if l in self.loans and self.loans[l][1] == "view"
                          and not self.fn.vars[self.loans[l][0][0]].kind == "global"
                          and not (self.loans[l][0][0] == own and self.into_heap(self.loans[l][0]))]
                    if vl:
                        self.err(line, f"{name}: what another thread receives holds a view of "
                                       f"{self.pname(self.loans[vl[0]][0])}")
        for k in sorted(dets):
            if k < len(avs):
                if ops[k][0] == "v" and ops[k][1] in self.pidx:
                    # (a parameter handed on to a callee that detaches it:
                    # this function detaches its argument - and so does one
                    # that hands on a part of it, `( thread_spawn . box cb )`)
                    self.s_detaches.add(self.pidx[ops[k][1]])
                for hp, l in avs[k].held:
                    if (l in self.loans and any(x.startswith("^") for x in hp)
                            and (self.loans[l][1] == "view"
                                 or (self.loans[l][1] == "held" and self.loans[l][0][0] in self.hvid
                                     and self.held_of_views(self.loans[l][0][0])
                                     and not self.crosses_with_owner(avs[k].held, hp, self.loans[l][0][0])))):
                        # what another thread runs holds no view: this side
                        # may release what it points into while the other
                        # runs (MEMORY.md §6.5) - nor a copy of the views a
                        # parameter holds (`held`), into its caller's storage
                        # (a closure parameter's are what its captures hold)
                        self.err(line, f"{name}: what another thread runs holds a view of "
                                       f"{self.pname(self.loans[l][0])}")
                        break
                for hp, l in avs[k].held:
                    if l in self.loans and hp and hp[-1].startswith("^") and hp[-1] not in CLO_BODY:
                        place = self.loans[l][0]
                        if self.loans[l][1] == "ref":
                            self.err(line, f"{name}: the closure points into this frame through "
                                           f"{self.pname(place)}, and another thread would run it")
                            continue
                        cur = st.vals.get(place[0])
                        # (the binding it captured - not what that binding's
                        # value holds a handle of, which stays where it is)
                        cty = self.fn.vars[place[0]].ty
                        if cty is not None and cty[0] == "named" and cty[1] in getattr(self.prog, "thread_share", ()):
                            # a handle whose copy is a share of one object
                            # two threads may use: the closure has a share
                            # of its own, both sides keep theirs (§6.5)
                            continue
                        if l in self.cap_loans and not place[1] and cur is not None and cur.own in ("O", "P"):
                            self.give(st, place[0], line)
                        elif (l in self.cap_loans and place[1] and self.loans[l][1] == "handle"
                              and cur is not None and cur.own == "O" and self.fn.vars[place[0]].kind == "local"):
                            # a binding read out of a library handle field,
                            # captured by what another thread runs: the
                            # handle there goes with it - its owner is moved
                            # (nurlc's "taking over a binding read out of its
                            # field")
                            pty = self.ty_of_place(place)
                            if (pty is not None and pty[0] == "named" and self.T.owns_handle(pty)
                                    and pty[1] not in getattr(self.prog, "thread_share", ())):
                                self.give(st, place[0], line)
        # a closure the callee may run does, at this call, what its body does
        # to its captures (MEMORY.md §2.11); a callee nothing says that of
        # may run any closure it is handed
        inv = sm.get("invokes")
        gone = dets
        outer = self.run_begin(st)
        for k, av in enumerate(avs):
            if k not in gone and inv is not None and k in inv:
                self.invokes_add(st, self.clo_from_caller(av.held))
            if k not in gone and inv is not None and k in inv and k < len(ops) and ops[k][0] == "v":
                # (a parameter - or a part of one - handed to a callee that
                # runs what it holds: this function runs it, agora #736)
                roots = {a[0] for a in av.alias} | {ops[k][1]}
                self.invokes_add(st, {self.pidx[r] for r in roots if r in self.pidx})
            # (one another thread runs took its captures with it, above)
            if k not in gone and (inv is None or k in inv) and self.closures_in(av):
                # (a callee that catches a panic of the closure it runs:
                # `catches`)
                caught = k in sm.get("catches", ())
                # (the call's other arguments are frozen for it: one that
                # reaches a shared payload the closure changes - another
                # handle on the Rc it replaces - is changed under the
                # callee, agora #736)
                regs = set()
                shared_tys = getattr(self.prog, "shared", ())
                # (a callee that keeps the closure - stores it, hands it back
                # - runs it later, under no call's arguments)
                kept_clo = (any(x[2] == k for x in sm.get("stores", ()))
                            or any(r[1] == k for r in sm.get("rholds", ())))
                for cbase, fname in (() if kept_clo else self.closures_in(av)):
                    csm = self.summ.get(fname)
                    cfn = self.prog.fns.get(fname)
                    if csm is None or cfn is None:
                        continue
                    regs |= {ty for (ty, _, eff) in csm.get("regions", ())
                             if eff in ("replace", "realloc", "drop", "take")}
                    # (…and a change under `*` of a capture that is a shared
                    # handle: inside the one payload every handle reaches)
                    for (kc, path, eff) in csm["effects"]:
                        if (kc >= getattr(cfn, "ncap", 0) or not path or path[0] != "*"
                                or eff not in ("replace", "realloc", "drop", "take")):
                            continue
                        for hp, l in av.held:
                            if hp == cbase + (f"^{kc}",) and l in self.loans:
                                cty = self.ty_of_place(self.loans[l][0])
                                if cty is not None and cty[0] == "named" and cty[1] in shared_tys:
                                    regs.add(cty[1])
                for i in range(len(avs)):
                    if not regs or i == k or ops[i][0] != "v":
                        continue
                    ity = self.ty_of_place((ops[i][1], ops[i][2]))
                    if ity is not None and self.T.shared_in(ity) & regs:
                        self.err(line, f"{name}: argument {i + 1} is reached by this call through the "
                                       f"closure in argument {k + 1}, which changes what it shares")
                        break
                at = len(self.rc["ran"])
                self.run_closures(st, av, line, f"{name}: the closure in argument {k + 1}", weak=caught, told=self.hands_to(sm, k))
                self.ran_as(at, sm, k)
                for a in av.alias:
                    if a[0] in self.pidx:
                        self.invokes_add(st, {self.pidx[a[0]]})
                        if caught:
                            self.s_catches.add(self.pidx[a[0]])
        self.run_end(st, outer, line, f"{name}: a closure in an argument")
        if RAN in st.dead and inv:
            # (…what it reads after one of this function's caller's has run, this function does)
            for k, av in enumerate(avs):
                if "after" not in sm or k in sm["after"]:
                    self.note_after(av, ops[k][1] if ops[k][0] == "v" else None)
        # …and what the callee hands that closure of its other arguments
        for (k, i, j, path) in sm.get("cloargs", ()):
            if j == TEXT_PARAM and k < len(avs):
                self.text_handed(ops[k], avs[k], i, tuple(path), line)
        rets = None
        if sm.get("cloargs") or sm.get("rets") or sm.get("knot"):
            lists = (0, list(ops), list(avs), [frozenset(a.held) for a in avs], [()] * len(avs))
            rets = self.made_run(st, site, sm, name, lists, f"{name}: ", line, f"{name}: what a closure handed back")
        # stores into arguments
        for (j, dpath, k, path, kind) in sm["stores"]:
            if j < len(ops) and ops[j][0] == "v" and (kind == "text" or (
                    k < len(ops) and kind in ("view", "handle") and self.texts_of(ops[k], avs[k])
                    and self.text_at(ops[j][1], tuple(ops[j][2]) + tuple(dpath)))):
                self.store_into(st, (ops[j][1], ops[j][2] + tuple(dpath)), {(tuple(dpath), TEXT_LOAN)}, already_rooted=True, base=ops[j][2])
            if j >= len(ops) or k >= len(ops) or ops[j][0] != "v":
                continue
            src = avs[k]
            dpath = tuple(dpath)
            if of_ret(path):
                self.store_into(st, (ops[j][1], ops[j][2]), self.rets_held(rets, k, path, dpath))
                continue
            if kind == "value":
                op = ops[k]
                sv = self.fn.vars[op[1]] if op[0] == "v" else None
                if (src.own == "L" and op[0] == "v" and not op[2] and op[1] in self.lit_lendcopy
                        and st.vals.get(op[1]) is not None and st.vals[op[1]].own == "L"):
                    # (a literal around a part of a parameter, kept by value:
                    # the copy is made - the literal is its own, and the
                    # bindings it names move into it, as when it is taken)
                    src = AV("O", (), (), src.held)
                    st.vals[op[1]] = src
                if (src.own in ("O", "P") and op[0] == "v" and not op[2] and sv.kind != "temp"
                        and sv.ty is not None and sv.ty[0] == "s"):
                    # an owned raw string in a binding: what keeps it holds a
                    # view of the binding's buffer (MEMORY.md §2.13) - a
                    # parameter's too, a `sink` one released on the way out
                    add = {(dpath, self.loan(st, (site, "sv", j, k), (op[1], ()), "view"))}
                elif (src.own in ("O", "P") and op[0] == "v" and not op[2] and sv.kind != "temp"
                      and sv.ty is not None and sv.ty[0] == "closure"):
                    # a closure binding kept by value is copied: it stays
                    # the binding's own (MEMORY.md §7.5)
                    add = hroot(self.closure_owned(src.held), dpath)
                elif src.own in ("O", "P") and op[0] == "v" and not op[2]:
                    self.fresh_string_kept(st, op, src, line, f"{name}, which keeps it")
                    if self.maybe_lent(st, op[1]):
                        self.err(line, f"{name} takes {self.vname(op[1])}, which is a borrow on some paths")
                    if k in cmoved:
                        # (…already gone into the call, which takes it as well
                        # as stores it: as it was then)
                        moved, self.moved_from = cmoved[k]
                    else:
                        if self.call_lends(op[1], st.vals[op[1]]) or self.join_lends(st, op[1], 2):
                            self.err(line, f"{name} takes a borrowed value that cannot be copied")
                        # (an `inout` parameter's place is left empty, as where a
                        # consumer takes it: it goes out of the caller's binding,
                        # and is no parameter this function takes over, AGORA-1525)
                        emptied = src.own == "P" and self.inout_empties(op[1])
                        cons0 = set(self.s_consumes)
                        moved = self.give(st, op[1], line)
                        if emptied:
                            self.s_consumes = cons0
                            self.s_effects.add((self.pidx[op[1]], (), "replace"))
                            st.vals[op[1]] = AV("P")
                            st.gone = st.gone | {(op[1], ())}
                    moved = self.reroot(st, moved, ops[j][1], ops[j][2] + dpath)
                    self.rehome_views(st, op[1], (ops[j][1], (ops[j][2] + dpath)[:PATH_MAX]))
                    add = hroot(self.closure_owned(moved.held), dpath)
                elif src.own == "L":
                    ty = self.ty_of_place((op[1], op[2])) if op[0] == "v" else None
                    if (ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES and not src.call
                            and op[0] == "v" and not op[2] and self.fn.vars[op[1]].mut
                            and self.fn.vars[op[1]].kind == "local" and src.alias
                            and all(self.gives_whole(st, a)
                                    and not self.gives_copy(op[1], src, a) for a in src.alias)
                            and self.lent_given(st, src.alias, line) and self.take_payload(st, src, line)):
                        # a `: ~` cursor of a binding hands on the value it
                        # copies the handle of: the binding is moved through
                        # it (MEMORY.md §7.6), and the cursor reads the
                        # value where it went. (Not what a call lent,
                        # `= z ( id a )`: that is copied, and `a` keeps its
                        # value)
                        # (its views of itself move with it: held_of_own)
                        own = self.held_of_own(st, src, *self.store_target(st, ops[j][1], ops[j][2] + dpath))
                        add = hroot(own, dpath)
                        went = (ops[j][1], ops[j][2] + dpath)
                        st.vals[op[1]] = AV("L", {self.loan(st, (site, "cm", j, k), went, "handle")}, {went}, own)
                    elif (ty is not None and self.T.owns_handle(ty) and ty[0] not in VIEW_TYPES and not src.call
                          and src.alias
                          and all("*" not in a[1] and st.vals.get(a[0]) is not None
                                  and (self.block_named(st, op, src) or (a[0] in self.pidx and self.fn.modes[self.pidx[a[0]]] == "in"
                                        and st.vals[a[0]].own == "P"
                                        # (…or the whole of one, by its second name,
                                        # `: String z p`: it goes as it does by its
                                        # own, AGORA-1497)
                                        and (a[1] or (op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "local"
                                                      # (not one given what a call lent: it is
                                                      # copied in by the call's answer)
                                                      and op[1] not in self.call_given
                                                      and self.pidx[a[0]] >= self.ncap
                                                      and not getattr(self.fn, "is_closure", False))))
                                       or (a[1] and st.vals[a[0]].own == "O" and a[1][-1].startswith("#")
                                           # (one read by its number is copied)
                                           and not (op[0] == "v" and self.T.copyable(ty) and self.num_name(op[1]))))
                                  for a in src.alias)
                          and self.take_payload(st, src, line, direct=bool(op[2]))):
                        # a field or a payload of an `in` parameter kept by
                        # value is taken out of it: the function owns the
                        # parameter from here and releases the rest of it,
                        # and the caller's argument moves into the call
                        # (MEMORY.md §7.6, h389-h404, h421-h423) - and so is
                        # a local option's payload; its views of itself move
                        # with it (held_of_own, agora #840)
                        add = hroot(self.held_of_own(st, src, *self.store_target(st, ops[j][1], ops[j][2] + dpath)), dpath)
                    elif (ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES and not src.call
                          and src.alias
                          and not (op[0] == "v" and self.T.copyable(ty) and self.num_name(op[1]))
                          and all(a[1] and all(e.startswith("#") for e in a[1])
                                  and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                                  and self.fn.vars[a[0]].kind == "local" for a in src.alias)
                          and self.take_payload(st, src, line)):
                        # a `??` payload of a local option, read in place -
                        # by its own name or a `: ~` cursor of it - kept by
                        # value is handed over with its option, not copied:
                        # `?? o { T x → { : ~ cur x  @ H { cur 0 } } }`
                        # moves o (MEMORY.md §7.6, agora #840); its views
                        # of itself move with it (held_of_own)
                        add = hroot(self.held_of_own(st, src, *self.store_target(st, ops[j][1], ops[j][2] + dpath)), dpath)
                    elif ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES and self.T.copyable(ty):
                        # a lend stored as an owner is copied, with the views it holds
                        # (…or goes over as it is, on the calls that made a
                        # value of its own: those of its own parts are the
                        # stored value's, held_of_own)
                        own = (src if op[0] != "v" or op[2] or op[1] not in self.call_mixed
                               else AV("L", src.loans, {(op[1], ())}, src.held))
                        add = hroot(self.held_of_own(st, own, *self.store_target(st, ops[j][1], ops[j][2] + dpath))
                                    if own is not src else src.held, dpath)
                    elif (ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES and not src.call
                          and src.alias and all(not a[1] for a in src.alias)
                          # (…not of one that is lent itself on some runs)
                          and self.lent_given(st, src.alias, line)
                          and self.take_payload(st, src, line)):
                        # a second name of an owner (a parameter renamed, a
                        # cursor of a binding) kept by value: the owner is
                        # taken over through it (MEMORY.md §7.6), and its
                        # views of itself with it (held_of_own)
                        add = hroot(self.held_of_own(st, src, *self.store_target(st, ops[j][1], ops[j][2] + dpath)), dpath)
                    elif ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES and k in sm["consumes"]:
                        # (…by the call that takes it, where it does)
                        add = hroot(self.held_of_own(st, src, *self.store_target(st, ops[j][1], ops[j][2] + dpath)), dpath)
                    else:
                        if ty is not None and self.T.owning(ty) and ty[0] not in VIEW_TYPES:
                            self.err(line, f"{name} keeps a borrowed value that would have to be copied, "
                                           f"and it cannot be copied")
                        add = hfrom(src.loans, dpath) | hroot(src.held, dpath)
                else:
                    add = hroot(src.held, dpath)
            elif kind == "heldin":
                add = hroot(captured_held(src.held), dpath)
            elif kind == "held":
                add = hroot(self.held_at_part(held_stored(self.held_of_copy(src.held, name), tuple(path), j, k, dpath),
                                              name, k, path, j, dpath), dpath)
                if not path:
                    add = add | self.view_kept(st, ops[k], src, self.ty_of_place((ops[j][1], tuple(ops[j][2]) + dpath)), sm, dpath,
                                               (site, "vk", j, k, dpath))
            else:
                add = set(hfrom(src.loans, dpath))
                for a in src.alias:
                    add.add((dpath, self.loan_al(st, (site, "s", j, k, dpath), src, a, path, kind, sm, k)))
            if sm.get("derived") and self.ty_of_place((ops[j][1], tuple(ops[j][2]) + dpath)) is None:
                # (a function of memory managed by hand says `*` of any container. One that is
                # a struct around its elements has none there: what it keeps is somewhere in it.)
                add = add | held_somewhere({(hp, l) for hp, l in add if not (l in self.loans and self.loans[l][0][0] == ops[j][1])}, False)
            self.store_into(st, (ops[j][1], ops[j][2] + dpath), add, already_rooted=True, base=ops[j][2])
        # the result
        held = set()
        # an owned temporary the callee hands back whole leaves with the
        # result: the result owns it (MEMORY.md §1, Temporaries)
        whole = set()
        if sm["res"] == "lent":
            # (not one it names twice: that is a part of it, which nurlc
            # copies out of the temporary - refused for a value with no copy)
            twice = set(sm.get("twice", ()))
            # (…and handed back, this function names them twice as well:
            # a forwarder of such a callee, nurlc's SM_TWICE)
            if dest_vid is not None:
                # (an argument that is a parameter, or a binding of one
                # whole: its alias names it)
                tw = set()
                for k in twice:
                    if k < len(ops) and ops[k][0] == "v" and not ops[k][2]:
                        if ops[k][1] in self.pidx:
                            tw.add(ops[k][1])
                        if k < len(avs):
                            tw |= {a[0] for a in avs[k].alias if not a[1] and a[0] in self.pidx}
                if tw:
                    self.call_twice.setdefault(dest_vid, set()).update(tw)
            whole = {k for (k, path, kind) in sm["lends"] if not path and k < len(ops) and k not in twice
                     and ops[k][0] == "v" and not ops[k][2] and self.fn.vars[ops[k][1]].kind == "temp"
                     and avs[k].own == "O"
                     # (a handle, or a raw string or an owned slice handed
                     # back as the value it is: an owned one is its own
                     # buffer - nurlc's per-call own bit, __slice_call_own_bit,
                     # AGORA-915)
                     and (kind == "handle" or (kind == "view" and dest_vid is not None
                                               and self.fn.vars[ops[k][1]].ty is not None
                                               and self.fn.vars[ops[k][1]].ty[0] in ("s", "slice")
                                               and self.fn.vars[dest_vid].ty == self.fn.vars[ops[k][1]].ty))}
        # the closure bodies the callee leaves in an argument, and in its result
        for (j, dpath, fname) in sm.get("sclos", ()):
            if j < len(ops) and ops[j][0] == "v":
                self.store_into(st, (ops[j][1], ops[j][2]), {(tuple(dpath), ("clo", fname))})
        for (dpath, fname) in sm.get("rclos", ()):
            held.add((tuple(dpath), ("clo", fname)))
        for (dpath, k, path, kind) in [*sm["rholds"], *(((), k, p, kd) for (k, p, kd) in sm["lends"])]:
            if kind == "text" or (k < len(ops) and kind in ("view", "handle") and self.texts_of(ops[k], avs[k])
                                  and self.text_at(dest_vid, dpath)):
                held.add((tuple(dpath), TEXT_LOAN))
        vcopy = None
        vcopy_own = False
        # (where in the result each temporary handed back whole sits: the
        # result itself, `^ p`, or a field of a literal that holds it whole,
        # `^ @ K { p }` - D4c, AGORA-995)
        whole_at = {}
        for (dpath, k, path, kind) in sm["rholds"]:
            if k in whole and not path and kind in ("held", "handle"):
                whole_at.setdefault(k, set()).add(tuple(dpath))
        for (dpath, k, path, kind) in sm["rholds"]:
            if k >= len(avs) or (k in whole and kind in ("held", "handle") and not path):
                # (what a temporary handed back whole holds comes with it)
                continue
            dpath = tuple(dpath)
            if of_ret(path):
                held |= self.rets_held(rets, k, path, dpath)
                continue
            if kind == "heldin":
                # what the captures of the closure in argument k hold (the
                # values it hands back when it runs): not its handles of
                # the captures themselves
                held |= hroot(captured_held(avs[k].held), dpath)
                continue
            if kind == "held":
                # (a closure the result keeps copies in what it can, §7.5 -
                # but a closure value handed back whole, `@ pick ( @ v ) f →
                # ( @ v ) { ^ f }` or through a forwarder, or captured whole
                # by a literal the callee hands back, `^ \ → v { ( f ) }`, is
                # that same closure: its environment, the handles it holds of
                # what it captured, comes back with it; agora #838)
                whole_clo = (not path and all(e.startswith("^") for e in dpath) and ops[k][0] == "v" and not ops[k][2]
                             and self.fn.vars[ops[k][1]].ty is not None
                             and self.fn.vars[ops[k][1]].ty[0] == "closure")
                sub = held_stored(self.held_of_copy(avs[k].held, name), tuple(path), 0, 0 if sum_path_cut(dpath) else 1, dpath)
                sub = self.held_at_part(sub, name, k, path, None, dpath)
                aty = self.ty_of_place((ops[k][1], tuple(ops[k][2]))) if ops[k][0] == "v" else None
                dty = self.fn.vars[dest_vid].ty if dest_vid is not None else None
                lent = any(x[0] == k and not x[1] and x[2] in ("view", "handle") for x in sm["lends"])
                if not path and not lent and not (dty is not None and dty[0] in VIEW_TYPES):
                    # (…and an argument that is a view itself is held there; where the result is
                    # lent from it, it is known for that)
                    held |= self.view_kept(st, ops[k], avs[k], self.T.at(dty, dpath) if dty is not None else None, sm, dpath,
                                           (site, "vk", k, dpath))
                held |= hroot(sub if whole_clo else self.closure_owned(sub), dpath)
                if not path and not dpath and avs[k].own == "L" and dest_vid is not None:
                    ty = self.fn.vars[dest_vid].ty
                    if ty is not None and ty[0] in VIEW_TYPES:
                        # a copy of a view is that view (MEMORY.md §2.13)
                        vcopy = avs[k]
                        cur = st.vals.get(ops[k][1]) if ops[k][0] == "v" and not ops[k][2] else None
                        vcopy_own = cur is not None and cur.own == "O" and self.fn.vars[ops[k][1]].kind != "temp"
                elif (not path and not dpath and avs[k].own == "O" and dest_vid is not None
                      and ops[k][0] == "v" and not ops[k][2] and self.fn.vars[ops[k][1]].kind != "temp"
                      and self.fn.vars[dest_vid].ty is not None and self.fn.vars[dest_vid].ty[0] == "s"
                      and self.fn.vars[ops[k][1]].ty == self.fn.vars[dest_vid].ty):
                    # (…and a copy of an owned raw string in a binding is a
                    # view of that binding's buffer)
                    vcopy = AV("L", {self.loan(st, (site, "vc", k), (ops[k][1], ()), "view")},
                               {(ops[k][1], ())}, frozenset())
                    vcopy_own = True
            else:
                held |= hfrom(avs[k].loans, dpath)
                behind = self.behind_view(avs[k], ops[k], path, kind)
                for q in behind:
                    held.add((dpath, self.loan(st, (site, "bvr", k, dpath, q), q, kind)))
                for a in avs[k].alias if not behind else ():
                    held.add((dpath, self.loan_al(st, (site, "r", k, dpath), avs[k], a, path, kind, sm, k)))
        # (a core library function whose summary is declared, that takes an
        # argument over and keeps it in its result, changing nothing of it
        # and storing it nowhere else: the argument goes on whole there -
        # the result itself, or the payload of the handle it makes, whichever
        # has its type (arc_new) - and so do its views of its own parts,
        # call_mo, AGORA-869)
        # (…and a function walked here says so itself: `rmoves`)
        if self.call_mo and dest_vid is not None and (self.declared(name) or name in self.summ):
            for (k, ov, _own, _skip) in self.call_mo:
                aty = self.fn.vars[ov].ty
                if name in self.summ:
                    kp = self.rmoves(sm, k)
                    # (…on every return: what other values view of it goes
                    # on too; a declared summary has one way out)
                    kall = self.rmoves(sm, k, strict=True) is not None
                else:
                    kp = self.keeps_whole(sm, k, dest_vid, aty) if aty is not None else None
                    kall = True
                if kp is not None:
                    self.call_mo_at.append((k, kp, kall))
        if dest_vid is not None:
            # what the result holds of its own parts (a field viewing a
            # sibling field): views of the result's holder. (…the value a
            # callee made on the runs it hands none of the caller's back, too)
            for (dpath, path, kind) in sm.get("selfholds", ()):
                held.add((tuple(dpath), self.loan(st, (site, "self", tuple(dpath)), (dest_vid, tuple(path)), kind)))
        if sm["res"] == "own":
            if vcopy is not None:
                # (a view of an owned raw string's own buffer is that
                # binding's view, not "what a call lent")
                if vcopy_own and dest_vid is not None:
                    self.vcopy_temps.add(dest_vid)
                return AV("L", vcopy.loans, vcopy.alias, held, vcopy.own == "L" and not vcopy_own)
            return AV("O", (), (), held)
        if sm["res"] == "lent":
            loans, alias = set(), set()
            if dest_vid is not None:
                self.call_by_fn[dest_vid] = name in self.prog.fns and name not in getattr(self.prog, "trusted", ())
                # (the arguments this call may hand back whole, as written)
                self.call_lent[dest_vid] = [ops[k] for (k, path, kind) in sm["lends"]
                                            if not path and kind == "handle" and k < len(ops)]
                # (…and whether that is all it lends: one argument, whole -
                # nurlc's lend kind 1, the return's handover)
                self.call_lent_only[dest_vid] = (len(sm["lends"]) == 1 and len(self.call_lent[dest_vid]) == 1
                                                 and not sm.get("twice"))
            part = False
            for k in whole:
                # (one the call took is moved already: what it held is in
                # `avs`, AGORA-869)
                took = k in cmoved
                if not took:
                    self.pays_go(st, ops[k][1], line)
                moved = avs[k] if took else self.move_out(st, ops[k][1], line)
                # (…and what it only borrowed on some path, `( f ? c a ( mk ) )`,
                # the result borrows through this call: it selects no owner. But
                # for a closure: the arm hands `a` over, and the result owns it.)
                clo = self.fn.vars[ops[k][1]].ty[0] == "closure"
                for l in moved.loans:
                    if (not clo and l in self.loans and self.loans[l][1] == "handle"
                            and self.fn.vars[self.loans[l][0][0]].kind in ("local", "param")):
                        # (…of a parameter or a capture as much as of a local:
                        # a payload of the result is lent on those runs, AGORA-1915)
                        nl = self.loan(st, (site, "l", k), self.loans[l][0], "handle",
                                       l[3] if len(l) > 3 else frozenset())
                        self.arm_lends.add(nl)
                        loans.add(nl)
                    else:
                        loans.add(l)
                ats = {d for d in whole_at.get(k, ()) if d} if () not in whole_at.get(k, {()}) else set()
                if took:
                    # (…and, taken, it goes on whole there: its views of its
                    # own parts are views of the result's - call_mo)
                    for d in (ats or {()}):
                        self.call_mo_at.append((k, d, False))
                if ats:
                    # (…under the field it sits in, where it is part of the
                    # result)
                    for d in ats:
                        held |= hroot(moved.held, d)
                else:
                    held |= moved.held
            for (k, path, kind) in sm["lends"]:
                if k >= len(avs) or avs[k].own == "N" or (k in whole and not path):
                    continue
                av = avs[k]
                if kind == "held":
                    # what the argument holds, handed back as the value itself
                    back = self.rets_held(rets, k, path, ()) if of_ret(path) else hsub(self.held_of_copy(av.held, name), tuple(path))
                    loans |= hloans(back)
                    bty = self.fn.vars[dest_vid].ty if dest_vid is not None else None
                    if bty is not None and bty[0] == "slice":
                        # (…a slice: what is done through it is done where the
                        # argument's own view of it points)
                        alias |= set(self.view_value(back).alias) | self.caller_views(back, bty, av.alias, path)
                    continue
                if kind == "handle" and not path and k in sm["consumes"] and k not in whole:
                    # an argument the callee took over and hands back as it
                    # is: the caller's own again, holding what it held
                    # (MEMORY.md §7.5, agora #463)
                    held |= av.held
                    part = True
                    if k in cmoved:
                        # (…taken, it goes on whole there: its views of its
                        # own parts are views of the result's - call_mo)
                        self.call_mo_at.append((k, (), False))
                    continue
                if (kind == "handle" and path and "*" not in path and ops[k][0] == "v" and not ops[k][2]
                        and av.own == "O" and self.fn.vars[ops[k][1]].kind == "temp"
                        and not self.views_part(dest_vid, self.ty_of_place((ops[k][1], tuple(path))))):
                    # a part of an owned temporary the callee hands back - a
                    # field, a payload: not an element of its buffer - is
                    # taken out of it: the result owns the part, the rest
                    # goes with the temporary (MEMORY.md §1, Temporaries)
                    held |= hsub(av.held, tuple(path))
                    self.part_gone(st, (ops[k][1], tuple(path)))
                    part = True
                    continue
                loans |= av.loans
                # (AGORA-1120: an element read at an index a literal wrote
                # lends that one element, where the elements hold no views:
                # A2's `RhsT.atIdx`; what is lent out of a value lending one
                # element is inside that element too)
                kix = None
                if (k == 0 and len(ops) == 2 and tuple(path) == ("*",) and kind == "handle"
                        and ops[1][0] == "c" and len(ops[1]) > 2 and idx_callee(name) and self.lib_callee(name)):
                    kix = ops[1][2]
                behind = self.behind_view(av, ops[k], path, kind)
                for q in behind:
                    alias.add(q)
                    loans.add(self.loan(st, (site, "bv", k, q), q, kind))
                cands = [(a[0], (a[1] + tuple(path))[:PATH_MAX]) for a in av.alias] if not behind else []
                # (the alias each place is below: what its cut left out, AGORA-1122)
                srcal = {(a[0], (a[1] + tuple(path))[:PATH_MAX]): a for a in av.alias}
                typed = [pl for pl in cands if not self.ill_typed(pl)]
                for pl in (typed or cands):
                    a0 = srcal[pl]
                    pix = self.alias_ix(av, a0) if ix_view_callee(name) and self.lib_callee(name) else None
                    if (kix is not None and not a0[1] and self.fn.vars[a0[0]].kind == "local"
                            and not self.fn.vars[a0[0]].byref and st.vals.get(a0[0]) is not None
                            and st.vals[a0[0]].own == "O"):
                        # (...of an owned Vec a local of the function holds,
                        # of Strings or Vecs that hold no views: what
                        # `RhsT.atIdx` types)
                        ety = self.ty_of_place(pl)
                        if ety is not None and ety[0] in ("String", "vec") and not self.holds_views_deep(ety):
                            pix = (0, kix)
                    # (a place the path cannot reach - a variant's payload
                    # asked of a Vec - is none the lend is of, where one
                    # the path reaches is there)
                    if kind == "handle" and path and self.scalar_place(pl):
                        # (a handle of a number is no handle: a lend of the
                        # elements of a `Vec f` lends their storage - the
                        # `view` beside it - and nothing else)
                        continue
                    alias.add(pl)
                    if not self.of_own_part_alone(st, av, pl):
                        loans.add(self.loan_al(st, (site, "l", k), av, srcal[pl], path, kind, sm, k, ix=pix))
                lheld = hsub(av.held, tuple(path))
                if dest_vid is not None and lheld and av.alias:
                    a0 = min(av.alias)
                    lheld = self.held_wrapped(lheld, self.lent_ty((a0[0], (a0[1] + tuple(path))[:PATH_MAX]), self.fn.vars[dest_vid].ty),
                                              self.fn.vars[dest_vid].ty)
                held |= lheld
                if (dest_vid is not None and not path and ops[k][0] == "v" and not ops[k][2]
                        and ops[k][1] in self.call_mixed and self.fn.vars[ops[k][1]].kind == "temp"):
                    # (…one that is this function's own on some calls goes on
                    # in the result, and its views of its own parts with it)
                    held = set(self.held_of_own(st, AV("L", (), {(ops[k][1], ())}, held), dest_vid))
                    if self.fn.vars[dest_vid].ty is not None and self.T.copyable(self.fn.vars[dest_vid].ty):
                        # (one with no copy stays a lend for what takes it)
                        self.call_mixed.add(dest_vid)
            if whole or part:
                # (its own on the calls that handed a temporary back, a lend
                # of the other arguments on the rest: owned per call)
                return AV("O", loans, alias, held)
            dty = self.fn.vars[dest_vid].ty if dest_vid is not None else None
            if dty is not None and dty[0] in VIEW_TYPES:
                # a view handed back out of where it was kept (an element
                # that is a slice, a raw string) is that view: it points
                # where the kept one points
                top = frozenset((hp, l) for hp, l in held if not hp)
                kept = self.view_through(self.view_value(top), top, dty)
                if kept.own == "L":
                    loans |= kept.loans
                    alias |= kept.alias
                    held = {(hp, l) for hp, l in held if hp}
            mixed = sm.get("mixed") or dty == ("s",) and any(
                k < len(ops) and ops[k][0] == "v" and not ops[k][2] and ops[k][1] in self.call_mixed
                for (k, path, _) in sm["lends"] if not path)
            if not loans and not alias:
                if mixed and dty == ("s",):
                    # (a string of the callee's own on some runs, a literal
                    # it was given on the rest)
                    self.call_mixed.add(dest_vid)
                # (…and a struct of views is what it holds)
                return AV("O" if held and self.T.nodrop(dty) else "N", (), (), held)
            if dty == ("s",) and (name not in self.prog.fns or name in getattr(self.prog, "trusted", ())):
                # (raw code may hand back a place inside the string it was
                # given: a view of a part of it, which is not told by the
                # buffer - raw_told)
                for l in [l for l in loans if l in self.loans and not self.loans[l][0][1]]:
                    root = self.loans[l][0][0]
                    if self.fn.vars[root].kind == "local" and self.fn.vars[root].ty == ("s",):
                        loans.add(self.loan(st, (site, "in", root), (root, ("*",)), "view"))
            if mixed and dest_vid is not None:
                self.call_mixed.add(dest_vid)
            return AV("L", loans, alias, held, call=True)
        return NONE

    def lent_ty(self, pl, rty):
        """The type of place `pl`, of which a call lent a part as its result of type `rty`.  What a
        map has at `*` is a key or a value: the one that the result is, or is around.  (nurlc's
        __lent_ty)"""
        ty = self.ty_of_place(pl)
        if ty is not None or rty is None or not pl[1] or pl[1][-1] != "*":
            return ty
        up = self.ty_of_place((pl[0], tuple(pl[1][:-1])))
        for u in getattr(self.prog, "containers", {}).get(up[1] if up is not None and up[0] == "named" else None, ()):
            if u == rty or rty[0] in ("opt", "res") and u in rty[1:]:
                return u
        return None

    @staticmethod
    def held_wrapped(held, lty, rty):
        """`held`, what a lent value of type `lty` holds, as a call's result of
        type `rty` holds it: at the payload's place, where the result is an
        option or a result around that value - `^ ( vec_get [T] v 0 )` lends
        the element, not an option."""
        if lty is None or rty is None or lty == rty or rty[0] not in ("opt", "res"):
            return held
        out = set()
        if lty == rty[1]:
            out |= hroot(held, ("#T0",))
        if rty[0] == "res" and lty == rty[2]:
            out |= hroot(held, ("#F0",))
        return out or held

    def named_param(self, st, op, ty):
        """The operand `op`, or the parameter it is a second name of, `: H b a`,
        for a type with no copy: named in a literal, the name is that parameter
        (nurlc's eng_named_param)."""
        if op[0] != "v" or op[2] or ty is None:
            return op
        v, av = self.fn.vars[op[1]], st.vals.get(op[1])
        if v.mut or v.kind != "local" or av is None or av.call or av.own != "L" or len(av.alias) != 1:
            return op
        ((p, path),) = av.alias
        if (not path and p in self.pidx and self.fn.modes[self.pidx[p]] == "in" and st.vals.get(p) is not None
                and st.vals[p].own == "P" and self.T.owning(ty) and not self.T.copyable(ty)):
            return ("v", p, path)
        return op

    def is_call_mixed(self, vid):
        """Is `vid` the result of a call that is the caller's own on some runs:
        by that call's own answer, or by that of a call it hands back whole,
        `( id ( pick c a ) )`?  (nurlc's eng_call_mixed)"""
        if vid in self.call_mixed:
            return True
        return self.fn.vars[vid].kind == "temp" and any(
            op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "temp" and self.is_call_mixed(op[1])
            for op in self.call_lent.get(vid, ()))

    def ho_on(self, av, place=None):
        """Does `av` hold the borrow the field hand-over made of the first
        reader at `place` (`ho`) - at any place, without one?"""
        return any(isinstance(l, tuple) and isinstance(l[0], tuple) and l[0] and l[0][0] == "ho"
                   and (place is None or self.loans.get(l, (None,))[0] == place) for l in av.loans)

    def ho_goes(self, st, vid, line):
        """A later reader that owns its value on some runs is given to what
        keeps it: on the runs it reads a binding that took a field's old
        value, that binding's value goes with it."""
        av = st.vals[vid]
        ho = {l for l in av.loans if isinstance(l, tuple) and isinstance(l[0], tuple) and l[0] and l[0][0] == "ho"
              and l in self.loans}
        for t in sorted({self.loans[l][0][0] for l in ho}):
            if st.vals.get(t) is not None and st.vals[t].own == "O":
                self.effect(st, (t, ()), "replace", line)
                st.vals[t] = AV("X")
        st.vals[vid] = AV(av.own, av.loans - ho, {a for a in av.alias if st.vals.get(a[0]) is None or st.vals[a[0]].own != "X"},
                          av.held, av.call)
        return st.vals[vid]

    def handover(self, st, place, dead0):
        """A store replacing a place whose old value a binding reads - the
        place itself, or a part of it - hands that old value over to the
        binding (MEMORY.md §7.6, agora #265): it owns it from here on.  A
        binding that owned its value on other paths already (a join) owns
        it on every path then.  Answers whether it handed the old value to
        someone on every path: then the store releases nothing, and runs no
        `% Drop`.  A binding that may read another place instead takes it on
        some runs only, and on the others the store releases it."""
        # (an `inout` parameter given a new value hands its old one to no
        # binding that reads it: codegen has no drop flag of its own to hand
        # over from and frees it outright, agora #886.)
        # (a part of another value it was stored into by name took it out of
        # the slot, agora #598, and keeps it: below)
        # (an element of a slice, or a part of one, has no slot codegen could
        # hand it over from: the store releases the old one)
        if self.kept_element(place, False):
            return False
        iop = (not place[1] and place[0] in self.pidx and self.fn.vars[place[0]].kind == "param"
               and self.fn.modes[self.pidx[place[0]]] == "inout")
        takers, sure = [], False
        for vid, av in sorted(st.vals.items()):
            if iop or av.own not in ("L", "O") or not av.alias or self.fn.vars[vid].kind == "temp":
                continue
            # (the place itself, or the payload of an option or a result
            # that is the place - agora #170: not a field, an enum's
            # payload or an element, which go with the value replaced)
            # (…one of the places a join's binding may read: which one it
            # holds is told at run time by the handle's identity. On the
            # paths that selected another it goes on borrowing that one)
            here = {a for a in av.alias if a[0] == place[0] and prefix(place[1], a[1])
                    and a[1][len(place[1]):] in ((), ("#T0",), ("#F0",))}
            if not here:
                continue
            if av.own == "O" and not av.loans:
                continue
            # (…nor the payload a call lent out of the place, `: String s (
            # pay o )`: codegen keys an option owner by its payload only for
            # a `??` cursor over it, and frees the old payload under a call's
            # lend - a use after free under --no-borrowck, AGORA-1006)
            if av.call and any(a[1][len(place[1]):] in (("#T0",), ("#F0",)) for a in here):
                continue
            # (a later reader the hand-over made a borrow of the first one:
            # replacing the first releases the value it was handed, which
            # codegen hands to no one - the borrow ends there, agora #387)
            # (…and where another place it may read is replaced: codegen links
            # it to the binding that took the field's old value alone)
            if self.ho_on(av):
                continue
            # (…nor one whose borrow of the place had ended before the store:
            # what a closure that ran gave the place since is not what it reads)
            if any(l in dead0 and self.loans.get(l, (None,))[0] in here for l in av.loans):
                continue
            # (…nor a binding codegen never linked to the place's variable
            # before this statement - one `=` gave a call's lend of it, `= o
            # ( id other )`, however often it is given back to itself after:
            # `= other` frees the old value under it. Its loan ends there
            # instead - agora #881, #886)
            # (But where a binding before it takes the old value on every run,
            # that one keeps it alive, and this one reads it there: AGORA-1879)
            if not (sure and takers) and not self.linked(vid, place[0]):
                continue
            # (…nor a copy of a struct whose part was taken, or given a value of
            # its own: it is not the old value any more, and codegen tells by
            # the whole)
            # (A part that owns nothing, a view, makes it no other value.)
            if (any(g[0] == vid and g[1] for g in st.cop | st.gone)
                    or any(d[0] == vid and d[1] and self.T.owning(self.ty_of_place(d))
                           and self.ty_of_place(d)[0] not in VIEW_TYPES for d in st.did)):
                continue
            ty = self.fn.vars[vid].ty
            if ty is None or ty[0] in VIEW_TYPES or ty[0] == "closure":
                continue
            # (…nor a binding of another type than the place it reads - an
            # option a call wrapped the place's value in, `wrap s → ? String`:
            # codegen hands the old value to no one and frees it under the
            # payload, agora #1000)
            if any(self.ty_of_place(a) != ty for a in here):
                continue
            keep = {l for l in av.loans if self.loans.get(l, (None,))[0] not in here}
            if not takers:
                # (the first binding that read it: one value has one owner)
                st.vals[vid] = AV("O", keep, frozenset(), av.held)
            else:
                # (a later reader of the same place borrows from the one that
                # took it: from the first, or, on the runs that one reads
                # another place, from the next - so from each up to the first
                # that reads nothing else. Where every one of those may read
                # another place, this one takes the old value on the runs they
                # do, and runs its `% Drop` when it ends; and so does one that
                # owns another value on some runs, `? p ( mk ) . h t`)
                ho = {self.loan(st, ("ho", vid, t), (t, ()), "handle") for t in takers}
                # (…and it goes on naming what else it may read: what is done
                # through it is done there)
                st.vals[vid] = AV("L" if sure and av.own != "O" else "O", keep | ho,
                                  {(t, ()) for t in takers} | (set(av.alias) - here), av.held)
            if not sure:
                takers.append(vid)
            sure = sure or (av.own == "L" and here == set(av.alias))
        if not takers:
            # …or to the part of another value that was given a copy of its
            # handle (a field of a struct the caller holds): that part owns
            # the old value from here on
            for vid, av in sorted(st.vals.items()):
                mine = {(hp, l) for hp, l in av.held
                        if hp and l in self.loans and self.loans[l] == (place, "handle")
                        and l not in self.cap_loans and not any(e.startswith("^") for e in hp)}
                if mine and av.own in ("O", "P"):
                    st.vals[vid] = AV(av.own, av.loans, av.alias, av.held - mine, av.call)
                    return True
        return sure

    def part_lost(self, st, vid, path):
        """A closure gives the part of binding `vid` at `path` a new value.
        Where the binding is a copy of what another keeps, on some runs or on
        all, would nothing release it?  (Codegen's flag of such a part is the
        function's that bound the copy.)"""
        cur, v = st.vals.get(vid), self.fn.vars[vid]
        if not path or "*" in path or cur is None or v.kind != "local" or v.ty is None or v.ty[0] != "named":
            return False
        fty = self.ty_of_place((vid, path))
        if fty is None or fty[0] in VIEW_TYPES or not self.T.owning(fty):
            return False
        return bool(cur.alias) if cur.own == "L" else bool(self.lent_part_readers(st, vid, path, cur)[1])

    def lent_part_readers(self, st, vid, path, cur):
        """Binding `vid` owns its value on some runs and holds a copy of
        another's on the others.  Its part at `path` is given a new value: the
        bindings that read the part, and where it stands in what `vid` is a
        copy of.  On the runs `vid` owns nothing the old part stays there, and
        its readers read it on there."""
        v = self.fn.vars[vid]
        if cur is None or cur.own != "O" or not (cur.alias or cur.loans) or v.kind != "local" or not self.part_own(vid, path):
            return [], frozenset()
        fty = self.ty_of_place((vid, path))
        if fty is None or fty[0] in VIEW_TYPES or fty[0] == "closure" or not self.T.owning(fty):
            return [], frozenset()
        srcs = [a for a in self.value_aliases(vid, cur.alias) if a[0] != vid] + self.lent_handles(vid, cur)
        lent = frozenset((a[0], (tuple(a[1]) + path)[:PATH_MAX]) for a in srcs)
        if not lent:
            return [], lent
        parts = {(vid, path + p) for p in ((), ("#T0",), ("#F0",))}
        return [ow for ow, ov in sorted(st.vals.items()) if ov is not None and ov.own in ("L", "O") and ow != vid
                and self.fn.vars[ow].kind != "temp" and parts & set(ov.alias)], lent

    def owned_outright(self, st, vid):
        """Does the local `vid` own its value on every run?"""
        av = st.vals.get(vid)
        return (vid in self.fn.vars and self.fn.vars[vid].kind != "param" and av is not None and av.own == "O"
                and not av.loans and not av.alias)

    def taken_lends(self, st, places):
        """What the owners `places` names whole read on the runs they own
        nothing: it goes with the value that is moved out of them."""
        out = set()
        for a in places:
            root = st.vals.get(a[0])
            if a[1] or root is None or root.own != "O":
                continue
            out |= {l for l in root.loans if l in self.loans and (self.loans[l][0][0], ()) not in places}
        return out

    def part_lent(self, st, vid, rv, new):
        """A `: ~` binding `vid` given `new`, a view of a part of a value, of a
        type with no copy: `: ~ H x . o 1`. It lends that part and hands it on
        under no name: it may be given another value, or a new field, while `o`
        keeps the part, and no second value stands in for it. A loan of the
        part (site "np") says so to whoever takes the value on, by this name or
        a second one (take_payload, move_out). A payload a `??` arm binds goes
        on through a `: ~` name of it: codegen follows that one to its option.
        AGORA-1496. So does the value of a block that ends in a payload read by
        its number, `{ . q 1 }`: nothing tells the option that it went
        (AGORA-1897)."""
        v = self.fn.vars[vid]
        # (…a payload read by its number, or a second name of one: num_name)
        by_num = rv[0] == "use" and rv[1][0] == "v" and (rv[1][2] or self.num_name(rv[1][1]))
        if new.alias:
            (self.num_names if by_num else self.own_names).add(vid)
        tail = v.kind == "temp" and rv[0] == "use" and rv[1][0] == "v" and bool(rv[1][2])
        if (v.kind != "local" and not tail and vid not in self.block_temps or not new.alias or v.ty is None or v.ty[0] in VIEW_TYPES or v.ty[0] == "closure"
                or not self.T.owning(v.ty) or self.T.copyable(v.ty)):
            return new
        src = rv[1][1] if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] else None
        named = (rv[0] == "use" and src is None) or src in self.part_names
        # (a block that ends in such a name is one, `: ~ H z { a }`)
        if not tail and (not v.mut or vid in self.block_temps):
            if named:
                self.part_names.add(vid)
            return new
        loans = set(new.loans)
        for a in sorted(new.alias):
            if tail and (self.fn.vars[a[0]].kind == "temp" or any(not e.startswith("#") for e in a[1])):
                continue
            if a[1] and (named or any(e != "*" and not e.startswith("#") for e in a[1])):
                loans.add(self.loan(st, ("np", vid, a), (a[0], tuple(a[1])), "handle"))
        return AV(new.own, loans, new.alias, new.held, new.call)

    @staticmethod
    def av_part_lent(av):
        """May `av` be such a part?"""
        return any(isinstance(l[0], tuple) and l[0][0] == "np" for l in av.loans)

    def gives_whole(self, st, a):
        """Is place `a` a whole binding that owns its value, this function's
        own to give away: a local, or a `sink` parameter not given up yet?
        nurlc moves the value of either out through a cursor of it
        (eng_gives_whole)."""
        v = st.vals.get(a[0])
        if a[1] or v is None:
            return False
        if self.fn.vars[a[0]].kind == "local":
            return v.own == "O"
        return v.own == "P" and a[0] in self.pidx and self.fn.modes[self.pidx[a[0]]] == "sink"

    def gives_payload(self, st, a):
        """Is place `a` the payload of an option or a result that a local of
        this function owns (eng_own_payload_at)?"""
        v = st.vals.get(a[0])
        if not a[1] or "*" in a[1] or not a[1][-1].startswith("#") or v is None:
            return False
        if self.fn.vars[a[0]].kind != "local" or v.own != "O":
            return False
        ty = self.ty_of_place((a[0], a[1][:-1]))
        return ty is not None and ty[0] in ("opt", "res")

    def zero_drops(self, ty, seen=frozenset()):
        """Would releasing a value of this type that is all zeros run a
        destructor of the program's own?  (An option, a String, a container
        and an enum are empty then; a result's zeros are its error arm.)"""
        if ty is None or ty in seen or self.T.is_scalar(ty):
            return False
        if ty[0] == "res":
            return self.zero_drops(ty[2], seen | {ty})
        if ty[0] != "named":
            return False
        if f"drop__{ty[1]}" in self.prog.fns:
            return True
        if ty[1] not in self.prog.structs:
            return False
        return any(self.zero_drops(p, seen | {ty}) for _, p in self.dtor_parts(ty))

    def zeros_are_a_value(self, ty, seen=frozenset()):
        """Are zeros a value of this type, one that every use of it is right
        with: a number, an option (`F`), a slice of no elements, a struct of
        those, an enum whose first variant holds nothing or those?"""
        if ty is None or ty in seen:
            return False
        if self.T.is_scalar(ty) or ty[0] in ("opt", "slice", "ptr"):
            return True
        if ty[0] == "res":
            return self.zeros_are_a_value(ty[2], seen | {ty})
        if ty[0] != "named" or f"drop__{ty[1]}" in self.prog.fns:
            return False
        if ty[1] in self.prog.structs:
            return all(self.zeros_are_a_value(p, seen | {ty}) for _, p in self.dtor_parts(ty))
        vs = self.T.variants(ty)
        return bool(vs) and all(self.zeros_are_a_value(p, seen | {ty}) for p in vs[0][1])

    def slot_no_empty(self, ty):
        """Is there no value of this type that a container's slot could be
        left with, once what was in it has been taken out?  It is left all
        zeros: what reads the place next would read them, and the container
        releases them with the rest (nurlc's et_slot_no_empty; AGORA-1489,
        AGORA-1903)."""
        if ty is None or self.T.is_scalar(ty) or ty[0] in ("closure", "s"):
            return False
        return self.zero_drops(ty) or not self.T.copyable(ty) and not self.zeros_are_a_value(ty)

    def own_on_some_runs(self, av, ty, into_literal=False):
        """Is `av`, of a type `ty` with no copy, what a call lends on some runs
        and makes on the others?  (`into_literal`: a literal takes it.  An option
        or a result that is lent out of a local whole brings the local's value
        along then, told apart by its buffer.  Not one that an arm of the call's
        argument lent, `( id ? c a ( mk ) )`: no code compares the two, and `a`
        keeps its value.  AGORA-1906)"""
        wrap = into_literal and ty is not None and ty[0] in ("opt", "res")
        return (av.own == "O" and bool(av.loans) and ty is not None and ty[0] not in VIEW_TYPES
                and self.T.owns_handle(ty) and not self.T.copyable(ty)
                and any(l in self.loans and self.loans[l][1] == "handle"
                        and not (wrap and l not in self.arm_lends and not self.loans[l][0][1] and self.fn.vars[self.loans[l][0][0]].kind == "local") and (
                    av.call or (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l")) for l in av.loans))

    def arm_runs(self, st, vid):
        """What the local `vid`, of a type with no copy, that owns its value on
        other runs borrows on those a join's arm or an `=` gave it what the
        caller keeps, or a part of what another value keeps.  (Not of a local
        an arm named: its value goes with the binding.)"""
        av = st.vals.get(vid)
        if av is None or av.own != "O":
            return set()
        if not self.param_names(st, vid, av) and not self.join_lends(st, vid, 4):
            return set()
        out = {l for l in av.loans if l in self.loans and self.loans[l][1] == "handle"}
        if not out:
            for a in sorted(av.alias):
                if self.fn.vars[a[0]].kind == "param":
                    return {self.loan(st, ("ar", vid), (a[0], tuple(a[1])), "handle")}
        return out

    def runs_lent(self, st, places):
        """What the parts `places` of owners are lent on some runs: a part of
        a value that a call lends on some runs, `: ?K o ( pick v c )`, is lent
        on those runs too, and so is one of what a join or an `=` gave a
        parameter on some, `: ~ ?K o ? c p ( mk )` (AGORA-1845).  Only of a
        part that has no copy: any other is copied where it is lent."""
        out = set()
        for vid, path in places:
            root = st.vals.get(vid)
            if not path or root is None or root.own != "O":
                continue
            pty, ty = self.ty_of_place((vid, path)), self.fn.vars[vid].ty
            if pty is None or not self.T.owns_handle(pty) or self.T.copyable(pty) or ty is None or ty[0] in VIEW_TYPES:
                continue
            out |= {l for l in root.loans if l in self.loans and self.loans[l][1] == "handle" and (
                root.call or vid in self.call_binds or (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l"))}
            out |= self.arm_runs(st, vid)
        return frozenset(out)

    def in_enum(self, a):
        """Is place `a`, which ends in a payload, one of a value of the
        program's own enum, or of an option or a result such an enum keeps, at
        any depth (nurlc's __ep_in_enum)?"""
        path = a[1]
        while path and path[-1].startswith("#"):
            path = path[:-1]
            ty = self.ty_of_place((a[0], tuple(path)))
            if ty is not None and ty[0] == "named":
                return True
        return False

    def take_payload(self, st, av, line, direct=True, named=False, gives=True):
        """A value read in place out of what owns it - a binding a cursor or
        a join names, a field, an element, a payload - is taken out of its
        owner when it is consumed: the owner (or that part of it) is moved,
        on some paths only when the value may be one of several.  (`named`: a
        binding takes it, whose drop flag tells on which runs it is lent;
        nothing else can.  `gives`: what an owner taken is itself a second name
        of goes with it - a `:` binding of a block or a join goes on borrowing
        that, and gives it away where it is given away.)"""
        if not av.alias or self.av_part_lent(av):
            return False
        if not named and self.runs_lent(st, av.alias):
            self.err(line, "a part of a value that is a borrow on some paths is handed on, and it cannot be copied")
        roots = []
        for vid, path in av.alias:
            root = st.vals.get(vid)
            if root is None or root.own not in ("O", "P"):
                return False
            if path and path[-1].startswith("#"):
                pty = self.ty_of_place((vid, path))
                if (pty is not None and self.T.owning(pty) and not self.T.copyable(pty)
                        and self.in_enum((vid, path))):
                    # the payload of an enum of the program's is taken out
                    # of its slot, which is left empty (agora #175): one
                    # that cannot be copied has no empty state, so the enum
                    # keeps it and the arm is lent it (agora #641). An
                    # option's or a result's payload is handed over, and
                    # its option with it; one that an enum keeps goes
                    # nowhere either, nor what is in it (AGORA-2149).
                    return False
            if "*" in path and self.slot_no_empty(self.ty_of_place((vid, path))):
                # an element taken out leaves its slot all zeros, and a
                # destructor of the program's own would run on them where the
                # container is released (AGORA-1489): it stays where it is
                return False
            if ("*" in path and vid in self.pidx and self.pidx[vid] < self.ncap
                    and self.ty_of_place((vid, path)) is not None and not self.T.copyable(self.ty_of_place((vid, path)))):
                # (…nor out of a container that a closure captured, which keeps
                # its elements for the next run, AGORA-1915)
                return False
            if "*" not in path and any(not e.startswith("#") for e in path):
                pty = self.ty_of_place((vid, path))
                if pty is not None and self.T.owning(pty) and not self.T.copyable(pty):
                    # a value that cannot be copied has no empty state to
                    # leave where it was: the field keeps it, and a read of
                    # it is a lend (MEMORY.md §7.6, "Values that cannot be
                    # copied"). The payload of a binding's own option is
                    # taken with the option, which is not read after.
                    return False
            roots.append((vid, path, root))
        sure = len(roots) == 1
        if self.take_pre is None:
            self.take_pre = st.dead
        for vid, path, root in roots:
            # (an element taken leaves its slot empty: what was lent out of
            # the elements before ends, as after a vec_remove - §2.5. A
            # field or a payload taken out leaves the rest of its value as
            # it was: only what was lent out of the part itself ends.)
            part = bool(path) and path[-1] != "*"
            if "*" in path:
                # an element taken out of its slot through another name of a
                # `~` loop's element (`: T y x`, then `y` consumed): that
                # loop moves its element out (AGORA-1073)
                for x in self.fe_walking:
                    xa = st.vals.get(x)
                    hit = [a for a in xa.alias if a[0] == vid and tuple(path[:len(a[1])]) == tuple(a[1])] if xa is not None else ()
                    for a in hit:
                        self.fe_part_viewed(st, x, tuple(path[len(a[1]):]), line)
                    if hit:
                        self.fe_note_moved(x, line)
            if root.own == "P" and not (path and self.fn.modes[self.pidx[vid]] == "inout") and "*" not in path:
                # (a part taken out of an `inout` parameter is a change to
                # the caller's binding, which stays the caller's; an element
                # taken out of a container parameter is a change to its
                # elements, which ends what the caller lent out of them and
                # leaves the container the caller's: agora #588. A part of a
                # capture held by pointer: nothing outside reads or releases
                # the binding without it)
                if path and vid in self.stale_caps:
                    self.s_consumes.add(self.pidx[vid])
                elif not path and self.inout_empties(vid):
                    # (an `inout` parameter handed on whole by a second name:
                    # its place in the caller is emptied there, as where its
                    # own name is handed on - the caller's binding is given a
                    # value, and stays its: AGORA-1868)
                    st.gone = st.gone | {(vid, ())}
                else:
                    self.param_given(st, vid)
            # (…on some runs: `: ~ ?H a o  ? c { = a ( mk ) } {}  : ~ ?H v o  = v a`.
            # A join's binding gives what its arms name where it is given itself)
            if gives and not path and vid not in self.join_bound and self.fn.vars[vid].kind == "local" and root.own == "O":
                self.owners_given(st, vid, line)
            self.effect(st, (vid, path), "take" if part else "replace", line)
            if not path:
                st.vals[vid] = AV("M" if sure else "X")
            elif "*" not in path and (direct or (path[-1].startswith("#") and (
                    self.ty_of_place((vid, path[:-1])) or ("?",))[0] in ("opt", "res"))
                    # (…or taken through a binding of it out of an `inout`
                    # parameter: the caller gets it back with the field
                    # emptied - nurlc's emptied Vec is a null handle, which
                    # the caller's next push faults on; AGORA-929)
                    or (root.own == "P" and vid in self.pidx and self.fn.modes[self.pidx[vid]] == "inout")
                    # (…or out of a field of a local's, or of a parameter's this
                    # function takes over, not through a payload: codegen
                    # empties it there too - a null handle, no empty Vec - and
                    # a push through it writes to address 0; h979, AGORA-877,
                    # AGORA-1724)
                    or (root.own in ("O", "P") and not any(str(e).startswith("#") for e in path))):
                # the field is moved where it lives: it, what is under it
                # and the value as a whole are not read until it is given a
                # value again (§2.1). Taken through a binding of it, the
                # field is left empty, and an empty String or Vec is one,
                # and so is an enum's payload slot; an option's payload has
                # no empty state, the option still says it is there
                # (agora #170).
                self.part_gone(st, (vid, path))
        return True

    def did_follows(self, st, vid, rv):
        """`vid` is given what `rv` names: a part that one was given for
        itself is no part of what the two are second names of."""
        if rv is not None and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]:
            st.did = st.did | {(vid, p) for (s, p) in st.did if s == rv[1][1]}

    def part_gone(self, st, place):
        """Part `place` was taken out of its owner: it is gone by each second
        name of the owner too, until that name is given a new one.  (Not a
        part of an element, for which one a name reads is not known; nor by a
        name of the part itself, whose handle ends with the take; nor by one
        that was given a part of its own there on every path.)"""
        gv, gp = place
        add = {place}
        if gp and "*" not in gp:
            for r, av in st.vals.items():
                if r != gv:
                    add |= {(r, gp[len(a[1]):]) for a in av.alias
                            if a[0] == gv and a[1] != gp and prefix(a[1], gp)}
        add = {g for g in add if g == place or not any(d[0] == g[0] and prefix(d[1], g[1]) for d in st.did)}
        st.gone = st.gone | add

    def store_sibling_view(self, st, vid, add):
        """What `add` holds, stored into `vid`, that views inside the
        elements of a Vec of vid's and sits inside the elements of that same
        Vec: a view of one element held by another (which ones, one loan
        does not say). Such a loan is marked: an effect that may leave some
        elements keeps it held, ended, so a later read is refused (`effect`;
        nurlc's store_sibling_view, AGORA-1156). One a move made in this
        statement, of the moved value's own parts where it went, is the
        element's own."""
        ty = self.fn.vars[vid].ty if vid in self.fn.vars else None
        if ty is None:
            return
        for hp, l in add:
            if l in PSELF or l in st.dead or l in self.rr_now or l not in self.loans:
                continue
            (v, qp), kind = self.loans[l]
            if v != vid or kind not in ("handle", "view", "ref"):
                continue
            qp, hp = tuple(qp), tuple(hp)
            for j in range(min(len(qp), len(hp))):
                if qp[j] != hp[j]:
                    break
                if qp[j] == "*":
                    ct = self.ty_at(ty, qp[:j])
                    if ct is not None and ct[0] == "vec":
                        self.el_sib.add(l)
                        break

    def store_into(self, st, place, add, depth=0, already_rooted=False, base=()):
        """Record loans now held inside the value at place.  `add` entries are
        rooted at the value's root var when already_rooted (paths include the
        place's own path minus base)."""
        vid, path = place
        av = st.vals.get(vid)
        if av is None or depth > 8:
            return
        if already_rooted:
            add = hroot(add, base)
        else:
            add = hroot(add, path)
        if av.own == "L":
            # through a handle: what its places hold
            for a in av.alias:
                self.store_into(st, (a[0], a[1]), frozenset((hp, l) for hp, l in add), depth + 1, True, a[1])
            # (…and what goes into a part of the binding's own storage, no buffer's: the
            # binding is a copy of the struct that it names, and holds that itself)
            mine = frozenset((hp, l) for hp, l in self.held_into(vid, add) if "*" not in hp) if depth == 0 else ()
            if mine:
                st.vals[vid] = AV(av.own, av.loans, av.alias, av.held | mine, av.call)
            return
        add = self.held_into(vid, add)
        self.younger_views(vid, add)
        self.store_sibling_view(st, vid, add)
        self.self_views_order(st, vid, add)
        st.vals[vid] = AV(av.own, av.loans, av.alias, av.held | frozenset(add))
        # what goes into a shared handle's payload is held by the one
        # object every share of it reaches: a binding that may be another
        # handle on it holds it too (MEMORY.md §2.10, agora #392)
        tails = self.shared_tails((vid, path))
        if tails and add:
            types = {t for t, _ in tails}
            # (…somewhere in it, and a closure with what that holds)
            add = held_somewhere(add, False)
            for w, wav in list(st.vals.items()):
                if w == vid or w < 0 or wav.own not in ("O", "P", "L"):
                    continue
                wty = self.fn.vars[w].ty
                if wty is None or not (types & self.T.shared_in(wty)):
                    continue
                st.vals[w] = AV(wav.own, wav.loans, wav.alias, wav.held | add, wav.call)

    def release_runs(self, ty, seen=frozenset()):
        """Does releasing a value of type `ty` run code of the program's own,
        as nurlc's drop glue asks it (__drop_runs_code): a `% Drop`, or a
        closure's environment, which may hold one?"""
        if ty is None or ty in seen or self.T.is_scalar(ty):
            return False
        if ty[0] == "closure" or (ty[0] == "named" and str(ty[1]).startswith("dyn.")):
            return True
        if ty[0] == "named" and f"drop__{ty[1]}" in self.prog.fns:
            return True
        return any(self.release_runs(p, seen | {ty}) for _, p in self.dtor_parts(ty))

    def own_dtor_views(self, ty, seen=frozenset()):
        """May a destructor the program wrote, run where a value of type `ty`
        is released, read a view?  (One of the library's reads only what it
        owns; nurlc's __own_drop_may_read_view.)"""
        if ty is None or ty in seen or not self.T.has_udrop(ty):
            return False
        if ty[0] == "named":
            if str(ty[1]).startswith("dyn."):
                return True
            dn = f"drop__{ty[1]}"
            if dn in self.prog.fns and not self.lib_callee(dn) and self.T.view_capable(ty):
                return True
        return any(self.own_dtor_views(p, seen | {ty}) for _, p in self.dtor_parts(ty))

    def ty_held(self, ty, path, clos):
        """The type at `path` of a value of type `ty`, a closure's captures
        typed by its body, which the step into it names."""
        for i, e in enumerate(path):
            if is_in(e):
                continue
            if ty is None:
                return None
            if e.startswith("^"):
                body = self.prog.fns.get(path[i - 1][3:]) if i and is_in(path[i - 1]) else None
                k = int(e[1:]) if e not in CLO_BODY else -1
                ty = body.vars[body.params[k]].ty if body is not None and 0 <= k < len(body.params) else None
            else:
                ty = self.ty_at(ty, (e,))
        return ty

    def part_first(self, ty, q, d, own, clos):
        """A value of type `ty` is released part by part: is its part `q`
        gone when the destructor of its part `d` runs?  Two fields of a
        struct, or payloads of a variant, go in declaration order, but one
        whose release runs no code of the program's own goes after the last
        whose destructor may read a view; of two elements of one container
        (`own`: one and the same) or two captures of a closure either may be
        first.  One inside the other: the outer value's destructor runs
        first.  (nurlc's eng_part_first, __et_glue_first.)"""
        for j in range(min(len(q), len(d))):
            up = self.ty_held(ty, tuple(q[:j]), clos)
            if up is None:
                return False
            if q[j] != d[j]:
                if q[j].startswith("^") and d[j].startswith("^"):
                    return True
                parts = self.dtor_parts(up)
                if q[j].startswith("#"):
                    v = q[j].rstrip("0123456789")
                    parts = [x for x in parts if x[0][0].rstrip("0123456789") == v]
                names = [sub[0] for sub, _ in parts]
                if q[j] not in names or d[j] not in names:
                    return False
                a, b = names.index(q[j]), names.index(d[j])
                return a < b and (self.release_runs(parts[a][1])
                                  or not any(self.own_dtor_views(x[1]) for x in parts[b:]))
            if q[j] == "*" and not own and up[0] in ("vec", "slice"):
                return True
        return False

    def dtor_names(self, name, d, hp):
        """Does the destructor `drop__<name>` of the part at `d` name what is
        held at `hp`? (nurlc's eng_dtor_names)"""
        fn = self.prog.fns.get(f"drop__{name}")
        if fn is None or not fn.params or getattr(fn, "body", None) is None:
            return True
        me, paths, todo = fn.params[0], set(), [fn.body]
        while todo:
            x = todo.pop()
            if isinstance(x, (tuple, list)):
                if len(x) == 3 and x[0] == "v" and x[1] == me and isinstance(x[2], (tuple, list)):
                    paths.add(tuple(x[2]))
                else:
                    todo.extend(x)
        return any(prefix(tuple(d) + p, tuple(hp)) or prefix(tuple(hp), tuple(d) + p) for p in paths)

    def self_views_order(self, st, vid, held, own=False, among=None):
        """A value holds, in one of its parts, a view of another part of it:
        a destructor that reads the view must run while what is viewed is
        there.  The type fixes the order of the release, so the view is
        refused where the value gains it (MEMORY.md §2.14).  `own`: a view an
        element holds is one of its own parts.  (nurlc's self_views_order)"""
        v = self.fn.vars.get(vid)
        if v is None or v.ty is None:
            return
        udrop = self.T.has_udrop(v.ty)
        clos = {hp[:-1]: l[1] for hp, l in (held if among is None else among)
                if isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and hp and hp[-1] in CLO_BODY}
        if not udrop and not clos:
            return
        for hp, l in held:
            if l in PSELF or l in st.dead or l not in self.loans:
                continue
            (w, q), kind = self.loans[l]
            if w != vid or kind not in ("handle", "view", "ref"):
                continue
            for m in range(1, len(hp) + 1):
                dt = self.ty_held(v.ty, tuple(hp[:m]), clos)
                if dt is None or dt[0] != "named":
                    continue
                # (a trait object runs the destructor of what it boxes)
                dyn = str(dt[1]).startswith("dyn.") and self.T.has_udrop(dt)
                if ((dyn or f"drop__{dt[1]}" in self.prog.fns)
                        and self.part_first(v.ty, tuple(q), tuple(hp[:m]), own or l in self.rr_now, clos)
                        and (dyn or self.dtor_names(dt[1], hp[:m], hp))):
                    self.err(self.cur_line, f"part {'/'.join(hp[:m])} of {self.vname(vid)} is given a view of "
                                            f"{'/'.join(q)}, which may be released before it, and its destructor reads it")
                    return

    def moved_views_order(self, st):
        """…asked of the views a move made in this statement where the moved
        value went: of its own parts (rr_now), and of its buffer, held by what
        went into the same value with it (rh_now)."""
        for ls, own in ((self.rr_now, True), (self.rh_now, False)):
            for vid in {self.loans[l][0][0] for l in ls if l in self.loans}:
                av = st.vals.get(vid)
                if av is not None:
                    self.self_views_order(st, vid, [(hp, l) for hp, l in av.held if l in ls], own=own, among=av.held)

    def younger_views(self, vid, add):
        """A value whose release runs a destructor that may read its views
        is given no view of a binding declared after it: that binding is
        released first, on every way out and on an unwind (MEMORY.md
        §2.14)."""
        v = self.fn.vars[vid]
        if v.kind != "local" or not self.T.has_udrop(v.ty):
            return
        for _, l in add:
            if l not in self.loans or self.loans[l][1] not in ("view", "handle"):
                continue
            src = self.fn.vars[self.loans[l][0][0]]
            if src.kind == "local" and src.id > vid and src.depth >= v.depth:
                self.err(self.cur_line, f"{v.name} is given a view of {src.name}, which was declared after it "
                                        f"and is released first")
                return

    # -- closures (MEMORY.md §2.11, §7.5) -----------------------------------------
    def make_closure(self, st, rv, line):
        """A closure literal holds what it captures: a copy of the handle of
        each value captured, and the views those hold.  What it may run is
        its body: `('clo', F)` beside its captures, below the step `^b:F`."""
        _, fname, ops, site = rv
        base = (AT + fname,)
        held = {(base + ("^f",), ("clo", fname))}
        self.prog.clo_makers[fname] = self.fn.name
        body = self.prog.fns.get(fname)
        sm = self.summ.get(fname) or {}
        # (a second name of a local's value that the body gives away: the name
        # owns that value from here on, and the local is moved - as at a call
        # that gives it another, inout_lent)
        if body is not None and sm:
            takes = []
            for i, op in enumerate(ops):
                if op[0] != "v" or op[2] or i >= len(body.params):
                    continue
                cv = body.vars[body.params[i]]
                if (not {(i, 0), (i, 2)}.isdisjoint(map(tuple, sm.get("gives", ()))) if getattr(cv, "byref", False)
                        else getattr(cv, "flagcap", False) and i in sm.get("consumes", ())):
                    src = self.takeover_source(st, op[1], clo=True)
                    if src is not None:
                        takes.append((op[1], src))
                    elif self.names_payload(st, op[1]) and self.take_payload(st, st.vals[op[1]], line):
                        # (...and one of the payload a match took out of an
                        # option or a result, which goes with it, as where
                        # that name is handed on)
                        st.vals[op[1]] = AV("O", (), (), st.vals[op[1]].held)
                elif not getattr(cv, "byref", False) and getattr(cv, "given", False) and i in sm.get("consumes", ()):
                    # (…and a value that has a copy, one this function has to
                    # give: codegen moves it into the env out of the binding, the
                    # option or the result that owns it, as where the name itself
                    # is handed on. AGORA-1947)
                    lav = st.vals[op[1]]
                    src = self.env_takes(st, op[1])
                    if src and self.take_payload(st, AV("L", lav.loans, src, lav.held), line):
                        if len(lav.alias) > 1:
                            # (one of several it may name: moved on some paths)
                            for a in src:
                                if not a[1]:
                                    st.vals[a[0]] = AV("X")
                        st.vals[op[1]] = AV("O", (), (), st.vals[op[1]].held)
            for _, src in takes:
                # (...which ends every other name of it, as any move does)
                own = st.vals[src].own
                st.vals[src] = AV(own, (), (), self.give(st, src, line).held)
                self.moved_from = None
            self.inout_taken(st, takes)
        # the captures the body hands back a view of
        # (…of a closure it hands back, a handle too: one that the
        # environment could not copy in, AGORA-1989)
        seen = ("view", "handle") if body is not None and body.ret is not None and body.ret[0] == "closure" else ("view",)
        vback = ({k for (k, _, kind) in sm.get("lends", ()) if kind in seen}
                 | {k for (_, k, _, kind) in sm.get("rholds", ()) if kind in seen})
        if body is not None and body.ret is not None and body.ret[0] == "s":
            # (a raw string a closure hands back is its caller's own: the
            # text is copied, whatever buffer the body read it out of)
            vback = set()
        for i, op in enumerate(ops):
            fp = base + (f"^{i}",)
            byref = body is not None and i < len(body.params) and getattr(body.vars[body.params[i]], "byref", False)
            if byref and op[0] == "v":
                # taken by pointer (a `: ~` binding the body assigns): the
                # closure points into this frame (MEMORY.md §2.3) - at the
                # binding, whatever value it holds when the body runs: it
                # reads nothing where it is made, and has no handle of the
                # value that a new one would end
                held.add((fp, self.loan(st, (site, i, "ref"), (op[1], op[2]), "ref")))
                self.stale_capture_check(st, fname, i, (op[1], op[2]), line)
                if i in vback:
                    self.err(line, "a closure hands back a view of what it captured")
                continue
            av = self.read(st, op, line, (site, i), f"capture {i + 1}")
            if TEXT_LOAN in av.loans and any(k == i and "*" in tuple(p) and eff != "end" for (k, p, eff) in sm.get("effects", ())):
                # (a view of a text: the body may not write it, wherever it
                # is run - nurlc's __clo_writes_text)
                self.err(line, "a closure writes a text it captured: a text is read-only")
            if av.own == "N":
                # (a number, a string literal: nothing a view could outlive)
                continue
            # (taken over: a value that cannot be copied, in a closure that
            # may leave its frame - the IR's capture flag 4. The binding moves
            # into the env, which releases it: the closure holds what it
            # held, and no handle of the binding. A by-value parameter too:
            # the function takes it over there, and its caller hands it over
            # - the engine's make_closure, agora #868, #887)
            taken = body is not None and i < len(body.params) and getattr(body.vars[body.params[i]], "taken", False)
            moved_in = False
            part = av.own == "L" and any(a[1] for a in av.alias)
            if (taken and op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "local"
                    and (av.call or op[1] in self.call_binds or part) and av.loans):
                # (a binding of what a call lent, on some runs: the env would
                # keep or release it while its owner still holds it, as a
                # `sink` given it would - refused as there, agora #899. And of
                # a part a holder keeps, `: H x . r o` or a match's payload:
                # the holder releases it too - AGORA-1492)
                self.err(line, "a closure takes over a borrowed value that cannot be copied")
            elif (taken and op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "local" and av.own == "O"
                  and op[1] not in self.join_direct
                  and (self.maybe_lent(st, op[1], always=True) or self.call_lent_whole(st, op[1]))):
                # (…nor a second name that on some runs is another's value,
                # given by `=`: the env would own it by the name's flag alone)
                self.err(line, "a closure takes over a borrowed value that cannot be copied")
            elif not taken and body is not None and op[0] == "v" and i in sm.get("consumes", ()):
                # (…nor what the body hands on where the env does not take the
                # capture: such a part, or an option or a result with no copy,
                # which the binding releases too; nor a value another binding
                # owns, where this frame's flag for it is out of the body's reach,
                # or says of one of two owners: the name did not take it over, above)
                cty = self.ty_of_place((op[1], op[2]))
                if (cty is not None and cty[0] not in VIEW_TYPES and self.T.owning(cty) and not self.T.copyable(cty)
                        and (part or cty[0] in ("opt", "res")
                             or av.own == "L" and av.alias and (
                                 not getattr(body.vars[body.params[i]], "flagcap", False)
                                 or any(self.fn.vars[a[0]].kind == "local" for a in av.alias)
                                 or len(av.alias) > 1 and op[1] not in self.join_bound)
                             # (…nor one whose flag it is not given at all: a
                             # match's payload, or a name of one)
                             or av.own == "O" and self.fn.vars[op[1]].kind == "local"
                             and not getattr(body.vars[body.params[i]], "flagcap", False)
                             # (…nor one that names another's value on some runs,
                             # a second name of a `: ~` one an `=` gave its own
                             # on the others)
                             or av.own == "O" and self.fn.vars[op[1]].kind == "local"
                             and op[1] not in self.join_direct
                             and (self.maybe_lent(st, op[1], always=True) or self.call_lent_whole(st, op[1])))):
                    self.err(line, "a closure takes over a borrowed value that cannot be copied")
            # (…and a handle the body gives away: codegen moves it into the env
            # where the closure is made, whatever the closure's use, and a
            # binding that only borrows it gives a copy - AGORA-1524)
            gives = body is not None and i < len(body.params) and getattr(body.vars[body.params[i]], "given", False)
            # (…one that stays in the frame and gives its capture away: a
            # parameter is the function's own then, and it releases it where
            # the closure did not run - AGORA-1575)
            if (body is not None and i < len(body.params) and getattr(body.vars[body.params[i]], "flagcap", False)
                    and op[0] == "v" and not op[2] and i in sm.get("consumes", ())):
                # (…itself, or by a second name of it, `: Sh y z`)
                names = [op[1]] + [a[0] for a in av.alias if av.own == "L" and not a[1] and op[1] not in self.join_vars]
                self.frame_drops |= {v for v in names if self.fn.vars[v].kind == "param"}
            if (taken or gives) and op[0] == "v" and not op[2]:
                okind = self.fn.vars[op[1]].kind
                if (okind == "local" and av.own == "O") or (okind == "param" and av.own in ("O", "P")):
                    moved = self.give(st, op[1], line)
                    # (consumed here, per capture: a later capture's move
                    # would overwrite it. What the moved value held of its
                    # own parts stays held, of a binding nothing changes now)
                    self.moved_from = None
                    held.add((fp, self.loan(st, (site, i, "take"), (op[1], op[2]), "share")))
                    held |= hroot(moved.held, fp)
                    # (…and what it borrows - a value a call lends on some
                    # paths - the closure depends on: those owners must
                    # outlive it. Not as its own handles (cap_loans): handing
                    # the closure on moves its captures, never an owner one
                    # of them only borrows from)
                    lent = moved.loans
                    if not taken and self.T.copyable(self.fn.vars[op[1]].ty):
                        # (…but where it only borrows a value that can be
                        # copied the env is given a copy, AGORA-1524: no handle
                        # of the owner - AGORA-1871)
                        lent = frozenset(l for l in lent if l not in self.loans or self.loans[l][1] != "handle")
                    held |= hfrom(lent, fp)
                    self.dep_loans |= lent
                    moved_in = True
            if (body is not None
                    and any(x[4] == "held" and x[2] == i and x[0] < len(body.params)
                            and self.T.view_capable(body.vars[body.params[i]].ty)
                            and self.T.view_capable(self.T.at(body.vars[body.params[x[0]]].ty, x[1]), ())
                            for x in sm.get("stores", ()))
                    and any(l in self.loans and self.loans[l][1] not in ("share",)
                            for l in hloans(av.held) | (av.loans if av.own == "L" else frozenset()))):
                # the body leaves an argument or a capture holding what this
                # capture holds, and nothing where it runs follows that: a
                # capture that holds a view or a lend is refused here (one
                # that holds none - a fresh buffer - gives none)
                self.err(line, "a closure leaves a capture or an argument holding a view")
            if i in vback:
                # a view a closure hands back may point into its arguments,
                # which the call follows, never into what it captured (§7.5)
                self.err(line, "a closure hands back a view of what it captured")
            cty = self.ty_of_place((op[1], op[2])) if op[0] == "v" else None
            if moved_in:
                # (moved into the env above: no handle of the binding; the
                # checks above still ran, as the engine's do)
                pass
            elif av.own in ("O", "P") and op[0] == "v" and cty is not None and cty[0] == "closure":
                # a captured closure is a copy of it: the new closure holds
                # what that one holds, and no handle of where it sits
                held |= hroot(av.held, fp)
            elif av.own in ("O", "P") and op[0] == "v" and cty is not None and cty[0] == "s":
                # a raw string captured by value is a copy of its address: a
                # view of the binding's buffer, which stays the binding's
                # (MEMORY.md §2.13)
                held.add((fp, self.loan(st, (site, i), (op[1], op[2]), "view")))
                held |= hroot(av.held, fp)
            elif av.own in ("O", "P") and op[0] == "v":
                lid = self.loan(st, (site, i), (op[1], op[2]), "handle")
                self.cap_loans.add(lid)
                held.add((fp, lid))
                held |= hroot(av.held, fp)
            elif (av.own == "L" and cty is not None and self.T.copyable(cty)
                  and (gives and i in sm.get("consumes", ())
                       or body is not None and i < len(body.params) and getattr(body.vars[body.params[i]], "envown", False)
                       and not op[2] and self.fn.vars[op[1]].kind == "local")):
                # (a lend of what another binding, an element or the caller
                # owns, which the body gives away: the env has a copy, so the
                # closure depends on nothing of the owner's, and what the body
                # does with it is nothing to that. It holds the views the value
                # holds. So it does of any name a closure handed back where it
                # is made captures, whatever the body does. AGORA-1614, 1918)
                held.add((fp, self.loan(st, (site, i, "take"), (op[1], op[2]), "share")))
                rest = {l for l in av.loans if l not in self.loans or self.loans[l][1] != "handle"}
                held |= hfrom(rest, fp) | hroot(av.held, fp)
            else:
                # (a captured view, or a lend: the closure reaches what it
                # borrows)
                self.cap_loans |= av.loans
                held |= hfrom(av.loans, fp) | hroot(av.held, fp)
        return AV("O", (), (), held)

    def rehome(self, st, rv, dest):
        """A temporary moved into a binding: what was lent out of the
        temporary is lent out of the binding from here on."""
        if not rv or rv[0] != "use" or rv[1][0] != "v" or rv[1][2]:
            return
        src = rv[1][1]
        cur = st.vals.get(src)
        if self.fn.vars[src].kind != "temp" or cur is None or cur.own != "M":
            return
        # (…one that was alive when the temporary moved: one that had ended
        # before stays ended, as in rehome_views - AGORA-869)
        pre = self.mo_pre[1] if self.mo_pre is not None and self.mo_pre[0] == src else st.dead
        sub = {}
        for vid, av in st.vals.items():
            for l in av.loans | hloans(av.held):
                if l in self.loans and self.loans[l][0][0] == src and l not in sub and l not in pre:
                    sub[l] = self.went("rh", l, (dest, ()), self.loans[l][0][1])
        if not sub:
            return
        self.arrive(st, sub)
        for vid, av in list(st.vals.items()):
            if not (av.loans & sub.keys() or hloans(av.held) & sub.keys()):
                continue
            st.vals[vid] = AV(av.own, {sub.get(l, l) for l in av.loans},
                              {(dest, a[1]) if a[0] == src else a for a in av.alias},
                              {(hp, sub.get(l, l)) for hp, l in av.held}, av.call)

    def drop_reads(self, tname):
        """The fields of its receiver a program's `% Drop` for `tname` reads
        (`drop__T`, parameter 0): a sink may not take those out (agora #929)."""
        memo = self.prog.__dict__.setdefault("_drop_reads", {})
        if tname in memo:
            return memo[tname]
        out = set()
        body = self.prog.fns.get("drop__" + tname)
        if body is not None:
            def walk(x):
                if isinstance(x, tuple) and len(x) == 3 and x[0] == "v" and x[1] == 0:
                    # (the receiver used whole - handed to a call, captured:
                    # what reads it is not known here, so every field)
                    out.add(x[2][0] if x[2] else "*")
                elif isinstance(x, (tuple, list)):
                    for y in x:
                        walk(y)
            walk(body.body)
        memo[tname] = out
        return out

    def handle_places(self, av):
        """The places a value holds the handle of (a binding taken into a
        literal)."""
        ls = set(av.loans) | hloans(av.held)
        return [self.loans[l][0] for l in ls if l in self.loans and self.loans[l][1] == "handle"]

    def views_into(self, av, places):
        """The binding of one of `places` that value `av` views into, or None."""
        if not places:
            return None
        ls = set(av.loans) | hloans(av.held)
        for l in ls:
            if l in self.loans and self.loans[l][1] == "view":
                v = self.loans[l][0]
                for h in places:
                    if v[0] == h[0] and tuple(v[1][:len(h[1])]) == tuple(h[1]):
                        return h[0]
        return None

    def rehome_views(self, st, src, went, held=None):
        """A binding moved into a container or a holder (`went`): a view of
        its buffer kept elsewhere is a view of that buffer where it went
        (MEMORY.md §2.10, agora #337)."""
        # (…one that was a view when the binding moved: one that had ended
        # before - its buffer grown, or released with an old value - stays
        # ended, and a use of it is refused, AGORA-869. The loans that had
        # ended before the move: move_out's note of them, where it moved
        # this binding last and nothing changed it since; else those ended
        # now. Not the value's own views of its parts, which go with it as
        # its own (reroot), and end in every other holder at the move)
        mine = self.mo_pre is not None and self.mo_pre[0] == src
        pre = self.mo_pre[1] if mine else st.dead
        extra = [AV("O", frozenset(), frozenset(), frozenset(held))] if held else []
        sub = self.rehome_plan(st, src, went, pre, self.mo_pre[2] if mine else set(), extra)
        if sub:
            # (…and in `held`, the held set of a literal being built, which
            # is no binding's value yet)
            extra = self.arrive(st, sub, avs=extra)
            self.rehome_apply(st, src, went, sub)
            if held:
                held = {(hp, sub.get(l, l)) for hp, l in extra[0].held}
        return held

    def rehome_plan(self, st, src, went, pre, own, extra):
        """The views of `src` or a part of it, held by a value of `st` or of
        `extra`, that are to be views of the same part of `went`: old -> new."""
        sub = {}
        for av in list(st.vals.values()) + list(extra):
            for l in av.loans | hloans(av.held):
                if (l in self.loans and l not in sub and l not in pre and l not in own
                        and self.loans[l][1] == "view" and self.loans[l][0][0] == src):
                    sub[l] = self.went("rh", l, went, self.loans[l][0][1])
        self.rh_now |= set(sub.values())
        return sub

    def take_views(self, st, name, sm, ops, dest):
        """A declared core library call that takes one element out of a
        container into its result (`vec_pop`, `vec_remove`: the result's
        payload holds what the argument's elements held, and the call
        releases the argument's old part): the live views and handle copies
        below that element, `(loan, result path, path below the element,
        container)` each. Its effects end them; the element's heap block
        goes on at one of two places, the container's or the result's, so
        such a view is held as one of each (take_views_on). Not where
        releasing the element runs a destructor of the program's own: it
        may run at the container's end with the view still read.
        (nurlc's eng_take_views, AGORA-869.)"""
        if dest is None or not self.declared(name):
            return ()
        k, rp = -1, None
        for (tp, kk, ap, kind) in sm.get("rholds", ()):
            if kind == "held" and len(tp) == 1 and tuple(ap) == ("*",):
                k, rp = kk, tuple(tp)
        if k < 0 or k >= len(ops) or ops[k][0] != "v":
            return ()
        if not any(kk == k and not tuple(p) and e == "drop" for (kk, p, e) in sm["effects"]):
            return ()
        cv = ops[k][1]
        ep = tuple(ops[k][2]) + ("*",)
        ety = self.ty_of_place((cv, ep))
        if ety is None or self.T.has_udrop(ety):
            return ()
        en = len(ep)
        out = set()
        for av in st.vals.values():
            for l in av.loans | hloans(av.held):
                pl, kind = self.loans.get(l, (None, None))
                if (kind in ("view", "handle") and pl[0] == cv and l not in st.dead
                        and tuple(pl[1])[:en] == ep):
                    out.add((l, rp, tuple(pl[1])[en:], cv))
        return out

    def take_views_on(self, st, tkv, dest, avs=None):
        """…after the call's effects: each view found there that they ended
        is held as two, one of the container's elements and one of the
        result's payload, alive both; ending either ends it. Not by a `: ~`
        cursor that names the container: its write-back is the container's
        (nurlc's eng_take_views_on)."""
        sub, cv = {}, None
        for (l, rp, below, cv) in tkv:
            if l not in st.dead:
                continue
            pl = self.loans[l][0]
            sub[l] = (self.went("po", l, (pl[0], ()), pl[1]), self.went("po", l, (dest, rp), below))
        if not sub:
            return
        made = {x for pr in sub.values() for x in pr}
        navs = [av for av in avs or () if av is not None]
        navs = iter(self.arrive(st, {x: x for x in made if x not in sub}, avs=navs))
        if avs is not None:
            avs[:] = [av if av is None else next(navs) for av in avs]
        def swap(av):
            if not (av.loans & sub.keys() or hloans(av.held) & sub.keys()):
                return av
            loans = set()
            for l in av.loans:
                loans |= set(sub.get(l, (l,)))
            held = set()
            for (hp, l) in av.held:
                for x in sub.get(l, (l,)):
                    held.add((hp, x))
            return AV(av.own, loans, av.alias, held, av.call)
        new = {vid: swap(av) for vid, av in st.vals.items()
               if not (self.fn.vars[vid].mut and any(a[0] == cv for a in av.alias))}
        # (a view an earlier take left as one of the container's elements is
        # itself again after this one: live, but in the cursors, which hold
        # it ended)
        self.arrive(st, {x: x for x in made if x in sub})
        st.vals.update(new)
        # (…and the arguments' values as the call read them: what the result
        # holds of an element is read from there - a value that views its
        # own fields, popped whole, AGORA-869)
        if avs is not None:
            for k, av in enumerate(avs):
                if av is not None:
                    avs[k] = swap(av)

    def rehome_av(self, av, src, went, sub):
        if not (av.loans & sub.keys() or hloans(av.held) & sub.keys()):
            return None
        return AV(av.own, {sub.get(l, l) for l in av.loans},
                  {(went[0], (tuple(went[1]) + tuple(a[1]))[:PATH_MAX]) if a[0] == src else a for a in av.alias},
                  {(hp, sub.get(l, l)) for hp, l in av.held}, av.call)

    def rehome_apply(self, st, src, went, sub):
        for vid, av in list(st.vals.items()):
            nav = self.rehome_av(av, src, went, sub)
            if nav is not None:
                st.vals[vid] = nav

    def gives_copy(self, vid, av, place):
        """Is what takes over the value of `vid`, a `: ~` binding that holds
        `av`, handed a copy, so that the binding `place` it is a second name
        of keeps its own?  One a call lent (`= m ( id a )`), and one an `=`
        gave another name's (`= m b`, b a name of a): nurlc's flag of `vid`
        says it owns nothing there.  What a parameter lent goes with the
        parameter."""
        if not self.T.copyable(self.fn.vars[vid].ty):
            return False
        if vid in self.turned and self.fn.vars[place[0]].kind == "local":
            return True
        return self.call_lent_of(av, place[0]) and not self.named_directly(av, place)

    def named_directly(self, av, place):
        """Is `place` one the value names itself (`? c a b`: the binding
        handed on) - not a view of it read out of something that held one
        (a payload, a field)?"""
        return any(l in self.loans and self.loans[l][0] == place and isinstance(l[0], tuple)
                   and l[0] and l[0][0] == "use" for l in av.loans)

    def note_fresh(self, vid, rv, new):
        """`vid` was given `new`: a value of its own that is no `None`?"""
        if (rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                and (rv[1][1] in self.call_temps and (new.own == "L" or rv[1][1] in self.call_mixed)
                     or rv[1][1] in self.call_given)):
            self.call_given.add(vid)
        if new.own not in ("O", "P"):
            return
        if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]:
            # (…and so is one given a call's result that is its own on some
            # calls and a lend on the others, on those calls: agora #679)
            if rv[1][1] in self.var_fresh or rv[1][1] in self.call_mixed:
                self.var_fresh.add(vid)
            return
        if new.loans:
            return
        if rv[0] == "agg" and self.temp_none.get(vid):
            return
        self.var_fresh.add(vid)

    def closure_moved_into(self, st, rv, dest):
        """`= keep f`, `: g f`: a closure binding handed to another binding
        gives it its environment and stays a borrow of it - readable while
        that binding holds the value (MEMORY.md §7.5, agora #835)."""
        if not rv or rv[0] != "use" or rv[1][0] != "v" or rv[1][2]:
            return
        src = rv[1][1]
        v = self.fn.vars[src]
        cur, d = st.vals.get(src), st.vals.get(dest)
        if (v.kind == "temp" or v.ty is None or v.ty[0] != "closure" or cur is None or cur.own != "M"
                or d is None or d.own != "O" or self.fn.vars[dest].kind == "temp"):
            return
        st.vals[src] = AV("L", {self.loan(st, ("clomv", src, dest), (dest, ()), "handle")}, {(dest, ())}, d.held)

    def closure_takes_over(self, st, av, line, direct=False):
        """A closure that leaves the frame it was made in owns a capture it
        cannot copy: the binding it captured moves into its environment,
        and the frame no longer releases it (MEMORY.md §7.5, h240)."""
        bases = {hp[:-1]: l[1] for hp, l in av.held
                 if isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and hp and hp[-1] in CLO_BODY}
        if not bases:
            return av
        held = set(av.held)
        for hp, l in av.held:
            if (not hp or hp[:-1] not in bases or not hp[-1].startswith("^") or hp[-1] in CLO_BODY
                    or l not in self.cap_loans or l not in self.loans or self.loans[l][1] != "handle"):
                continue
            place = self.loans[l][0]
            v = self.fn.vars[place[0]]
            # (one its body hands on to a consumer - or, for a closure
            # handed back as it is written, a struct with a destructor of
            # its own that it only reads, h224. An option, a container or a
            # raw string it only reads stays the frame's, and the closure
            # may not outlive it: agora #463, h141.)
            consumed = int(hp[-1][1:]) in (self.summ.get(bases[hp[:-1]]) or {}).get("consumes", ())
            plain = (direct and v.ty is not None and v.ty[0] == "named"
                     and v.ty[1] not in getattr(self.prog, "handle_elem", ()))
            if not consumed and not plain:
                continue
            cur = st.vals.get(place[0])
            if (place[1] or v.kind != "local" or cur is None or cur.own != "O" or v.ty is None
                    or v.ty[0] == "closure" or self.T.copyable(v.ty)):
                continue
            moved = self.give(st, place[0], line)
            self.moved_from = None
            held.discard((hp, l))
            held |= hroot(moved.held, hp)
        return AV(av.own, av.loans, av.alias, held, av.call)

    def stale_capture_check(self, st, fname, i, place, line, runs=False):
        """Closure body `fname` reads, through its by-pointer capture `i`
        (the binding at `place`), a part the body did not give a value
        first: what the binding holds there now must still be live, and
        the binding's own (AGORA-1507). `runs`: it runs here; it is made
        here otherwise."""
        sm = self.summ.get(fname) or {}
        cur = st.vals.get(place[0])
        if cur is None:
            return
        reads = [sp for (k, sp) in sm.get("stale", ()) if k == i]
        # (made while its binding has no value, a closure finds the one the
        # binding is given before it runs)
        if runs and cur.own in ("M", "X", "D") and reads:
            name = self.vname(place[0])
            self.err(line, f"{name} is used, by a closure that holds it, after it was "
                           f"{'released' if cur.own == 'D' else 'moved'}")
            return
        if runs and not place[1] and (i, 0) in map(tuple, sm.get("gives", ())):
            # (…and where the body gives that value away, one with no copy is
            # not a borrow's to give; a closure body that runs it gives it
            # away too)
            if self.maybe_lent(st, place[0], always=True) or self.call_lent_whole(st, place[0]):
                self.err(line, f"the closure gives away {self.vname(place[0])}, a borrowed value that cannot be copied")
                return
            if place[0] in self.stale_caps:
                self.param_given(st, place[0])
        # (…and what the binding itself borrows, `: ~ H b . w h`, as where its
        # name is read. AGORA-1950)
        if runs and reads and not self.check_live(st, cur, line, self.vname(place[0])):
            return
        for sp in reads:
            at = place[1] + tuple(sp)
            # (…gone from it, a part the body reads)
            for gv, gp in st.gone if runs else ():
                if gv == place[0] and (prefix(gp, at) or prefix(at, gp)):
                    self.err(line, f"{self.pname((gv, gp))} is used, by a closure that holds it, after it was taken out")
                    return
            if place[0] in self.stale_caps:
                # (a closure a closure body makes, over a capture of its own
                # held by pointer: it reads what the binding outside holds
                # when that body runs)
                for hp, l in cur.held:
                    if (stale_of(l) == place[0]
                            and (prefix(at, hp) or prefix(hp, at))):
                        self.s_stale.add((self.pidx[place[0]], hp[:3]))
            for hp, l in cur.held:
                if l in st.dead and (prefix(at, hp) or prefix(hp, at)):
                    self.err(line, f"a closure reads, through {self.pname(place)}, a view of a value that has ended")
                    return

    def closure_owned(self, held, ret=False, itself=False):
        """What a closure kept by an owner - stored into a container, a
        field or a literal, or handed back - holds: it copies in every
        capture it held a handle of that has a copy (§7.5), so only what it
        cannot copy, the views its captures hold and its pointers into the
        frame still borrow. `ret`: the literal is handed back as it is (no
        owner adopts it): a parameter's handle stays in its env as it is, a
        view of the caller's value lent through the result - as nurlc's
        engine reads it (__closure_owned_at, AGORA-877). `itself`: the value
        is the closure, so nobody adopts it, and only what its environment
        was given where it was made is its own: the IR says so of each
        capture. The arms of a join put theirs at one place, so each that
        captured the value is asked (AGORA-1954)."""
        bases = [(hp[:-1], l[1]) for hp, l in held
                 if isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and hp and hp[-1] in CLO_BODY]
        if not bases:
            return held
        # (a closure captured by another keeps the handles it holds as they
        # are where the environment is only copied, agora #161; an owner that
        # adopts it adopts those it captured too, all the way down: AGORA-1220,
        # AGORA-1989)
        bases = [(b, f) for b, f in bases
                 if not (ret or itself) or not (clo_step(b) < len(b) - 1 or b[-1].startswith(HELD_IN))]
        drop = set()
        add = set()
        shared = getattr(self.prog, "shared", ())
        for base, fname in bases:
            body = self.prog.fns.get(fname)
            if body is None:
                continue
            n = len(base)
            for hp, l in held:
                if hp[:n] != base or len(hp) != n + 1 or not hp[n].startswith("^") or hp[n] in CLO_BODY:
                    continue
                # (…or that its environment took over where it was made: the
                # copy has one of its own, and running it leaves the other's)
                if l not in self.loans or self.loans[l][1] not in ("handle", "share"):
                    continue
                # (A share a kept copy has already is what a copy of that one
                # gets: named anew it would be another name in every round of
                # a loop.)
                if isinstance(l, tuple) and l[0] == "share":
                    continue
                if ret and self.loans[l][0][0] in self.pidx:
                    continue
                i = int(hp[n][1:])
                cty = body.vars[body.params[i]].ty if i < len(body.params) else None
                if itself and cty is not None and cty[0] != "closure" and not self.cap_all_own(bases, base, i, self.loans[l][0][0]):
                    continue
                if cty is not None and (self.T.copyable(cty) or cty[0] == "closure"):
                    # (a captured closure is copied as any closure kept is)
                    drop.add((hp, l))
                    if cty[0] == "named" and cty[1] in shared:
                        # its copy of a shared handle is a share: it ends
                        # with nothing, and still reaches the one payload
                        sl = ("share", l)
                        self.loans[sl] = (self.loans[l][0], "share")
                        add.add((hp, sl))
        return (frozenset(held) - drop) | add

    def cap_all_own(self, bases, base, i, vid):
        """Do the environments of the closures at `base` own their capture
        `i`, `vid`'s value? Each that captured `vid` is asked or, where none
        names it, each with such a capture."""
        named, other = [], []
        for b, f in bases:
            fn = self.prog.fns.get(f)
            if b != base or fn is None or i >= getattr(fn, "ncap", 0):
                continue
            v = fn.vars[fn.params[i]]
            own = getattr(v, "envown", False) or getattr(v, "taken", False)
            (named if v.name == self.fn.vars[vid].name else other).append(own)
        return all(named or other)

    def closures_in(self, av):
        """The closure bodies a value may run, with where its captures sit."""
        return [(hp[:-1], l[1]) for hp, l in av.held
                if isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and hp and hp[-1] in CLO_BODY]

    def closures_at(self, held, path):
        """…and those that the part of it at `path` is or has in it (that `hsub` would show there),
        by where they are in `held` itself: each has one place, whatever ways lead to it.  Not
        those that they hold: whoever runs such a one is asked what that runs.  (nurlc's
        closures_at)"""
        out, n = [], len(path)
        for hp, l in held:
            if not (isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and hp and hp[-1] in CLO_BODY):
                continue
            base = hp[:-1]
            if prefix(path, hp):
                if not base[-1].startswith(HELD_IN) and clo_step(base[:-1], True) < n:
                    out.append((base, l[1]))
            elif (0 <= (at := clo_step(hp)) < n and hp[:at] == tuple(path[:at])
                  and not (hp[at].startswith(AT) and str(path[at]).startswith("^"))):
                out.append((base, l[1]))
        return sorted(out, key=repr)

    def invokes_add(self, st, roots):
        """This function runs the closures of its parameters `roots`.  What it reads of its
        parameters, a closure's body of its captures, from here on it reads after them:
        `after`."""
        self.s_invokes |= set(roots)
        if roots:
            st.dead = st.dead | {RAN}

    def read_after(self, st, av, vid=None):
        """A value `av`, of variable `vid`, is read: after such a run, if there was one."""
        if RAN in st.dead:
            self.note_after(av, vid)

    def note_after(self, av, vid=None):
        """…what of this function's parameters the value is: one of them, what one came with,
        or a part of one, by another name or lent out of it."""
        own = {vid} | {a[0] for a in av.alias}
        for l in set(av.loans) | {l for _, l in av.held}:
            if l in self.loans and isinstance(self.loans[l][0], tuple):
                v = self.loans[l][0][0]
                own.add(-1 - v if isinstance(v, int) and v < 0 else v)
        self.s_after |= {self.pidx[v] for v in own if v in self.pidx}

    def view_is(self, st, av, ty, dpath):
        """What the value `av`, a view that borrows, of type `ty`, is a view of, held at `dpath`:
        read out of a part that is one, `. o s`, it is of what that is, and not of where that
        lies.  (nurlc's __view_is)"""
        out = set()
        for l in av.loans:
            q = self.loans[l][0] if l in self.loans and self.loans[l][1] in ("handle", "view") else None
            cur = st.vals.get(q[0]) if q is not None and q[0] >= 0 and self.ty_of_place(q) == ty else None
            held = hsub(cur.held, tuple(q[1])) if cur is not None else ()
            out |= hroot(held, dpath) if held else {(dpath, l)}
        return out

    def view_kept(self, st, op, av, dty, sm, dpath, key):
        """What whoever keeps the argument `op` (its value `av`) at `dpath` holds there beside
        what that holds, where it is a view itself: what it is a view of.  A raw string that a
        binding owns is one of the binding's buffer.  But only where there is one of its type, at
        a place of type `dty`: `slice_to_vec` keeps what the elements are views of, and not the
        slice.  (nurlc's __view_kept)"""
        ty = self.ty_of_place((op[1], tuple(op[2]))) if op[0] == "v" else None
        if ty is None or ty[0] not in VIEW_TYPES:
            return set()
        if dty is not None and dty != ty and ("releases" in sm or not self.has_in(dty, ty)):
            return set()
        if av.own == "L":
            return self.view_is(st, av, ty, tuple(dpath))
        if av.own in ("O", "P") and not op[2] and ty[0] == "s":
            return {(tuple(dpath), self.loan(st, key, (op[1], ()), "view"))}
        return set()

    def has_in(self, ty, u):
        """May a value of type `ty` have one of type `u` in it?  (nurlc's et_has_in)"""
        todo, met = [ty], {ty}
        while todo:
            for _, p in self.dtor_parts(todo.pop()):
                if p is not None and p not in met:
                    met.add(p)
                    todo.append(p)
        return u in met

    def views_part(self, dest_vid, pty):
        """Is a call's result, `dest_vid`, a raw string or a slice, and a part of type `pty` of an
        argument that it is a lend of none: a view of that part, which it does not take out?"""
        dty = self.fn.vars[dest_vid].ty if dest_vid is not None else None
        return dty is not None and dty[0] in VIEW_TYPES and pty is not None and pty[0] not in VIEW_TYPES

    def clo_from_caller(self, held, itself=False):
        """The parameters of this function whose closures a value that holds `held` may be, or
        may run: what a parameter came with (`held`) held as it is - a copy of a closure, one
        of the values of a join - or held by a capture that the body which has it runs.
        `itself`: only those that the value may be, not those that a known body runs for it.
        (nurlc's clo_from_caller)"""
        out = set()
        for hp, l in held:
            vid = self.came_with(l)
            if vid is None or not self.reaches_clo(self.fn.vars[vid].ty):
                continue
            at = clo_step(hp, True)
            if at >= 0 and itself:
                continue
            if at >= 0:
                sm = self.summ.get(hp[at][3:])
                if len(hp) < at + 2 or hp[at + 1] in CLO_BODY or (sm is not None and int(hp[at + 1][1:]) not in sm.get("invokes", ())):
                    continue
            # (…or of what that hands back)
            out.add(self.pidx[vid] + (len(self.fn.params) if of_ret(self.loans[l][0][1]) else 0))
        return out

    def ret_placeholder(self, roots, ty):
        """What a run of this function's parameters `roots` hands back, of type `ty`, where that
        may have a closure in it.  (nurlc's __ret_placeholder)"""
        if ty is not None and not self.reaches_clo(ty):
            return set()
        out, n = set(), len(self.fn.params)
        for r in roots:
            # (…and of what that hands back: the caller looks for both, rets_of)
            v = self.fn.params[r % n]
            for l in [l for l in self.loans if ph_in_place(l) and l[1][0] == -1 - v][:1]:
                out.add(((), ph_moved(l, (RET,))))
        return out

    def came_with(self, l):
        """The parameter that loan `l` is the stand-in of (what it came with), or None."""
        if l not in self.loans or self.loans[l][1] not in ("held", "heldin") or self.loans[l][0][0] >= 0:
            return None
        vid = -1 - self.loans[l][0][0]
        return vid if vid in self.pidx else None

    def reaches_clo(self, ty):
        """May a value of type `ty` hold a closure?  (nurlc's et_reaches_clo)"""
        todo, met = [ty], {ty}
        while todo:
            u = todo.pop()
            if u is None:
                continue
            if u[0] == "closure" or u[0] == "named" and str(u[1]).startswith("dyn."):
                return True
            for p in [p for _, p in self.dtor_parts(u)] + getattr(self.prog, "containers", {}).get(u[1] if u[0] == "named" else None, []) + [x for x in u[1:] if isinstance(x, tuple) and x and isinstance(x[0], str)]:
                if p not in met:
                    met.add(p)
                    todo.append(p)
        return False

    def run_begin(self, st):
        """What runs from here to run_end is one run: a closure with those it runs, or all that
        a call runs.  What each holds is noted, with what is known of when it reads that: after
        another has run, where a body on the way to it reads that capture then (OWN), after
        another, it may be (LATE), or before any other (FIRST)."""
        outer, self.rc = self.rc, {"met": self.rc["met"] if self.rc else set(), "made": self.rc["made"] if self.rc else set(), "ran": [], "dead": st.dead, "said": False}
        return outer

    def run_end(self, st, outer, line, what):
        """…and what one of them ended, another that holds a view of it, or its handle, may read
        after: refused, as for two captures of one body.  Not the capture that a body ends
        itself: what it reads of that, its own walk has seen.  Nor one that is read before the
        others run: a token is compared, and then the handler runs."""
        rc, self.rc = self.rc, outer
        now = st.dead - rc["dead"]
        for held, when in rc["ran"] if now and not rc["said"] else ():
            for hp, l in held if when != "FIRST" else ():
                if (l in now and l in self.loans and self.loans[l][1] in ("view", "handle")
                        and (when == "LATE" or self.read_late(hp))
                        and (not self.ends_itself(hp) or self.another_ends(st, rc["dead"], rc["ran"], hp, l))):
                    self.err(line, f"{what}: a closure that runs here changes {self.pname(self.loans[l][0])}, and one "
                                   f"that runs with it holds a view of that")
                    rc["said"] = True
                    break
            if rc["said"]:
                break
        if outer is not None:
            # (…and what they hold is what runs in the run around this one, too)
            outer["said"] = outer["said"] or rc["said"]
            outer["ran"] += rc["ran"]

    def ran_as(self, at, sm, k):
        """What ran since `at` is a closure that the function of summary `sm` runs, its
        parameter or capture `k`: after another, it may be, or before any."""
        if self.rc is not None:
            when = "LATE" if sm is None or "after" not in sm or k in sm["after"] else "FIRST"
            self.rc["ran"][at:] = [(held, when) for held, _ in self.rc["ran"][at:]]

    def read_late(self, hp):
        """Is what is held at `hp` read after another closure has run, by one of the bodies on
        the way to it: the closure that holds it, or one that holds that?"""
        for i, e in enumerate(hp):
            if is_in(e):
                sm = self.summ.get(e[3:])
                if (not e.startswith(AT) or len(hp) < i + 2 or hp[i + 1] in CLO_BODY or sm is None
                        or int(hp[i + 1][1:]) in sm.get("after", ())):
                    return True
        return False

    def another_ends(self, st, dead, ran, hp, l):
        """May a body that runs in the same run as the one that holds `l` at `hp`, and is not
        that one, end it through a capture of its own?  What a body ends itself another may have
        ended before it read it.  (Asked as the run began: that loan has ended since.  nurlc's
        __another_ends)"""
        at = clo_step(hp, True)
        if at < 0:
            return False
        st = st.copy()
        st.dead = dead
        for held, _ in ran:
            for h2, l2 in held:
                if (len(h2) < 2 or not is_in(h2[-2]) or not h2[-1].startswith("^") or h2[-1] in CLO_BODY
                        or h2[-2][3:] == hp[at][3:] or l2 not in self.loans):
                    continue
                pl = self.loans[l2][0]
                for (k, p, eff) in (self.summ.get(h2[-2][3:]) or {}).get("effects", ()):
                    if (k == int(h2[-1][1:]) and eff in ("replace", "realloc", "drop", "take")
                            and self.would_kill(st, (pl[0], (tuple(pl[1]) + tuple(p))[:PATH_MAX]), eff, {l})):
                        return True
        return False

    def ends_itself(self, hp):
        """Is what is held at `hp` in a part of a capture that the body which has it ends itself?
        One that it gives away whole it has no handle of after: what that held, whoever took it
        read."""
        at = clo_step(hp, True)
        if at < 0 or len(hp) < at + 2 or hp[at + 1] in CLO_BODY:
            return True
        sm, k, rest = self.summ.get(hp[at][3:]), int(hp[at + 1][1:]), hp[at + 2:]
        if sm is None:
            return True
        if k in sm["consumes"]:
            return not rest
        return any(x[0] == k and (prefix(tuple(x[1]), rest) or prefix(rest, tuple(x[1])))
                   and x[2] in ("replace", "realloc", "drop", "take") for x in sm["effects"])

    @staticmethod
    def hands_to(sm, k):
        """Does the callee say what it runs its parameter `k`, a closure, on?"""
        return any(x[0] == k and x[2] != TEXT_PARAM for x in sm.get("cloargs", ()))

    def run_closures(self, st, av, line, what, weak=False, told=False):
        """Running a closure reads every capture and does what its body does
        to them.  `weak`: it is run where a panic in it is caught (`recover`),
        so the body may stop anywhere: what it ends is ended, what it would
        have given a new value may still hold what it held.  `told`: its arguments are
        known, and closure_arg_effects says what becomes of what its own closures hand back."""
        self.check_live(st, AV("N", held=av.held), line, what, held=True)
        if not self.closures_in(av):
            return
        self.read_after(st, AV("N", held=av.held))
        outer = self.run_begin(st)
        self.rc["ran"].append((av.held, "OWN"))
        self.run_bodies(st, av, line, what, weak, told)
        self.run_end(st, outer, line, what)

    def run_bodies(self, st, av, line, what, weak, told=False):
        for base, fname in self.closures_in(av):
            sm = self.summ.get(fname)
            fn = self.prog.fns.get(fname)
            if sm is None or fn is None:
                continue
            ncap = getattr(fn, "ncap", 0)
            if not told and (sm.get("rets") or sm.get("knot")) and (av.held, base, fname) not in self.rc["made"]:
                self.rc["made"].add((av.held, base, fname))
                self.handed_on(st, fname, [None] * (len(fn.params) - ncap), None, av.held, base, line)
            n = len(base)
            caps = {}
            # (…and what the cut of each one's place left out, AGORA-1122)
            capdeep = {}
            caploans = {}
            for hp, l in av.held:
                if hp[:n] == base and len(hp) == n + 1 and hp[n].startswith("^") and hp[n] not in CLO_BODY and l in self.loans:
                    caps.setdefault(int(hp[n][1:]), []).append(self.loans[l][0])
                    caploans.setdefault(int(hp[n][1:]), []).append(l)
                    capdeep.setdefault(int(hp[n][1:]), []).append(self.deep.get(l, frozenset()))
            for k, places in caps.items():
                for place in places:
                    self.stale_capture_check(st, fname, k, place, line, runs=True)
            # (what the body leaves a capture taken by pointer holding of
            # another capture: the binding it points at holds it here, as an
            # argument a call leaves holding another does - what the source
            # holds read before the body's effects, stored after them; one
            # whose capture is not named here is refused. The engine's
            # run_cap_stores, agora #887)
            cap_stores = []
            for (j, dpath, k, path, kind) in sm["stores"]:
                if not (j < ncap and k < ncap and (j != k or kind == "held") and j < len(fn.params)
                        and getattr(fn.vars[fn.params[j]], "byref", False)):
                    continue
                if not caps.get(j) or not caps.get(k):
                    self.err(line, f"{what}: a closure leaves a capture holding a view of another capture, "
                                   f"and where it runs that capture is not known")
                    continue
                for pj in caps[j]:
                    for ps in caps[k]:
                        src = (ps[0], ps[1] + tuple(path))
                        if kind in ("view", "handle"):
                            cap_stores.append((pj, None, (j, k, src, kind, tuple(dpath))))
                        else:
                            sav = st.vals.get(src[0])
                            add = (hroot(self.held_at_part(held_stored(hsub(sav.held, tuple(ps[1])), tuple(path), j, k, dpath),
                                                           fname, k, path, j, dpath), tuple(dpath))
                                   if sav is not None else frozenset())
                            cap_stores.append((pj, add, None))
            # (…and what a capture by pointer runs as it finds it: the body may run that
            # before it gives the binding another closure, on some runs or all)
            self.run_cap_invokes(st, fname, sm, ncap, caps, line, what, weak, found=True)
            # (…and the closures that the body releases, of what it captured)
            for k, part in sm.get("releases", ()):
                for place in caps.get(k, ()) if not of_ret(part) else ():
                    self.closures_release(st, (place[0], (tuple(place[1]) + tuple(part))[:PATH_MAX]), line)
            # (what the body changes through one capture may end what
            # another of its captures views: the body reads that one too,
            # in this run or the next - MEMORY.md §2.11)
            self_hit = False
            for (k, path, eff) in sm["effects"]:
                if k >= ncap or eff not in ("replace", "realloc", "drop", "take") or self_hit:
                    continue
                for place in caps.get(k, ()):
                    ch = (place[0], (place[1] + tuple(path))[:PATH_MAX])
                    for hp, l in av.held:
                        if (hp[:n] == base and len(hp) > n and hp[n].startswith("^") and hp[n] not in CLO_BODY and hp[n] != f"^{k}"
                                and l in self.loans and l not in st.dead and self.loans[l][1] in ("view", "handle")
                                and self.kills(eff, ch, l)):
                            self.err(line, f"{what}: its body changes {self.pname(ch)}, which another of its "
                                           f"captures views, when it runs here")
                            self_hit = self.rc["said"] = True
                            break
                    if self_hit:
                        break
            for (k, path, eff) in sm["effects"]:
                if k < ncap:
                    # (what the capture's value views, where the value is the
                    # environment's own: a change of a part of it that is a
                    # view is one of what that views)
                    if path and all(self.loans[cl][1] == "share" for cl in caploans.get(k, ())):
                        for hp, l in av.held:
                            if (hp[:n] == base and len(hp) > n + 1 and hp[n] == f"^{k}" and l in self.loans
                                    and self.loans[l][1] == "view" and len(hp) - n - 1 < len(path)
                                    and prefix(hp[n + 1:], tuple(path))):
                                q = self.loans[l][0]
                                if q[0] >= 0 and q[0] in st.vals:
                                    rest = tuple(path)[len(hp) - n - 1:]
                                    self.effect(st, (q[0], (q[1] + rest)[:PATH_MAX]), eff, line, 0, weak)
                                    self.effect_deep(st, self.deep.get(l), rest, eff, line, q)
                    for place, pdt, cl in zip(caps.get(k, ()), capdeep.get(k, ()), caploans.get(k, ())):
                        # (what the env took over is its own: the body changes
                        # that, and nothing of the binding it came from, whose
                        # views ended with the move. Not a payload that
                        # another handle may reach)
                        if self.loans[cl][1] == "share":
                            ty = self.ty_of_place(place)
                            if ty is not None and not self.T.shared_in(ty):
                                continue
                        cur = st.vals.get(place[0])
                        if (eff == "replace" and not path and not place[1] and cur is not None and cur.own == "L"
                                and self.fn.vars[place[0]].kind == "local"):
                            # the body gives a binding that borrows its value
                            # (a `: ~` copy of another) a new one: the binding
                            # owns that, and what it borrowed stays its
                            # owner's, untouched (MEMORY.md §2.11: the
                            # closure is handed the binding's drop flag)
                            if weak or k in sm.get("keeps", ()):
                                st.vals[place[0]] = AV("O", cur.loans, cur.alias, cur.held, cur.call)
                            else:
                                st.vals[place[0]] = AV("O")
                            # (what it is given is not seen from here: it
                            # may be a value of its own that holds something)
                            self.var_fresh.add(place[0])
                            continue
                        if (eff == "replace" and path and cur is not None and cur.own in ("M", "X")
                                and self.fn.vars[place[0]].kind == "local" and (k, (), "replace") not in sm.get("effects", ())):
                            # (a part of what is not there any more: the body
                            # gives the binding no whole value. One whose scope
                            # has ended the closure may not read at all: above)
                            self.err(line, f"{self.vname(place[0])} is used, by a closure that runs here, after it was moved")
                        if eff == "replace" and self.part_lost(st, place[0], tuple(place[1]) + tuple(path)):
                            self.err(line, f"a closure gives {self.pname((place[0], tuple(place[1]) + tuple(path)))} a new value, and "
                                           f"{self.vname(place[0])} is a copy of a value another binding keeps: nothing would release it")
                        self.effect(st, (place[0], place[1] + tuple(path)), eff, line, weak=weak)
                        # (…and in the payloads below the capture's place its
                        # cut left out, AGORA-1122)
                        self.effect_deep(st, pdt, tuple(path), eff, line, place)
            # (what the body takes out of a capture it holds by pointer and
            # does not give a value again - handed to a callee that empties
            # it - is taken out of the binding outside, AGORA-996)
            for (k, path) in sm.get("gone", ()):
                if k < ncap:
                    for place in caps.get(k, ()):
                        self.part_gone(st, (place[0], tuple(place[1]) + tuple(path)))
            for pj, add, lk in cap_stores:
                if lk is not None:
                    j, k, src, kind, dpath = lk
                    add = {(dpath, self.loan(st, ("cs", fname, j, k), src, kind))}
                self.store_into(st, pj, add)
            # (what the body changes inside a shared payload is changed in
            # the one payload every handle on it reaches: MEMORY.md §2.2)
            for (ty, tail, eff) in sm.get("regions", ()):
                self.region_effect(st, ty, tuple(tail), eff)
            for k in sm["consumes"]:
                if k < ncap:
                    for place, cl in zip(caps.get(k, ()), caploans.get(k, ())):
                        # (…its own, where the env took the value over: the
                        # binding it came from was moved then, and what it was
                        # given since is not the closure's)
                        if self.loans[cl][1] == "share":
                            continue
                        # the body releases its capture when it runs
                        # - with what that one selected
                        cur = st.vals.get(place[0])
                        if cur is not None and cur.own == "O" and not place[1]:
                            if self.join_lends(st, place[0], 2):
                                self.err(line, f"{self.vname(place[0])} borrows its value on some paths, and it cannot be copied")
                            self.owners_given(st, place[0], line)
                        self.effect(st, place, "replace", line)
                        cur = st.vals.get(place[0])
                        if cur is not None and cur.own in ("O", "P") and not place[1]:
                            if cur.own == "P" and place[0] not in self.stale_caps:
                                # (a capture by pointer of the body walked:
                                # stale_capture_check)
                                self.s_consumes.add(self.pidx[place[0]])
                            st.vals[place[0]] = AV("X")
                    if k < len(fn.params) and getattr(fn.vars[fn.params[k]], "given", False):
                        # (…one the env took over where the closure was made:
                        # what still holds this closure's captures holds one
                        # that is gone. A closure run by its name holds none
                        # from here. A copy an owner keeps has a share of its
                        # own, and other copies have theirs, all named alike:
                        # its second run is stopped by the environment.)
                        for l in caploans.get(k, ()):
                            if self.loans[l][1] == "share" and not (isinstance(l, tuple) and l[0] == "share"):
                                st.dead = st.dead | {l}
                                self.end_set(l, (line, "replace"))
            if weak:
                # (…and where the panic of one that gave a capture away is
                # caught, the binding may have none, AGORA-1507)
                for k, unw in sm.get("gives", ()):
                    for place, cl in zip(caps.get(k, ()), caploans.get(k, ())) if unw else ():
                        if self.loans[cl][1] == "share":
                            continue
                        cur = st.vals.get(place[0])
                        if cur is not None and cur.own in ("O", "P") and not place[1]:
                            st.vals[place[0]] = AV("X")
            self.run_cap_invokes(st, fname, sm, ncap, caps, line, what, weak)

    def _alias_takes(self, st, vid, sub, k, sm, own_takes):
        """The `inout` parameters a consumed operand `vid`+`sub` takes a
        field out of through `vid`'s aliases (a binding that reads a field,
        or a whole parameter's alias with a part of it): onto `own_takes`.
        A number, and a part a keeping callee is handed a copy of, are
        copied (agora #939)."""
        av = st.vals.get(vid)
        alias = av.alias if av is not None else ()
        # (…copied only as the transfer copies it: every alias a part of an
        # `inout` parameter, or of an element of a parameter's container - a
        # mixed set, one a local's part too, is taken (take_payload), the
        # `inout` parameter's part with it; CodeRabbit on github#2129)
        all_param = bool(alias) and all(
            (tuple(b[1]) + tuple(sub)) and b[0] in self.pidx
            and (self.fn.modes[self.pidx[b[0]]] == "inout" or "*" in b[1])
            for b in alias)
        for a in alias:
            path = tuple(a[1]) + tuple(sub)
            if not (path and "*" not in path and a[0] in self.pidx
                    and self.fn.modes[self.pidx[a[0]]] == "inout"):
                continue
            fty = self.ty_of_place((a[0], path))
            kept = all_param and fty is not None and self.T.copyable(fty) and (
                any(r[1] == k for r in sm.get("rholds", ()))
                or any(x[2] == k for x in sm.get("stores", ())))
            if not (fty is not None and self.T.is_scalar(fty)) and not kept:
                own_takes.add(a[0])

    def unwind_check(self, st, ops, line, name, sm):
        """A call that may unwind - a function of the program's, the
        library's (an index past the end, `panic` itself), a runtime entry
        by nurlc's rt_starts_panic table (__call_may_unwind), a closure's
        whose body is not known here: storage the caller holds may not
        view this frame's values across it - unless the call is handed that
        storage and gives it a value that views nothing before anything
        else (MEMORY.md §3.3d; agora #382). That is an `inout` parameter,
        or in a closure body a capture taken by pointer: the binding
        outside."""
        # (where the call may panic, as nurlc's module pass finds: a way out)
        if call_may_panic(self.prog, None if name == "the closure" else name):
            self.unw_note(st)
        # (a field of an `inout` parameter the call itself takes, a consumed
        # argument: handed over as the call starts, so a panic in the call
        # hands it back empty - where the call may panic, as nurlc's module
        # pass finds; a number handed over is a copy, agora #939)
        own_takes = set()
        if sm is not None and call_may_panic(self.prog, None if name == "the closure" else name):
            for k in sm.get("consumes", ()):
                if k < len(ops) and ops[k][0] == "v" and ops[k][2]:
                    fty = self.ty_of_place((ops[k][1], tuple(ops[k][2])))
                    # (A part named by its path, `( keep . h buf k )`, handed
                    # to a `sink` is taken where it lives - codegen empties
                    # the field before the call - whether or not the sink
                    # keeps it, in its result or another argument: `= . h
                    # buf ( keep . h buf k )` with `keep` panicking hands `h`
                    # back without it, AGORA-947. A function that keeps it
                    # through an `in` parameter is handed a copy where one
                    # can be made (codegen's cloneif at the call), and the
                    # field stays: packages/arima's `( _ar_job . o sp . o w
                    # … )`, AGORA-877. A binding that reads the part is
                    # handed over as a copy where the callee keeps it,
                    # _alias_takes.)
                    kept = (k < len(sm.get("modes", ())) and sm["modes"][k] != "sink"
                            and fty is not None and self.T.copyable(fty)
                            and (any(r[1] == k for r in sm.get("rholds", ()))
                                 or any(x[2] == k for x in sm.get("stores", ()))))
                    # (…and so is an element of a slice, which the slice
                    # keeps: kept_element)
                    elem = (fty is not None and self.T.copyable(fty)
                            and self.kept_element((ops[k][1], tuple(ops[k][2])), False))
                    if not (fty is not None and self.T.is_scalar(fty)) and not kept and not elem:
                        own_takes.add(ops[k][1])
                    # (…and a part of a binding that is a whole `inout`
                    # parameter's alias, `b.buf`: the parameter's own part;
                    # CodeRabbit on github#2129)
                    if ops[k][1] not in self.pidx:
                        self._alias_takes(st, ops[k][1], tuple(ops[k][2]), k, sm, own_takes)
                elif k < len(ops) and ops[k][0] == "v" and not ops[k][2]:
                    # (…or a binding that reads such a field, `: b . h buf`,
                    # handed over whole: taking it takes the field out of `h`
                    # (take_payload, AGORA-929), at the same moment - so a
                    # panic in the call hands `h` back without it; CodeRabbit
                    # on github#2129)
                    # (A call's temporary is handed over as a copy of the
                    # value, as the consumed-argument rule copies it:
                    # nothing is taken out of what it was read from.)
                    av = st.vals.get(ops[k][1])
                    if av is not None and av.call and self.fn.vars[ops[k][1]].kind == "temp":
                        oty = self.ty_of_place((ops[k][1], ()))
                        if oty is not None and self.T.copyable(oty):
                            continue
                    # (…and a value block's temporary that names an outer
                    # binding's part only lends it: the consumed-argument
                    # rule gives the consumer a copy (agora #555), the
                    # field stays; CodeRabbit on github#2129)
                    if (av is not None and av.own == "L" and not av.call and av.alias
                            and ops[k][1] in self.block_temps):
                        continue
                    self._alias_takes(st, ops[k][1], (), k, sm, own_takes)
        for vid, k in self.pidx.items():
            if self.fn.modes[k] != "inout" and not (
                    self.fn.modes[k] == "cap" and getattr(self.fn.vars[vid], "byref", False)):
                continue
            if self.fn.modes[k] == "inout" and vid in own_takes:
                self.err(line, f"{self.vname(vid)} is the caller's and {name} takes a field of it, "
                               f"which it may unwind without")
                continue
            # (…nor be handed back with a field a callee took still empty: a
            # panic here is a way out to a `recover`ing caller, agora #929.
            # A taken field is the caller's across a call only where that
            # call cannot panic, as nurlc's module pass finds - whichever
            # statement took it, and whether or not this one gives it a
            # value again, `= . h buf ( make … )`: the store comes after the
            # call. agora #939, AGORA-948)
            if (self.fn.modes[k] == "inout" and any(g[0] == vid and g[1] for g in st.gone)
                    and call_may_panic(self.prog, None if name == "the closure" else name)):
                self.err(line, f"{self.vname(vid)} is the caller's and has a field taken "
                               f"while {name} runs, which may unwind")
                continue
            av = st.vals.get(vid)
            credited = sm is not None and any(
                op == ("v", vid, ()) and i in sm.get("credits", ()) for i, op in enumerate(ops))
            # (...nor hold a view of a parameter's value that ended in this
            # frame: unwound there, the caller's storage points at the old
            # buffer, as at a normal exit, and no store the summary records
            # says so - AGORA-1121; CodeRabbit on github#2569)
            if not credited and self.unw_ended(st, vid, name, line):
                continue
            if av is None or not any(
                    l in self.loans and l not in st.dead and self.loans[l][1] not in ("share", "held", "heldin", "stale")
                    and self.fn.vars[self.loans[l][0][0]].kind != "param" for _, l in av.held):
                continue
            credited = sm is not None and any(
                op == ("v", vid, ()) and i in sm.get("credits", ()) for i, op in enumerate(ops))
            if not credited:
                self.err(line, f"{self.vname(vid)} is the caller's and views a value of this frame "
                               f"while {name} runs, which may unwind")

    def opaque_effect(self, st, place, eff, line, told):
        """One change that a closure whose body nothing here knows may make to
        `place` (opaque_changes): its callers know what they hand it, so it is
        no effect of this function. It may not make it, too: what the place
        held it may hold still.  (nurlc's __eng_opaque_effect)"""
        effects, regions = set(self.s_effects), set(self.s_regions)
        self.opaque, self.told = True, told
        self.effect(st, place, eff, line, weak=True)
        self.opaque = self.told = False
        self.s_effects, self.s_regions = effects, regions

    @staticmethod
    def clo_inout(ty, i):
        """Does a closure of type `ty` take its parameter `i` as `inout`?  (Its
        spelling marks each: `{ R (i8*, T addrspace(0)*, …)*, i8* }`.)"""
        if ty is None or ty[0] != "closure":
            return False
        t = str(ty[1])
        depth, at, params, start = 0, 0, [], None
        # (the function's parameter list: the last top-level bracket before `)*, i8*`)
        end = t.rindex(")*, i8*") if ")*, i8*" in t else -1
        if end < 0:
            return False
        depth, at = 1, end - 1
        while at >= 0 and depth:
            depth += {")": 1, "(": -1}.get(t[at], 0)
            at -= 1
        start, depth = at + 2, 0
        for k in range(start, end + 1):
            c = t[k]
            if k == end or c == "," and depth == 0:
                params.append(t[start:k].strip())
                start = k + 1
            else:
                depth += {"(": 1, "{": 1, "[": 1, "<": 1, ")": -1, "}": -1, "]": -1, ">": -1}.get(c, 0)
        return i + 1 < len(params) and params[i + 1].endswith("addrspace(0)*")

    def opaque_changes(self, st, place, line, told=False, depth=None, whole=False):
        """What a closure whose body nothing here knows - its caller chose
        it - may do to the argument at `place`: grow it or give its elements
        new values. A view of its buffer, or an element lent out of it, ends
        at the call, as a container a `~` loop walks is refused there. Its
        parts - fields, payloads - are the body's to change alike, and so is
        the whole value where the closure takes it `inout` (`whole`). What a
        shared handle reaches is left out: the handle's own rules say what may
        change under it. A parameter's place is said to this function's callers
        by `cloargs`, not as an effect: they know what they hand it
        (AGORA-1768, AGORA-1981)."""
        ty = self.ty_of_place(place)
        depth = PATH_MAX - len(place[1]) if depth is None else depth
        if ty is None or depth < 0 or self.T.is_scalar(ty):
            return
        path = tuple(place[1])
        if whole:
            self.opaque_effect(st, (place[0], path), "replace", line, told)
            return
        for sub, eff in self.opaque_parts(ty, depth):
            self.opaque_effect(st, (place[0], path + sub), eff, line, told)

    def opaque_parts(self, ty, depth):
        """The changes that a closure of unknown body may make in a value of
        type `ty` it is handed, not `inout` (opaque_changes): (path, effect),
        of parts at most `depth` steps down. Of more than LENT_PLACES_MAX of
        them one for all: anything the value holds may go.  (nurlc's
        et_opaque_changes)"""
        if ty is None or depth < 0 or not self.T.owning(ty) or ty[0] == "named" and ty[1] in getattr(self.prog, "shared", ()):
            return ()
        if ty[0] == "String":
            return (((), "realloc"),)
        if ty[0] == "box":
            return ((("*",), "replace"),)
        if ty[0] == "vec" or ty[0] == "named" and ty[1] in getattr(self.prog, "handle_elem", {}):
            return (((), "realloc"), (("*",), "replace"))
        key = (ty, depth, "opaque")
        if key not in self.views_memo:
            out = []
            for sub, sty in self.dtor_parts(ty):
                below = self.opaque_parts(sty, depth - 1)
                if len(out) + len(below) > LENT_PLACES_MAX:
                    out = [((), "drop")]
                    break
                out += [(tuple(sub) + p, e) for p, e in below]
            self.views_memo[key] = tuple(out)
        return self.views_memo[key]

    def opaque_moves(self, st, place, told):
        """…and it may move what the argument holds about in it, one field's
        view into another: it may hold any of it anywhere from here on.
        `told`: the closure is one this function was handed.  (nurlc's
        eng_opaque_moves)"""
        av = st.vals.get(place[0])
        ty = self.ty_of_place(place)
        if av is None or (ty is not None and not self.T.view_capable(ty)):
            return
        held = hsub(av.held, place[1])
        if held:
            self.store_into(st, place, held_mixed(held, BY_CLO if told else ()))

    def view_rooms(self, ty, behind=False, depth=PATH_MAX):
        """The types of the views that a value of type `ty` has room for behind
        a handle of its own - an element of a Vec, what an Rc shares: a copy of
        the value reaches those too.  (nurlc's et_view_rooms)"""
        if ty is None or depth < 0:
            return frozenset()
        if ty[0] in VIEW_TYPES or ty[0] == "closure":
            return frozenset((ty,)) if behind else frozenset()
        key = (ty, behind, depth, "rooms")
        if key not in self.views_memo:
            self.views_memo[key] = frozenset().union(*(
                self.view_rooms(sty, behind or sub[-1] == "*", depth - 1) for sub, sty in self.dtor_parts(ty)))
        return self.views_memo[key]

    def paths_below(self, ty, own, parts):
        """The paths `own`, and those of each part of a `ty` behind the step to
        it (`parts`: a step, its paths); past LENT_PLACES_MAX of them, `~`: some
        part below.  (nurlc's __paths_below, __paths_any)"""
        out = list(own)
        for step, paths in parts:
            if len(out) + len(paths) > LENT_PLACES_MAX and self.view_split(ty):
                return (("~",),)
            out += [step + p for p in paths]
        return tuple(out)

    def viewed_as(self, ty, rooms, depth=PATH_MAX):
        """Where a value of type `ty` has text or elements that a view of one of
        the types `rooms` may be of: a path to each.  (nurlc's et_viewed_as)"""
        if ty is None or depth < 0:
            return ()
        key = (ty, rooms, depth, "as")
        if key not in self.views_memo:
            # (a closure's type does not say what it captured: any view)
            clo = any(w[0] == "closure" for w in rooms)
            here = (ty[0] == "String" and (clo or ("s",) in rooms)
                    or ty[0] in ("vec", "slice") and (clo or ("slice", ty[1]) in rooms))
            self.views_memo[key] = self.paths_below(ty, ((),) if here else (), (
                (tuple(sub), self.viewed_as(sty, rooms, depth - 1)) for sub, sty in self.dtor_parts(ty)))
        return self.views_memo[key]

    def callers_place(self, st, place):
        """Is `place` a part of what this function's caller holds on to: of a
        parameter that is not a `sink`, or of a local that is a second name of
        one?"""
        def param(v):
            return v in self.pidx and self.fn.modes[self.pidx[v]] != "sink"
        av = st.vals.get(place[0])
        return param(place[0]) or (av is not None and av.own == "L" and bool(av.alias)
                                   and all(param(a[0]) for a in av.alias))

    def opaque_lends(self, st, places, roots):
        """…and it may leave one argument holding a view of another, or of a
        part of its own, where a copy of the argument reaches: a raw string
        pushed into a `Vec s` it was handed.  `roots`: the closure is one of
        these parameters of this function's, and what it leaves between two
        places the caller holds is the caller's to follow, who knows the
        closure: this function says only where it ends what such a view is of
        (`State.left`, the summary's `cloends`).  (nurlc's eng_opaque_lends,
        AGORA-1936)"""
        for i, p in enumerate(places):
            rooms = self.view_rooms(self.ty_of_place(p)) if p is not None else None
            if not rooms:
                continue
            mine = not (roots and self.callers_place(st, p))
            add, left = set(), set()
            for j, q in enumerate(places):
                if q is None:
                    continue
                qty, qav = self.ty_of_place(q), st.vals.get(q[0])
                if qty is None or qav is None or self.T.is_scalar(qty):
                    continue
                own = mine or not self.callers_place(st, q)
                at = {(q[0], tuple(q[1]))}
                if qav.own == "L":
                    at |= {(a[0], (tuple(a[1]) + tuple(q[1]))[:PATH_MAX]) for a in qav.alias if a[0] >= 0}
                for a in at:
                    for sub in self.viewed_as(qty, rooms):
                        # (one for every such call: as long as it lives the next
                        # call's says the same, and is made anew where it ended)
                        l = self.loan(st, ("cb" if own else "cbt", i, j), (a[0], (a[1] + sub)[:PATH_MAX]), "view")
                        if own:
                            add.add(((), l))
                        else:
                            # (…of some part: its callers are told of the whole)
                            some = sub[:sub.index("~")] if "~" in sub else sub
                            left |= {(l, r, i, j, some[:3]) for r in roots}
                if own and j != i and self.T.view_capable(qty):
                    # (…or one of the views that argument holds)
                    add |= held_mixed(hsub(qav.held, tuple(q[1])), BY_CLO if roots else ())
                    if qty[0] in VIEW_TYPES:
                        add |= {((), l) for l in qav.loans}
            if add:
                self.store_into(st, p, frozenset(add))
            st.left = st.left | left

    def closure_ends_it(self, sm, k, f, src, path, ops, avs, ncap=0):
        """The callee, of summary `sm`, runs `f`, the closure in its argument
        `k`, which leaves a view of `path` in its argument `src`: does a
        closure the callee runs, this one again or another, end what that view
        is of?  `ops`, `avs`: the call's arguments, those of the callee's
        parameters from `ncap` on.  What the callee captured is not known here,
        and with `ops` None nothing is: then two of them may be one value, and
        another closure's body is any.  What one changes through its captures
        is held against the call's arguments where it is run.
        (nurlc's __eng_clo_ends_it)"""
        ran = sm.get("cloargs", ())

        def known(j):
            return ops is not None and 0 <= j - ncap < len(avs) and avs[j - ncap] is not NONE

        def reach(j, sub):
            op, av = ops[j - ncap], avs[j - ncap]
            return [(p[0], (tuple(p[1]) + sub)[:PATH_MAX])
                    for p in {(a[0], tuple(a[1])) for a in av.alias} | ({(op[1], tuple(op[2]))} if op[0] == "v" else set())]

        def changes(h, p, path):
            nc = getattr(self.prog.fns[h], "ncap", 0)
            for (q, at, eff) in self.summ[h]["effects"]:
                if q - nc != p or eff not in ("replace", "realloc", "drop", "take"):
                    continue
                at = tuple(at)
                # (elements that move leave what they own where it is)
                if path is None or prefix(path, at) or prefix(at, path) and eff != "realloc":
                    return True
            return False

        for (c, pi, j, p1) in ran:
            if c == k:
                bodies = [f]
            else:
                bodies = [h for _, h in self.closures_in(avs[c - ncap])] if known(c) else []
                if not bodies:
                    return True
            for (c0, pi0, j0, p0) in ran:
                if c0 != k or pi0 != src:
                    continue
                p0, p1 = tuple(p0), tuple(p1)
                if j == j0:
                    meet = prefix(p0, p1) or prefix(p1, p0)
                else:
                    meet = not (known(j) and known(j0)) or any(
                        p[0] == q[0] and (prefix(p[1], q[1]) or prefix(q[1], p[1]))
                        for p in reach(j, p1) for q in reach(j0, p0))
                if meet and any(self.summ.get(h) is None or self.prog.fns.get(h) is None
                                or c != k and self.summ[h]["invokes"]
                                or changes(h, pi, tuple(path) if (j, p1) == (j0, p0) else None) for h in bodies):
                    return True
        return False

    def closure_ends(self, st, name, sm, k, av, op, line, ncap=0, ops=None, avs=None, bodies=None):
        """The callee `name` (its summary `sm`) runs the closure `op`, of value
        `av`, its parameter `k`, and ends after that what the closure may have
        left a view of (`cloends`): refused where the closure does leave one
        there.  `ops`, `avs`: the call's arguments (None: not known here).
        (nurlc's eng_closure_ends)"""
        ends = [x[1:] for x in sm.get("cloends", ()) if x[0] == k]
        if not ends:
            return
        bodies = self.closures_in(av) if bodies is None else bodies
        if not bodies:
            roots = {self.pidx[a[0]] for a in av.alias if a[0] in self.pidx}
            if op is not None and op[0] == "v" and op[1] in self.pidx:
                roots.add(self.pidx[op[1]])
            self.s_cloends |= {(r,) + x for r in roots for x in ends}
        for _, f in bodies:
            csm, fn = self.summ.get(f), self.prog.fns.get(f)
            if csm is None or fn is None:
                continue
            nc = getattr(fn, "ncap", 0)
            for (j, _, k2, path, kind) in csm["stores"]:
                for (i, src, end, again) in ends:
                    if (again == 2 or kind not in ("view", "handle") or j - nc != i or k2 - nc != src
                            or not (prefix(tuple(path), tuple(end)) or prefix(tuple(end), tuple(path)))):
                        continue
                    if again and not self.closure_ends_it(sm, k, f, src, path, ops, avs, ncap):
                        # (…by a run of a closure only, and none changes
                        # anything that the view is of)
                        continue
                    self.err(line, f"{name}: the closure in argument {k - ncap + 1} leaves in its argument {i + 1} a view "
                                   f"of its argument {src + 1}, which the call ends")
                    return

    @staticmethod
    def texts_in(av, at=()):
        """Where in what lies at `at` of a value that is `av` a text is held."""
        out = {hp[len(at):] for hp, l in av.held if l == TEXT_LOAN and hp[:len(at)] == at}
        return out | ({()} if TEXT_LOAN in av.loans or any(l == TEXT_LOAN and at[:len(hp)] == hp for hp, l in av.held) else set())

    def text_handed(self, op, cav, i, hp, line):
        """The closure `op`, `cav` (None: known by `cav` alone), is run on an
        argument `i` that holds a text at `hp`: its body may not write there.
        A closure this function was handed is its caller's to ask
        (AGORA-2155)."""
        bodies = self.closures_in(cav)
        for _, fname in bodies:
            ncap = getattr(self.prog.fns.get(fname), "ncap", 0)
            for (k, path, eff) in (self.summ.get(fname) or {}).get("effects", ()):
                path = tuple(path)
                if k - ncap == i and path[:len(hp)] == hp and "*" in path[len(hp):]:
                    self.err(line, "a closure that writes what it is handed is run on a text: a text is read-only")
                    return
        if not bodies:
            roots = {self.pidx[a[0]] for a in cav.alias if a[0] in self.pidx}
            if op is not None and op[0] == "v" and op[1] in self.pidx:
                roots.add(self.pidx[op[1]])
            self.s_cloargs |= {(r, i, TEXT_PARAM, hp[:3]) for r in roots}

    def opaque_handed(self, st, op, cav, pl, line):
        """A callee runs the closure `op` (its value `cav`), whose body
        nothing here knows, on the places `pl` (None: none): they are changed
        as by a call of it here, and where the closure is a parameter's this
        function's summary says what it is run on."""
        cty = op[1] if op[0] == "ty" else self.ty_of_place((op[1], tuple(op[2]))) if op[0] == "v" else None
        # (…one that the value names, or that it is a copy of: clo_from_caller)
        roots = {self.pidx[a[0]] for a in cav.alias if a[0] in self.pidx} | self.clo_from_caller(cav.held, True)
        if op[0] == "v" and op[1] in self.pidx:
            roots.add(self.pidx[op[1]])
        for i, p in enumerate(pl):
            if p is None:
                continue
            cur = st.vals.get(p[0])
            for hp in self.texts_in(cur, tuple(p[1])) if cur is not None else ():
                self.text_handed(op, cav, i, hp, line)
            places = {(p[0], tuple(p[1]))} | (set(cur.alias) if cur is not None and not p[1] else set())
            self.knot_run_on(roots, ("v", p[0], tuple(p[1])), cur, hsub(cur.held, tuple(p[1])) if cur is not None else frozenset(), places)
            for q in places:
                if q[0] in self.pidx:
                    self.s_cloargs |= {(r, i, self.pidx[q[0]], tuple(q[1])[:3]) for r in roots}
                    if roots and self.pidx[q[0]] < self.ncap:
                        # (What a closure captured is no argument of whoever runs it: it is found
                        # in the closure, with the one that is run on it.)
                        self.knot_tie(roots | {self.pidx[q[0]]}, ())
            self.opaque_changes(st, (p[0], tuple(p[1])), line, bool(roots), whole=self.clo_inout(cty, i))
            self.opaque_moves(st, (p[0], tuple(p[1])), bool(roots))
        self.opaque_lends(st, [p and (p[0], tuple(p[1])) for p in pl], roots)

    def call_closure(self, st, rv, line, dest_ty=None):
        """A call through a closure value: its arguments are lent, its result
        is its caller's own (§7.5)."""
        _, ops, site = rv
        # (a closure's body is not known here: it may unwind, agora #382)
        self.unwind_check(st, ops[1:], line, "the closure", None)
        cav = self.read(st, ops[0], line, (site, 0), "the closure")
        avs = []
        for i, op in enumerate(ops[1:]):
            avs.append(self.read(st, op, line, (site, i + 1), f"argument {i + 1} of the closure"))
        self.joined_args(st, ops[1:], line)
        # an argument the body is handed is frozen for the call, as any
        # call's are: the body may not end, through what it captured, what
        # an argument borrows (`( c e )`, e a payload of the option `o` the
        # body replaces) - it reads its parameter after (agora #445)
        for base, fname in self.closures_in(cav):
            sm = self.summ.get(fname)
            body = self.prog.fns.get(fname)
            if sm is None or body is None:
                continue
            ncap = getattr(body, "ncap", 0)
            n = len(base)
            caps = {}
            for hp, l in cav.held:
                if hp[:n] == base and len(hp) == n + 1 and hp[n].startswith("^") and hp[n] not in CLO_BODY and l in self.loans:
                    # (…not what the env took over: the body changes its own,
                    # and the binding it came from holds a new value, unless
                    # both reach one shared payload)
                    if self.loans[l][1] == "share" and not self.T.shared_in(self.ty_of_place(self.loans[l][0])):
                        continue
                    caps.setdefault(int(hp[n][1:]), []).append(self.loans[l][0])
            hit = False
            capl = [p for ps in caps.values() for p in ps]
            # (an argument the body changes through its parameter that the
            # body also captured: two names for one value inside it)
            for (k, path, eff) in sm["effects"]:
                i = k - ncap
                if hit or i < 0 or i >= len(avs) or eff not in ("replace", "realloc", "drop", "take"):
                    continue
                op = ops[i + 1]
                if op[0] != "v":
                    continue
                mine = {(op[1], tuple(op[2]))} | {(x[0], tuple(x[1])) for x in avs[i].alias}
                if any(q[0] == r[0] and (prefix(q[1], r[1]) or prefix(r[1], q[1])) for q in capl for r in mine):
                    self.err(line, f"argument {i + 1} is changed by the closure it is handed to, which also "
                                   f"captured it: two names for one value inside the body")
                    hit = True
            for (k, path, eff) in sm["effects"]:
                if k >= ncap or eff not in ("replace", "realloc", "drop", "take") or hit:
                    continue
                for place in caps.get(k, ()):
                    ch = (place[0], (place[1] + tuple(path))[:PATH_MAX])
                    for i, a in enumerate(avs):
                        # (…and an argument that is the place itself, `( c o )`,
                        # with the body giving o a new value through its
                        # capture; not one the body takes over, nor a number)
                        op = ops[i + 1]
                        mode = sm["modes"][ncap + i] if ncap + i < len(sm["modes"]) else None
                        oty = self.ty_of_place((op[1], op[2])) if op[0] == "v" else None
                        if (op[0] == "v" and op[1] == ch[0] and mode != "sink" and oty is not None
                                and not self.T.is_scalar(oty)
                                and self.kills_paths(self.eff_at(eff, self.ty_of_place(ch)), ch, ch[1], (op[1], op[2]), op[2], "handle")):
                            self.err(line, f"argument {i + 1} is reached by this call through the closure it "
                                           f"calls, which gives {self.pname(ch)} a new value when it runs here")
                            hit = True
                            break
                        if any(l in self.loans and l not in st.dead and self.kills(eff, ch, l) for l in a.loans):
                            self.err(line, f"argument {i + 1} is reached by this call through the closure it "
                                           f"calls, which gives {self.pname(ch)} a new value when it runs here")
                            hit = True
                            break
                    if hit:
                        break
        dead0, seen0 = st.dead, len(self.errors)
        outer = self.run_begin(st)
        self.run_closures(st, cav, line, "the closure called here", told=True)
        # (…nor by a way that no capture's place shows: an element replaced
        # through a slice that a capture holds)
        if len(self.errors) == seen0:
            for i, a in enumerate(avs):
                holds = [l for _, l in a.held if l in self.loans and self.loans[l][1] in ("view", "handle")]
                ended = [l for l in [*a.loans, *holds] if l in self.loans and l in st.dead and l not in dead0]
                if ended:
                    self.err(line, f"argument {i + 1} is reached by this call through the closure it calls, "
                                   f"which gives {self.pname(self.loans[ended[0]][0])} a new value when it runs here")
                    break
        known = self.closures_at(cav.held, ())
        for i, a in enumerate(avs):
            for hp in self.texts_in(a):
                self.text_handed(ops[0], cav, i, hp, line)
        # what the body does to its parameters it does to these arguments
        for base, fname in known:
            self.clo_args_apart(st, None, fname, cav.held, base, [(i, i, ()) for i, op in enumerate(ops[1:]) if op[0] == "v"],
                                ops[1:], avs, -1, "the closure: ", line)
            self.closure_arg_effects(st, fname, [(op[1], op[2]) if op[0] == "v" else None for op in ops[1:]], line,
                                     cav.held, base, avs)
            if self.summ.get(fname) is not None and fname in self.prog.fns:
                self.args_released(st, self.summ[fname], ops[1:], avs, line, "the closure",
                                   getattr(self.prog.fns[fname], "ncap", 0))
            # …and a closure it is handed and runs does, here, what its own
            # body does: to what it captured, and to the arguments the body
            # hands it (the body's `invokes` / `cloargs`)
            sm = self.summ.get(fname)
            body = self.prog.fns.get(fname)
            if sm is None or body is None:
                continue
            ncap = getattr(body, "ncap", 0)
            for k in sm.get("invokes", ()):
                i = k - ncap
                if 0 <= i < len(avs):
                    known_clo = bool(self.closures_in(avs[i]))
                    if known_clo:
                        at = len(self.rc["ran"])
                        self.run_closures(st, avs[i], line, f"the closure in argument {i + 1}", told=self.hands_to(sm, k))
                        self.ran_as(at, sm, k)
                    # (a closure this function was handed, handed on to one
                    # that runs it: this function runs it, on what that one
                    # hands it - the summary's `invokes` / `cloargs`, as for
                    # a closure called here directly, agora #420)
                    roots = self.clo_from_caller(avs[i].held)
                    if not known_clo:
                        roots |= {self.pidx[a[0]] for a in avs[i].alias if a[0] in self.pidx}
                        if ops[1 + i][0] == "v" and ops[1 + i][1] in self.pidx:
                            roots.add(self.pidx[ops[1 + i][1]])
                    self.invokes_add(st, roots)
            for (k, pi, j, path) in sm.get("cloargs", ()):
                if j == TEXT_PARAM and 0 <= k - ncap < len(avs):
                    self.text_handed(ops[1 + k - ncap], avs[k - ncap], pi, tuple(path), line)
        self.run_end(st, outer, line, "the closure called here")
        if RAN in st.dead:
            # (…what the body reads after one of this function's caller's has run, this function does)
            for i, a in enumerate(avs):
                if not known or any(f not in self.prog.fns or self.summ.get(f) is None
                                    or i + getattr(self.prog.fns[f], "ncap", 0) in self.summ[f].get("after", ())
                                    for _, f in known):
                    self.note_after(a, ops[1 + i][1] if ops[1 + i][0] == "v" else None)
        # (…or what is run may be the caller's all the same: one of two values that a `?` gives)
        self.invokes_add(st, self.clo_from_caller(cav.held))
        chosen = self.clo_from_caller(cav.held, True)
        if (not known or chosen) and getattr(self.fn, "is_closure", False):
            self.clo_opaque_run(st, ops, avs, line)
        if (not known or chosen) and self.walking:
            # (a closure nothing here says the body of may change what it is
            # handed - its caller chooses it: a container a `~` loop walks
            # handed to it is changed under the loop, agora #436)
            walked = {self.loans[l][0] for l in self.walking if l in self.loans}
            for i, op in enumerate(ops[1:]):
                if op[0] != "v":
                    continue
                places = {(op[1], op[2])} | set(avs[i].alias)
                # (the container itself, or what holds it - not an element of
                # it, a copy the loop hands out)
                if any(p[0] == w[0] and prefix(p[1], w[1]) for p in places for w in walked):
                    self.err(line, f"argument {i + 1} of the closure is a container a loop walks, which the "
                                   f"closure may change")
                    break
        out = set()
        if not known or chosen:
            roots = set(chosen)
            if not known:
                roots |= {self.pidx[a[0]] for a in cav.alias if a[0] in self.pidx}
                if ops[0][0] == "v" and ops[0][1] in self.pidx:
                    roots.add(self.pidx[ops[0][1]])
            self.invokes_add(st, roots)
            # (…it may run a closure that is handed to it: `( f \\ → v { ( grow x ) } )`)
            for i, a in enumerate(avs):
                if self.closures_in(a):
                    self.run_closures(st, a, line, f"the closure in argument {i + 1}", weak=True)
            # (…and where a closure goes into it, or comes out of one that came back itself, that is
            # further than a summary says)
            if self.knot_deep(roots) and dest_ty is not None and self.reaches_clo(dest_ty):
                self.knot_tie(roots, ())
            for i, op in enumerate(ops[1:]):
                self.knot_run_on(roots, op, avs[i], avs[i].held, set(avs[i].alias) | ({(op[1], tuple(op[2]))} if op[0] == "v" else set()))
            # a closure the caller chose is run on these arguments: which of
            # this function's parameters they are parts of is its summary's
            for k in roots:
                for i, av in enumerate(avs):
                    op = ops[1 + i]
                    places = set(av.alias)
                    if op[0] == "v":
                        places.add((op[1], op[2]))
                    for a in places:
                        if a[0] in self.pidx:
                            self.s_cloargs.add((k, i, self.pidx[a[0]], a[1][:3]))
            # …and on which of them beside another that reaches it (the callers
            # know the body)
            for i in range(len(avs)):
                if any(m != i and self.reaches(ops[1:], avs, i, (), m) for m in range(len(avs))):
                    self.s_cloends |= {(k, i, i, (), 2) for k in roots}
            cty = self.ty_of_place((ops[0][1], tuple(ops[0][2]))) if ops[0][0] == "v" else None
            for i, op in enumerate(ops[1:]):
                if op[0] == "v":
                    self.opaque_changes(st, (op[1], tuple(op[2])), line, bool(roots), whole=self.clo_inout(cty, i))
                    self.opaque_moves(st, (op[1], tuple(op[2])), bool(roots))
            self.opaque_lends(st, [(op[1], tuple(op[2])) if op[0] == "v" else None for op in ops[1:]],
                              roots)
            # …and an argument that is no part of a parameter (a value of this frame) is followed by
            # no caller: it may be left holding what the closure's captures hold, as its result may
            views = self.closure_result_views(st, cav)
            for i, op in enumerate(ops[1:]) if views else ():
                if (op[0] == "v" and self.T.view_capable(self.ty_of_place((op[1], tuple(op[2])))) and op[1] not in self.pidx
                        and not any(a[0] in self.pidx for a in avs[i].alias)):
                    self.store_into(st, (op[1], tuple(op[2])), frozenset(views))
            # what a closure the caller chose hands back is its caller's
            # own, and may hold what the closure holds: the views its
            # captures hold (an iterator's elements) - and views of what it
            # is handed: a body nothing here says may hand back a holder of
            # views of its arguments (agora #422, AGORA-877)
            # (a raw string comes back a copy, whatever the body lent of it,
            # MEMORY.md §7.5: it views nothing)
            held = out if dest_ty == ("s",) else set(self.closure_result_views(st, cav))
            held = set(held) | self.ret_placeholder(roots, dest_ty)
            if dest_ty != ("s",) and dest_ty is not None and self.view_result(dest_ty):
                for i, op in enumerate(ops[1:]):
                    if op[0] == "v":
                        oty = self.ty_of_place((op[1], tuple(op[2])))
                        if oty is not None and not self.T.is_scalar(oty):
                            if oty[0] in VIEW_TYPES and avs[i].own == "L" and avs[i].loans:
                                # (A view goes in as it is, not by where it lies: what it is a view of.)
                                held |= self.view_is(st, avs[i], oty, ())
                            else:
                                held.add(((), self.loan(st, ("ca", site, i), (op[1], tuple(op[2])), "view")))
                            # (…of its elements too: one given a new value
                            # leaves the container as it is, AGORA-1931)
                            # (…and of a slice's, in what the slice views)
                            for q in {(op[1], tuple(op[2]))} | {a for a in avs[i].alias if a[0] >= 0}:
                                for sub in self.owned_elements(oty):
                                    held.add(((), self.loan(st, ("ca", site, i),
                                                            (q[0], (tuple(q[1]) + sub)[:PATH_MAX]), "view")))
            out |= held
            if not known:
                return AV("O", (), (), frozenset(out))
        # what a known body's result holds of its parameters, the result of
        # this call holds of these arguments (MEMORY.md §2.8, agora #422)
        vloans, valias = set(), set()
        if (any(self.summ.get(f) is None or f not in self.prog.fns for _, f in known)
                and self.view_result(dest_ty)):
            # (a body nothing says the result of - a library's closure: what
            # it hands back may hold what the closure holds, as an unknown
            # one's may - where the result is a view or a container of views,
            # the elements an iterator produces; any other value it hands
            # back is copied, MEMORY.md §7.5)
            out |= self.closure_result_views(st, cav)
        for base, fname in known:
            sm = self.summ.get(fname)
            body = self.prog.fns.get(fname)
            if sm is None or body is None:
                continue
            ncap = getattr(body, "ncap", 0)
            if (sm["res"] == "lent" and body.ret is not None and body.ret[0] in ("slice", "closure")):
                # a slice the body hands back is that view: what it lends of
                # its parameters, the result of this call lends of these
                # arguments - and of what its captures point at (a value it
                # hands back is copied, MEMORY.md §7.5 - a raw string too,
                # h220; a `( Slice T )` has no copy).
                # A closure it hands back out of a
                # capture is that closure, lent out of the capture as a slice
                # is (agora #838).
                for (k, path, kind) in sm["lends"]:
                    i = k - ncap
                    places = set()
                    pdeep = {}
                    if 0 <= i < len(avs):
                        if kind == "held":
                            vloans |= hloans(hsub(self.held_of_copy(avs[i].held, fname), tuple(path)))
                            continue
                        if avs[i].own == "N":
                            continue
                        vloans |= avs[i].loans
                        places = set(avs[i].alias)
                        pdeep = {a: self.av_deep_at(avs[i], a) for a in places}
                        op = ops[1 + i]
                        if op[0] == "v" and st.vals.get(op[1]) is not None and st.vals[op[1]].own in ("O", "P"):
                            places.add((op[1], op[2]))
                    elif 0 <= k < ncap and kind != "held":
                        places = {self.loans[l][0] for hp, l in cav.held
                                  if hp == base + (f"^{k}",) and l in self.loans}
                        pdeep = {}
                        for hp, l in cav.held:
                            if hp == base + (f"^{k}",) and l in self.loans:
                                pdeep[self.loans[l][0]] = pdeep.get(self.loans[l][0], frozenset()) | self.deep.get(l, frozenset())
                    for a in places:
                        pl = (a[0], (a[1] + tuple(path))[:PATH_MAX])
                        valias.add(pl)
                        # (…with what the cut of that place left out, and what
                        # the closure's summary does, AGORA-1122)
                        adt = self.deep_ext(pdeep.get(a, frozenset()), path)
                        lid = self.loan(st, (site, "cv", k), (a[0], tuple(a[1]) + tuple(path)), kind,
                                        adt | self.sm_deep_at(sm, k, path), not any(d[0] is None for d in adt))
                        vloans.add(lid)
            places = [(op[1], tuple(op[2])) if op[0] == "v" else None for op in ops[1:]]
            rets = (self.rets_of(st, site, sm, fname, *self.clo_lists(st, fname, places, avs, cav.held, base))
                    if sm.get("rets") else None)
            out |= self.clo_hands_back(st, site, fname, base, cav.held, ops[1:], avs, rets)
        if vloans or valias:
            return AV("L", vloans, valias, out)
        return AV("O", (), (), out)

    def clo_hands_back(self, st, site, fname, base, held, ops, avs, rets):
        """What the body `fname` of a closure, at `base` in `held`, hands back of a run on the
        arguments `ops`, of values `avs`: what its summary says that holds of them, and of what it
        captured.  `rets`: what its captures and its arguments hand back that are closures
        (rets_of), None where it runs none for that.  (nurlc's __clo_hands_back)"""
        sm, ncap, out = self.summ[fname], getattr(self.prog.fns[fname], "ncap", 0), set()
        # (the closure bodies its result may run: a closure the body
        # builds and hands back, `\ ( Vec u ) p → ( @ v ) { ^ ( mk p ) }`,
        # runs on what it holds below - as a function's `rclos`; agora
        # #838)
        for (dpath, f2) in sm.get("rclos", ()):
            out.add((tuple(dpath), ("clo", f2)))
        for (dpath, k, path, kind) in sm.get("rholds", ()):
            i = k - ncap
            if of_ret(path):
                out |= self.rets_held(rets, k, path, dpath)
                continue
            if 0 <= k < ncap and kind == "held":
                # (what a capture holds - the views a captured Vec's
                # elements are - handed back: the result holds them,
                # where the closure value holds them)
                # (below the capture: not the closure's own handle of
                # the binding it captured)
                # (…but a closure parameter's placeholder sitting at the
                # capture itself - a closure-typed capture, `\ → ( @ v ) {
                # ^ f }` with f a parameter - is what it holds: kept, as
                # captured_held keeps it; agora #838)
                cb = base + (f"^{k}",)
                below = {(hp, l) for hp, l in held if len(hp) > len(cb) or (
                    hp == cb and isinstance(l, tuple) and len(l) == 3 and l[2] in ("held", "heldin"))}
                out |= hroot(self.held_at_part(hsub(below, cb + part_known(path)), fname, k, path, None, dpath), tuple(dpath))
                continue
            if not (0 <= i < len(avs)):
                continue
            dpath = tuple(dpath)
            if kind == "held":
                out |= hroot(self.held_at_part(hsub(self.held_of_copy(avs[i].held, fname), part_known(path)),
                                               fname, k, path, None, dpath), dpath)
            elif kind in ("view", "handle"):
                op = ops[i]
                out |= hfrom(avs[i].loans, dpath)
                places = set(avs[i].alias)
                if op[0] == "v" and st.vals.get(op[1]) is not None and st.vals[op[1]].own in ("O", "P"):
                    places.add((op[1], op[2]))
                for a in places:
                    out.add((dpath, self.loan_al(st, (site, "cr", i, dpath), avs[i], a, path, kind, sm, k)))
        return out

    def clo_lists(self, st, fname, places, avs, held, base):
        """The parameters of closure body `fname`, at `base` in `held`, for a run on `places`
        (`avs`: their values, None where they are what the places hold): what it captured first.
        How many it captured, and four lists: the operand of each, its value, what the value holds
        that it is a part of, and where in that.  (nurlc's __clo_lists)"""
        nc = getattr(self.prog.fns[fname], "ncap", 0)
        ops, vals, roots, ats = [], [], [], []
        for k in range(nc):
            at = tuple(base) + (f"^{k}",)
            ops.append(("n",))
            vals.append(AV("N", (), {self.loans[l][0] for hp, l in held if hp == at and l in self.loans and self.loans[l][1] != "view"},
                           hsub(held, at)))
            roots.append(frozenset(held))
            ats.append(at)
        for k, p in enumerate(places):
            cur = st.vals.get(p[0]) if p is not None else None
            root = avs[k].held if avs is not None else cur.held if cur is not None else frozenset()
            at = () if avs is not None or p is None else tuple(p[1])
            ops.append(("n",) if p is None else ("v", p[0], tuple(p[1])))
            vals.append(avs[k] if avs is not None else None if cur is None else cur if not at else AV("N", (), (), hsub(root, at)))
            roots.append(frozenset(root))
            ats.append(at)
        return nc, ops, vals, roots, ats

    def rets_of(self, st, site, sm, name, nc, ops, avs, roots, ats):
        """What the closures among the parameters of `name` hand back, for each that its summary
        `sm` says something of what it does (`rets`), by what it runs them on (`cloargs`): a list
        of what that holds, None for none at all.  The lists become those of twice as many
        parameters, what each hands back behind them (RET).  Of one in its knot, all that is in
        that; and of any, where this goes round (a closure that is known somewhere in a value may
        be in itself).  (`ats` None: no closure comes back.)  (nurlc's __rets_of)"""
        if not sm.get("rets"):
            return None
        n = len(ops)
        ps = set(range(n)) if self.rets_depth > 4 else self.knot_of(sm, n)
        out, nobody = [frozenset()] * n, set()
        if ps:
            everything = self.knot_held(sm, ps, nc, ops, avs, roots, ats)[0]
            for k in sm["rets"]:
                if k in ps:
                    out[k] = everything
        self.rets_depth += 1
        for k in sm["rets"]:
            if k >= n or k in ps:
                continue
            hand = [(i, j, tuple(path)) for (q, i, j, path) in sorted(sm.get("cloargs", ())) if q == k and j < n and ops[j][0] == "v"]
            bodies = self.closures_at(roots[k], ats[k])
            kav = avs[k]
            came = self.clo_from_caller(kav.held if kav is not None else (), True)
            if not bodies and kav is not None:
                came = came | self.param_roots(kav, ops[k])
            if self.knot_deep(came):
                # (…what a closure makes that one of the caller's made is further than that)
                self.knot_tie(came, ())
            held = self.ret_placeholder(came, None)
            if not bodies or came:
                # (Of one whose body nothing here knows, it may be a view of all that it is run on.)
                for (i, j, path) in hand:
                    at = (ops[j][1], (tuple(ops[j][2]) + path)[:PATH_MAX])
                    ty = self.ty_of_place(at)
                    if ty is None or not self.T.is_scalar(ty):
                        held = held | {((), self.loan(st, (site, "cr", k, ()), at, "view"))}
            # (…and where no body that it may be makes a closure, there is none to run: a method of
            # another type would, were this one of that)
            fns = [self.prog.fns.get(f) for _, f in bodies]
            if bodies and not came and all(f is not None and (f.ret is None or not self.reaches_clo(f.ret)) for f in fns):
                nobody.add(k)
            for base, f in bodies:
                if self.summ.get(f) is None or f not in self.prog.fns:
                    continue
                na = len(self.prog.fns[f].params) - getattr(self.prog.fns[f], "ncap", 0)
                for pl in (self.hand_places(hand, ops) if hand else ([],)):
                    held = held | self.one_hands_back(st, site, f, base, roots[k], (pl + [None] * na)[:max(na, len(pl))])
            out[k] = frozenset(held)
        self.rets_depth -= 1
        for k in range(n):
            ops.append(("n",))
            avs.append(None)
            roots.append(out[k])
            ats.append(None if k in nobody else ())
        return out

    # A knot of closures (AGORA-2270).  Who runs a closure that it was handed says which, on what,
    # and what becomes of what that hands back (`invokes`, `cloargs`, RET): its callers know the
    # body.  What comes back may be a closure that takes one and makes another of it, and so on, or
    # one of the function's own may go to one that it was handed.  The parameters that take part
    # are named together, with the function's own closures that do (`knot`, `given`).  A caller has
    # the bodies of all of them, of what they captured and of what any of them makes: each is run
    # on each place that is in the knot and of its parameter's type, and what comes out of it holds
    # all that is in it.

    def knot_tie(self, roots, held):
        """A closure that is one of this function's parameters `roots` (or that one of those made)
        is run on a value that holds `held`: both are in its knot.  (nurlc's __knot_tie)"""
        n = len(self.fn.params)
        self.s_knot |= {r % n for r in set(roots) | self.clo_from_caller(held)}
        self.s_given |= {f for _, f in self.closures_in(AV("N", held=frozenset(held)))}

    def knot_deep(self, roots):
        return any(r >= len(self.fn.params) for r in roots)

    def knot_told(self, places, held):
        """Is what such a closure is run on, in `places` and holding `held`, a part of a parameter
        and no more: what `cloargs` says?  (nurlc's __knot_told)"""
        # (nor of what a closure captured: no argument of whoever runs it)
        return (bool(places) and all(self.pidx.get(p[0], -1) >= self.ncap for p in places) and not self.closures_in(AV("N", held=frozenset(held)))
                and self.clo_from_caller(held) <= {self.pidx[p[0]] for p in places})

    def knot_run_on(self, roots, op, av, held, places):
        """`roots` are run on the argument `op`, of value `av`, which holds `held`."""
        ty = self.ty_of_place((op[1], tuple(op[2]))) if op[0] == "v" else None
        if roots and op[0] == "v" and (ty is None or self.reaches_clo(ty)) and (self.knot_deep(roots) or not self.knot_told(places, held)):
            own = {self.pidx[p[0]] for p in places if p[0] in self.pidx}
            self.knot_tie(set(roots) | own, held)

    @staticmethod
    def knot_of(sm, n):
        """The parameters of a callee, of `n`, that are in its knot: those that its summary names,
        and those that go to them, or that they go to.  (nurlc's __knot_of)"""
        out, was = set(sm.get("knot", ())), set()
        while out != was:
            was = set(out)
            for (k, i, j, path) in sm.get("cloargs", ()) if out else ():
                if 0 <= j < n and (k % n in out or j in out):
                    out |= {k % n, j}
        return out

    def knot_held(self, sm, ps, nc, ops, avs, roots, ats):
        """All that is in the knot `ps`, somewhere in one value: what those parameters hold, the
        closures that the callee put in, and those that any of them makes; the places that it
        reaches; and the bodies whose captures it does not know.  (nurlc's __knot_held)"""
        out, places, made = frozenset(), set(), []
        for p in sorted(ps):
            held = hsub(roots[p], ats[p])
            out |= held_somewhere(held, False)
            if p >= nc and avs[p] is not None:
                places |= {(a[0], tuple(a[1])) for a in avs[p].alias}
            if ops[p][0] == "v":
                places.add((ops[p][1], tuple(ops[p][2])))
            # (what an environment took over is its own, and no part of what it came from: but for
            # what a handle in it shares)
            places |= {self.loans[l][0] for _, l in held if l in self.loans and self.loans[l][1] not in ("held", "heldin")
                       and (self.loans[l][1] != "share" or self.T.shared_in(self.ty_of_place(self.loans[l][0])))}
        places = sorted((p[0], tuple(p[1])) for p in places if p[0] >= 0 and (
            self.ty_of_place(p) is None or not self.T.is_scalar(self.ty_of_place(p))))
        known = {f for _, f in self.closures_in(AV("N", held=out))}
        todo = sorted(known) + sorted(set(sm.get("given", ())) - known)
        for f in todo:
            fsm = self.summ.get(f) or {}
            todo.extend(g for g in sorted({g for _, g in fsm.get("rclos", ())} | set(fsm.get("given", ()))) if g not in todo)
            if f not in known:
                made.append(f)
                out |= {((AROUND + f, "^f"), ("clo", f))}
        return frozenset(out), places, made

    def knot_fits(self, ty, want):
        """May a closure's parameter of type `want` be a place of type `ty`: 1 that, 2 something in
        it, 0 no.  (nurlc's __knot_fits)"""
        return 1 if ty == want else 2 if ty is None or want is None or self.has_in(ty, want) else 0

    def knot_run(self, st, sm, name, n, nc, ops, avs, roots, ats, who, line):
        """The closures of the callee's knot run: what any of them does to a parameter, or to what
        it captured where that is not known, it may do to each place of the knot that is of that
        type or has one in it, and what it leaves in one it may leave there.  (nurlc's __knot_run)"""
        ps = self.knot_of(sm, n)
        if not ps:
            return
        held, places, made = self.knot_held(sm, ps, nc, ops, avs, roots, ats)
        for _, f in self.closures_in(AV("N", held=held)):
            fsm, fn = self.summ.get(f), self.prog.fns.get(f)
            if fsm is None or fn is None:
                continue
            first = 0 if f in made else getattr(fn, "ncap", 0)
            pty = lambda k: fn.vars[fn.params[k]].ty
            for (k, path, eff) in fsm["effects"]:
                for p in places if k >= first else ():
                    how = self.knot_fits(self.ty_of_place(p), pty(k))
                    if not how:
                        continue
                    q, qeff = ((p[0], (p[1] + tuple(path))[:PATH_MAX]), eff) if how == 1 else (p, "drop")
                    # (…nothing else that the callee has may reach that)
                    for m, av in enumerate(avs[:n]):
                        if av is not None and self.would_kill(st, q, qeff, hloans(av.held) if ops[m][0] == "v" and (ops[m][1], tuple(ops[m][2])) == p
                                                              else av.loans | hloans(av.held)):
                            self.err(line, f"{who}a closure that runs there changes {self.pname(q)}, and "
                                           + ("what it captured" if m < nc else f"argument {m + 1 - nc}") + " views it")
                            break
                    self.effect(st, q, qeff, line, weak=True)
            for (j, dpath, k, path, kind) in fsm["stores"]:
                for p in places:
                    if self.knot_fits(self.ty_of_place(p), pty(j)):
                        self.store_into(st, p, held)
            for (rty, tail, eff) in fsm.get("regions", ()) if f in made else ():
                self.region_effect(st, rty, tuple(tail), eff)
        # (…and one of them may be this function's caller's, or nobody's here)
        mine = set(self.clo_from_caller(held))
        unknown = bool(mine)
        for p in ps:
            phd = hsub(roots[p], ats[p])
            fn = self.prog.fns.get(name)
            ty = (self.ty_of_place((ops[p][1], tuple(ops[p][2]))) if ops[p][0] == "v"
                  else fn.vars[fn.params[p]].ty if fn is not None and p < len(fn.params) else None)
            if not self.closures_in(AV("N", held=phd)) and (ty is None or self.reaches_clo(ty)):
                unknown = True
                if p >= nc and avs[p] is not None:
                    mine |= self.param_roots(avs[p], ops[p])
        if not unknown:
            return
        self.invokes_add(st, mine)
        if mine:
            self.knot_tie(mine, held)
            self.s_knot |= {self.pidx[p[0]] for p in places if p[0] in self.pidx}
        for p in places:
            self.opaque_changes(st, p, line, bool(mine))
            self.opaque_moves(st, p, bool(mine))
        self.opaque_lends(st, places, mine)

    def one_hands_back(self, st, site, fname, base, held, places):
        """What closure body `fname`, at `base` in `held`, hands back of a run on `places`.
        (nurlc's __one_hands_back)"""
        sm, fn = self.summ[fname], self.prog.fns[fname]
        lists = self.clo_lists(st, fname, places, None, held, base)
        nc, ops, vals = lists[:3]
        args = [v if v is not None else NONE for v in vals]
        rets = self.rets_of(st, site, sm, fname, *lists)
        out = self.clo_hands_back(st, site, fname, base, held, ops[nc:nc + len(places)], args[nc:], rets)
        # (…and one that it captured, whole: `\\ → ( @ v ) { ^ f }`; or a view: of a part of what it
        # is run on, or one that is there)
        for (p, path, kind) in sm.get("lends", ()):
            if p >= len(args):
                continue
            # (a parameter that is a view itself, handed back, is of what it was)
            pty = fn.vars[fn.params[p]].ty
            if not path and pty is not None and pty[0] in VIEW_TYPES or kind in ("handle", "held"):
                out |= hsub(args[p].held, tuple(path))
            elif kind == "view" and ops[p][0] == "v":
                out.add(((), self.loan(st, (site, "cr", p, tuple(path)), (ops[p][1], (tuple(ops[p][2]) + tuple(path))[:PATH_MAX]), "view")))
        return out

    @staticmethod
    def rets_held(rets, k, path, dpath):
        """What `rets` has of what parameter `k` hands back, its part at `path` (from the step to
        it on), held at `dpath`.  (nurlc's __ret_held)"""
        return hroot(hsub(rets[k], tuple(path)[1:]), tuple(dpath)) if rets is not None and k < len(rets) else frozenset()

    def made_run(self, st, site, sm, name, lists, who, line, what):
        """All that becomes of the closures that callee `name` was given, in `lists` (clo_lists):
        what they are run on, what they hand back, and what that is, where the callee runs, keeps
        and lets go of it.  Answers what each hands back (rets_of).  (nurlc's __made_run)"""
        if not (sm.get("cloargs") or sm.get("rets") or sm.get("knot")):
            return None
        n = len(lists[1])
        rets = self.rets_of(st, site, sm, name, *lists)
        self.rets_run(st, sm, n, rets, line, what)
        self.callee_hands(st, sm, name, *lists, who, line)
        self.rets_released(st, sm, n, rets, line)
        return rets

    def rets_released(self, st, sm, n, rets, line):
        """The callee lets go of those that its summary says (`releases`): what each environment
        took over goes with it, and its destructors run.  (nurlc's __rets_released)"""
        for k, path in sm.get("releases", ()) if rets is not None else ():
            if not of_ret(path) or k >= n:
                continue
            held = rets[k]
            self.s_releases |= self.released_held(held)
            if self.closures_in(AV("N", held=held)):
                # (It lies in no variable here: for as long as it goes, it is in one's place.)
                v = min(st.vals)
                was, effects = st.vals[v], set(self.s_effects)
                st.vals[v] = AV("O", (), (), held)
                self.release_all(st, (v, ()), None, line, True)
                st.vals[v] = was
                self.s_effects = effects

    def rets_run(self, st, sm, n, rets, line, what):
        """`sm`'s function runs those of them that it says (`invokes`, of twice `n` parameters).
        (nurlc's __rets_run)"""
        for k in range(n) if rets is not None else ():
            if rets[k] and n + k in sm.get("invokes", ()):
                self.run_closures(st, AV("N", held=rets[k]), line, what)
                self.invokes_add(st, self.clo_from_caller(rets[k]))

    def view_result(self, ty):
        """Is a value of type `ty` a view, or does it have a place for one (`?s`,
        a `Vec s`, a struct with a slice in it)?  (Not known: yes.)"""
        if ty is None:
            return True
        k = ty[0]
        if k in VIEW_TYPES:
            return True
        if k in ("opt", "vec", "box"):
            return self.view_result(ty[1]) if ty[1] is not None else False
        if k == "res":
            return any(t is not None and self.view_result(t) for t in ty[1:3])
        # (a copy of a struct or an enum has what it views in common with it)
        return k == "named" and self.T.view_capable(ty)

    def owned_elements(self, ty, depth=PATH_MAX):
        """Where a value of type `ty` holds elements that own memory, a path to
        each, no longer than a loan's place is.  (nurlc's eng_owned_elements)"""
        if ty is None or depth <= 0:
            return ()
        key = (ty, depth, "own")
        if key not in self.views_memo:
            def below(sub, sty):
                el = sub[-1] == "*" and sty is not None and self.T.owning(sty)
                return tuple(sub), (((),) if el else ()) + self.owned_elements(sty, depth - 1)
            self.views_memo[key] = self.paths_below(ty, (), (below(*x) for x in self.dtor_parts(ty)))
        return self.views_memo[key]

    def closure_result_views(self, st, cav):
        """What a call of a closure no summary speaks for may hand back of
        what the closure holds: the views its captures hold."""
        out = set()
        for hp, l in cav.held:
            if l not in self.loans:
                continue
            place, kind = self.loans[l]
            if kind == "held" and place[0] in self.hvid:
                # (of a closure parameter: what its captures hold, in the
                # caller's words - `heldin`)
                out.add(((), self.loan(st, ("phin", place[0]), place, "heldin")))
            elif kind in ("view", "heldin") or (kind == "held" and place[0] not in self.hvid):
                out.add(((), l))
        return out

    def closure_capture_effects(self, av):
        """(place, effect) for what the closures a value may run do to what
        they captured."""
        out = []
        for base, fname in self.closures_in(av):
            sm = self.summ.get(fname)
            fn = self.prog.fns.get(fname)
            if sm is None or fn is None:
                continue
            ncap = getattr(fn, "ncap", 0)
            n = len(base)
            for (k, path, eff) in sm["effects"]:
                if k >= ncap:
                    continue
                for hp, l in av.held:
                    if hp[:n] == base and len(hp) == n + 1 and hp[n] == f"^{k}" and l in self.loans:
                        place = self.loans[l][0]
                        # (what the env took over is its own, and none of the
                        # binding it came from: run_closures. Not a payload
                        # that another handle reaches too: that one goes on)
                        if self.loans[l][1] == "share":
                            ty = self.ty_of_place(place)
                            if ty is not None and not self.T.shared_in(ty):
                                continue
                        out.append(((place[0], place[1] + tuple(path)), eff))
                    # (…and through a view that the capture holds, what that
                    # views)
                    elif (hp[:n] == base and len(hp) > n + 1 and hp[n] == f"^{k}" and l in self.loans
                            and self.loans[l][1] == "view" and len(hp) - n - 1 < len(path)
                            and prefix(hp[n + 1:], tuple(path))):
                        q = self.loans[l][0]
                        out.append(((q[0], (q[1] + tuple(path)[len(hp) - n - 1:])[:PATH_MAX]), eff))
        return out

    def clo_opaque_run(self, st, ops, avs, line):
        """Inside a closure, a closure nothing here knows the body of - one
        it was handed, or one a capture holds whose maker is the caller's -
        may be one that captured what this one captured, and may re-enter
        this one: running it may grow or clear each capture, so their views
        end here (MEMORY.md §2.11). The summary says so only of a capture
        taken by pointer, or one handed to the run: a closure that changes a
        capture through a copy of its handle does so where it was made, and
        the callers run it there (the summary's invokes, run_cap_invokes) -
        the engine's clo_opaque_run, AGORA-869."""
        for vid in self.fn.params[:getattr(self.fn, "ncap", 0)]:
            said = getattr(self.fn.vars[vid], "byref", False)
            for i, op in enumerate(ops[1:]):
                if (op[0] == "v" and op[1] == vid) or (i < len(avs) and any(a[0] == vid for a in avs[i].alias)):
                    said = True
            se = set(self.s_effects)
            self.effect(st, (vid, ()), "realloc", line)
            self.effect(st, (vid, ()), "drop", line)
            if not said:
                self.s_effects = se

    def run_cap_invokes(self, st, fname, sm, ncap, caps, line, what, weak, found=False):
        """What a closure body runs of what its capture holds - a closure in
        a struct, an element, one a call handed back (`: qq . s q ( qq )`:
        the summary's invokes names the capture) - runs where the closure
        runs, as a call of it there would: the closures the capture's place
        holds, on what the body hands them of its captures (cloargs); or,
        where those are a parameter's, this function's summary says it runs
        them, and its callers run them (the engine's run_cap_invokes,
        AGORA-869)."""
        fn = self.prog.fns.get(fname)
        for ik in sm.get("invokes", ()):
            if ik >= ncap:
                continue
            # (`found`: only what the body runs as it finds it, by value or before it gave the
            # binding another)
            if (found and fn is not None and getattr(fn.vars[fn.params[ik]], "byref", False)
                    and not any(x[0] == ik for x in sm.get("stale", ()))):
                continue
            for place in caps.get(ik, ()):
                pv = place[0]
                vid = -1 - pv if pv < 0 else pv
                sav = None if pv < 0 else st.vals.get(pv)
                h2 = hsub(sav.held, place[1]) if sav is not None else frozenset()
                inner = AV("N", held=h2)
                known = bool(self.closures_in(inner))
                # (…where that binding may still have what the caller put there)
                roots = self.clo_from_caller(h2) if known else {self.pidx[vid]} if vid in self.pidx else set()
                if not known and sav is not None:
                    roots |= {self.pidx[a[0]] for a in sav.alias if a[0] in self.pidx}
                self.invokes_add(st, roots)
                # (Once in a run, whatever the ways to it: what it changes is changed, and
                # what it reads is to be there when all has run, run_end.)
                if known and (place, h2) not in self.rc["met"]:
                    self.rc["met"].add((place, h2))
                    at = len(self.rc["ran"])
                    self.run_closures(st, inner, line, what, weak=weak)
                    self.ran_as(at, sm, ik)
                if (not known or self.clo_from_caller(h2, True)) and getattr(self.fn, "is_closure", False):
                    # (none known here: inside a closure, it may re-enter
                    # this one, as a closure parameter run here may)
                    self.clo_opaque_run(st, [None], [], line)
                self.closure_ends(st, what, sm, ik, inner, None, line)
                self.s_cloends |= {(r,) + tuple(x[1:]) for x in sm.get("cloends", ()) if x[0] == ik for r in roots}
                # …on what the body hands it of its captures
                for (k2, pi, src, path) in sm.get("cloargs", ()):
                    if k2 == ik and src == TEXT_PARAM:
                        self.text_handed(None if vid is None else ("v", vid, ()), inner if self.closures_in(inner) or sav is None else sav,
                                         pi, tuple(path), line)
                    if k2 != ik or src >= ncap:
                        continue
                    for sp in caps.get(src, ()):
                        ap = (sp[0], (tuple(sp[1]) + tuple(path))[:PATH_MAX])
                        for _, f2 in self.closures_in(inner):
                            pl = [None] * (pi + 1)
                            pl[pi] = ap
                            self.closure_arg_effects(st, f2, pl, line)
                        sv = sp[0]
                        svid = -1 - sv if sv < 0 else sv
                        if svid in self.pidx:
                            for r in roots:
                                self.s_cloargs.add((r, pi, self.pidx[svid], tuple(ap[1])[:3]))

    def hand_places(self, hand, ops):
        """The places that a closure is run on, by its parameters (None: none):
        every choice among those that `hand` has for each.  (nurlc's
        __eng_hand_places)"""
        by = {}
        for (i, j, path) in hand:
            by.setdefault(i, []).append((ops[j][1], tuple(ops[j][2]) + path))
        idx = sorted(by)
        for pick in itertools.product(*(by[i] for i in idx)):
            pl = [None] * (idx[-1] + 1)
            for i, p in zip(idx, pick):
                pl[i] = p
            yield pl

    def reaches(self, ops, avs, j, sub, m):
        """Is the call's argument `m` what is at `sub` of its argument `j`, a
        part of that or around it, or does it hold a view of it? A number is a
        copy, and reaches nothing.  (nurlc's __eng_reaches)"""
        def places(k, sub):
            own = {(ops[k][1], tuple(ops[k][2]))} if ops[k][0] == "v" else set()
            return {(p[0], (tuple(p[1]) + tuple(sub))[:PATH_MAX]) for p in own | {(a[0], a[1]) for a in avs[k].alias}}
        for k, at in ((j, sub), (m, ())):
            ty = self.ty_of_place((ops[k][1], tuple(ops[k][2]) + tuple(at))) if ops[k][0] == "v" else None
            if ty is not None and self.T.is_scalar(ty):
                return False
        mine = places(j, sub)
        other = places(m, ()) | {(self.loans[l][0][0], tuple(self.loans[l][0][1])) for l in avs[m].loans | hloans(avs[m].held)
                                 if l in self.loans and self.loans[l][1] in ("view", "handle")}
        return any(p[0] == q[0] and (prefix(p[1], q[1]) or prefix(q[1], p[1])) for p in mine for q in other)

    def changes_param(self, f, i):
        """Does the body `f` of a closure give its own parameter `i`, or a part
        of it, a new value, or move or release it? Not a number in an element,
        nor what a shared handle's payload holds, which is every handle's.
        (nurlc's __eng_changes_param)"""
        fn, sm = self.prog.fns.get(f), self.summ.get(f)
        if fn is None or sm is None:
            return True
        k = i + getattr(fn, "ncap", 0)
        for (q, path, eff) in sm["effects"]:
            if q != k or eff not in ("replace", "realloc", "drop", "take"):
                continue
            ty, shared = fn.vars[fn.params[k]].ty, False
            for e in path:
                if ty is None:
                    break
                shared = shared or e == "*" and ty[0] == "named" and ty[1] in getattr(self.prog, "shared", ())
                ty = self.ty_at(ty, (e,))
            if not shared and not (eff == "replace" and "*" in path and ty is not None and self.T.is_scalar(ty)):
                return True
        return False

    def clo_args_apart(self, st, sm, f, held, base, hand, ops, avs, k, who, line, nc=0):
        """What the body `f` of a closure (at `base` in `held`) changes in what
        it is run on is changed for the whole call: an argument beside it may
        not be, view or hold a view of that, nor may what the closure captured.
        `hand`: (the body's parameter, the argument, the path in it).  `k`: the
        argument that holds the closure (-1: it is the one called, whose
        captures call_closure has held against the arguments).  `sm`: the
        callee that runs it (None with that), whose summary says what it runs
        it on beside something that reaches it, too.  (nurlc's
        __eng_clo_args_apart, AGORA-1980)"""
        csm, fn = self.summ.get(f), self.prog.fns.get(f)
        if csm is None or fn is None:
            return
        for x in (sm or {}).get("cloends", ()):
            if x[4] == 2 and x[0] == k and self.changes_param(f, x[1]):
                self.err(line, f"{who}the closure in argument {k + 1} changes its argument {x[1] + 1}, which the call "
                               f"reaches by another way while the closure runs")
                return
        ncap = getattr(fn, "ncap", 0)
        for (q, epath, eff) in csm["effects"]:
            if eff not in ("replace", "realloc", "drop", "take"):
                continue
            for (i, j, path) in hand:
                if i != q - ncap or ops[j][0] != "v":
                    continue
                sub = tuple(path) + tuple(epath)
                place = (ops[j][1], (tuple(ops[j][2]) + sub)[:PATH_MAX])
                if self.shared_tails(place) or eff == "replace" and "*" in place[1] and self.scalar_place(place):
                    continue
                at = {place} | {(a[0], (tuple(a[1]) + sub)[:PATH_MAX]) for a in avs[j].alias}

                # (…behind a lock: whoever has the handle has a name of what is there, and nobody
                # else may be there while the lock is held)
                locked = self.lock_below(place, 0)

                def meets(p):
                    return any(p[0] == r[0] and (prefix(p[1], r[1]) or prefix(r[1], p[1])) for r in at)

                for m, av in enumerate(avs):
                    mty = self.ty_of_place((ops[m][1], tuple(ops[m][2]))) if ops[m][0] == "v" else None
                    if m == k or mty is not None and self.T.is_scalar(mty):
                        continue
                    mine = ({(ops[m][1], tuple(ops[m][2]))} if ops[m][0] == "v" else set()) | {(a[0], tuple(a[1])) for a in av.alias}
                    if (m != j and not locked and any(meets(p) for p in mine)
                            or self.would_kill(st, place, eff, hloans(av.held) if m == j else av.loans | hloans(av.held))):
                        self.err(line, f"{who}the closure run on argument {j + 1} changes it, and "
                                       + ("a part of that argument views it" if m == j else f"argument {m + 1} reaches it too"))
                        return
                if k < 0:
                    continue
                for hp, l in held:
                    if not (hp[:len(base)] == base and len(hp) == len(base) + 1 and hp[-1].startswith("^") and hp[-1] not in CLO_BODY
                            and l in self.loans):
                        continue
                    if (self.would_kill(st, place, eff, {l})
                            or not locked and (self.loans[l][1] != "share" or self.T.shared_in(self.ty_of_place(self.loans[l][0])))
                            and meets((self.loans[l][0][0], tuple(self.loans[l][0][1])))):
                        self.err(line, f"{who}the closure run on argument {j + 1} changes it, and also captured it or a "
                                       f"view of it: two names for one value inside the body")
                        return

    def callee_hands(self, st, sm, name, nc, ops, avs, roots, ats, who, line):
        """What callee `name`, of summary `sm`, hands those of its parameters that are closures of
        its other ones: what such a closure does to its own parameters it does there, and nothing
        else that the callee has may reach what it changes.  Of each parameter in `ops` what it
        was given, in `avs` its value (None: not known), in `roots` and `ats` the value that it is
        a part of, by what that holds, and where in that.  The first `nc` are what `name`, the
        body of a closure, captured.  (nurlc's __callee_hands)"""
        fn = self.prog.fns.get(name)
        np = len(ops) // 2 if None in ats or len(ops) > len(sm["modes"]) else len(ops)
        self.knot_run(st, sm, name, np, nc, ops, avs, roots, ats, who, line)
        knot = self.knot_of(sm, np)
        outer = self.handed
        if outer is None:
            # (each once, by its place in the value that is run, whatever the ways to it)
            self.handed, self.handed_run = set(), set()
        hands = {}
        for (k, i, j, path) in sorted(sm.get("cloargs", ())):
            if k < len(ops) and nc <= j < len(ops) and ops[j][0] == "v":
                hands.setdefault(k, []).append((i, j, tuple(path)))
        vals = [a if a is not None else NONE for a in avs]
        for k, hand in hands.items():
            if k >= np and (k - np in knot or ats[k] is None):
                continue
            # (every argument the callee hands that closure, together: what
            # the closure leaves one holding of another is between them)
            kav = vals[k] if avs[k] is not None else AV("N", held=roots[k])
            bodies = self.closures_at(roots[k], ats[k])
            chosen = self.clo_from_caller(kav.held, True)
            for base, f in bodies:
                self.clo_args_apart(st, sm, f, roots[k], base, hand, ops, vals, k, who, line, nc)
            # (…run on one place here and on another there, each is one: every
            # choice of a place for each of its parameters)
            for pl in self.hand_places(hand, ops):
                met = (name, k, roots[k], ats[k], tuple(pl))
                if met in self.handed:
                    continue
                self.handed.add(met)
                for base, f in bodies:
                    run = (f, roots[k], base, tuple(pl))
                    if run not in self.handed_run:
                        self.handed_run.add(run)
                        self.closure_arg_effects(st, f, pl, line, roots[k], base)
                # (…or it may be either: one of two values that a `?` gives)
                if not bodies or chosen:
                    op = ops[k]
                    if op[0] != "v" and k < nc:
                        fn = self.prog.fns[name]
                        op = ("ty", fn.vars[fn.params[k]].ty)
                    self.opaque_handed(st, op, kav if not bodies else AV("N", held=kav.held), pl, line)
            if not bodies or self.clo_from_caller(kav.held):
                # (…the callers of this function hold its body against what
                # else the callee is handed)
                mine = set(self.clo_from_caller(kav.held))
                if not bodies:
                    mine |= self.param_roots(kav, ops[k])
                for (i, j, path) in hand:
                    if any(m not in (k, j) and self.reaches(ops, vals, j, path, m) for m in range(nc, len(ops))):
                        self.s_cloends |= {(q, i, i, (), 2) for q in mine}
            self.closure_ends(st, who.rstrip(": "), sm, k, kav, ops[k], line, 0, ops, vals, self.closures_at(roots[k], ats[k]))
        self.handed = outer

    def handed_on(self, st, fname, places, avs, held, base, line):
        """Closure body `fname`, at `base` in `held`, run on `places` (`avs`: their values, None
        where they are what the places hold), hands a closure that it captured, or that is in one
        of its arguments, some of those arguments.  (nurlc's __handed_on)"""
        sm = self.summ[fname]
        if sm.get("cloargs") or sm.get("rets") or sm.get("knot"):
            self.made_run(st, 0, sm, fname, self.clo_lists(st, fname, places, avs, held, base),
                          "a closure that runs here: ", line, "what a closure handed back")

    def closure_arg_effects(self, st, fname, places, line, held=frozenset(), base=(), avs=None):
        """The effects of closure body `fname`, at `base` in `held`, on its own parameters,
        applied to the places it is called with (None: not a place)."""
        sm = self.summ.get(fname)
        fn = self.prog.fns.get(fname)
        if sm is None or fn is None:
            return
        ncap = getattr(fn, "ncap", 0)
        takes = self.inout_lent(st, sm, ncap, [None if p is None else ("v", p[0], tuple(p[1])) for p in places],
                                "the closure", line)
        # (what one argument holds that the body leaves in another, `= . q b
        # . q a`, is read before the body's effects: `= . q a …` after it ends
        # what `. q a` held. As run_closures reads a capture's)
        was = {}
        # (…and so is what the closures among them hand back)
        rets = (self.rets_of(st, 0, sm, fname, *self.clo_lists(st, fname, places, avs, held, base))
                if sm["stores"] and sm.get("rets") else None)
        for (j, dpath, k, path, kind) in sm["stores"]:
            a, b = j - ncap, k - ncap
            if of_ret(path):
                was[j, dpath, k, path, kind] = self.rets_held(rets, k, path, dpath)
            elif kind not in ("view", "handle") and 0 <= a < len(places) and 0 <= b < len(places) and None not in (places[a], places[b]):
                av = st.vals.get(places[b][0])
                was[j, dpath, k, path, kind] = (
                    hroot(self.held_at_part(held_stored(hsub(av.held, tuple(places[b][1])), tuple(path), a, b, dpath),
                                            fname, k, path, j, dpath), tuple(dpath))
                    if av is not None else frozenset())
        for (k, path, eff) in sm["effects"]:
            i = k - ncap
            if 0 <= i < len(places) and places[i] is not None:
                self.effect(st, (places[i][0], places[i][1] + tuple(path)), eff, line)
        # …and the closures in an argument that it runs: `( vec_each fs \\ ( @ v ) g → v { ( g ) } )`
        for k in sm.get("invokes", ()):
            i = k - ncap
            if 0 <= i < len(places) and places[i] is not None:
                sav = st.vals.get(places[i][0])
                hd = AV("N", held=hsub(sav.held, tuple(places[i][1])) if sav is not None else frozenset())
                roots = self.clo_from_caller(hd.held)
                if self.closures_in(hd):
                    at = len(self.rc["ran"]) if self.rc is not None else 0
                    self.run_closures(st, hd, line, "the closure called here", told=self.hands_to(sm, k))
                    self.ran_as(at, sm, k)
                else:
                    roots |= {self.pidx[v] for v in {places[i][0]} | {a[0] for a in (sav.alias if sav is not None else ())} if v in self.pidx}
                self.invokes_add(st, roots)
        # …and what it leaves one argument holding of another, where the
        # call that runs it is seen: the holder holds it here (agora #403)
        for (j, dpath, k, path, kind) in sm["stores"]:
            a, b = j - ncap, k - ncap
            if of_ret(path) and 0 <= a < len(places) and places[a] is not None:
                self.store_into(st, places[a], was[j, dpath, k, path, kind])
                continue
            if not (0 <= a < len(places) and 0 <= b < len(places)) or places[a] is None or places[b] is None:
                continue
            src = (places[b][0], places[b][1] + tuple(path))
            if kind in ("view", "handle"):
                add = {(tuple(dpath), self.loan(st, ("cs", fname, j, k), src, kind))}
            else:
                add = was[j, dpath, k, path, kind]
            self.store_into(st, places[a], add)
        self.handed_on(st, fname, places, avs, held, base, line)
        self.inout_taken(st, takes)

    def sink_viewed(self, st, av, keep):
        """Does `av`, the returned value, hold a view of a `sink` parameter
        this function still has where it is left, and so releases: a view into
        it, or its handle in the environment of a closure that was not handed
        back where it is made, which holds it as the function does?"""
        for hp, l in av.held:
            if l not in self.loans:
                continue
            (vid, path), kind = self.loans[l][0], self.loans[l][1]
            k = self.pidx.get(vid)
            if (k is None or k < getattr(self.fn, "ncap", 0) or k >= len(self.fn.modes) or self.fn.modes[k] != "sink"
                    or vid == keep or st.vals.get(vid) is None or st.vals[vid].own not in ("P", "X")):
                continue
            # (a slice named whole hands its buffer on)
            if kind == "view" and (path or self.fn.vars[vid].ty is None or self.fn.vars[vid].ty[0] != "slice"):
                return True
            ty = self.ty_of_place((vid, path))
            if (kind == "handle" and hp and str(hp[-1]).startswith("^") and hp[-1] not in CLO_BODY and ty is not None
                    and ty[0] not in VIEW_TYPES and ty[0] != "closure" and self.T.owning(ty)
                    and not self.cap_envown(av, hp, vid)):
                return True
        return False

    def cap_envown(self, av, hp, vid):
        """Is the capture at `hp` the environment's own value, by every
        closure of a join that captured `vid` there?"""
        owned = False
        for b, f in self.closures_in(av):
            fn = self.prog.fns.get(f)
            i = int(hp[-1][1:])
            if b != hp[:-1] or fn is None or i >= len(fn.params):
                continue
            v = fn.vars[fn.params[i]]
            if v.name == self.fn.vars[vid].name:
                if not getattr(v, "envown", False):
                    return False
                owned = True
        return owned

    def exit_drops(self, st, line, keep=None):
        """A function's exit releases what its frame still owns, newest
        first: the drop of a value whose destructor may read its views is a
        use of them (MEMORY.md §2.14)."""
        udrop = getattr(self.prog, "udrop", ())
        killed = set()
        if st.bottom or not udrop:
            return killed
        for vid in sorted(st.vals, reverse=True):
            av = st.vals[vid]
            v = self.fn.vars[vid]
            # (…or lent out of what it went into, on some ways only: join_loose)
            if (v.kind == "param" and vid in self.pidx and vid != keep
                    and (av.own in ("P", "X") or ("loose", self.pidx[vid], None) in st.dead)
                    and (self.fn.modes[self.pidx[vid]] == "sink" or vid in self.frame_drops)):
                # (a `sink` parameter still held at the exit is released by
                # this function: its `% Drop` runs here, and what it changes
                # of a shared payload is in this summary's regions - so a
                # caller's view through another handle ends at the call;
                # one consumed on some paths only, `X`, is released on the
                # others)
                d0 = st.dead
                self.run_dtor(st, (vid, ()), v.ty, line)
                killed |= st.dead - d0
                continue
            if av.own not in ("O", "X") or v.kind == "param" or vid == keep:
                continue
            if av.held and v.ty is not None and v.ty[0] == "named" and v.ty[1] in udrop:
                # (one moved on some paths only is dropped on the others:
                # formal's DtorSafe join rule, agora #252)
                self.check_live(st, AV("N", held=av.held), line, f"the drop of {v.name}", held=True)
            if av.own != "O":
                # (…and its `% Drop` runs on those paths: what it changes of
                # a shared payload is changed when this frame is left)
                d0 = st.dead
                self.run_dtor(st, (vid, ()), v.ty, line)
                killed |= st.dead - d0
                continue
            d0 = st.dead
            self.run_dtor(st, (vid, ()), v.ty, line)
            killed |= st.dead - d0
            self.effect(st, (vid, ()), "replace", line)
            st.vals[vid] = AV("D")
        return killed

    def params_hold_dead(self, st, line, dk):
        """Storage the caller holds - a parameter, or what one points into -
        may not be left holding a view that a destructor run at this exit
        changed (`dk`, exit_drops' kills): the caller would read it after
        the call (agora #918)."""
        if st.bottom or not dk:
            return
        for vid in self.pidx:
            av = st.vals.get(vid)
            # (a `sink` parameter's stand-in is never a finding)
            if av is not None and {l for l in hloans(av.held) & dk if self.loans.get(l, (None, None))[1] != "pself"}:
                self.err(line, f"{self.vname(vid)} is left holding a view of what a destructor run "
                               f"at the function's exit changes")

    def params_hold_locals(self, st, line):
        """Storage the caller holds - a parameter, or what one points into -
        may not be left holding a view of this frame's own values."""
        if st.bottom:
            return
        # (…nor an `inout` parameter go back with a field a callee took
        # still empty: a closure's too, whose caller sees no summary of it -
        # agora #280, #929)
        for vid, k in self.pidx.items():
            if k < len(self.fn.modes) and self.fn.modes[k] == "inout" and any(g[0] == vid and g[1] for g in st.gone):
                self.err(line, f"{self.vname(vid)} is the caller's, and goes back with a field taken")
        for vid in self.pidx:
            av = st.vals.get(vid)
            if av is None:
                continue
            for hp, l in av.held:
                # (live or ended: a view of a local that ended inside the
                # function is one the caller's storage still holds - not a
                # `sink` parameter's stand-in, PSELF)
                if l in self.loans and l not in PSELF and l != TEXT_LOAN:
                    v = self.fn.vars[self.loans[l][0][0]]
                    if v.kind != "param" and self.loans[l][1] != "share":
                        self.err(line, f"{self.vname(vid)} is the caller's, and goes back holding a view of {v.name}")
                        return
                    # (…or of a parameter's value this function changed or
                    # released after the view was made: the caller's storage
                    # points at the old buffer - the order inside the call
                    # is not in its summary)
                    if (self.loans[l][0][0] >= 0 and v.kind == "param" and self.loans[l][1] != "share"
                            and l in st.dead):
                        self.err(line, f"{self.vname(vid)} is the caller's, and goes back holding a view of "
                                       f"{self.pname(self.loans[l][0])}, which this function changed or released "
                                       f"after the view was made")
                        return

    def effect_at(self, st, place, eff, line, eline):
        """`effect`, with what it ends recorded as ended at `eline` (nurlc's
        eng_effect_as)."""
        was, self.ek_line = self.ek_line, eline
        try:
            self.effect(st, place, eff, line)
        finally:
            self.ek_line = was

    def run_dtor_at(self, st, place, ty, line, eline):
        """`run_dtor` (its findings at `line`), with what the destructor's
        effects end recorded as ended at `eline`."""
        was, self.ek_line = self.ek_line, eline
        try:
            self.run_dtor(st, place, ty, line)
        finally:
            self.ek_line = was

    def run_defers(self, st, xl):
        """A function's exit (at line `xl`) runs the `;` blocks armed on
        the way, newest first."""
        if st.bottom or not st.defers:
            return st
        # (what a block binds lives on after the block, until the whole
        # chain has run - a block armed inside a block, which runs after
        # it, reads it: released then, newest first. MEMORY.md §7.2)
        outer = self.chain_scopes is None
        if outer:
            self.chain_scopes, self.chain_kept = set(), []
        pending = st.defers
        st.defers = ()
        was_in_defer, self.in_defer = self.in_defer, True
        try:
            return self.run_defers_(st, pending, outer, xl)
        finally:
            self.in_defer = was_in_defer

    def run_defers_(self, st, pending, outer, xl):
        for d in reversed(pending):
            for x in self.defer_bodies[d]:
                if x[0] == "scope" and isinstance(x[1], list):
                    self.chain_scopes.add(id(x[1]))
            # what was bound after this `;` is released at its scope's exit,
            # before the block runs (what was bound before it, after the
            # chain: MEMORY.md §7.2) - a block that reads a holder pointed
            # at one of those reads a released value
            seen = self.defer_before.get(d, frozenset())
            for vid in sorted(st.vals, reverse=True):
                av = st.vals[vid]
                v = self.fn.vars[vid]
                if (vid in seen or av.own not in ("O", "X") or v.kind != "local" or vid == self.ret_watch
                        or vid in self.defer_reads_of(d) or vid in self.chain_kept):
                    continue
                if (av.held and v.ty is not None and v.ty[0] == "named"
                        and v.ty[1] in getattr(self.prog, "udrop", ())):
                    # (its destructor may read the views it holds, as at a
                    # scope end - MEMORY.md §2.14)
                    self.check_live(st, AV("N", held=av.held), v.line, f"the drop of {self.vname(vid)}", held=True)
                # (released here: its `% Drop` runs, as at a scope end -
                # what it and the release end ended at the exit. One moved on
                # some paths only is released on the others)
                self.run_dtor_at(st, (vid, ()), v.ty, v.line, xl)
                if av.own == "O":
                    self.effect_at(st, (vid, ()), "replace", v.line, xl)
                self.effect_at(st, (vid, ()), "end", v.line, xl)
                st.vals[vid] = AV("D")
            # (a loop's element read there is read outside every round:
            # the block runs at the function's exit, its slot in the
            # container is no slot of a round any more - a view of the
            # container's element, MEMORY.md §7.2, agora #672)
            was_fe, self.fe_outside = self.fe_outside, self.defer_fe.get(d, frozenset())
            st = self.run(st, self.defer_bodies[d])
            self.fe_outside = was_fe
            if st.bottom:
                break
        if not st.bottom and st.defers:
            # (blocks the chain's own blocks armed run after them)
            st = self.run_defers(st, xl)
        if outer:
            kept, self.chain_scopes, self.chain_kept = self.chain_kept, None, []
            if not st.bottom:
                for vid in reversed(kept):
                    av = st.vals.get(vid)
                    if av is None:
                        continue
                    vty = self.fn.vars[vid].ty
                    if (av.own in ("O", "X") and av.held and vty is not None and vty[0] == "named"
                            and vty[1] in getattr(self.prog, "udrop", ())):
                        # (its destructor may read the views it holds: its
                        # drop after the chain is a use of what they point
                        # into, as at a scope end - MEMORY.md §2.14)
                        self.check_live(st, AV("N", held=av.held), self.fn.vars[vid].line,
                                        f"the drop of {self.vname(vid)}", held=True)
                    if av.own == "O":
                        self.run_dtor_at(st, (vid, ()), self.fn.vars[vid].ty, self.fn.vars[vid].line, xl)
                        self.effect_at(st, (vid, ()), "replace", self.fn.vars[vid].line, xl)
                    elif av.own == "X":
                        # (moved on some paths only: released on the others)
                        self.run_dtor_at(st, (vid, ()), self.fn.vars[vid].ty, self.fn.vars[vid].line, xl)
                    self.effect_at(st, (vid, ()), "end", self.fn.vars[vid].line, xl)
                    if av.own != "M":
                        st.vals[vid] = AV("D")
        return st

    def held_of_views(self, h):
        """Is what parameter `h` stands for holds (a `held` loan's place) a
        set of views into its caller's storage - not what a closure
        parameter's captures hold?"""
        ty = self.fn.vars[self.fn.params[self.hvid[h]]].ty
        if ty is None or ty[0] == "closure":
            return False
        # (a container whose elements are views - a `( Vec s )`: what a
        # derived summary says a value made from an argument holds is no
        # view of it otherwise)
        e = self.T.elem(ty)
        return e is not None and (e[0] in VIEW_TYPES or (not self.T.is_scalar(e) and not self.T.owning(e)))

    def crosses_with_owner(self, held, hp, h):
        """Does the capture that holds, at `hp`, what parameter `h` stands
        for holds also hold the parameter itself (a closure over it): the
        views go with their owner's value, judged where it was given."""
        cap = next((i for i in range(len(hp)) if hp[i].startswith("^") and hp[i] not in CLO_BODY), None)
        if cap is None:
            return False
        base = hp[:cap + 1]
        pv = self.fn.params[self.hvid[h]]
        return any(p[:cap + 1] == base and l2 in self.loans and self.loans[l2][0][0] == pv
                   and self.loans[l2][1] in ("handle", "ref") for p, l2 in held)

    def note_called(self, vid, rv):
        """`vid` is given `rv`: a call's result?  (By a `:` or, on some path,
        by an `=`: it is one from there on.)"""
        if rv is not None and (rv[0] == "call" or (
                rv[0] == "use" and rv[1][0] == "v" and ("*" in rv[1][2] or (
                    rv[1][1] in self.called and self.fn.vars[rv[1][1]].kind == "temp")))):
            self.called.add(vid)

    def carry_call_lent(self, vid, rv):
        """A temporary given another's value whole (a value block's tail, a
        join's arm) is that call's result: the arguments it may hand back
        whole go with it (`call_lent`, `call_mixed`)."""
        if rv is None or rv[0] != "use" or rv[1][0] != "v" or rv[1][2]:
            return
        src = rv[1][1]
        # (…and, any binding of it, the parameters its callee names twice:
        # handed back, this function names them twice as well)
        if src in self.call_twice:
            # (a join's arms add up)
            self.call_twice.setdefault(vid, set()).update(self.call_twice[src])
        if self.fn.vars[vid].kind != "temp":
            return
        if src in self.call_lent:
            self.call_lent[vid] = list(self.call_lent[src])
        if src in self.call_mixed:
            self.call_mixed.add(vid)

    def hands_back(self, st, op, vid):
        """Is `op` the result of a call that hands the binding `vid` back
        whole on every run, `( id o )`, `( id ( id o ) )`, or a binding of
        one, `: T n ( id o )`? (Not one that owns its value on some run by
        now: `= o X` on that run left it o's old value.)"""
        while (op[0] == "v" and not op[2] and op[1] not in self.call_mixed
               and (self.fn.vars[op[1]].kind == "temp"
                    or (st.vals.get(op[1]) is not None and st.vals[op[1]].own == "L"))
               and (self.call_lent_only.get(op[1]) or op[1] in self.bind_lent)):
            op = (self.call_lent if self.call_lent_only.get(op[1]) else self.bind_lent)[op[1]][0]
            if op == ("v", vid, ()):
                return True
        return False

    def carry_bind_lent(self, vid, rv):
        """`: K k ( g x )`: a binding never given another value, of a call
        that lends `x` back whole and nothing else, is handed back as the
        call is (`^ k` as `^ ( g x )`: nurlc's __bind_hand, AGORA-995) - on
        the runs it lent, where the call answers per call."""
        if (rv is None or rv[0] != "use" or rv[1][0] != "v" or rv[1][2]
                or self.fn.vars[vid].kind != "local" or self.fn.vars[vid].mut):
            return
        src = rv[1][1]
        if self.call_lent_only.get(src):
            self.bind_lent[vid] = list(self.call_lent[src])
            if src in self.call_mixed:
                self.call_mixed.add(vid)

    def share_handle_at(self, place):
        """Is the value at `place` a library handle whose copy is a share
        of one object (nurlc's `h`: a PNCounter, a Shared)?"""
        ty = self.ty_of_place(place)
        return ty is not None and ty[0] == "named" and ty[1] in getattr(self.prog, "share_handles", ())

    def option_payload_field(self, st, av):
        """Is `av` a field viewer of a field of a payload of an option a local
        owns (`: ( Vec u ) pl . f payload`, f an arm's payload)?"""
        def one(a):
            if (len(a[1]) >= 2 and a[1][0].startswith("#") and self.fn.vars[a[0]].kind == "local"
                    and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                    and (self.fn.vars[a[0]].ty or ("?",))[0] in ("opt", "res")):
                return True
            # (…or a field of the arm's payload binding itself)
            return (a[1] and a[0] in self.payload_bound
                    and self.own_payload(st, st.vals.get(a[0])))
        return av is not None and av.own == "L" and not av.call and bool(av.alias) and all(one(a) for a in av.alias)

    def field_viewer(self, st, vid):
        """Is `vid` a binding read out of a field (`: Q e . r q`): a local,
        not a cursor, lent - not by a call - by field paths only?"""
        v = self.fn.vars.get(vid)
        av = st.vals.get(vid)
        return (v is not None and v.kind == "local" and not v.mut and av is not None and av.own == "L"
                and not av.call and bool(av.alias)
                and all(a[1] and all(not e.startswith(("#", "*", "^")) for e in a[1]) for a in av.alias))

    def clo_has_env(self, st, rv):
        """Does the closure value `rv` stored into a field own an environment
        there?  A literal does when it captured anything (a `^k` capture
        among what it holds); any other closure value may (agora #851)."""
        if rv[0] != "use" or rv[1][0] != "v" or rv[1][2]:
            return True
        src = rv[1][1]
        if self.fn.vars[src].kind != "temp":
            return True
        caps = self.closure_lit_caps().get(src)
        # (a temporary bound to anything but a closure literal may own one)
        return caps is None or caps > 0

    def closure_lit_caps(self):
        """The temporaries this function binds to a closure literal, each
        with how many values it captures, scalars included: every capture
        has a place in the environment (agora #851)."""
        if getattr(self, "_clo_caps", None) is None:
            found = {}

            def walk(x):
                if isinstance(x, tuple):
                    if (len(x) >= 3 and x[0] == "let" and isinstance(x[2], tuple)
                            and x[2] and x[2][0] == "closure"):
                        found[x[1]] = len(x[2][2])
                    for y in x:
                        walk(y)
                elif isinstance(x, list):
                    for y in x:
                        walk(y)
            walk(self.fn.body)
            self._clo_caps = found
        return self._clo_caps

    def borrowed_copy(self, vid):
        """Is `vid` a copy of a value this frame only borrows: a by-value
        (`in`) parameter (not a destructor's receiver), a `~` loop's
        element, a closure body's by-value capture or parameter, a program
        enum's `??` payload, lent to the arm?"""
        if vid in self.fe_vars:
            return True
        if vid in self.enum_lent:
            # (…a `??` arm's payload a program enum binding lends it: the
            # store lands in the arm's copy, agora #883)
            return True
        if vid not in self.pidx:
            return False
        i = self.pidx[vid]
        if i < self.ncap:
            return not getattr(self.fn.vars[vid], "byref", False)
        return self.fn.modes[i] == "in" and not self.fn.name.startswith("drop__")

    def defer_reads_of(self, d):
        if d not in self.defer_vars:
            found = set()

            def walk(x):
                if isinstance(x, tuple) and len(x) == 3 and x[0] == "v" and isinstance(x[1], int):
                    found.add(x[1])
                elif isinstance(x, (tuple, list)):
                    for y in x:
                        walk(y)
            walk(self.defer_bodies[d])
            self.defer_vars[d] = found
        return self.defer_vars[d]

    # -- rvalues ---------------------------------------------------------------
    def rvalue(self, st, rv, line, dest_depth, dest_ty, what, copy_ok=False, lend_owner=lambda vid: False,
               dest_vid=None, named=False, keep_lend=False, cursor=False):
        k = rv[0]
        if k == "use":
            return self.transfer(st, rv[1], line, ("use", id(rv)), dest_depth, dest_ty, what, copy_ok=copy_ok,
                                 lend_owner=lend_owner, dest_vid=dest_vid, named=named, keep_lend=keep_lend,
                                 cursor=cursor)
        if k == "call":
            av = self.apply_call(st, rv, line, dest_vid)
            if av.own == "L" and dest_ty is not None and dest_ty[0] == "closure":
                # a closure a call hands back is its caller's own copy: it
                # holds what the lent one holds, and is no borrow of where
                # that one sat (MEMORY.md §7.5)
                av = AV("O", (), (), av.held)
            if av.own == "L" and self.local_depth(AV("L", av.loans, av.alias)) > dest_depth:
                if copy_ok and dest_ty is not None and self.T.copyable(dest_ty) and not self.T.is_scalar(dest_ty):
                    return AV("O")
                if cursor and named and dest_vid is not None:
                    # (a `: ~` cursor re-pointed at the lend borrows it: its
                    # use after that ended is the error - transfer's rule)
                    return av
                self.err(line, f"{what}: a view of a value released before its holder escapes")
            return av
        if k == "agg":
            _, ty, variant, ops, site = rv
            if dest_vid is not None:
                self.temp_none[dest_vid] = variant == "F" and ty is not None and ty[0] == "opt"
                # (what this literal names is this evaluation's: a loop's
                # second round does not find its first round's parameters,
                # which would read as named twice - review of github#2280)
                for tbl in (self.lit_params, self.lit_twice, self.lit_mixed, self.lit_nocopy):
                    tbl.pop(dest_vid, None)
                self.lit_boxed.discard(dest_vid)
                self.lit_beside.discard(dest_vid)
            names = self.agg_paths(ty, variant, len(ops))
            held = set()
            lent = {}
            nc_loans, nc_alias = set(), set()
            uncopy_lent = owned_fresh = False
            for i, op in enumerate(ops):
                fty = self.ty_of_field(ty, variant, i)
                op = self.named_param(st, op, fty)
                fp = (names[i],)
                cur = st.vals.get(op[1]) if op[0] == "v" and not op[2] else None
                if (cur is not None and cur.own == "O" and self.fn.vars[op[1]].kind == "temp"
                        and fty is not None and fty[0] not in VIEW_TYPES
                        # (a closure's own is its environment, AGORA-1958)
                        and (self.T.owning(fty) or fty[0] == "closure" and self.clo_has_env(st, ("use", op)))
                        # (a literal nested in this one that lends the
                        # parameters it names whole is no value of its own;
                        # nor is an option's `F`, which holds nothing)
                        and not self.temp_none.get(op[1])
                        and not (op[1] in self.lit_params and not self.lit_mixed.get(op[1]))):
                    owned_fresh = True
                if (is_slc(ty) and cur is not None and cur.own in ("O", "P")
                        and self.fn.vars[op[1]].kind != "temp" and fty is not None and fty[0] not in VIEW_TYPES
                        and fty[0] != "closure" and self.T.owning(fty)):
                    # a slice literal owns its elements: one that names a
                    # binding or a parameter is given a copy of it, and the
                    # binding keeps its value (MEMORY.md §7.6, agora #485)
                    self.read(st, op, line, (site, i), f"element {i + 1}")
                    if not self.T.copyable(fty):
                        self.err(line, f"element {i + 1}: a borrowed value would have to be copied here, "
                                       f"and it cannot be copied")
                    held |= hroot(cur.held, fp)
                    continue
                # (…a `sink` parameter is the function's own as a local is:
                # codegen moves it into the literal only where the literal is
                # taken, as it does a local - AGORA-869)
                own_sink = (cur is not None and cur.own == "P" and self.fn.vars[op[1]].kind == "param"
                            and op[1] in self.pidx and self.fn.modes[self.pidx[op[1]]] == "sink")
                if (dest_vid is not None and self.fn.vars[dest_vid].kind == "temp" and cur is not None
                        and ((cur.own == "O" and self.fn.vars[op[1]].kind == "local") or own_sink)
                        and fty is not None and fty[0] not in VIEW_TYPES and fty[0] != "closure"):
                    # (a closure binding is copied into the literal: below)
                    # a literal that is a statement's temporary shows its
                    # consumer the bindings it names: they move into it only
                    # where the literal itself is taken (stored, handed to a
                    # consumer, handed back) - a callee that borrows it
                    # leaves them their owners' (MEMORY.md §7.6, h693)
                    av = self.read(st, op, line, (site, i), f"field {i + 1}")
                    held.add((fp, self.loan(st, (site, i, "lit"), (op[1], ()), "handle")))
                    held |= hroot(av.held, fp)
                    lent[names[i]] = op[1]
                    continue
                if cur is not None:
                    self.fresh_string_kept(st, op, cur, line, "a field")
                if dest_vid is not None and self.fn.vars[dest_vid].kind == "temp" and cur is not None:
                    wrapper = ty is not None and ty[0] in ("opt", "res")
                    up = self.lit_params_up(op[1], wrapper)
                    # (…an option or a result too, where nothing could be copied:
                    # AGORA-1720)
                    if ((not wrapper or fty is not None and not self.T.copyable(fty)) and cur.own == "P" and self.fn.modes[self.pidx[op[1]]] == "in"
                            and fty is not None and fty[0] not in VIEW_TYPES and fty[0] != "closure"
                            and self.T.owning(fty)
                            # (…not a struct a returned enum literal holds in
                            # a box: codegen copied it in, and says so by not
                            # marking the literal a lend; AGORA-1577)
                            # (…a handle sits in the enum's slot itself, and is
                            # treated as a struct's field; AGORA-1707)
                            and not (variant is not None and dest_vid in self.ret_aggs and self.T.copyable(fty)
                                     and not self.in_slot(fty) and not getattr(self.fn.vars[dest_vid], "agglend", False))
                            # (…nor in one that only may have a value of its
                            # own beside it: copied, not taken over)
                            and not (getattr(self.fn.vars[dest_vid], "aggpcopy", False) and self.T.copyable(fty))):
                        # a parameter named whole in a struct literal or as
                        # a variant's payload: handed back as it is, the
                        # literal keeps the caller's argument (below, `ret`)
                        if op[1] in self.lit_params.get(dest_vid, ()):
                            self.lit_twice.setdefault(dest_vid, set()).add(op[1])
                            self.lit_twice_nocopy(dest_vid, {op[1]}, line)
                        self.lit_params.setdefault(dest_vid, set()).add(op[1])
                    elif (up and (wrapper or variant is None or dest_vid not in self.ret_aggs
                                  or self.in_slot(fty) or fty is not None and not self.T.copyable(fty)
                               or getattr(self.fn.vars[dest_vid], "agglend", False))):
                        # (…or as the payload of an option or a result, or in
                        # a literal nested in this one that lends them - each
                        # name counted, a nested literal's twice included)
                        mine = self.lit_params.setdefault(dest_vid, set())
                        tw = (mine & up) | self.lit_twice.get(op[1], set())
                        if tw:
                            self.lit_twice.setdefault(dest_vid, set()).update(tw)
                        if self.lit_mixed.get(op[1]):
                            self.lit_mixed[dest_vid] = True
                            self.lit_twice_nocopy(dest_vid, mine & up, line)
                        mine.update(up)
                if (cur is not None and cur.own == "L" and not cur.call and self.fn.vars[op[1]].mut
                        and self.fn.vars[op[1]].kind == "local" and cur.alias and dest_vid is not None
                        and fty is not None and fty[0] not in VIEW_TYPES and fty[0] != "closure" and self.T.owning(fty)
                        # (…not what a call lent, which is copied)
                        and any(self.gives_whole(st, a)
                                and not self.gives_copy(op[1], cur, a) for a in cur.alias)
                        and all(self.gives_whole(st, a) or self.gives_payload(st, a) for a in cur.alias)
                        and self.read(st, op, line, (site, i), f"field {i + 1}") is not None
                        and self.lent_given(st, cur.alias, line, dest_vid, i) and self.take_payload(st, cur, line)):
                    # (the cursor is read first, as every value a literal
                    # takes is: a binding with a field taken out of it, or
                    # given a new one, is not whole any more)
                    # a `: ~` cursor of a binding hands on the value it
                    # copies the handle of: the binding is moved into the
                    # literal through it, and the cursor reads it there. So
                    # does one that is over a binding on some paths and over
                    # a local option's payload on others
                    # (eng_cursor_hands_on); one over a payload alone is
                    # taken below, with its views of itself
                    held |= hroot(cur.held, fp)
                    went = (dest_vid, fp)
                    st.vals[op[1]] = AV("L", {self.loan(st, (site, i, "cm"), went, "handle")}, {went}, cur.held)
                    continue
                if (dest_vid in self.ret_aggs and op[0] == "v" and op[2]
                        and all(e != "*" and not e.startswith("#") for e in op[2])
                        and self.fn.vars[op[1]].kind == "local" and st.vals.get(op[1]) is not None
                        and st.vals[op[1]].own == "O" and not st.vals[op[1]].loans
                        and fty is not None and fty[0] == "named" and fty[1] in getattr(self.prog, "zmove", ())):
                    # a field of a struct this function owns, of a type with
                    # no copy whose zero value is empty (a struct of Strings
                    # and options of `% Drop` values), named in a literal
                    # handed back: it moves out whole, zeroed in the struct,
                    # which releases the rest of itself (nurlc's `z` flag,
                    # h264). One whose zero value would still run a `% Drop`
                    # has no such move, and is lent (AGORA-865)
                    self.read(st, op, line, (site, i), f"field {i + 1}")
                    # (what it holds of its own heap blocks goes with it:
                    # held of the field it moved into - AGORA-869)
                    held |= self.reroot_part(st, hroot(hsub(st.vals[op[1]].held, tuple(op[2])), fp), op, dest_vid, fp)
                    self.effect(st, (op[1], tuple(op[2])), "take", line)
                    self.part_gone(st, (op[1], tuple(op[2])[:PATH_MAX]))
                    continue
                self.moved_from = None
                was = cur.own if cur is not None else None
                carried = None
                if (ty is not None and op[0] == "v" and not op[2]
                        and op[1] in self.lit_nocopy and self.lit_params_up(op[1], ty[0] in ("opt", "res"))
                        and dest_vid is not None and self.fn.vars[dest_vid].kind == "temp"):
                    # (a literal that keeps an `in` parameter with no copy,
                    # as the payload of an option or a result literal, or a
                    # field of a struct or a variant literal that lends it on
                    # - `^ @ KK { @ K { p } }`: good to hand back as it is,
                    # as the literal was; anything else that takes the outer
                    # literal still meets its lit_nocopy)
                    carried = self.lit_nocopy.pop(op[1])
                # (…and a literal nested in one handed back, which codegen kept as
                # the lend it is, AGORA-1577)
                nested = (dest_vid in self.ret_aggs and op[0] == "v" and not op[2] and op[1] in self.lit_lendcopy
                          and getattr(self.fn.vars[dest_vid], "agglend", False))
                av = self.transfer(st, op, line, (site, i), dest_depth, fty, f"field {i + 1}", stored=True,
                                   dest_vid=dest_vid if nested else None)
                if carried is not None:
                    self.lit_nocopy[dest_vid] = carried
                    if op[1] in self.lit_boxed:
                        self.lit_boxed.add(dest_vid)
                    if op[1] in self.lit_beside:
                        self.lit_beside.add(dest_vid)
                if dest_vid is not None:
                    av = self.reroot(st, av, dest_vid, (names[i],))
                    if op[0] == "v" and op[2] and dest_vid in self.ret_aggs and self.ret_part_moves(st, op):
                        # (a part of a local named in a literal handed back
                        # moves out with it: what it holds of its own heap
                        # blocks is held of the field it went to - AGORA-869)
                        av = AV(av.own, av.loans, av.alias, self.reroot_part(st, av.held, op, dest_vid, (names[i],)), av.call)
                    if was == "O" and st.vals[op[1]].own == "M":
                        # (a binding moved into the literal: a view of its
                        # buffer is a view of the field's from here on - and
                        # a call's result that a view followed into it,
                        # call_mo_fix)
                        held = self.rehome_views(st, op[1], (dest_vid, (names[i],)), held)
                if av.own == "L":
                    if (fty is not None and self.T.owning(fty) and fty[0] not in VIEW_TYPES and not av.call
                            and av.alias and op[0] == "v" and not op[2]
                            # (one read by its number is copied: num_name)
                            and not (self.T.copyable(fty) and self.num_name(op[1]))
                            and all(a[1] and all(e.startswith("#") for e in a[1])
                                    and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                                    and self.fn.vars[a[0]].kind == "local" for a in av.alias)
                            and self.take_payload(st, av, line)):
                        # a `??` payload of a local option, read in place -
                        # by its own name or a `: ~` cursor of it - named in
                        # a literal: codegen hands the option's payload over,
                        # and the option with it, not a copy (`?? o { T x →
                        # { : ~ cur x  @ H { cur 0 } } }`; MEMORY.md §7.6,
                        # agora #840)
                        # (its views of itself move with it: held_of_own)
                        held |= (hroot(self.held_of_own(st, av, dest_vid, fp), fp) if dest_vid is not None
                                 else hroot(av.held, fp))
                        continue
                    if (fty is not None and self.T.owning(fty) and fty[0] not in VIEW_TYPES
                            and not self.T.copyable(fty)):
                        dv = self.fn.vars[dest_vid] if dest_vid is not None else None
                        # (a statement's temporary, or the unnamed binding a
                        # `\` try hands its failure on in)
                        # (…or codegen says it kept the field as a lend: a
                        # second name of a parameter, `: ?H b p  @ B { b 1 }`)
                        # (…or an element of a container a closure captured: the
                        # closure's environment keeps the container as it is)
                        if (getattr(dv, "agglend", False)
                                or (op[0] == "v" and not op[2] and op[1] in self.slot_vars and not av.call
                                    and dest_vid is not None and dest_vid not in self.ret_aggs
                                    and any(0 <= self.pidx.get(a[0], -1) < self.ncap for a in av.alias))
                                or dv is not None and (dv.kind == "temp" or dv.name.startswith("%t")) and not av.call
                                and av.alias and (all(a[0] in self.pidx and a[1] for a in av.alias)
                                                  or (op[0] == "v" and not op[2] and (
                                                      op[1] in self.lit_params.get(dest_vid, ())
                                                      or self.lit_params_up(op[1], ty is not None and ty[0] in ("opt", "res")))))):
                            keeps = (op[0] == "v" and not op[2]
                                     and (op[1] in self.lit_params.get(dest_vid, ()) or self.lit_params_up(op[1], False)))
                            # (…and says that it does, `aggcopy`: a name of the
                            # parameter that code generation does not follow left
                            # the box with no owner, AGORA-2005)
                            if (variant is not None and ty[0] == "named" and dest_vid in self.ret_aggs and not self.in_slot(fty)
                                    and (not (getattr(dv, "aggcopy", False) or self.lit_mixed.get(op[1])) if keeps
                                         else getattr(dv, "agglend", False) or all(a[0] in self.pidx and a[1] for a in av.alias))):
                                # the box a variant keeps the payload in is a value
                                # of the literal's own, so the payload is no lend;
                                # a parameter named whole is taken over beside it
                                # (AGORA-1805)
                                self.err(line, f"payload {i + 1}: the variant keeps it in a block of its own, and a "
                                               f"borrowed value would have to be copied into that, which it cannot be")
                            # a part of a parameter, read in place: the
                            # literal is a lend of the caller's value, good
                            # to hand back as it is and nothing else
                            # (MEMORY.md §7.6, agora #200)
                            # (…or an `in` parameter named whole: handed
                            # back as it is, the literal keeps the caller's
                            # argument - `ret`)
                            nc_loans |= av.loans
                            nc_alias |= av.alias
                            self.lit_nocopy[dest_vid] = i + 1
                            if (variant is not None and ty[0] == "named" and not self.in_slot(fty)
                                    and not all(a[0] in self.pidx and a[1] for a in av.alias)):
                                self.lit_boxed.add(dest_vid)
                            # (a PART of a parameter: one named whole is the
                            # caller's argument, moved into the result, h207)
                            # (…or a `: ~` name of one, `: ~ H m p  ^ @ B { m ( mk ) }`:
                            # it is lent, whatever the literal does, AGORA-2005)
                            uncopy_lent = (uncopy_lent or all(a[0] in self.pidx and a[1] for a in av.alias)
                                           or getattr(dv, "agglend", False) and not keeps)
                        elif (dest_vid in self.ret_aggs and op[0] == "v" and not op[2] and self.own_payload(st, av)
                              and self.take_payload(st, av, line)):
                            # the payload of an option or a result a local of
                            # this function owns, named in a literal handed
                            # back: it goes over with its option, which is
                            # not read after (h264's move for a payload)
                            held |= hroot(av.held, fp)
                            continue
                        elif (not av.call and av.alias and op[0] == "v" and not op[2] and op[1] in self.slot_vars
                              and all(st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O" for a in av.alias)
                              and self.take_payload(st, av, line)):
                            # the payload of a library getter's option over
                            # one of this frame's containers: a slot, which
                            # is emptied, and the literal owns what was in
                            # it (MEMORY.md §7.6)
                            held |= hroot(av.held, fp)
                            continue
                        else:
                            self.err(line, f"field {i + 1}: a borrowed value would have to be copied here, "
                                           f"and it cannot be copied")
                    if fty is not None and self.T.owning(fty) and fty[0] not in VIEW_TYPES and self.T.copyable(fty):
                        dv = self.fn.vars[dest_vid] if dest_vid is not None else None
                        if (dv is not None
                                and ((dv.kind == "temp" or dv.name.startswith("%t")) and not av.call and not getattr(dv, "aggcopy", False)
                                     and av.alias and all(a[0] in self.pidx and a[1] for a in av.alias)
                                     # (…not, in a literal handed back, one
                                     # codegen copied in: it says where it did not)
                                     and dest_vid not in self.ret_aggs
                                     # (…or a returned literal codegen built without
                                     # copying the field it was given lent:
                                     # CORE_VF_AGGLEND, agora #907)
                                     or getattr(dv, "agglend", False))):
                            # a part of a parameter, read in place: handed
                            # back as it is, the literal is a lend of the
                            # caller's value (no copy is made); taken by
                            # anything else, it is copied there
                            nc_loans |= av.loans
                            nc_alias |= av.alias
                            self.lit_lendcopy.add(dest_vid)
                        # a lend stored into an owning field is copied: the
                        # copy holds the views the value holds (§2.13) -
                        # those into a shared payload, of the copy's own share
                        ch = av.held
                        if dest_vid is not None and op[0] == "v" and av.held:
                            ch = self.reroot_shared(st, av.held, op, dest_vid, fp)
                        held |= hroot(ch, fp)
                        continue
                    held |= hfrom(av.loans, fp)
                held |= hroot(self.closure_owned(av.held), fp)
            if lent:
                self.agg_lends[dest_vid] = lent
            # (…and a `sink` parameter named whole: the function's own, it
            # moves in, a value of its own beside the `in` ones - nurlc's
            # gen_agg_lit, AGORA-995)
            sunk_in = any(op[0] == "v" and not op[2] and op[1] in self.pidx
                          and self.fn.modes[self.pidx[op[1]]] == "sink"
                          and (self.ty_of_field(ty, variant, i) or ("?",))[0] not in VIEW_TYPES
                          for i, op in enumerate(ops))
            # (…as does a copy codegen made of a field it was given lent, AGORA-1577)
            copied_in = dest_vid in self.ret_aggs and getattr(self.fn.vars[dest_vid], "aggcopy", False)
            if dest_vid is not None and (owned_fresh or lent or sunk_in or copied_in):
                # a value of its own beside the parameters it names whole: a
                # struct is dropped whole, so handed back it takes them over
                # (`ret`)
                self.lit_mixed[dest_vid] = True
            if uncopy_lent and (owned_fresh or lent):
                # a field of its own beside a part of a parameter it only
                # borrows, which cannot be copied: lent whole, the literal's
                # own field is released by no one; owned whole, the borrowed
                # one is released twice (agora #635)
                self.err(line, "a literal holds a value of its own beside one it only borrows, which cannot be copied")
            if dest_vid is not None and dest_vid in self.lit_nocopy and (owned_fresh or lent or sunk_in):
                self.lit_beside.add(dest_vid)
            if nc_loans:
                return AV("L", nc_loans, nc_alias, held)
            return AV("O", (), (), held)
        if k == "closure":
            return self.make_closure(st, rv, line)
        if k == "callind":
            av = self.call_closure(st, rv, line, dest_ty)
            if dest_ty is not None and self.T.is_scalar(dest_ty):
                return NONE
            if av.own == "L" and dest_ty is not None and dest_ty[0] == "closure":
                # (a closure a closure's call hands back is its caller's own
                # copy too, as a named call's: it holds what the lent one
                # holds, and is no borrow of where that one sat - §7.5)
                av = AV("O", (), (), av.held)
            return av
        if k == "scalar":
            for i, op in enumerate(rv[1]):
                self.read(st, op, line, ("sc", id(rv), i))
            return NONE
        if k == "payload":
            _, op, variant, idx = rv
            av = self.read(st, op, line, ("pl", id(rv)), "matched value")
            if av.own == "N":
                return NONE
            if dest_ty is not None and self.T.is_scalar(dest_ty):
                # (a number: a copy, nothing to follow)
                return NONE
            tag = f"#{variant}{idx}"
            sub = hsub(av.held, (tag,))
            pty = self.ty_of_field(self.fn.vars[op[1]].ty if op[0] == "v" and not op[2] else None, variant, idx)
            mty = self.fn.vars[op[1]].ty if op[0] == "v" else None
            own_dtor = (mty is not None and mty[0] == "named"
                        and ("drop__" + mty[1]) in getattr(self.prog, "fn_flags", ()))
            # (…nor of what a `?` or a `??` picked where an arm names a binding:
            # that one keeps it, and a payload with no copy is a lend of it,
            # not to be taken - which binding it is part of, no flag says)
            picks = set()
            if (op[0] == "v" and not op[2] and pty is not None and pty[0] != "slice" and self.T.owning(pty)
                    and not self.T.copyable(pty)):
                picks = self.picks(st, op[1], av)
            if (not picks and op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "temp" and av.own == "O"
                    and not own_dtor):
                # (…not of one with a destructor of its own: it runs on the
                # whole value, payloads and all - a payload is a lend of it,
                # agora #641)
                # (…and a view in it is a copy of the view: of a call that lent
                # nothing and holds nothing there, it views nothing of this
                # frame, `?? ( parse x ) { … F e → ^ @ !i s { F e } }`. A slice
                # owns its buffer there.)
                if (pty is not None and pty[0] in VIEW_TYPES and pty[0] != "slice" and not av.loans
                        and self.view_value(sub).own != "L"):
                    return NONE
                if dest_vid is not None:
                    sub = self.rebase_self(st, sub, op[1], tag, dest_vid)
                # (…of a call's temporary that is its own on some calls and a
                # lend on the others: the payload is that lend there, #679 -
                # a second name of the payload of what the call lent, so what
                # is done through it is done there too)
                tv = st.vals.get(op[1])
                palias = frozenset(q if self.pay_wrapped(q, pty, op) else (q[0], (q[1] + (tag,))[:PATH_MAX])
                                   for q in (tv.alias if tv is not None else ()))
                # (…and one with no copy is what a call lends on some runs, as
                # its option is: only its owner's to give away there,
                # agora #1832)
                some = (pty is not None and pty[0] not in VIEW_TYPES and self.T.owns_handle(pty)
                        and not self.T.copyable(pty) and any(
                            l in self.loans and self.loans[l][1] == "handle" and (
                                av.call or op[1] in self.call_binds
                                or (isinstance(l[0], tuple) and len(l[0]) == 3 and l[0][1] == "l"))
                            for l in av.loans))
                return self.lent_part(AV("O", av.loans, palias, sub, some or av.call and bool(av.loans)))
            if pty is not None and not self.T.owning(pty) and not self.T.view_capable(pty):
                # (a payload with no room for a view or a handle - an error
                # code and an offset - borrows nothing, whatever its option
                # lends: a copy of its words)
                return NONE
            if pty is not None and pty[0] in VIEW_TYPES:
                v = self.view_value(sub)
                # (…the view inside a parameter - the slice an `in` option of
                # a slice carries - is one the caller lent, as the parameter
                # itself would be: what is done through it is done to the
                # caller's argument, AGORA-877)
                cur = st.vals.get(op[1]) if op[0] == "v" else None
                if (cur is not None and cur.own == "P" and op[1] in self.pidx
                        and self.fn.modes[self.pidx[op[1]]] != "sink"):
                    vp = (op[1], (tuple(op[2]) + (tag,))[:PATH_MAX])
                    vl = {self.loan(st, ("pl", id(rv), vp), (op[1], tuple(op[2]) + (tag,)), "view")}
                    return AV("L", vl | (v.loans if v.own == "L" else set()), {vp}, frozenset())
                if v.own == "L":
                    v = self.view_through(v, sub, pty, av.alias, (tag,))
                    return AV("L", v.loans | av.loans, v.alias, frozenset())
                return NONE
            loans, alias = set(av.loans), set()
            for a in picks or av.alias:
                wrapped = self.pay_wrapped(a, pty, op)
                pl = a if wrapped else (a[0], (a[1] + (tag,))[:PATH_MAX])
                if wrapped:
                    # (…and what the element holds is what the payload
                    # holds: the lend put it at the option's own root - a
                    # closure read out of a Vec of closures, agora #736)
                    sub = sub | {(hp, l) for hp, l in av.held if not (hp and hp[0].startswith("#"))}
                alias.add(pl)
                loans.add(self.loan_al(st, ("pl", id(rv), pl), av, a, () if wrapped else (tag,), "handle"))
            # (the payload of what a function of the program lent is that
            # call's lend still: not a slot a consumer may empty, as the
            # payload of a library getter's option is)
            lent_by_fn = (av.call and op[0] == "v" and not op[2] and self.fn.vars[op[1]].kind == "temp"
                          and self.call_by_fn.get(op[1], False))
            # (…nor is the payload of what a shared handle lends: every
            # share reaches it, agora #463)
            shared = av.call and any(self.shared_tails(a) for a in alias)
            if (dest_vid is not None and av.call and not lent_by_fn and not shared and op[0] == "v" and not op[2]
                    and self.fn.vars[op[1]].kind == "temp" and alias and all("*" in a[1] for a in alias)):
                self.slot_vars.add(dest_vid)
            return AV("L", loans, set() if picks else alias, sub, lent_by_fn or shared)
        raise CheckError(f"rvalue {k}")

    def pay_wrapped(self, a, pty, op):
        """Is `a`, a place the matched value `op` lends, the payload itself?
        An option a callee made around a lend of an element - `vec_get` - is
        no place of its own: its payload is the element. So is one around a
        lend of a place whose type is the payload's `pty` - an enum of the
        program's too: `json_get` lends `?Json` around an element `Json`
        (nurlc's pay_wrapped)."""
        aty = self.ty_of_place(a)
        if aty is None:
            return False
        if aty[0] not in ("opt", "res") and not (aty[0] == "named" and aty[1] in self.prog.enums):
            return True
        return pty is not None and aty == pty and aty != self.fn.vars[op[1]].ty

    def agg_paths(self, ty, variant, n):
        if variant is not None:
            return [f"#{variant}{i}" for i in range(n)]
        if ty and ty[0] == "named" and ty[1] in self.prog.structs:
            fs = self.prog.structs[ty[1]]
            return [fs[i][1] or str(i) for i in range(min(n, len(fs)))] + [str(i) for i in range(len(fs), n)]
        return ["*"] * n

    def in_slot(self, fty):
        """Is a payload of this type a word of the enum itself, a handle that is
        one pointer (nurlc's enum_payload_storage 2), and not in a box?"""
        return fty in getattr(self.prog, "slots", ())

    def lit_params_up(self, vid, wrapper):
        """The parameters the literal `vid` names whole that the one it is nested
        in is a lend of, or takes over with it: all of them, or beside a value
        of its own those with no copy (codegen copied the others). An option
        or a result (`wrapper`) hands on the literal as it is."""
        ps = self.lit_params.get(vid, set())
        if wrapper or not self.lit_mixed.get(vid):
            return ps
        return {p for p in ps if not self.T.copyable(self.fn.vars[p].ty)}

    def lit_twice_nocopy(self, dest, params, line):
        """A literal that takes over the parameters it names whole names one of
        them in two of its fields: the value goes into one, and with no copy
        there is none for the other."""
        for p in sorted(params):
            if self.lit_mixed.get(dest) and not self.T.copyable(self.fn.vars[p].ty):
                self.err(line, f"a literal takes over '{self.fn.vars[p].name}' for one of its fields and names it in "
                               f"another: that one would have to be given a copy, and it cannot be copied")

    def ty_of_field(self, ty, variant, i):
        if ty is None:
            return None
        if variant is not None:
            vs = self.T.variants(ty)
            d = dict(vs or [])
            return d[variant][i] if variant in d and i < len(d[variant]) else None
        if ty[0] == "named" and ty[1] in self.prog.structs:
            fs = self.prog.structs[ty[1]]
            from ir import norm
            return norm(fs[i][0]) if i < len(fs) else None
        return self.T.elem(ty)

    # -- statements --------------------------------------------------------------
    def run(self, st, stmts):
        for s in stmts:
            if st.bottom:
                break
            st = self.stmt(st, s)
            self.settle(st)
        return st

    def defer_reads(self, st):
        """The variables the `;` blocks armed so far may read: the ones they
        name, and what those hold or borrow - a closure the block calls
        reads what it captured (agora #655: every one of them is kept
        until the chain has run)."""
        out = set()
        for d in st.defers:
            out |= self.defer_reads_of(d)
        work = list(out)
        while work:
            av = st.vals.get(work.pop())
            if av is None:
                continue
            for l in av.loans | hloans(av.held):
                if l in self.loans:
                    w = self.loans[l][0][0]
                    if w not in out:
                        out.add(w)
                        work.append(w)
        return out

    def boxed(self, ty):
        """The types that trait object type `ty` boxes somewhere in the program (nurlc's
        __dyn_box: every type that it may)."""
        memo = self.prog.__dict__.get("boxed_types")
        if memo is None:
            memo = self.prog.boxed_types = {}
            for fn in self.prog.fns.values():
                todo = [getattr(fn, "body", None) or ()]
                while todo:
                    x = todo.pop()
                    if isinstance(x, tuple) and len(x) > 2 and x[0] == "let" and isinstance(x[2], tuple) and x[2][:2] == ("call", "dyn"):
                        op = x[2][2][0]
                        src = self.T.at(fn.vars[op[1]].ty, tuple(op[2])) if op[0] == "v" else None
                        if src is not None and src not in memo.setdefault(fn.vars[x[1]].ty, []):
                            memo[fn.vars[x[1]].ty].append(src)
                    todo.extend(y for y in x if isinstance(y, (tuple, list)))
        return memo.get(ty, ())

    def boxed_by(self, rv):
        """The type that the trait object `rv` has in its box: of `( dyn Sh x )` that of `x`, of
        another name of one what that has.  (nurlc's __boxed_by)"""
        op = rv[2][0] if rv[:2] == ("call", "dyn") and len(rv[2]) == 1 else None
        if op is not None:
            return self.ty_of_place((op[1], tuple(op[2]))) if op[0] == "v" else None
        return self.box_ty.get(rv[1][1]) if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] else None

    def reaches_dtor(self, ty):
        """May releasing a value of type `ty` run a destructor of the program's own - its own, or
        one of a part released with it, however deep?  Asked once a type.  (nurlc's
        et_reaches_dtor)"""
        memo = self.prog.__dict__.setdefault("dtor_reach", {})
        if ty is not None and ty not in memo:
            todo, met, hit = [ty], {ty}, False
            while todo and not hit:
                u = todo.pop()
                hit = memo.get(u) or u[0] == "named" and f"drop__{u[1]}" in self.prog.fns
                for _, p in () if u in memo else self.dtor_parts(u):
                    if p is not None and p not in met and not self.T.is_scalar(p):
                        met.add(p)
                        todo.append(p)
            memo.update({ty: True} if hit else {u: False for u in met})
        return ty is not None and memo[ty]

    def dtor_parts(self, ty):
        """The parts of a value of type `ty` that are released with it, each
        with its path below the value: a struct's fields, an enum's and a
        result's payloads, an option's, a container's or a handle's element
        (an Rc released by what may be its last share)."""
        k = ty[0]
        if k == "named":
            if ty[1] in getattr(self.prog, "containers", {}):
                # (a container of the library's that is no handle, a HashMap: what it is one of)
                return [(("*",), a) for a in self.prog.containers[ty[1]] if a is not None]
            if str(ty[1]).startswith("dyn."):
                # (a trait object: one of the types that it may box)
                return [(("*",), a) for a in self.boxed(ty)]
            if ty[1] in self.prog.structs:
                from ir import norm
                return [((fname or str(i),), norm(fty0)) for i, (fty0, fname) in enumerate(self.prog.structs[ty[1]])]
            if ty[1] in getattr(self.prog, "enums", ()):
                return [((f"#{vname}{i}",), fty) for vname, ftys in (self.T.variants(ty) or ()) for i, fty in enumerate(ftys)]
            if ty[1] in getattr(self.prog, "handle_elem", {}):
                return [(("*",), self.prog.handle_elem[ty[1]])]
            return []
        if k in ("vec", "slice", "box"):
            return [(("*",), ty[1])]
        if k == "opt":
            # (its payload's place, as lowering spells it: `#T0`)
            return [(("#T0",), ty[1])]
        if k == "res":
            return [(("#T0",), ty[1]), (("#F0",), ty[2])]
        return []

    def lit_named_fields(self, st, vid):
        """The fields a literal names a binding at (its `lit` handle loan):
        still that binding's, so releasing the literal releases them
        nowhere (run_dtor)."""
        av = st.vals.get(vid)
        return {tuple(hp) for hp, ln in av.held
                if isinstance(ln, tuple) and len(ln) == 3 and isinstance(ln[0], tuple)
                and ln[0] and ln[0][-1] == "lit" and ln[2] == "handle"} if av is not None else set()

    def dtor_unw(self, st, place, ty, line):
        """A destructor of the program's (`drop__T`) that releasing the
        value of type `ty` at `place` runs - its own, a part's, or one of a
        capture a closure held there took over - and that may panic, is a
        point the frame may unwind from, as a call that may is: what the
        caller holds must be whole there and view nothing of this frame,
        where the module's panic graph says it may (agora #942). The parts
        run_dtor releases, a field a literal names included (see below)."""
        av = st.vals.get(place[0])
        # (Every closure held there, a field a literal names included: the
        # `lit` marks are a union over the paths that joined, so a field
        # one path names may be owned on another - asked of all, a refusal
        # at worst; CodeRabbit on github#2194.)
        if av is not None:
            n = len(place[1])
            for base, fname in self.closures_in(av):
                if tuple(base[:n]) != tuple(place[1]):
                    continue
                body = self.prog.fns.get(fname)
                if body is None:
                    continue
                for c in body.params[:getattr(body, "ncap", 0)]:
                    cv = body.vars.get(c)
                    if cv is not None and (getattr(cv, "taken", False) or getattr(cv, "given", False)):
                        if self.dtor_unw_ty(st, cv.ty, line, None, frozenset()):
                            return
        self.dtor_unw_ty(st, ty, line, (place, frozenset()), frozenset())

    def dtor_unw_ty(self, st, ty, line, at, seen):
        """dtor_unw's walk of a type: True once a destructor that may panic
        was asked of (one unwind point per release). `at` is the released
        place and the literal's fields, or None for a value nothing else
        names (a closure's environment)."""
        if ty is None or ty in seen or ty[0] == "closure":
            return False
        seen = seen | {ty}
        if ty[0] == "named":
            dn = f"drop__{ty[1]}"
            if dn in self.prog.fns and call_may_panic(self.prog, dn):
                self.unwind_check(st, [], line, dn, None)
                return True
        for sub, pty in self.dtor_parts(ty):
            sat = None
            if at is not None:
                p2 = tuple((at[0][1] + sub)[:PATH_MAX])
                if p2 in at[1]:
                    continue
                sat = ((at[0][0], p2), at[1])
            if self.dtor_unw_ty(st, pty, line, sat, seen):
                return True
        return False

    def run_dtor(self, st, place, ty, line):
        """A value of type `ty` at `place` is released: each `% Drop` of the
        program's own it holds runs, the value's own first (`drop__T`, a
        function of the program's whose summary says what it changes of its
        parameter, and inside which shared payloads), then its parts'. A
        type already being walked (a recursive one) is not walked again:
        its parts' destructors were reached on the way in. Released with no
        effect of its own, a `% Drop` that cleared a shared Rc payload left
        another handle's view of it live (agora #766, #918, #919; nurlc's
        `+d=` / `+dk=` notes, __bck_udrop_*)."""
        self.dtor_unw(st, place, ty, line)
        if not getattr(self.prog, "udrop", ()):
            return
        # (a closure released with the value releases its environment: each value the
        # environment took over runs its `% Drop` - a capture's place is the environment's
        # own, so only what the destructor changes inside shared payloads reaches anything
        # else; agora #919. Every closure held at or under `place`, whatever the value's type
        # says: one in a struct's field is released with the struct.)
        av = st.vals.get(place[0])
        # (What the value holds of what a parameter came with is the caller's to say, and
        # goes where nothing else here has it: a closure's environment goes with the last
        # that holds the closure. A maker that hands back `\\ → { ( b ) }` lets go of `b`, and
        # the one it made has it.)
        for k, of in sorted(self.released_from_caller(hsub(av.held, place[1]), ty)) if av is not None else ():
            # (…but one that moved there, or was stored, on some ways only is released here on
            # the others)
            some = av.own == "X" or ("loose", k, None) in st.dead
            if of_ret(of):
                # (…what a closure of it handed back is this function's own, and goes with this)
                self.s_releases.add((k, of))
                continue
            # (each part by itself: of two closures in a struct one may stay)
            parts = self.clo_places(self.fn.vars[self.fn.params[k]].ty)
            for part in parts:
                if (prefix(of, part) or prefix(part, of)) and (some or not self.held_beside(st, place[0], k, part, len(parts) == 1)):
                    self.s_releases.add((k, () if len(parts) == 1 else part))
        self.release_all(st, place, ty, line, False)

    def closures_release(self, st, place, line):
        """Of the value at `place` only the closures are released, wherever in it they are: of
        an argument that the callee releases, where what its type says is the callee's to
        say."""
        ty, av = self.ty_of_place((place[0], tuple(place[1]))), st.vals.get(place[0])
        if av is not None:
            self.s_releases |= self.released_from_caller(hsub(av.held, tuple(place[1])), ty)
        self.release_all(st, place, ty, line, True)

    def release_all(self, st, place, ty, line, only):
        av = st.vals.get(place[0])
        clos = self.closures_in(av) if av is not None else []
        runs = [b for b, f in clos if any(self.T.has_udrop(c) for c in self.own_captures(f).values())]
        if only and not runs:
            return
        # (Closures that are not at their own places, ep_fold, or are in a value whose type
        # does not say where: the order among them is not known. Released twice, each comes
        # after each other one. Where one destructor ran, there is no other.)
        every = only and ty is None
        for _ in range(2):
            how = (clos, runs, set(), ran := [], {}, only)
            if every:
                self.release_every(st, place, line, how)
            else:
                self.release(st, place, ty, line, how)
            if len(ran) < 2 or not (every or any(not b[-1].startswith(AT) or "*" in b for b in runs)):
                break

    def released_from_caller(self, held, ty):
        """The parameters, and the part of each, (): all, whose closures the release of a value of
        type `ty` that holds `held` may release.  Not what a closure in it was only lent, its
        handle beside it: the environment releases nothing of that.  (nurlc's
        __released_from_caller)"""
        return self.released_held(held) if held and self.reaches_clo(ty) else set()

    def released_held(self, held):
        # (`heldin` is what the captures of its closures view: what those hand back is RET's)
        # (A closure that another captured is not lent to it: the environment has a copy, and what has
        # no copy went along, MEMORY.md §7.5.)
        lent = [hp for hp, l in held if l in self.loans and self.loans[l][1] == "handle"
                and hp and hp[-1].startswith("^") and hp[-1] not in CLO_BODY
                and (self.ty_of_place(self.loans[l][0]) or ("?",))[0] != "closure"]
        return {(self.pidx[v], () if q[:1] == ANY_PART else q) for hp, l in held if (v := self.came_with(l)) is not None and self.loans[l][1] == "held"
                and self.reaches_clo(self.fn.vars[v].ty) and not (clo_step(hp) >= 0 and any(prefix(p, hp) for p in lent))
                for q in [self.loans[l][0][1]]}

    def clo_places(self, ty, path=(), depth=0):
        """The parts of a value of type `ty` that may be a closure or hold some, by path: a
        container as a whole.  (nurlc's __clo_places)"""
        if not self.reaches_clo(ty):
            return []
        name = ty[1] if ty[0] == "named" else None
        split = ty[0] in ("opt", "res") or ((name in self.prog.structs or name in self.prog.enums)
                                            and name not in self.prog.handle_elem and name not in self.prog.containers)
        if not split or depth > 3:
            return [path]
        return [p for step, pty in self.dtor_parts(ty) for p in self.clo_places(pty, path + tuple(step), depth + 1)]

    def join_loose(self, a, b):
        """A parameter that the function takes over holds its closures together with whatever it
        stored them in, and its own release then lets go of none (held_beside).  Where that is
        so on one of the paths `a` and `b` only, the release after they join does on the other:
        a mark among the loans that ended says it, for the parameter, and for each variable that
        holds what it came with on one of them only.  (nurlc's __join_loose)"""
        out = set()
        for vid, k in self.pidx.items():
            if not ((self.fn.modes[k] == "sink" or vid in self.frame_drops) and self.reaches_clo(self.fn.vars[vid].ty)):
                continue
            if self.held_beside(a, vid, k, (), True) != self.held_beside(b, vid, k, (), True):
                out.add(("loose", k, None))
            for w in set(a.vals) | set(b.vals):
                if w != vid:
                    has = [any(self.came_with(l) == vid for _, l in s.vals[w].held) if w in s.vals else False for s in (a, b)]
                    if has[0] != has[1]:
                        out.add(("loose", k, w))
        return frozenset(out)

    def loose_carry(self, st, src, dst):
        """Variable `dst` is given what `src` has, or a part of it, or holds it: what that holds
        on some ways only, `dst` does.  (nurlc's __loose_carry)"""
        more = {(m, k, dst) for m, k, w in [x for x in st.dead if x[0] == "loose"] if w == src}
        if more:
            st.dead = st.dead | more

    def join_clo_own(self, st, vid):
        """A closure that a `?` or a `??` picks is a copy of the arm's, but for one that is made
        there: the join's temporary owns it, and holds what the arm's holds.  What has no copy went
        along, and goes where that does (MEMORY.md §7.5).  Nor is the value of a block, `{ a }`, a
        copy.  (nurlc's __join_clo_own)"""
        v, av = self.fn.vars[vid], st.vals.get(vid)
        if (v.kind == "temp" and v.ty is not None and v.ty[0] == "closure" and vid not in self.block_temps
                and av is not None and av.own == "L" and not av.call):
            st.vals[vid] = AV("O", (), (), av.held)

    def loose_from(self, st, rv, vid):
        """Variable `vid` is made of the operands of `rv`."""
        todo = [rv]
        while todo:
            x = todo.pop()
            if isinstance(x, tuple) and len(x) == 3 and x[0] == "v" and isinstance(x[1], int):
                self.loose_carry(st, x[1], vid)
            elif isinstance(x, (tuple, list)):
                todo.extend(x)

    def held_beside(self, st, vid, k, part, only):
        """Does anything but `vid`, or the value that is handed back, still hold the part at `part`
        of what parameter `k` came with (`only`: the one part that has closures), whatever way led
        here?  (nurlc's __held_beside)"""
        def has(held):
            for _, l in held:
                # (…and not what a closure of it handed back)
                if self.came_with(l) == self.fn.params[k] and not of_ret(self.loans[l][0][1]):
                    q = self.loans[l][0][1]
                    # (some of it, and not known which)
                    which = not q or q[0] == ANY_PART[0]
                    if only or which or prefix(q, part) or prefix(part, q):
                        return True
            return False

        def sure(v):
            return ("loose", k, v) not in st.dead
        # (…a lend has nothing of its own. Nor does the parameter hold what was copied out of
        # it: a closure's environment gives the copy the values in it that have no copy,
        # MEMORY.md §7.5, and they go with that)
        return has(self.ret_held) and sure(self.ret_var) or any(
            has(av.held) and sure(v) for v, av in st.vals.items()
            if v not in (vid, self.fn.params[k]) and av.own not in ("M", "X", "D", "L"))

    def callee_releases(self, sm, k):
        """May the callee whose summary is `sm` release the closures of its argument `k`?  What
        one that is walked says; of any other, that it takes the argument and it is nowhere
        after.  (nurlc's __callee_releases)"""
        if "releases" in sm:
            return any(x[0] == k and not of_ret(x[1]) for x in sm["releases"])
        if (k, (), "drop") in {(x[0], tuple(x[1]), x[2]) for x in sm["effects"]}:
            return True
        return (k in sm["consumes"] and k not in sm.get("handkeeps", ()) and k not in (sm.get("detaches") or ())
                and not any(x[2] == k for x in sm.get("stores", ()))
                and not any(x[1] == k for x in sm.get("rholds", ())) and not any(x[0] == k for x in sm.get("lends", ())))

    def args_released(self, st, sm, ops, avs, line, name, ncap=0):
        """The closures in the arguments of a call that its callee `sm` may release: what each
        captured goes with it, and the destructors of that run, in the call.  An argument that
        views what one of them ends may be read after.  (nurlc's __args_released)"""
        dead0 = st.dead
        gone = [k for k in range(len(avs)) if ops[k][0] == "v" and self.callee_releases(sm, k + ncap)]
        for k in gone:
            place = (ops[k][1], tuple(ops[k][2]))
            dtors = False
            if ("releases" not in sm and self.reaches_dtor(self.ty_of_place(place))
                    and not any(x[0] == k + ncap and not x[1] and x[2] == "drop" for x in sm["effects"])):
                # (…and one that is not walked does not say what the destructors do that it
                # runs: `vec_free` of a Vec of a type with a `% Drop`. Where it says that it
                # drops the argument, that was done with its effects.)
                self.run_dtor(st, place, self.ty_of_place(place), line)
                dtors = True
            # (the parts of it that it says; of one that is not walked, all)
            for part in [tuple(x[1]) for x in sm["releases"] if x[0] == k + ncap and not of_ret(x[1])] if "releases" in sm else [()]:
                at, hd = (place[0], (place[1] + part)[:PATH_MAX]), hsub(avs[k].held, part)
                if hd and not dtors:
                    self.closures_release(st, at, line)
                self.s_releases |= self.released_from_caller(hd, self.ty_of_place(at))
        if st.dead != dead0:
            for k, av in enumerate(avs):
                if k not in gone:
                    self.check_live(st, av, line, f"argument {k + 1} of {name}", held=True)

    def own_captures(self, fname):
        """The types of the captures that the environment of closure body `fname` owns, by
        their number."""
        body = self.prog.fns.get(fname)
        out = {}
        for i, c in enumerate(body.params[:getattr(body, "ncap", 0)] if body is not None else ()):
            cv = body.vars.get(c)
            if cv is not None and cv.ty is not None and (getattr(cv, "taken", False) or getattr(cv, "given", False)):
                out[i] = cv.ty
        return out

    def copied_in(self, st, v, path, fname, i):
        """The type of capture `i` of closure body `fname`, held at `path` of variable `v`, if it
        is a value with parts that the environment was given a copy of: no handle of what its
        lender still has is there.  (nurlc's __dtor_lent)"""
        fn = self.prog.fns.get(fname)
        cv = fn.vars.get(fn.params[i]) if fn is not None else None
        av = st.vals.get(v)
        if cv is None or av is None or cv.ty is None or cv.ty[0] in SCALARS or cv.ty[0] in ("closure",) + tuple(VIEW_TYPES):
            return None
        if getattr(cv, "byref", False) or getattr(cv, "flagcap", False):
            return None
        for hp, l in av.held:
            if hp == path and l in self.loans and self.loans[l][1] in ("handle", "ref"):
                own = st.vals.get(self.loans[l][0][0])
                if own is None or own.own not in ("M", "X", "D"):
                    return None
        return cv.ty

    def clo_in(self, path, base, ty):
        """Is the closure at `base` in the part at `path`, of type `ty`: there, or at a place
        around that part, for any closure there (ep_fold)?"""
        return prefix(path, base) or not base[-1].startswith(AT) and prefix(base[:-1], path) and self.reaches_clo(ty)

    def release_closures(self, st, v, path, clo, line, held):
        """The closures at `path` itself are released, and, where a closure is there (`clo`),
        those at a place around it.  One at its own place is one of the bodies that it may be
        (a join's), and what holds after is what holds after any.  The others are all there:
        gone through together, the first capture of each, then the second, every order that a
        run has is in that one.  Each is released once, whatever the ways to it."""
        clos, runs, done, ran, deep, only = held
        if not runs:
            return
        here = [b for b, _ in clos if b not in done
                and (b[:-1] == path or clo and not b[-1].startswith(AT) and prefix(b[:-1], path))]
        # (…and the elements of a container are all there)
        own = [b for b in here if b[-1].startswith(AT) and "*" not in b]
        if len(own) > 1:
            out, most = None, []
            for b in own:
                c, r = st.copy(), []
                self.release_captures(c, v, [b], line, (clos, runs, done, r, deep, only))
                out = c if out is None else join(out, c, self)
                most = max(most, r, key=len)
            st.become(out)
            ran.extend(most)
        else:
            self.release_captures(st, v, own, line, held)
        self.release_captures(st, v, [b for b in here if b not in own], line, held)

    def release_captures(self, st, v, bases, line, held):
        bases = [b for b in bases if b not in held[2]]
        held[2].update(bases)
        caps = {b: self.own_captures(b[-1][3:]) for b in bases}
        ncap = {b: getattr(self.prog.fns.get(b[-1][3:]), "ncap", 0) for b in bases}
        for i in range(max(ncap.values(), default=0)):
            for b in bases:
                p2 = b + (f"^{i}",)
                cty = caps[b].get(i)
                if cty is not None and cty[0] != "closure":
                    # (what it holds by value is its own, whatever is released around it)
                    self.release(st, (v, p2), cty, line, held[:5] + (False,))
                elif i < ncap[b] and self.copied_in(st, v, p2, b[-1][3:], i) is not None:
                    self.release(st, (v, p2), self.copied_in(st, v, p2, b[-1][3:], i), line, held[:5] + (False,))
                elif i < ncap[b]:
                    # (…and the closures that they hold, whatever takes them over: each has an
                    # environment of its own, or shares one that the last of them releases)
                    self.release_closures(st, v, p2, True, line, held)

    def release_every(self, st, place, line, held):
        """The closures in the part at `place`, or at a place around it for any there, are
        released, each that is no other's."""
        v, path = place[0], tuple(place[1])
        for b, _ in held[0]:
            at = b[:clo_step(b)]
            if prefix(path, at) or not b[-1].startswith(AT) and prefix(at, path):
                self.release_closures(st, v, at, True, line, held)

    def release(self, st, place, ty, line, held):
        """run_dtor's walk: the value's own destructor, then its parts', in their order, and
        at each place the closures that are held there. `held`: the closures of the whole
        value, the places of those that run a destructor, the closures done, the destructors
        that ran, the values done that are further in than paths are followed, and whether
        only closures are released here."""
        clos, runs, done, ran, deep, only = held
        v, path = place[0], tuple(place[1])
        under = any(self.clo_in(path, b, ty) for b in runs)
        if len(path) > 6 and ty is not None and ty[0] != "closure" and (under or self.reaches_dtor(ty)):
            # (A type that holds itself has no end.  Further in than paths are followed, what one
            # value of a type reads and changes, another that holds the same does, until something
            # has ended between the two.)
            av = st.vals.get(v)
            key = (ty, hsub(av.held, path) if av is not None else frozenset(), st.dead)
            if self.release_again(st, key, deep):
                return
            self.release_(st, place, ty, line, held, under)
            deep[key] = st.dead
            return
        self.release_(st, place, ty, line, held, under)

    @staticmethod
    def release_again(st, key, deep):
        """Was a value that did the same released before?  Then what it ended has ended here, too:
        the other may have been on another way to here, a trait object's other type.  (nurlc's
        __dtor_again)"""
        if key in deep:
            st.dead = deep[key]
            return True
        deep[key] = st.dead
        return False

    def release_(self, st, place, ty, line, held, under):
        clos, runs, done, ran, deep, only = held
        v, path = place[0], tuple(place[1])
        if under:
            self.release_closures(st, v, path, ty is not None and ty[0] == "closure", line, held)
        if ty is None or ty[0] == "closure" or not (under or self.reaches_dtor(ty)):
            return
        k = ty[0]
        inner = clo_step(path) >= 0
        if not only and k == "named" and f"drop__{ty[1]}" in self.prog.fns:
            ran.append(place)
            # (what it reads of the value must still be there: what was released before it
            # may have ended a view it holds. Of a whole binding, its release asks.)
            av = st.vals.get(v)
            reads = self.drop_reads(ty[1]) if path and av is not None else ()
            for r in sorted(reads):
                part = hsub(av.held, path if r == "*" else path + (r,))
                if not self.check_live(st, AV("N", held=part), line, f"the drop of {self.pname((v, path))}", held=True):
                    return
            sm = self.summary(f"drop__{ty[1]}")
            if sm is not None:
                # (a capture's place is the environment's own)
                for (pk, p, eff) in sm["effects"] if not inner else ():
                    if pk == 0 and eff in ("replace", "realloc", "drop", "take"):
                        self.effect(st, (v, path + tuple(p)), eff, line)
                for (rty, tail, eff) in sm.get("regions", ()):
                    self.region_effect(st, rty, tuple(tail), eff)
                # (…and what the closures do that it runs: a guard's)
                av = st.vals.get(v)
                if 0 in sm.get("invokes", ()) and av is not None:
                    hd = AV("N", held=hsub(av.held, path))
                    self.run_closures(st, hd, line, f"the drop of {self.pname((v, path))}")
                    roots = self.clo_from_caller(hd.held)
                    self.invokes_add(st, roots)
                    if getattr(self.fn, "is_closure", False) and (self.clo_from_caller(hd.held, True) or not self.closures_in(hd)):
                        self.clo_opaque_run(st, [None], [], line)
                    # (…and with what those hand back)
                    self.made_run(st, 0, sm, f"drop__{ty[1]}", (0, [("v", v, path)], [AV("N", held=hd.held)], [hd.held], [()]),
                                  "in a drop: ", line, "what a closure handed back")
        # (…but a field a literal names a binding at, its `lit` handle loan,
        # is still that binding's: a literal handed to a callee that only
        # borrows it leaves the binding the owner, and releasing the
        # literal releases the field nowhere - lit_named_fields)
        lit = self.lit_named_fields(st, v)
        # (A part handed on - `st.gone` - still runs its destructor here:
        # gone is a union at joins, so a part taken on one path only is
        # still the owner's on the other, and skipping it there would miss
        # what its `% Drop` changes. On the path that took it, the effects
        # come early: a refusal, never a missed change.)
        parts = self.dtor_parts(ty)
        box = k == "named" and str(ty[1]).startswith("dyn.")
        # (…one of the types that it may box, or the one that is known to be there)
        known = self.box_ty.get(v) if box and not path else None
        if known is not None:
            parts = [(sub, pty) for sub, pty in parts if pty == known]
        if len(parts) > 1 and box:
            # (what holds after the release of a trait object is what holds after that of any
            # type that it may box. One that holds the same as one before it, with nothing
            # ended between the two, does the same. nurlc's __dtor_boxed)
            av = st.vals.get(v)
            key = (ty, hsub(av.held, path) if av is not None else frozenset(), st.dead)
            if self.release_again(st, key, deep):
                return
            out, most = None, []
            for sub, pty in parts:
                c, r = st.copy(), []
                self.release(c, (v, tuple(path) + tuple(sub)), pty, line, (clos, runs, done, r, deep, only))
                out = c if out is None else join(out, c, self)
                most = max(most, r, key=len)
            st.become(out)
            ran.extend(most)
            deep[key] = st.dead
            return
        many = k == "vec" or k == "named" and ty[1] in getattr(self.prog, "containers", {})
        for sub, pty in parts:
            p2 = tuple(path) + tuple(sub)
            if p2[:PATH_MAX] in lit:
                continue
            dead = st.dead
            self.release(st, (v, p2), pty, line, held)
            if many and st.dead != dead:
                # (what the destructor of one element ends, that of the next may read)
                self.release(st, (v, p2), pty, line, held)
        # (…a container of the library's that is no handle, a HashMap: where in it a value is
        # its type does not say, and so all that it holds goes)
        if under and k == "named" and ty[1] in getattr(self.prog, "containers", {}):
            self.release_every(st, (v, path), line, held)

    def dtor_regions(self, st, ty, seen=frozenset()):
        """What the `% Drop`s a value of type `ty` holds change inside shared
        payloads, done: a value released where nothing else reaches it (a
        closure's environment). The same walk as run_dtor's."""
        if ty is None or ty in seen or not self.T.has_udrop(ty):
            return
        seen = seen | {ty}
        if ty[0] == "named" and f"drop__{ty[1]}" in self.prog.fns:
            sm = self.summary(f"drop__{ty[1]}")
            if sm is not None:
                for (rty, tail, eff) in sm.get("regions", ()):
                    self.region_effect(st, rty, tuple(tail), eff)
        for _sub, pty in self.dtor_parts(ty):
            self.dtor_regions(st, pty, seen)

    def cop_release(self, st, vid, line):
        """A `: ~` struct cursor given a new value, or out of scope: the
        parts it was given through itself (`st.cop`) are released with its
        copy, and what views them ends - recorded where the cursor's reads
        go, on what it is a second name of (agora field_given_through_a_
        struct_cursor_released_at_its_repoint; the walk's BCK_MAYBE_OWNED)."""
        parts = [p for v, p in st.cop if v == vid]
        if not parts:
            return
        cur = st.vals.get(vid)
        for p in sorted(parts):
            for a, ap in sorted(cur.alias if cur is not None else (), key=repr):
                self.effect(st, (a, tuple(ap) + tuple(p)), "replace", line)
            self.effect(st, (vid, tuple(p)), "replace", line)
        self.cop_home(st, frozenset(x for x in st.cop if x[0] != vid))

    def loop_leave(self, st, line):
        """A `break` or a `continue` leaves every scope opened inside its
        loop, innermost first: what each bound ends there, as at the scope's
        own end, before the path goes on."""
        for body in reversed(self.scopes[self.loop_stack[-1][2]:]):
            st = self.scope_end(st, body, line)
        return st

    def scope_end(self, st, stmts, line):
        if st.bottom:
            return st
        # (a temporary of a join's arm that the arm's value may view is
        # the enclosing statement's: released where its `drop` says)
        declared = [s[1] for s in stmts if s[0] == "let" and not self.fn.vars[s[1]].carried]
        if self.chain_scopes is not None and id(stmts) in self.chain_scopes:
            # (a `;` block's own bindings: released after the chain)
            self.chain_kept.extend(declared)
            return st
        # a binding a `;` block armed here may read is released after the
        # chain has run, at the function's exit: not where its scope ends
        # (MEMORY.md §7.2, "values registered before a defer")
        kept = self.defer_reads(st) if st.defers else ()
        for vid in reversed(declared):
            av = st.vals.get(vid)
            if av is None or vid in kept:
                continue
            if st.cop:
                self.cop_release(st, vid, line)
            self.pays_go(st, vid, line)
            if av.own in ("O", "X"):
                vty = self.fn.vars[vid].ty
                if av.held and vty is not None and vty[0] == "named" and vty[1] in getattr(self.prog, "udrop", ()):
                    # its destructor may read the views it holds: its drop
                    # is a use of what they point into (MEMORY.md §2.14) -
                    # one moved on some paths only is dropped on the others
                    # (formal's DtorSafe join rule, agora #252)
                    self.check_live(st, AV("N", held=av.held), line, f"the drop of {self.vname(vid)}", held=True)
            if av.own == "O":
                self.run_dtor(st, (vid, ()), self.fn.vars[vid].ty, line)
                self.effect(st, (vid, ()), "replace", line)
            elif av.own == "X":
                # (moved on some paths only, it is released on the others:
                # what its `% Drop` changes of a shared payload is changed)
                self.run_dtor(st, (vid, ()), self.fn.vars[vid].ty, line)
            # (the binding itself is gone: what points at it ends)
            self.effect(st, (vid, ()), "end", line)
            if av.own != "M":
                st.vals[vid] = AV("D")
        self.settle(st)
        if st.gone:
            st.gone = frozenset(g for g in st.gone if g[0] not in declared)
        return st

    @staticmethod
    def own_text(v, new):
        """A `: ~ s` born from a literal holds a copy of its text, which its
        next value or the scope's end releases, and so does such a one given
        a text that is nobody's in the frame: it owns that, and another name
        of it is a view (AGORA-1771). A slot born from a view points at what
        it is given."""
        if new.own == "N" and v.mut and v.kind == "local" and v.ty == ("s",):
            return AV("O", (), (), new.held)
        return new

    def stmt(self, st, s):
        # (a move's note of what had ended before it holds within the
        # statement that moved: only a later statement can give the moved
        # binding a new value - rehome_views)
        self.mo_pre = None
        self.take_pre = None
        self.rr_now = set()
        self.rh_now = set()
        at = self.order.get(id(s))
        if at is not None:
            self.cur_at = at
        st = self._stmt(st, s)
        if s[0] in ("let", "assign") and s[2] is not None and not st.bottom:
            self.loose_from(st, s[2], s[1] if s[0] == "let" else s[1][0])
        if s[0] == "assign" and not s[1][1] and not st.bottom:
            self.join_clo_own(st, s[1][0])
        # (a whole value handed on holds what it held)
        if ((self.rr_now or self.rh_now) and not st.bottom
                and (s[0] == "eval" or (s[0] == "let" and (s[2] is None or s[2][0] != "use"))
                     or (s[0] == "assign" and (s[1][1] or s[2] is None or s[2][0] != "use")))):
            self.moved_views_order(st)
        if at is not None and s[0] in ("let", "assign") and not st.bottom:
            # codegen links a binding to what it names where a `:` binds it
            # (by name, a call's lend, a payload) or an `=` gives it a
            # binding by name - not where an `=` gives it a call's result
            vid = s[1] if s[0] == "let" else s[1][0]
            # (…a `let` of a binding codegen linked to no owner links nothing:
            # a call's result whose callee is compiled after this function,
            # CORE_VF_UNLINKED - a later `=` by name still links it; AGORA-1005)
            byname = (not self.fn.vars[vid].unlinked) if s[0] == "let" else (
                not s[1][1] and s[2] is not None and s[2][0] == "use"
                and s[2][1][0] == "v" and (self.fn.vars[s[2][1][1]].kind != "temp"
                                           or self.fn.vars[vid].kind == "temp"
                                           or (s[2][1][1] in self.join_temps
                                               and s[2][1][1] not in self.block_temps)))
            av = st.vals.get(vid)
            if byname and av is not None:
                for a in av.alias:
                    # (a field's readers are told by the field, whichever way
                    # they came by it)
                    if (vid, a[0]) not in self.links and (
                            (a[1] and tuple(a[1]) not in (("#T0",), ("#F0",))) or self.rv_links(s[2], a[0])):
                        self.links[(vid, a[0])] = at
                # (…and to the struct cursors whose own parts it borrows)
                for a in {self.loans[x][0] for x in av.loans if st.cop and x in self.loans and self.of_own_part(st, x)
                          and self.rv_names(s[2], self.loans[x][0][0])}:
                    self.links.setdefault((vid, a[0]), at)
        return st

    def _clo_ret_lends(self, st, op):
        """Does the value of `op`, handed back by a closure body, borrow a
        parameter or capture the body does not own on some path - the place
        itself, or a loan of the value on one (a join selecting it)?"""
        def lent(v):
            k = self.pidx.get(v)
            cur = st.vals.get(v)
            return k is not None and cur is not None and cur.own == "P" and self.fn.modes[k] != "sink"
        if lent(op[1]):
            return True
        av = st.vals.get(op[1])
        if av is None:
            return False
        return any(l in self.loans and self.loans[l][1] in ("handle", "view") and lent(self.loans[l][0][0])
                   for l in av.loans)

    def kept_lend(self, st, src):
        """Does nurlc hand `src`'s value over as it is - with its owner flag,
        no copy made: a join's binding, or a call's temporary that holds a
        lend of locals only?  Then a lend of it stays the lend it is, and its
        use after what it borrows ended is the error (the engine's
        eng_kept_lend, agora #887)."""
        if src is None or src not in self.fn.vars:
            return False
        v = self.fn.vars[src]
        # (a value block's join too, of a type with no copy: no copy is made)
        jv = v.kind == "local" and (src in self.join_vars or src in self.join_bound and v.ty is not None and not self.T.copyable(v.ty))
        cl = v.kind == "temp" and src not in self.join_temps
        if not (jv or cl):
            return False
        av = st.vals.get(src)
        if av is None or (cl and not av.call):
            return False
        mine = [l for l in av.loans if l in self.loans and self.loans[l][1] != "clo"]
        for l in mine:
            pv = self.loans[l][0][0]
            if pv is None or pv not in self.fn.vars or self.fn.vars[pv].kind != "local":
                return False
        return bool(mine)

    def rv_names(self, rv, var):
        """Is `var` itself, or a part of it, what the value `rv` is read out
        of, by itself or in an arm of the block it is (a temporary linked to
        it), or handed to the call that makes it?  A part read through another
        name of a cursor is told to nobody (nurlc's __eng_rv_names)."""
        if rv is None or rv[0] not in ("use", "payload", "call"):
            return False
        if rv[0] == "call":
            return any(op[0] == "v" and op[1] == var for op in rv[2])
        op = rv[1]
        return op[0] == "v" and (op[1] == var or self.fn.vars[op[1]].kind == "temp" and self.linked(op[1], var))

    def rv_links(self, rv, var):
        """Is a value made by `rv` linked to the owner `var`: read out of it, or
        lent by a call it was handed to, by its own name or by one linked to
        it?  A call's temporary links nothing further, nor does a name `=`
        gave a call's lend (nurlc's __eng_link_rv)."""
        def named(op):
            return op[0] == "v" and (op[1] == var or self.linked(op[1], var))
        if rv is not None and rv[0] == "use":
            return named(rv[1]) and (self.fn.vars[rv[1][1]].kind != "temp" or not rv[1][2])
        if rv is not None and rv[0] == "payload":
            return named(rv[1]) and self.fn.vars[rv[1][1]].kind != "temp"
        if rv is not None and rv[0] == "call":
            return any(named(op) and self.fn.vars[op[1]].kind != "temp" for op in rv[2])
        return True

    def linked(self, vid, var):
        """Was `vid` linked to `var` by a statement before this one?  Codegen
        hands a replaced owner's old value only to the readers it linked to
        it in code generated before the replacing statement (agora #881,
        #886)."""
        at = self.links.get((vid, var))
        return at is not None and at < self.cur_at

    def _stmt(self, st, s):
        k = s[0]
        if isinstance(s[-1], int):
            self.cur_line = s[-1]
        if k == "let":
            _, vid, rv, ln = s
            v = self.fn.vars[vid]
            self.note_called(vid, rv)
            if rv is not None and v.ty is not None and v.ty[0] == "named" and str(v.ty[1]).startswith("dyn."):
                self.box_ty[vid] = None if v.mut else self.boxed_by(rv)
            if v.kind == "local" and not v.mut and rv is not None and rv[0] == "use" and rv[1][0] == "v" and rv[1][2]:
                self.read_of[vid] = (rv[1][1], tuple(rv[1][2]))
            if rv is not None and rv[0] == "payload":
                self.payload_bound.add(vid)
                # (a program enum's payload: lent to the arm, read in place,
                # the arm's a copy - MEMORY.md h231)
                # (…a binding's, a field path's, `?? . w e`, or a matched
                # temporary's: nurlc's arm works on a copy in each)
                sop = rv[1]
                if isinstance(sop, tuple) and sop[0] == "v":
                    sty = self.ty_of_place((sop[1], tuple(sop[2])))
                    if sty is not None and sty[0] == "named" and sty[1] in self.prog.enums:
                        self.enum_lent.add(vid)
                        if (self.fn.vars[sop[1]].kind == "temp" and not sop[2] and v.ty is not None
                                and self.T.owns_handle(v.ty) and not self.T.copyable(v.ty)):
                            self.tmp_pays.add(vid)
                    # (…and an option's payload, the option kept by a binding,
                    # a parameter or a field, or a temporary that holds a lend
                    # - `vec_get`'s result: the arm works on a copy too. A
                    # temporary that owns its value - a literal, a call's own
                    # result, one whose payload views an argument, one handed
                    # back whole by a forwarder - hands the payload over:
                    # nurlc's `scrut_own`. AGORA-850.)
                    elif sty is not None and sty[0] == "opt":
                        sv = self.fn.vars.get(sop[1])
                        sav = st.vals.get(sop[1])
                        if sv is not None and (sv.kind != "temp" or (sav is not None and sav.own == "L")):
                            self.enum_lent.add(vid)
            self.carry_call_lent(vid, rv)
            self.carry_bind_lent(vid, rv)
            if (rv is not None and rv[0] == "use" and rv[1][0] == "v" and rv[1][2] and v.kind == "local"
                    and not v.mut):
                # (a binding read out of a field of another: which one)
                self.view_src[vid] = rv[1][1]
            if rv is not None and v.kind == "temp":
                # (a call whose summary says its result is its own)
                self.temp_fresh[vid] = rv[0] == "call" and self.summary(rv[1])["res"] == "own" and not self.summary(rv[1])["rholds"]
            if rv is None:
                st.vals[vid] = AV("U")
            else:
                # `: ~ T c x` is a cursor: it borrows the owner x
                # (a join's temporary that selects owners on some paths and
                # owns its value on the others: what it selects is read
                # before the move takes it, for the rule below - §2.2)
                jalias = frozenset()
                if (v.kind == "local" and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                        and self.fn.vars[rv[1][1]].kind == "temp"):
                    jsrc = st.vals.get(rv[1][1])
                    if jsrc is not None and jsrc.own == "O" and jsrc.alias:
                        # (a `: ~` binding: the fields alone. A store to a
                        # field hands its readers the old value; a whole
                        # value given another ends what reads it)
                        jalias = frozenset(a for a in jsrc.alias if a[1]) if v.mut else jsrc.alias
                # (a raw text an arm's call was handed, which waits for the
                # enclosing statement's end, may view what the arm bound:
                # nothing reads it after the call, and it is no owner)
                at_depth = 99 if v.carried and v.ty == ("s",) else v.depth
                new = self.rvalue(st, rv, ln, at_depth, v.ty, v.name, dest_vid=vid,
                                  lend_owner=(lambda x: True) if v.mut or v.second else (lambda x: False))
                if rv is None or rv[0] not in ("use", "payload"):
                    new = av_held_moved(new)
                if new is not None:
                    new = AV(new.own, self.loans_into(new.loans, v.ty), new.alias, new.held, new.call)
                if jalias and new.own == "O" and not new.alias:
                    new = AV("O", new.loans, jalias, new.held, new.call)
                self.join_given(vid, rv)
                # (…a second name of such a one is copied as it is)
                if v.kind == "local" and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and rv[1][1] in self.turned:
                    self.turned.add(vid)
                else:
                    self.turned.discard(vid)
                jmixed = bool(jalias) and new.own == "O"
                if v.kind == "local" and v.ty == ("s",) and getattr(v, "cpcopy", False):
                    # a raw string binding nurlc gave a copy of its own: the
                    # raw view a value block lent out of one of its own
                    # locals (`: s e { : String x … ( string_data x ) }`,
                    # gen_let_or_struct; AGORA-953) - it owns the copy, `:` or
                    # `: ~` alike, as the engine's stmt_let has it
                    new = AV("O")
                if rv[0] == "use" and rv[1][0] == "c":
                    new = self.own_text(v, new)
                if v.mut and v.kind == "local" and v.ty == ("s",) and not self.rawown(vid):
                    self.cursor_slots.add(vid)
                if v.kind == "local" and v.ty == ("s",) and new.own != "O" and self.raw_mixed(rv):
                    # (what a call hands back as its caller's own on some
                    # calls: the binding owns it on those, as a slot given it
                    # by `=` does, and what views it ends with it, AGORA-1757)
                    new = AV("O", new.loans, frozenset(), new.held)
                if v.ty == ("s",) and self.rawown(vid):
                    # (codegen owns its string on every run: a fresh one, a
                    # copy it was given, of a literal's text too)
                    if v.mut:
                        self.own_slots.add(vid)
                    if new.own != "O":
                        new = AV("O", new.loans, new.alias, new.held, new.call)
                # (…what it selects there is a part of a value - a field, a
                # payload: the rules for a part below decide)
                jparts = any(a[1] for a in jalias)
                if (not v.mut and v.kind == "local" and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                        # (what an arm's call lent selects none: of such a
                        # join only the owners its other arms name)
                        and self.fn.vars[rv[1][1]].kind == "temp" and (not new.call or rv[1][1] in self.join_temps)
                        and new.alias and not jparts
                        and (new.own == "L" or (new.own == "O" and new.loans))
                        and v.ty is not None and v.ty[0] not in VIEW_TYPES and v.ty[0] != "closure"
                        and not self.T.is_scalar(v.ty)):
                    # a `?` / `??` (or a value block) that selects among
                    # owners moves the one it selects into the binding, on
                    # the paths that select it (MEMORY.md §2.2)
                    # - owners of this frame that live no longer than the
                    # binding: a parameter is the caller's, and a binding of
                    # an inner scope is a second name of an outer owner
                    # (…an owner of the binding's type: a value that only
                    # views an owner - a reader over a Vec's bytes - selects
                    # none)
                    roots = [st.vals.get(a[0]) for a in new.alias]
                    # (…and none where an arm reads a field: the field is its
                    # struct's, so the binding borrows whatever it is given)
                    # (…nor an element, `: ?H a . v 0  : ?H z { a }`: what it is
                    # an element of keeps it)
                    field = any(a[1] and ("*" in a[1] or not any(e.startswith("#") for e in a[1]))
                                for a in new.alias)
                    went, runs = self.taken_lends(st, new.alias), self.runs_lent(st, new.alias)
                    named = {a for a in new.alias if not new.call or (
                        self.named_directly(new, a) and (self.T.copyable(v.ty) or not self.call_lent_of(new, a[0])))}
                    # (…or, where the other arms lend the caller's values - a
                    # parameter, a part of one - the owners it selects, on
                    # their paths: the binding owns its value by a flag,
                    # MEMORY.md §7.6, agora #242)
                    owners = {a for a in named if not a[1] and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                              and self.fn.vars[a[0]].kind == "local" and self.fn.vars[a[0]].depth >= v.depth
                              and self.is_value_place(v.ty, a, True)}
                    if (not field and named == set(new.alias) and all(r is not None and r.own == "O" for r in roots)
                            and all(self.fn.vars[a[0]].depth >= v.depth for a in new.alias)
                            and all(self.is_value_place(v.ty, a, True) for a in new.alias)
                            and self.take_payload(st, new, ln, named=True, gives=False)):
                        if jmixed:
                            # (owning its value on the other paths, it moved
                            # what it selects on the paths that select it only)
                            for a in new.alias:
                                if st.vals.get(a[0]) is not None and st.vals[a[0]].own == "M":
                                    st.vals[a[0]] = AV("X")
                        new = AV("O", frozenset(went) | runs, (), new.held, bool(runs))
                    elif owners and all(self.fn.vars[a[0]].kind == "param" for a in new.alias if a not in owners):
                        lent = self.taken_lends(st, owners) | {
                            l for l in new.loans if not (l in self.loans and (self.loans[l][0][0], ()) in owners)}
                        if self.take_payload(st, AV("L", new.loans, owners, new.held), ln):
                            for a in owners:
                                st.vals[a[0]] = AV("X")
                            new = AV("O", lent, set(new.alias) - owners, new.held)
                elif (not v.mut and v.kind == "local" and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                      and self.fn.vars[rv[1][1]].kind == "temp" and new.own == "O" and new.loans and not new.call
                      and v.ty is not None and v.ty[0] not in VIEW_TYPES and v.ty[0] != "closure"
                      and all(isinstance(l, tuple) and isinstance(l[0], tuple) and l[0] and l[0][0] == "pl"
                              and l in self.loans and self.loans[l][1] == "handle" for l in new.loans)):
                    # …and one that is its own on some arms and a payload of
                    # this frame's owner on the others moves that payload
                    # out of its owner, as one that only selects does
                    sel = {self.loans[l][0] for l in new.loans}
                    roots = [st.vals.get(a[0]) for a in sel]
                    if (all(r is not None and r.own == "O" for r in roots)
                            and all(self.fn.vars[a[0]].depth >= v.depth for a in sel)
                            and all(self.is_value_place(v.ty, a, True) for a in sel)):
                        # (…with what its option is lent on some runs: `y` is
                        # lent it on those, by its own drop flag)
                        runs = self.runs_lent(st, sel)
                        if self.take_payload(st, AV("L", new.loans, sel, new.held), ln, named=True, gives=False):
                            new = AV("O", runs, (), new.held, bool(runs))
                    elif (not self.T.copyable(v.ty) and self.T.owning(v.ty)
                          and any(a[1] and a[1][-1].startswith("#") and any(not e.startswith("#") for e in a[1])
                                  for a in sel)):
                        # the payload of an option a field keeps: the struct
                        # keeps it (a value with no copy is not taken out of
                        # a field), so the binding, which owns its value on
                        # the other arms, would need a copy of it
                        # (MEMORY.md §7.6, h227)
                        self.err(ln, f"{v.name}: a borrowed value would have to be copied here, "
                                     f"and it cannot be copied")
                if (new.own == "L" and v.kind == "local" and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                        and rv[1][1] in self.call_mixed and v.ty is not None and v.ty[0] not in VIEW_TYPES):
                    # what the call handed back is the caller's own on the
                    # calls that made it fresh: the binding owns it there
                    # and releases it, and borrows on the others (owned per
                    # call, MEMORY.md §7.6 "Call results") - and a change
                    # through it is one to what it may borrow (its alias is
                    # kept: `effect`)
                    new = AV("O", new.loans, new.alias, new.held)
                    self.call_mixed.add(vid)
                if (new.own == "L" and new.loans and v.kind != "temp" and v.ty is not None
                        and v.ty[0] not in VIEW_TYPES and self.T.copyable(v.ty)
                        and all(l in self.loans and self.loans[l][1] == "handle" for l in new.loans)
                        and any(self.fn.vars[self.loans[l][0][0]].kind == "temp" for l in new.loans)):
                    # a binding of what a call lent out of a temporary: the
                    # temporary ends with the statement, so the binding is
                    # handed a copy (MEMORY.md §7.6, "a lend handed to a
                    # holder that outlives what it borrows")
                    new = AV("O", (), (), new.held)
                if new.own == "L" and new.call and v.kind == "local" and v.ty is not None and v.ty[0] in VIEW_TYPES:
                    # (a binding of a view a call handed back is a view like
                    # any other: no longer "what a call lent")
                    new = AV("L", new.loans, new.alias, new.held)
                new = self.part_lent(st, vid, rv, new)
                jt = rv[1][1] if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] else None
                if v.kind == "local" and jt in self.join_temps and self.fn.vars[jt].kind == "temp":
                    tail = self.block_tail.get(jt)
                    if tail is None or self.fn.vars[tail].kind == "temp":
                        self.join_direct.add(vid)
                st.vals[vid] = self.part_move_reroot(st, self.reroot(st, new, vid), rv, vid)
                self.note_fresh(vid, rv, new)
                self.closure_moved_into(st, rv, vid)
                self.rehome(st, rv, vid)
                if st.did:
                    self.did_follows(st, vid, rv)
            return st
        if k == "assign":
            dead0 = st.dead
            _, (vid, path), rv, ln = s
            if not path and rv[0] == "use" and rv[1][0] == "v" and rv[1][1] == vid and not rv[1][2]:
                # (`= s s` gives s no new value: codegen stores nothing and
                # hands the old value to no one - AGORA-1914)
                self.read(st, rv[1], ln, ("use", id(s)))
                return st
            v = self.fn.vars[vid]
            cur = st.vals.get(vid)
            if vid in self.block_temps and not path and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]:
                # (…of a block that ends in one, `{ { a } }`, too)
                self.block_tail[vid] = self.block_tail.get(rv[1][1], rv[1][1])
            src = self.stands_for(st, rv, vid, path)
            if src is not None:
                st.vals[rv[1][1]] = self.reroot(st, self.give(st, src, ln), rv[1][1])
            if (path and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                    and rv[1][1] in st.vals and st.vals[rv[1][1]].own == "O"):
                # (…and a field takes the parameter that such a name is on some runs)
                self.params_given(st, rv[1][1], st.vals[rv[1][1]], ln)
            if (not path and v.kind == "temp" and v.ty in (None, ("v",)) and rv[0] == "use"
                    and rv[1][0] == "v" and not rv[1][2]):
                # (a join's temporary the core IR leaves untyped, `? c { ( mk
                # ) } {}`: released, it runs the arm value's `% Drop` - the
                # type the arm gave it; agora #917, #766)
                sty = self.fn.vars[rv[1][1]].ty
                if sty is not None and (self.T.has_udrop(sty) or sty[0] == "closure"):
                    self.join_ty[vid] = sty
            if not path and st.pb and any(p[0] == vid for p in st.pb):
                # (a copy that still owes its write-back given another value:
                # the old copy is never written back - agora #870)
                for p in sorted(x for x in st.pb if x[0] == vid):
                    self.err(p[1], f"a field of {v.name}, a copy of a value its container still holds, "
                                   f"hands its old value to the binding that read it, and the copy is not written back")
                st.pb = frozenset(x for x in st.pb if x[0] != vid)
            if not path and st.cop:
                self.cop_release(st, vid, ln)
            first = s is self.first_stmt and not path and vid in self.pidx
            ddepth = v.depth if v.kind != "param" else 0
            if not path:
                outer = lambda x: self.fn.vars[x].depth <= v.depth and self.fn.vars[x].blk != vid
                # (…not one given a `sink` parameter that is an option or a
                # result: codegen moves that into it, whatever it held)
                given = rv[1][1] if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] else None
                takes = (given in self.pidx and self.pidx[given] >= self.ncap and self.fn.modes[self.pidx[given]] == "sink"
                         and v.kind == "local" and v.ty is not None and v.ty[0] in ("opt", "res"))
                repoint = cur is not None and cur.own == "L" and not takes
                # (…and a `: ~` String or Vec - or a by-pointer capture of
                # one - given a field read of a binding it does not own, a
                # parameter, a capture or a lend, `= c . x v`: nurlc releases
                # its old value by its flag and it borrows the field from
                # then on, no copy is made - agora #696)
                if (not repoint and rv[0] == "use" and rv[1][0] == "v" and rv[1][2] and rv[1][1] != vid
                        and ((v.kind == "local" and v.mut) or v.byref)
                        and v.ty is not None and v.ty[0] in ("String", "vec")):
                    src = rv[1][1]
                    sav = st.vals.get(src)
                    if sav is not None and (sav.own == "L" or (sav.own == "P" and src in self.pidx and (
                            self.fn.modes[self.pidx[src]] != "sink"))):
                        repoint = True
                # (…and a `: ~` closure binding given a closure field of any
                # binding, the function's own local included, `= f . h cb`:
                # nurlc neither takes the closure out of its holder nor
                # copies its env - it releases f's old closure by its flag,
                # and f calls h's from then on, a borrow of it)
                if (not repoint and rv[0] == "use" and rv[1][0] == "v" and rv[1][2] and rv[1][1] != vid
                        and ((v.kind == "local" and v.mut) or v.byref)
                        and v.ty is not None and v.ty[0] == "closure"):
                    repoint = True
                # (…and a `: ~ s` binding born from a view, whatever it is
                # given: codegen copies the text only where a raw string
                # binding owns it - raw_told -, and never a view of a String)
                if v.ty == ("s",) and vid in self.cursor_slots:
                    repoint = True
                # (a lend of something that ends before the target - an inner
                # block's local, an arm's - is copied in: MEMORY.md §7.6,
                # "hands it a value of its own")
                # (…an owner is: a cursor given a lend stays a borrow, of
                # whatever it is pointed at now. A cursor given a binding
                # that owns its value takes the value over, as any name
                # given an owner does: the cursor's slot owns from here on,
                # and the binding is moved - nurlc's owner-slot flag)
                # (…a `sink` parameter that still has its value too, where the
                # type has no copy)
                sunk = lambda x: (x in self.pidx and self.fn.modes[self.pidx[x]] == "sink"
                                  and not self.T.copyable(self.fn.vars[x].ty))
                cursor_lends = lambda x: not ((self.fn.vars[x].kind == "local" or sunk(x)) and st.vals.get(x) is not None
                                              and st.vals[x].own == ("P" if sunk(x) else "O") and not st.vals[x].loans)
                psrc = rv[1][1] if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] else None
                self.carry_call_lent(vid, rv)
                self.note_called(vid, rv)
                if (v.kind != "temp" and psrc is not None and self.fn.vars[psrc].kind == "local"
                        and not self.fn.vars[psrc].mut
                        and v.ty is not None and v.ty[0] not in VIEW_TYPES and v.ty[0] != "closure"
                        and self.T.owning(v.ty) and self.option_payload_field(st, st.vals.get(psrc))
                        and all(self.take_payload(st, st.vals[a[0]], ln) if a[0] in self.payload_bound
                                else self.take_payload(st, st.vals[psrc], ln)
                                for a in sorted(st.vals[psrc].alias))):
                    # a binding read out of a field of an arm's payload of an
                    # option a local owns, given to an owner: the field goes
                    # over with its option, as nurlc moves it (the option is
                    # moved on that path; agora #336)
                    st.vals[psrc] = AV("O", (), (), self.held_of_own(st, st.vals[psrc], psrc))
                runs = self.runs_lent(st, st.vals[psrc].alias) if psrc in self.payload_bound and psrc in st.vals else frozenset()
                if (v.kind == "temp" and psrc is not None and psrc in self.payload_bound
                        and v.ty is not None and v.ty[0] not in VIEW_TYPES and v.ty[0] != "closure"
                        and self.T.owning(v.ty) and self.own_payload(st, st.vals.get(psrc))
                        # (…unless it went before: `( eat a )  ^ ? c a y`)
                        and self.check_live(st, st.vals[psrc], ln, self.vname(psrc))
                        and self.take_payload(st, st.vals[psrc], ln, named=True)):
                    # an arm's payload of an option a local owns, handed out
                    # by a value `??`: it goes over with its option - nurlc
                    # moves it (the option is moved on that path, read after
                    # it is a possibly-moved value; agora #175). With what its
                    # option is lent on some runs (AGORA-1774)
                    st.vals[psrc] = AV("O", runs, (), self.held_of_own(st, st.vals[psrc], psrc), bool(runs))
                src_var = self.fn.vars.get(rv[1][1]) if (rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]) else None
                # (a binding codegen gave a value of its own - the copy-in or
                # the keyed takeover it marks cpcopy, read just below - is
                # handed the lend as it is, and owns it there: it is no view
                # of what the lend borrowed, whether or not a copy of its type
                # could be made - a `??P` has none; AGORA-971)
                cp_given = cur is not None and cur.own in ("O", "P", "L") and getattr(src_var, "cpcopy", False)
                # (a join's temporary given an inner join's temporary whole -
                # a `?` nested in an arm of another: what the inner one
                # selects on some paths, the outer one selects there, for the
                # binding it is given - MEMORY.md §2.2; AGORA-1118)
                ijalias = frozenset()
                if (v.kind == "temp" and vid in self.join_temps and src_var is not None and src_var.kind == "temp"
                        and rv[1][1] in self.join_temps):
                    isrc = st.vals.get(rv[1][1])
                    if isrc is not None and isrc.own == "O" and isrc.alias:
                        ijalias = isrc.alias
                if st.cop and psrc is not None and v.kind != "temp" and cur is not None and cur.own in ("O", "P"):
                    self.parts_home(st, vid, psrc, ln)
                new = self.rvalue(st, rv, ln, ddepth, v.ty, v.name, copy_ok=not repoint, dest_vid=vid,
                                  named=v.kind != "temp",
                                  lend_owner=outer if v.kind == "temp" else (cursor_lends if v.mut and repoint else (lambda x: False)),
                                  keep_lend=cp_given or (not repoint and v.kind != "temp" and self.kept_lend(st, psrc)),
                                  cursor=v.mut and repoint)
                new = self.av_held_into(vid, new)
                if cp_given and psrc is not None and psrc not in self.join_bound:
                    # (codegen took the value over from the owner a call
                    # lent it out of)
                    self.selected_go(st, st.vals[psrc], psrc, v.depth, ln)
                if any(a[1] for a in new.alias):
                    self.asg_part.add(vid)
                new = self.part_lent(st, vid, rv, new)
                self.join_given(vid, rv)
                if new.own == "L" and v.kind == "local":
                    self.turned.add(vid)
                if ijalias and new.own == "O" and not new.alias:
                    new = AV("O", new.loans, ijalias, new.held, new.call)
                if (cur is not None and cur.own == "P" and vid in self.pidx and self.pidx[vid] < self.ncap
                        and new.own == "L" and getattr(src_var, "cpcopy", False)):
                    # a capture given what a call lends of what dies with the
                    # closure - a local or a parameter of it: it is a place
                    # outside the closure's frame, as an `inout` parameter is,
                    # and nurlc copies the lend in where the call lent - the
                    # capture owns the copy (gen_assign, agora #872). Read off
                    # the fact codegen copied on, which the IR carries on the
                    # stored value (cpcopy, agora #884). (A lend of another
                    # capture is left a lend.)
                    new = AV("O", (), (), new.held)
                if (cur is not None and cur.own in ("O", "P", "L") and getattr(src_var, "cpcopy", False)
                        and (new.own == "L" or (new.own == "O" and new.loans))):
                    # (…and any binding codegen copied a call's lend into where
                    # the call lent: a part of its own old value, or itself,
                    # handed back by a call that may hand back a literal around
                    # a lend out of its parameter - gen_assign's part copy,
                    # agora #906, #907. The binding owns it.)
                    new = AV("O", (), (), new.held)
                if vid in self.own_slots:
                    new = self.own_text(v, new)
                # (…through a join too: `= x ? c x ( f )` - where the join may
                # select the target, its value is copied in, h373)
                own_parts = cur is not None and cur.own in ("O", "P") and new.own in ("L", "O") and any(
                    self.loans.get(l, ((None,),))[0][0] == vid for l in new.loans) and v.kind != "temp"
                if own_parts:
                    # `= o ( f o … )`: o is given (a part of) its own value back
                    # - it keeps owning it; nothing is released (the keep rule)
                    rest = {l for l in new.loans if self.loans.get(l, ((None,),))[0][0] != vid}
                    # (`= o ( f o other )`: the call is handed the binding
                    # itself and another argument, and may hand back either)
                    lent = self.call_lent.get(rv[1][1], ()) if rv[0] == "use" and rv[1][0] == "v" else ()
                    direct = ("v", vid, ()) in lent and any(op != ("v", vid, ()) for op in lent)
                    # (…or o itself on some runs and a PART of it on others -
                    # `( npick o ( tail o ) k )`: no per-run key tells them
                    # apart either; agora #907)
                    mine = [self.loans[l][0] for l in new.loans if self.loans.get(l, ((None,),))[0][0] == vid]
                    # (…the binding alone too, whole on one run and a part on
                    # another: refused below for a value with no copy)
                    # (…and a part of it alone, `= o ( kid o )`, where the value has
                    # no copy: the old value goes, the part with it. AGORA-1487)
                    part = any(pl[1] for pl in mine)
                    # (…a part on an owned result too: a fresh temporary the
                    # call may hand back beside the binding and its part)
                    if (rest or part) and (new.call or part) and v.ty is not None and v.ty[0] not in VIEW_TYPES and (
                            (v.ty[0] in ("opt", "res") and direct) or not self.T.copyable(v.ty)):
                        # which of them a run hands back is not known, so
                        # neither is whether the binding still owns its value.
                        # (A handle is told apart at run time by its buffer.
                        # An option or a result has no such key, and no
                        # binding borrows the call's result to take the old
                        # value over: agora #412, #425.)
                        self.err(ln, f"{v.name} is given back what this call may lend out of itself "
                                     f"or out of another argument")
                    mixed = rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and rv[1][1] in self.call_mixed
                    # (`= o ( id o )` hands o's value back whole, whoever lent
                    # it that: `rest` is then what o borrowed before)
                    other = rest and not (rv[0] == "use" and self.hands_back(st, rv[1], vid))
                    if other or any(pl[1] for pl in mine) or new.own == "O" or mixed:
                        # On the runs X is anything but o's own value whole -
                        # another binding's, a part of o copied in, a fresh one
                        # (a join's arm, the payload of a result, a call that
                        # answers so on some runs) - the old one goes, nurlc
                        # tells them apart by key: what was lent out of it
                        # ends; what it held it may still hold (AGORA-1481)
                        self.effect(st, (vid, ()), "replace", ln, weak=True)
                    st.vals[vid] = AV(cur.own, () if cur.own == "P" else rest, frozenset(),
                                      cur.held | new.held | (hfrom(rest) if cur.own == "P" else frozenset()))
                    return st
                inside = {(hp, l) for hp, l in new.held if l in self.loans and self.loans[l][0][0] == vid
                          and self.loans[l][1] == "handle"}
                if inside and cur is not None and cur.own in ("O", "P") and new.own == "O" and v.kind != "temp":
                    # `= base ( wrap base )`: the new value holds a handle of
                    # the binding's old one (a closure that captured it). The
                    # old value is kept inside the new: nothing is released
                    # (the keep rule, as for a part handed back)
                    st.vals[vid] = AV(cur.own, new.loans, frozenset(), cur.held | (new.held - inside))
                    return st
                if cur is not None and cur.own in ("O", "P", "X"):
                    # (the old value is released - unless a binding that reads
                    # it was handed it - and its `% Drop` runs: agora #766. One
                    # that moved on some paths only is, on the others, and what
                    # was lent out of it there ends)
                    if not self.handover(st, (vid, ()), dead0):
                        self.run_dtor(st, (vid, ()), v.ty, ln)
                    self.effect(st, (vid, ()), "replace", ln)
                new = self.part_move_reroot(st, self.reroot(st, new, vid), rv, vid)
                if cur is not None and cur.own == "P" and v.ty is not None and v.ty[0] == "closure":
                    # a closure binding reached through a pointer (an
                    # `inout` parameter, a capture taken by pointer) is a
                    # place that owns its closure, as a field is: the one
                    # stored copies in every capture that has a copy
                    # (MEMORY.md §7.4, h297)
                    new = AV(new.own, new.loans, new.alias, self.closure_owned(new.held), new.call)
                if (cur is not None and cur.own == "P" and vid in self.pidx and self.pidx[vid] < self.ncap
                        and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and rv[1][1] in self.pidx
                        and self.pidx[rv[1][1]] >= self.ncap and self.fn.modes[self.pidx[rv[1][1]]] != "sink"
                        and new.own == "L" and v.ty is not None and v.ty[0] not in VIEW_TYPES
                        and self.T.copyable(v.ty)):
                    # the closure's own parameter assigned whole over a
                    # capture: it is lent for the call only, and is copied
                    # in - the capture owns the copy (nurlc, agora #864)
                    new = AV("O", (), (), new.held)
                if cur is not None and cur.own == "P":
                    if ((new.own == "L" or self.pidx[vid] >= self.ncap and self.own_on_some_runs(new, v.ty))
                            and v.ty is not None and v.ty[0] not in VIEW_TYPES
                            and self.T.owning(v.ty) and not self.T.copyable(v.ty)):
                        # the caller's binding owns what it is given: a
                        # lend is copied in, and this one has no copy
                        # (MEMORY.md §2.12, agora #697; one that is lent on
                        # some runs only, AGORA-1806)
                        self.err(ln, f"{v.name}: a borrowed value would have to be copied here, "
                                     f"and it cannot be copied")
                    # (…and one that has a copy, given to an `inout` parameter -
                    # not to a capture - is given that copy: it holds what the
                    # lent value holds, and no handle of where it was lent
                    # from; the engine's lcopy, agora #887)
                    lcopy = (new.own == "L" and self.pidx[vid] >= self.ncap and self.fn.modes[self.pidx[vid]] == "inout"
                             and v.ty is not None and v.ty[0] not in VIEW_TYPES and v.ty[0] != "closure"
                             and self.T.owning(v.ty) and self.T.copyable(v.ty))
                    held = (new.held | hfrom(new.loans)) if (new.own == "L" and not lcopy) else new.held
                    st.vals[vid] = AV("P", (), (), held)
                    if first and not held:
                        self.s_credits.add(self.pidx[vid])
                elif (new.own == "L" and v.mut and v.kind == "local" and v.ty == ("s",)
                      and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] and rv[1][1] in self.call_mixed):
                    # a `: ~ s` slot given what a call hands back as its
                    # caller's own on some calls (a fresh slice, or the
                    # argument): the slot owns it there - nurlc's owner-slot
                    # flag - and its next value releases it, so what viewed
                    # it ends then
                    st.vals[vid] = AV("O", new.loans, frozenset(), new.held)
                elif (new.own == "L" and v.kind == "local" and rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                      and rv[1][1] in self.call_mixed and v.ty is not None and v.ty[0] not in VIEW_TYPES):
                    # ...and a slot of any other owning type the same: what the
                    # binding of that call holds, `= x ( f ... )` leaves in it
                    # (AGORA-1834)
                    st.vals[vid] = AV("O", new.loans, new.alias, new.held)
                elif cur is not None and cur.own == "O" and new.own == "L" and new.call:
                    # (an owner given a call's lend holds its own copy of
                    # the handle from here on: no longer "what a call lent")
                    # (one with no copy has none of its own: what it holds
                    # stays the lender's, AGORA-1508)
                    st.vals[vid] = AV("L", new.loans, new.alias, new.held,
                                      self.T.owns_handle(v.ty) and not self.T.copyable(v.ty))
                else:
                    st.vals[vid] = new
                self.younger_views(vid, hfrom(new.loans) | new.held)
                if first and not new.loans and not new.held:
                    # (the body's first statement gives the parameter a value
                    # that views nothing: nothing can unwind before it)
                    self.s_credits.add(self.pidx[vid])
                self.note_fresh(vid, rv, new)
                self.closure_moved_into(st, rv, vid)
                if st.gone:
                    st.gone = frozenset(g for g in st.gone if g[0] != vid)
                if st.did:
                    st.did = frozenset(d for d in st.did if d[0] != vid)
                    self.did_follows(st, vid, rv)
                return st
            fty = self.ty_of_place((vid, path))
            if (fty is not None and path[0] not in ("*",) and not path[0].startswith(("#", "^"))
                    and (self.T.owning(fty) or self.T.has_udrop(fty)
                         or (fty[0] == "closure" and self.clo_has_env(st, rv)))
                    and self.borrowed_copy(vid)):
                # a field of a copy of a value this frame only borrows - a
                # by-value parameter's, a loop's element, a closure's
                # by-value capture or parameter - given a value that owns
                # memory: the store lands where the owner never looks, and
                # nothing releases the value stored (agora #488, #643)
                # (a closure with an environment owns it once stored in a
                # field - nurlc adopts or copies it - so it is one too:
                # agora #851)
                self.err(ln, f"field {path[0]} of {v.name} is given a value that owns memory, "
                             f"but {v.name} is a copy of a value this function borrows")
            src = rv[1][1] if rv[0] == "use" and rv[1][0] == "v" and not rv[1][2] else None
            if (src is not None and src in self.payload_bound and fty is not None and self.T.owning(fty)
                    and self.own_payload(st, st.vals.get(src))
                    and (not self.T.copyable(fty) or self.holds_its_source(st.vals[src]))
                    and self.take_payload(st, st.vals[src], ln)):
                # an arm's payload of an option or a result a local owns,
                # stored into a field, with no copy - or one whose copy
                # would go on viewing the payload it was made from (a
                # tokenizer whose closure reads its own tables): it goes
                # over with its option, which is not read after (as into a
                # literal handed back)
                st.vals[src] = AV("O", (), (), self.held_of_own(st, st.vals[src], src))
            was = st.vals[src].own if src is not None and st.vals.get(src) is not None else None
            if was is not None and fty is not None and fty[0] == "s":
                # (a fresh raw string stored into a field: a raw string a
                # value holds is a view, MEMORY.md §2.13)
                self.fresh_string_kept(st, rv[1], st.vals[src], ln, "a field")
            # (a lend of something that ends before the field's holder is
            # copied in, where the field's type has a copy: MEMORY.md §7.6,
            # "borrowed values are copied into owners")
            fcopy = (fty is not None and fty[0] not in VIEW_TYPES and fty[0] != "closure"
                     and self.T.copyable(fty) and not self.T.is_scalar(fty))
            if src is not None and self.maybe_lent(st, src):
                self.err(ln, f"{self.pname((vid, path))}: a borrowed value would have to be copied here, "
                             f"and it cannot be copied")
            if src is not None and self.kept_pay(st, src):
                self.kept_pay_err(ln, src, "this store")
            if (src is not None and self.fn.vars[src].kind == "temp" and fty is not None and fty[0] not in VIEW_TYPES
                    and fty[0] != "closure" and self.T.owning(fty) and not self.T.copyable(fty)
                    and self.temp_lent(st, src)):
                # what a call lends, or a join on the runs an arm lends,
                # stored into a field: the holder drops what it holds, and
                # so does the value's owner (AGORA-1487)
                self.err(ln, f"{self.pname((vid, path))}: a borrowed value would have to be copied here, "
                             f"and it cannot be copied")
            self.moved_from = None
            if (rv[0] == "use" and rv[1][0] == "v" and not rv[1][2]
                    and (self.sel_taken(st, rv[1][1], ln) or self.call_lends(rv[1][1], st.vals[rv[1][1]]))):
                self.err(ln, f"{self.pname((vid, path))}: a borrowed value would have to be copied here, and it cannot be copied")
                return st
            new = self.rvalue(st, rv, ln, ddepth, fty, self.pname((vid, path)), copy_ok=fcopy, named=True)
            new = self.av_held_into(vid, new)
            mf, self.moved_from = self.moved_from, None
            if (new.own == "L" and fcopy and v.kind == "local" and self.T.has_udrop(v.ty)
                    and any(l in self.loans and self.loans[l][1] in ("view", "handle")
                            and self.fn.vars[self.loans[l][0][0]].kind == "local"
                            and self.fn.vars[self.loans[l][0][0]].id > vid and self.fn.vars[self.loans[l][0][0]].depth >= v.depth
                            for l in new.loans)):
                # (a lend of a binding declared after the holder - released
                # before it, newest first - stored into a holder whose drop
                # may read what it holds: copied in, where it has a copy, as
                # a lend of an inner scope's binding is. MEMORY.md §2.14)
                new = AV("O", (), (), new.held)
            if (new.own == "L" and v.kind != "local" and fty is not None and fty[0] not in VIEW_TYPES
                    and fty[0] != "closure" and self.T.owning(fty) and not new.call and new.alias
                    and all(not a[1] and a[0] in self.pidx and self.pidx[a[0]] >= self.ncap
                            and self.fn.vars[a[0]].kind == "param"
                            and self.fn.modes[self.pidx[a[0]]] == "in"
                            and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "P" for a in new.alias)
                    and self.take_payload(st, new, ln)):
                # (a second name of a whole `in` parameter - a `: ~` cursor
                # of it - stored into a field of a value that is not this
                # function's own (an `inout` parameter's): codegen stores the
                # handle as it is, so the field owns it, and the parameter is
                # taken over through it, as `= . dst items v` takes it: the
                # walk's __cursor_param_kept, MEMORY.md §7.6. Into a local's
                # field it is copied, as the parameter itself is)
                new = AV("O", (), (), new.held)
            if (new.own == "L" and v.kind == "local" and fcopy and self.T.owning(fty) and not new.call and new.alias
                    and all(not a[1] and a[0] in self.pidx and self.pidx[a[0]] >= self.ncap
                            and self.fn.vars[a[0]].kind == "param"
                            and self.fn.modes[self.pidx[a[0]]] == "in"
                            and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "P" for a in new.alias)):
                # (…and the copy is the field's own: what the local is stored
                # in after holds nothing of the caller's argument, AGORA-1490)
                new = AV("O", (), (), new.held)
            if (new.own == "L" and v.kind == "local" and fcopy and self.T.owning(fty) and new.alias and src is not None
                    and self.fn.vars[src].mut and self.gives_copy(src, new, min(new.alias))):
                # (…and so is the copy of what a second name of a local holds)
                new = AV("O", (), (), new.held)
            if was == "O" and st.vals[src].own == "M" and self.fn.vars[src].kind != "temp":
                self.rehome_views(st, src, (vid, tuple(path)[:PATH_MAX]))
            if new.own == "L" and fty is not None and fty[0] == "closure":
                # a closure stored into a field is the field's own copy: it
                # holds what the one it was copied from holds, and is no
                # borrow of where that one sits (MEMORY.md §7.5)
                new = AV("O", (), (), self.closure_owned(new.held))
            if (new.own == "L" and src in self.join_temps - self.block_temps and fty is not None and self.T.owning(fty)
                    and not self.T.copyable(fty)):
                # (the `sink` parameters that the arms of a `?` or a `??` name
                # go with it into the field, `= . q e ? c x z`.  What a block
                # ends in stays put.)
                new = self.without(new, self.sinks_go(st, new, ln))
            if (new.own == "L" and fty is not None and fty[0] not in VIEW_TYPES and fty[0] != "closure"
                    and self.T.owning(fty) and not self.T.copyable(fty)
                    and rv[0] == "use" and rv[1][0] == "v"
                    and (new.call or rv[1][2] or self.fn.vars[rv[1][1]].kind != "temp"
                         or rv[1][1] in self.join_temps)):
                # a borrowed value stored into a field - a field of a
                # binding, a parameter, a name of either: the holder would
                # own it, so it has to be copied, and it cannot be (MEMORY.md
                # §7.6; a `sink` or the owner itself hands a value over)
                self.err(ln, f"{self.pname((vid, path))}: a borrowed value would have to be copied here, "
                             f"and it cannot be copied")
            if cur is not None and cur.own in ("M", "X", "D"):
                self.err(ln, f"{v.name} is used after it was moved")
            if st.cop and cur is not None and cur.own == "L" and new.own == "L" and fcopy:
                # (a part of the cursor's own given back to it is copied: no
                # view of the old one)
                new = AV("L", frozenset(x for x in new.loans if x not in self.loans or self.loans[x][0][0] != vid
                                        or not self.of_own_part(st, x)), new.alias, new.held, new.call)
            add = (hfrom(new.loans) | new.held) if new.own == "L" else new.held
            vty = v.ty
            if cur is not None and cur.own == "L" and vty is not None and vty[0] == "named" and path[0] != "*":
                # a struct cursor is a copy of the struct: its field store
                # writes the copy; the value it replaced stays the owner's,
                # and a binding that reads the field reads it on there -
                # unless a call lent the copy, and a binding reads exactly
                # that field: codegen hands it the old value (the field
                # viewer, h196), which the slot the copy was read from still
                # holds, until the copy is written back there (`putback`,
                # agora #870)
                fty0 = self.ty_of_place((vid, tuple(path)))
                if (vid, tuple(path)) in st.cop:
                    self.own_part_handover(st, vid, tuple(path), dead0)
                # (what it was given there before is released, and what was
                # read of that ends: own_part_loans)
                for p in sorted(p for w, p in st.cop if w == vid and (prefix(p, tuple(path)) or prefix(tuple(path), p))):
                    self.effect(st, (vid, tuple(path) if prefix(p, tuple(path)) else p), "replace", ln, here=True)
                # (the reader's alias is flattened onto the copy's own sources)
                rd = {frozenset({(vid, tuple(path))}),
                      frozenset((a, tuple(ap) + tuple(path)) for a, ap in cur.alias)}
                if vid in self.called and fty0 is not None and self.T.owning(fty0) and fty0[0] not in VIEW_TYPES and cur.alias and any(
                        ov is not None and ov.own == "L" and self.read_of.get(ow) == (vid, tuple(path)) and ov.alias in rd
                        for ow, ov in st.vals.items() if ow != vid):
                    st.pb = st.pb | {(vid, ln, tuple(path))}
                if fty0 is not None and (fty0[0] in ("closure", "slice")
                                         or self.T.owning(fty0) and fty0[0] not in VIEW_TYPES):
                    # (a closure's environment and a slice's buffer are the
                    # struct's own as a String's is)
                    if new.own == "O":
                        # (the value stored is the copy's own: released with it)
                        st.cop = st.cop | {(vid, tuple(path)[:PATH_MAX])}
                if (fty0 is not None and not self.T.is_scalar(fty0) and cur.alias and not self.in_defer
                        and len(path) <= PATH_MAX):
                    # (…and, one it borrows too, not the part it was a second
                    # name of: on every path, unless a `;` block does it,
                    # which may not run; and not one deeper than a place is
                    # followed: cut, it would stand for the parts beside it)
                    st.did = st.did | {(vid, tuple(path))}
                # (a call's lend, if it was one, with a part of its own)
                st.vals[vid] = AV("L", cur.loans, cur.alias, cur.held | hroot(add, path), cur.call)
                if st.gone:
                    st.gone = frozenset(g for g in st.gone if not (g[0] == vid and prefix(path, g[1])))
                return st
            readers, lent = self.lent_part_readers(st, vid, tuple(path), cur)
            if vid in self.called and any(self.read_of.get(ow) == (vid, tuple(path)) for ow in readers):
                # (a copy a call lent on some runs: as on every run, above)
                st.pb = st.pb | {(vid, ln, tuple(path))}
            # (…and a field's old value, `= . h x v`: its `% Drop` runs)
            if not self.handover(st, (vid, path), dead0):
                self.run_dtor(st, (vid, tuple(path)), self.ty_of_place((vid, tuple(path))), ln)
            self.effect(st, (vid, path), "replace", ln)
            for ow in readers:
                ov = st.vals[ow]
                st.vals[ow] = AV(ov.own, ov.loans | {self.loan(st, ("lp", ow, a), a, "handle") for a in lent},
                                 ov.alias | lent, ov.held, ov.call)
            if mf:
                # (a binding moved into the part: what it holds of its own
                # parts is held of the part from here on, as for a whole
                # binding given it - once the part's old value is gone;
                # nurlc's stmt_assign, AGORA-869)
                self.moved_from = mf
                add = self.reroot(st, AV("O", (), (), add), vid, tuple(path)[:PATH_MAX]).held
            self.store_into(st, (vid, path), add)
            if cur is not None and cur.call and v.kind == "local":
                # (…and what a call lent on some runs it lends on them still)
                now = st.vals[vid]
                st.vals[vid] = AV(now.own, now.loans, now.alias, now.held, True)
            if st.gone:
                st.gone = frozenset(g for g in st.gone if not (g[0] == vid and prefix(path, g[1])))
            return st
        if k == "eval":
            _, rv, ln = s
            self.rvalue(st, rv, ln, 99, None, "value")
            if self.tmp_pays and rv[0] in ("call", "callind"):
                # (nothing views the arguments after it, so codegen releases a
                # join's value here, not at the statement's end)
                for op in rv[2] if rv[0] == "call" else rv[1]:
                    if op[0] == "v" and not op[2] and op[1] in self.join_temps:
                        self.pays_go(st, op[1], ln)
            return st
        if k == "gstore":
            # a module global outlives every frame: it may hold no view of a
            # frame's value, nor of what a caller lent (MEMORY.md §2.13)
            _, gname, rv, ln = s
            av = self.rvalue(st, rv, ln, 99, None, f"the global {gname}")
            if (av.own == "L" and av.loans) or [l for _, l in av.held if l in self.loans]:
                self.err(ln, f"the global {gname} is given a view of a value it outlives")
            return st
        if k == "drop":
            _, vid, ln = s
            if st.cop:
                self.cop_release(st, vid, ln)
            self.pays_go(st, vid, ln)
            av = st.vals.get(vid)
            if av and av.own == "O":
                self.run_dtor(st, (vid, ()), self.join_ty.get(vid, self.fn.vars[vid].ty), ln)
                self.effect(st, (vid, ()), "replace", ln)
                st.vals[vid] = AV("D")
            elif av and self.fn.vars[vid].carried and av.own != "M":
                # (a join arm's temporary the statement releases: no scope
                # ends it, so the binding is gone here)
                st.vals[vid] = AV("D")
            elif av and av.own == "L" and vid in self.call_mixed and av.held:
                # (a call's result that is the caller's own on some calls: on
                # those it ends here, and with it what views its parts)
                st.dead = st.dead | {l for hp, l in av.held if l in self.loans and self.loans[l][0][0] == vid}
            return st
        if k == "scope":
            _, body, ln = s
            self.scopes.append(body)
            st = self.run(st, body)
            self.scopes.pop()
            return self.scope_end(st, body, ln)
        if k == "if":
            _, op, a, b, ln = s
            self.read(st, op, ln, ("if", id(s)))
            return join(self.run_arm(st.copy(), a), self.run_arm(st.copy(), b), self)
        if k == "match":
            _, op, arms, ln = s
            if op[0] == "v":
                self.lit_opened(st, op[1], ln)
            self.read(st, op, ln, ("m", id(s)))
            if op[0] == "v" and not op[2] and op[1] in self.call_mixed:
                # a payload matched straight out of a call that answers per
                # call: the temporary is the call's own storage on the
                # calls that made it fresh, released with the `??`
                # (MEMORY.md §7.6 "Call results", agora #679)
                cur = st.vals.get(op[1])
                mty = self.fn.vars[op[1]].ty
                if cur is not None and cur.own == "L" and mty is not None and mty[0] not in VIEW_TYPES:
                    # (…keeping what it names: a change through the payload is
                    # one to what the call may lend)
                    st.vals[op[1]] = AV("O", cur.loans, cur.alias, cur.held)
            out = State(bottom=True)
            for vname, body in arms:
                out = join(out, self.run_arm(st.copy(), body), self)
            return out
        if k == "while":
            _, cond, cop, body, ln = s
            return self.loop(st, s, cond, cop, body, ln)
        if k == "foreach":
            _, vid, sop, body, ln = s
            return self.foreach(st, s, vid, sop, body, ln)
        if k == "defer":
            _, body, ln = s
            # (a `;` is armed once: met again in a later round of a loop, it
            # is armed already, and the block runs once, at the function's
            # exit - MEMORY.md §7.1, nurlc's CO_DEFER. Armed anew each round,
            # it kept a loop's head from ever settling.)
            if any(self.defer_bodies[d] is body for d in st.defers):
                return st
            self.defer_bodies.append(body)
            st.defers = st.defers + (len(self.defer_bodies) - 1,)
            self.defer_before[len(self.defer_bodies) - 1] = frozenset(st.vals)
            self.defer_fe[len(self.defer_bodies) - 1] = frozenset(self.fe_walking)
            return st
        if k == "ret":
            _, op, ln = s
            if (op is not None and op[0] == "v" and not op[2] and not st.defers
                    and not getattr(self.fn, "is_closure", False)
                    and (self.call_lent_only.get(op[1]) or op[1] in self.bind_lent)):
                # `^ ( g x )` where g hands x back whole and lends nothing
                # else, x a local this frame owns: on the runs g lent, its
                # value IS the result, so x is handed over with it - nothing
                # copied, nothing left for x's release (nurlc's
                # __ret_local_hand, D4c AGORA-995). Not under a `;` block,
                # which still reads x after the result is made.
                (a,) = self.call_lent[op[1]] if op[1] in self.call_lent else self.bind_lent[op[1]]
                cur = st.vals.get(op[1])
                xv = st.vals.get(a[1]) if a[0] == "v" and not a[2] else None
                # (a binding of a call fresh on some runs owns per call -
                # `O` with the call's loans - and lends on the others)
                if (cur is not None and (cur.own == "L" or (cur.own == "O" and cur.loans and op[1] in self.call_mixed))
                        and xv is not None and xv.own == "O"
                        and self.fn.vars[a[1]].kind == "local" and (a[1], ()) in cur.alias
                        # (…not an x that holds another's value on some path:
                        # what g lent of it is copied, AGORA-1577)
                        and not (xv.loans and self.fn.ret is not None and self.T.copyable(self.fn.ret))
                        # (…nor one given another value since g lent it: the
                        # read of the result that follows says so, AGORA-1916)
                        and not cur.loans & st.dead):
                    moved = self.move_out(st, a[1], ln)
                    if op[1] in self.call_mixed:
                        # (a call that hands back a fresh value on some runs:
                        # x is handed over on the runs it lent and released
                        # on the others, its destructor run at the exit -
                        # moved on some paths only, as nurlc's per-call bit
                        # says - with what it holds, as a join of the run
                        # that kept it and the run that moved it leaves it:
                        # its release there runs its closures' captures)
                        st.vals[a[1]] = AV("X", xv.loans, xv.alias, xv.held)
                    mine = {l for l in cur.loans if self.loans.get(l, (None,))[0] == (a[1], ())}
                    # (…and where the result holds x as a field - a literal
                    # over it - what x held sits there)
                    hmine = {(hp, l) for hp, l in cur.held if self.loans.get(l, (None,))[0] == (a[1], ())}
                    held = (set(cur.held) - hmine) | (set(moved.held) if mine or not hmine else set())
                    for hp in {hp for hp, _ in hmine}:
                        held |= hroot(moved.held, hp)
                    st.vals[op[1]] = AV("O" if not (cur.loans - mine) or cur.own == "O" else "L", cur.loans - mine,
                                        cur.alias - {(a[1], ())}, frozenset(held))
            if (op is not None and op[0] == "v" and getattr(self.fn, "is_closure", False)
                    and self.fn.ret is not None and self.fn.ret[0] not in VIEW_TYPES
                    and self.T.owning(self.fn.ret) and not self.T.copyable(self.fn.ret)
                    and self._clo_ret_lends(st, op)):
                # a closure hands its result to its caller as the caller's
                # own: its type says nothing of what it lends (MEMORY.md
                # §7.5). A value the body only borrows - a parameter its
                # caller keeps, a capture, a join selecting one - is copied
                # there, and one with no copy is released twice (agora #186)
                self.err(ln, "a closure hands its result to its caller as the caller's own, but on some path "
                             "it hands back a value the body only borrows, which cannot be copied")
            if (op is not None and op[0] == "v" and not op[2] and st.defers and op[1] in self.join_temps
                    and self.fn.ret is not None and self.fn.ret != ("s",) and self.T.owning(self.fn.ret)
                    and not self.T.copyable(self.fn.ret)):
                # (a join handed back under a `;` block that selects a local:
                # the block may still read it, so it is not moved out - its
                # arm is a lend, copied, and this value has no copy: #186)
                jav = st.vals.get(op[1])
                # (any armed block, whether it reads the local or not: codegen
                # moves no local out of a join handed back under a `;` block -
                # the join is a lend, copied for the caller - so a value with
                # no copy would be released twice;
                # fall_off_join_selecting_a_local_under_a_defer)
                # (…not a raw string: the exit tells its owner by the buffer,
                # once the blocks have run - raw_told)
                if jav is not None and any(not a[1] and self.fn.vars[a[0]].kind == "local"
                                           and st.vals.get(a[0]) is not None and st.vals[a[0]].own == "O"
                                           for a in jav.alias):
                    self.err(ln, "the returned value: a borrowed value would have to be copied here, and it cannot be copied")
            if op is not None:
                before = st.vals.get(op[1]) if op[0] == "v" and not op[2] else None
                av = self.transfer(st, op, ln, ("ret", id(s)), 0, self.fn.ret, "the returned value",
                                   copy_ok=True, is_ret=True)
                self.moved_from = None
                if op[0] == "v" and not op[2]:
                    # (a call's result whose callee names a parameter twice:
                    # this function names it twice as well, nurlc's SM_TWICE)
                    self.s_twice |= {self.pidx[b] for b in self.call_twice.get(op[1], ()) if b in self.pidx}
                    # a literal handed back as it is lends the parameters it
                    # names whole: the result borrows the caller's arguments,
                    # as `^ p` does (D4c, AGORA-995). Beside a value of its
                    # own it takes them over instead - a struct is dropped
                    # whole: the caller's arguments move into the result, as
                    # into a `sink` (MEMORY.md §1 temporaries, §7.6 h207).
                    # Bound, pushed or assigned first, it holds copies of
                    # them.
                    lp = sorted(self.lit_params.get(op[1], ()))
                    # (…and one of several parameters, some of which this
                    # function takes over on another path, takes them all
                    # over, as a declared `sink` beside them makes it -
                    # nurlc's __mixlit_take_all; the summary of the round
                    # before says which it consumes)
                    # (…and one beside other lends, which codegen copied on
                    # the runs the function takes it over: CORE_VF_AGGDYN)
                    dyn = getattr(self.fn.vars[op[1]], "aggdyn", False)
                    if len(lp) > 1 or lp and dyn:
                        took = set(self.s_consumes) | set(self.summ.get(self.fn.name, {}).get("consumes", ()))
                        if any(self.pidx.get(b) in took for b in lp):
                            self.lit_mixed[op[1]] = True
                    if lp and not self.lit_mixed.get(op[1]):
                        # (a parameter named twice is lent in part: no
                        # handover of what a caller hands it, as nurlc's
                        # twicelit says)
                        self.s_twice |= {self.pidx[b] for b in self.lit_twice.get(op[1], ()) if b in self.pidx}
                        for b in lp:
                            if st.vals[b].own == "P":
                                mine = {l for l in av.loans | hloans(av.held)
                                        if self.loans.get(l, (None,))[0] == (b, ()) and self.loans[l][1] == "handle"}
                                if not mine:
                                    # (a literal over one that lends it - copied
                                    # in by its own rule - lends it all the same)
                                    mine = {self.loan(st, ("ret", id(s), b), (b, ()), "handle")}
                                av = AV("L", av.loans | mine, av.alias | {(b, ())}, av.held, av.call)
                        lp = []
                    for b in lp:
                        if st.vals[b].own == "P":
                            self.param_given(st, b)
                            self.effect(st, (b, ()), "replace", ln)
                            st.vals[b] = AV("M")
                            # (the result owns it: it is no lend of the
                            # argument the call took)
                            mine = {l for l in av.loans | hloans(av.held)
                                    if self.loans.get(l, (None,))[0] == (b, ()) and self.loans[l][1] == "handle"}
                            if mine or (b, ()) in av.alias:
                                rest = av.loans - mine
                                av = AV("L" if rest and av.own == "L" else "O", rest, av.alias - {(b, ())},
                                        {(hp, l) for hp, l in av.held if l not in mine}, av.call and bool(rest))
                    if dyn and lp:
                        av = AV("O", (), (), av.held)
                # (The payload of an `in` parameter's option or result handed
                # back as the value of the `??` over it, or by a binding given
                # that value whole, is lent, as `^ x` inside the arm is: the
                # function answers per call, and the caller keeps its option
                # (D4c, AGORA-995; before, it was taken as by a `sink`, h408-
                # h415, agora #887).)
                gone = st.vals.get(op[1]) if before is not None else None
                self.kept.append({l for v in (av, gone) if v is not None for l in v.loans | hloans(v.held)})
                if st.defers and before is not None and gone is not None and gone.own == "M":
                    # the `;` blocks run after the result is made and before
                    # it leaves the frame: they still read the binding it
                    # was made from (MEMORY.md §1)
                    st.vals[op[1]] = before
                    self.ret_watch, self.ret_changed = op[1], False
                    st = self.run_defers(st, ln)
                    self.ret_watch = None
                    if not st.bottom:
                        after = st.vals.get(op[1])
                        if (self.ret_changed or after is None or after.own != before.own
                                or any(g[0] == op[1] for g in st.gone)):
                            # (…read it: a block that releases or changes
                            # it does so to the value the caller was handed)
                            self.err(ln, f"a `;` block releases or changes {self.vname(op[1])}, "
                                         f"which was handed back")
                        st.vals[op[1]] = gone
                else:
                    st = self.run_defers(st, ln)
                self.kept.pop()
                self.check_live(st, av, ln, "the returned value", held=True)
                self.params_hold_locals(st, ln)
                self.pb_check(st)
                if self.pself_of:
                    self.rmoves_ret(st, av)
                self.rets.append((av, st.copy()))
                if av.own in ("O", "P") and (not av.loans or av.own == "O") and not (
                        op[0] == "v" and not op[2] and op[1] not in self.var_fresh):
                    # (a value of its own that holds something: an option's
                    # `None` hands no storage over, nor does a binding that
                    # was only ever given one)
                    self.ret_fresh = True
                if op[0] == "v" and self.is_call_mixed(op[1]) and (not op[2] or op[1] in self.call_temps):
                    # (…and a call's result that is the caller's own on some
                    # calls, handed back as it is, or a field read out of the
                    # call where it stands: so is this function's)
                    self.ret_fresh = True
                # (…and what the frame's destructors change as it is left: a
                # `% Drop` of a local that clears a shared payload the
                # returned value views - agora #918)
                # (…a `sink` parameter handed back whole goes to the caller
                # with the result: not released here)
                rk = op[1] if op[0] == "v" and not op[2] else None
                self.ret_held, self.ret_var = av.held, op[1] if op[0] == "v" else None
                dk = self.exit_drops(st, ln, keep=rk)
                self.ret_held, self.ret_var = frozenset(), None
                if dk and (av.loans | hloans(av.held)) & dk:
                    self.err(ln, "the returned value views what a destructor run at the function's exit changes")
                if self.sink_viewed(st, av, rk):
                    self.err(ln, "the returned value: holds a view of a value released before it")
                self.params_hold_dead(st, ln, dk)
            else:
                st = self.run_defers(st, ln)
                self.params_hold_locals(st, ln)
                self.pb_check(st)
                self.exits.append(st.copy())
                self.params_hold_dead(st, ln, self.exit_drops(st, ln))
            return State(bottom=True)
        if k == "break":
            if self.loop_stack:
                st = self.loop_leave(st, s[1])
                self.loop_stack[-1][0].append(st.copy())
            self.end_exit(1)
            return State(bottom=True)
        if k == "continue":
            if self.loop_stack:
                st = self.loop_leave(st, s[1])
                self.loop_stack[-1][1].append(st.copy())
            self.end_exit(2)
            return State(bottom=True)
        raise CheckError(f"stmt {k}")

    def loop(self, st, s, cond, cop, body, ln):
        head = st.copy()
        final = self.final
        self.final = False
        carry = []
        # (until a round adds nothing, however many that takes: an unsettled
        # head is no state the loop keeps - AGORA-1448)
        while True:
            self.loop_stack.append(([], [], len(self.scopes)))
            self.end_round(carry)
            c = self.run(head.copy(), cond)
            if not c.bottom:
                self.read(c, cop, ln, ("wc", id(s)))
            b = self.run_arm(c.copy(), body)
            _, conts, _ = self.loop_stack.pop()
            carry = self.end_loops.pop()[2]
            nxt = join(head, b, self, head=True)
            for x in conts:
                nxt = join(nxt, x, self, head=True)
            if nxt.key() == head.key():
                break
            head = nxt
        self.final = final
        self.loop_stack.append(([], [], len(self.scopes)))
        self.end_round(carry)
        c = self.run(head.copy(), cond)
        if not c.bottom:
            self.read(c, cop, ln, ("wc", id(s)))
        self.run_arm(c.copy(), body)
        breaks, _, _ = self.loop_stack.pop()
        _, eb, ec = self.end_loops.pop()
        # (after the loop: what the head held, then what each `break` carried)
        self.end_apply(ec)
        self.end_apply(eb)
        # (a condition that is a true literal never lets the loop end: what
        # holds after it is what held at a `break`)
        out = State(bottom=True) if len(cop) > 2 and cop[2] == "always" else c
        for x in breaks:
            out = join(out, x, self)
        return out

    def foreach(self, st, s, vid, sop, body, ln):
        self.fe_vars.add(vid)
        src = self.read(st, sop, ln, ("fs", id(s)), "the loop's container")
        self.check_live(st, src, ln, "the loop's container", held=True)
        # the loop walks the container's buffer for as long as it runs
        walk = set(src.loans)
        elem_alias = set()
        for a in src.alias:
            walk.add(self.loan(st, ("fw", id(s), a), a, "view"))
            elem_alias.add((a[0], a[1] + ("*",)))
        head = st.copy()
        final = self.final
        self.final = False
        outer = set(self.walking)
        self.walking |= walk
        self.kept.append(src.loans | hloans(src.held))
        carry = []
        while True:
            nxt, _ = self._fe_round(head, s, vid, walk, elem_alias, src, body, ln, carry)
            carry = self.end_loops.pop()[2]
            if nxt.key() == head.key():
                break
            head = nxt
        self.final = final
        took = self._fe_take(head, vid, sop, walk, ln) if vid in self.fe_moved else None
        if took is not None:
            self.fe_reading.append(took)
        _, out = self._fe_round(head, s, vid, walk, elem_alias, src, body, ln, carry)
        if took is not None:
            self.fe_reading.pop()
        _, eb, ec = self.end_loops.pop()
        self.end_apply(ec)
        self.end_apply(eb)
        self.walking = outer
        self.kept.pop()
        if took is not None and not out.bottom:
            # the value the loop took over is moved - into the loop, which is
            # gone: dead until it is given a new value; a part of a struct is
            # taken, as by a consuming callee
            cv, cp = took
            if cp:
                self.part_gone(out, (cv, tuple(cp)))
            elif out.vals.get(cv) is not None and out.vals[cv].own not in ("M", "X", "D", "U"):
                if cv in self.fe_walking:
                    # (an enclosing loop's element: that loop moved it out)
                    self.fe_moved.add(cv)
                self.move_out(out, cv, ln)
                out.vals[cv] = AV("M")
        return out

    def _fe_take(self, head, vid, sop, walk, ln):
        """The loop of element `vid` moves it out, or a part of it: it takes
        over what it iterates, `sop`, which must be this function's own - a
        local it bound or a `sink` parameter, whole or a field of it - or an
        enclosing loop's element where that loop took its own container over.
        Every borrow of it but the loop's own walk ends in `head`. The place
        taken over, or None with the loop refused (AGORA-1073)."""
        ok = False
        if sop[0] == "v":
            cv, cp = sop[1], tuple(sop[2])
            cur = head.vals.get(cv)
            if cv in self.fe_walking:
                ok = cv in self.fe_taken
                if not ok:
                    # (it will be asked again once that loop is known to
                    # move its element out: this loop moves a part of it)
                    self.fe_moved.add(cv)
            elif cv in self.pidx:
                i = self.pidx[cv]
                ok = (i >= self.ncap and self.fn.modes[i] == "sink"
                      and cur is not None and cur.own in ("P", "O"))
            else:
                # (not a value that is this function's own on some paths
                # or calls only and a borrow on the others - a call's
                # result that may be its argument, a `?` or `??` that
                # selects a fresh value or a parameter, a binding given a
                # parameter's handle on one path: what it holds now still
                # carries that borrow. One given a fresh value since holds
                # none.)
                ok = (self.fn.vars[cv].kind == "local" and cur is not None and cur.own == "O"
                      and not cur.loans and not cur.alias)
        if not ok:
            self.err(ln, f"the loop moves {self.vname(vid)} out of a container this function does not own")
            return None
        self.fe_taken[vid] = (cv, cp)
        dead = {l for l, (place, _) in self.loans.items()
                if place[0] == cv and (prefix(cp, tuple(place[1])) or prefix(tuple(place[1]), cp))
                and l not in walk and l not in self.walking}
        head.dead = head.dead | dead
        return (cv, cp)

    def _fe_round(self, head, s, vid, walk, elem_alias, src, body, ln, carry):
        self.loop_stack.append(([], [], len(self.scopes)))
        self.end_round(carry)
        cur = head.copy()
        if walk & cur.dead:
            self.err(ln, "the loop's container was changed while the loop walks it")
        loans = set(src.loans)
        for a in elem_alias:
            loans.add(self.loan(cur, ("fe", id(s), a), a, "handle"))
        ety = self.fn.vars[vid].ty
        if ety is not None and self.T.is_scalar(ety):
            cur.vals[vid] = NONE
        elif ety is not None and ety[0] in VIEW_TYPES:
            v = self.view_through(self.view_value(hsub(src.held, ("*",))), hsub(src.held, ("*",)), ety, elem_alias)
            cur.vals[vid] = AV("L", v.loans | src.loans, v.alias, frozenset()) if v.own == "L" else NONE
        else:
            cur.vals[vid] = AV("L", loans, elem_alias, hsub(src.held, ("*",)))
        self.fe_walking.append(vid)
        b = self.run_arm(cur, body)
        self.fe_walking.pop()
        breaks, conts, _ = self.loop_stack.pop()
        nxt = join(head, b, self, head=True)
        for x in conts:
            nxt = join(nxt, x, self, head=True)
        out = nxt
        for x in breaks:
            out = join(out, x, self)
        return nxt, out

    # -- the whole function ----------------------------------------------------
    def check(self):
        LOANS[0] = self.loans
        st = State()
        for vid in self.fn.params:
            v = self.fn.vars[vid]
            if v.ty is not None and self.T.is_scalar(v.ty):
                st.vals[vid] = NONE
            else:
                # what a parameter's value holds is the caller's to say: one
                # loan stands for it, and the summary hands it on by name
                held = {((), self.loan(st, ("ph", vid), (-1 - vid, ()), "held"))}
                k = self.pidx[vid]
                if (self.ncap == 0 and self.fn.modes[k] == "sink" and v.ty is not None
                        and self.T.owning(v.ty)):
                    # (…and what it may view of its own parts - a field
                    # viewing a sibling field - its stand-in, PSELF: where the
                    # value goes whole into the result untouched, the caller's
                    # views go there with it, and so do the views other
                    # values hold of its buffer - AGORA-869)
                    pl = self.loan(st, ("pself", vid), (vid, ()), "pself")
                    held.add(((), pl))
                    self.pself_of[k] = pl
                if getattr(v, "byref", False):
                    # a capture taken by pointer holds, part by part, what
                    # the binding held when the closure runs (`stale`)
                    self.stale_caps.add(vid)
                    sl = self.loan(st, ("stale", vid), (-1 - vid, ()), "stale")
                    fields = (self.prog.structs.get(v.ty[1]) if v.ty is not None and v.ty[0] == "named" else None)
                    if fields:
                        held |= {((fname,), sl) for _, fname in fields if fname}
                    else:
                        held.add(((), sl))
                st.vals[vid] = AV("O" if self.sink_text(vid) else "P", (), (), held)
        end = self.run(st, self.fn.body)
        if not end.bottom:
            end = self.run_defers(end, self.fn.line)
            self.params_hold_locals(end, self.fn.line)
            self.pb_check(end)
            # (falling off the end hands back no `sink` parameter whole:
            # `rmoves` says nothing of one)
            if self.pself_of:
                self.rmoves_ret(end, None)
            self.exits.append(end)
            # (falling off the end leaves the frame too: a `sink` parameter
            # still held is released here, as at a `^`)
            self.params_hold_dead(end, self.fn.line, self.exit_drops(end, self.fn.line))
        return self.make_summary()

    def only_elem_replace(self, sm, k):
        """Are all the effects a call has on its argument `k` the
        replacement of an element (a write-back's store)?"""
        effs = [(p, e) for (j, p, e) in sm["effects"] if j == k]
        return bool(effs) and all(e == "replace" and "*" in tuple(p) for p, e in effs)

    def putback_on_every_exit(self):
        """The parameters written back into their slots on every way out
        (agora #870): a guarantee, so an intersection, not a union."""
        outs = [x for _, x in self.rets] + self.exits
        if not outs:
            return set()
        g = set(outs[0].pbd)
        for x in outs[1:]:
            g &= set(x.pbd)
        return g

    def pb_check(self, st):
        """A way out with a borrowed copy's field handed to its reader and
        the copy not written back: the reader and the slot own one value
        (MEMORY.md §7.6, agora #870)."""
        for vid, ln, _ in sorted(st.pb, key=repr):
            self.err(ln, f"a field of {self.fn.vars[vid].name}, a copy of a value its container still holds, "
                         f"hands its old value to the binding that read it, and the copy is not written back")
        st.pb = frozenset()

    def param_roots(self, av, op):
        """The parameters (not captures) the value `av` at operand `op` is,
        or holds a handle of, or holds what they hold."""
        out = set()
        def add(vid):
            if vid in self.pidx and self.fn.modes[self.pidx[vid]] != "cap":
                out.add(self.pidx[vid])
        if op is not None and op[0] == "v":
            add(op[1])
        for a in av.alias:
            add(a[0])
        for _, l in av.held:
            pl = self.param_loan(l)
            if pl and self.fn.modes[pl[0]] != "cap":
                out.add(pl[0])
        return out

    def param_loan(self, lid):
        if lid == TEXT_LOAN:
            # (its summary's word: no parameter's)
            return TEXT_PARAM, (), "text"
        if lid not in self.loans:
            return None
        place, kind = self.loans[lid]
        if kind in ("stale", "pself"):
            return None
        if place[0] in self.hvid:
            # (…of the part that it was read at, where it is known: ph_moved)
            part = place[1] if kind != "heldin" and place[1] not in ((), WHOLE, BY_CLO) else ()
            return self.hvid[place[0]], part_said(part), "heldin" if kind == "heldin" else "held"
        if place[0] in self.pidx:
            pi, p3 = self.pidx[place[0]], tuple(place[1][:3])
            # (…and what its cut there leaves out - and what the cut of the
            # loan's own place left out - for the summary's `deep`, AGORA-1122)
            dl = self.deep.get(lid, frozenset())
            # (the type at the loan's real place: its anchor's, where its
            # place was cut - one end, or not known - and the place's own
            # otherwise)
            ends = {d[2] for d in dl if d[0] is None}
            end = (next(iter(ends)) if len(ends) == 1 else None) if ends else self.ty_of_place(place)
            dt = set(dl)
            if len(place[1]) > 3:
                # (…and a path past the summary's three steps: what its cut
                # leaves out, and its real end, so a caller types below it)
                dt |= self.cut_tails(place, 3, end) | {(None, (), end)}
            for (name, below, e) in dt:
                self.s_deep.add((pi, p3, name, tuple(below), e))
            return pi, p3, kind
        return None

    def same_range(self, lid, ty):
        """Is loan `lid`, in a value of type `ty`, only that the value names the
        elements of a slice a parameter holds, as a slice cut out of that one
        does?  An element given a new value ends it as little as it ends the
        slice; the loan of the slice itself stays.  (nurlc's el_same_range)"""
        if ty is None or ty[0] != "slice" or lid not in self.loans or self.deep.get(lid):
            return False
        (root, path), kind = self.loans[lid][:2]
        return (kind == "handle" and root in self.pidx and bool(path) and path[-1] == "*"
                and self.ty_of_place((root, tuple(path[:-1]))) == ty)

    def held_into(self, vid, held):
        """What goes into variable `vid`, `held` (held_moved).  A lend out of a
        slice of `vid`'s own, `vid` a parameter, is of what that slice viewed
        too, which the parameter came with: that is what it is to the caller.
        Here it is of the element as well, and ends where the element is
        changed.  (nurlc's held_into)"""
        held = frozenset((hp, l) for hp, l in held_moved(held)
                         if not self.same_range(l, self.ty_of_place((vid, tuple(hp)))))
        if vid not in self.pidx:
            return held
        out = set()
        for hp, l in held:
            place, kind = self.loans[l][:2] if l in self.loans else ((None, ()), None)
            if place[0] == vid and kind in ("view", "handle"):
                for n in range(1, len(place[1]) + 1):
                    ty = self.ty_of_place((vid, tuple(place[1][:n])))
                    if ty is not None and ty[0] == "slice":
                        out.add((hp, ph_moved((("ph", vid), (-1 - vid, ()), "held"), tuple(place[1][:n]))))
                        break
            out.add((hp, l))
        return frozenset(out)

    def av_held_into(self, vid, av):
        return av if av is None else AV(av.own, self.loans_into(av.loans, self.fn.vars[vid].ty), av.alias,
                                        self.held_into(vid, av.held), av.call)

    def loans_into(self, loans, ty):
        return frozenset(l for l in loans if not self.same_range(l, ty))

    def store_said(self, j, lid, pl):
        """The store of `lid`, `pl` in the summary, into parameter `j`: of what
        `j` came with itself, the part it was in."""
        if pl[2] != "held" or pl[0] != j:
            return pl
        part = self.loans[lid][0][1]
        return j, () if part in (WHOLE, BY_CLO) else part_said(part), "held"

    def moved_in(self, vid, hp, lid, pl):
        """Is what parameter `vid` came with (`lid`, `pl` in the summary) held
        at `hp` of it, elsewhere in it than where it was, and where there is
        room for a view?"""
        if pl[2] != "held" or ph_in_place(lid):
            return False
        at = self.loans[lid][0]
        ty = self.ty_of_place((vid, tuple(hp)))
        return not (at[0] < 0 and at[1] in (tuple(hp), BY_CLO)) and (ty is None or self.T.view_capable(ty))

    def clo_ret_changes(self, held):
        """Does a closure in `held`, a value handed back, change what it is
        about to be given a copy of?  (nurlc's __clo_ret_changes)"""
        for hp, l in held:
            if not (isinstance(l, tuple) and len(l) == 2 and l[0] == "clo" and hp and hp[-1] in CLO_BODY):
                continue
            body = self.prog.fns.get(l[1])
            ch = {k for (k, _, _) in (self.summ.get(l[1]) or {}).get("effects", ())}
            for hq, m in held:
                if (len(hq) == len(hp) and hq[:-1] == hp[:-1] and hq[-1] not in CLO_BODY and hq[-1].startswith("^")
                        and m in self.loans and self.loans[m][1] == "handle" and int(hq[-1][1:]) in ch
                        and self.param_loan(m)):
                    # (…not of one its environment owns already, which is its
                    # own state: a literal made here owns what it took of this
                    # function, but for its parameters. One that a call handed
                    # back holds a handle only of what it views, whatever its
                    # flag says of where it was made.)
                    v = body.vars[body.params[int(hq[-1][1:])]]
                    if ((getattr(v, "envown", False) or getattr(v, "taken", False))
                            and self.prog.clo_makers.get(l[1]) == self.fn.name and self.param_loan(m)[0] < self.ncap):
                        continue
                    self.err(self.fn.line, f"the closure handed back changes {self.pname(self.loans[m][0])}, and would change a "
                                           f"copy of it: what a closure hands back owns what it reads of what that closure captured")

    def make_summary(self):
        res = "none"
        lends, rholds = set(), set()
        rclos, sclos = set(), set()

        calllends = set()
        if getattr(self.fn, "is_closure", False) and self.fn.ret is not None and self.fn.ret[0] == "closure":
            # (a closure that hands back one that views something it captured
            # gives what it hands back copies of what that only viewed, on
            # every way out: nurlc's __clo_rets_own, AGORA-1989)
            pls = [self.param_loan(l) for av, _ in self.rets for _, l in av.held if l in self.loans]
            if self.fn.name in self.prog.clo_adopts or any(pl and pl[0] < self.ncap for pl in pls):
                self.prog.clo_adopts.add(self.fn.name)
                for av, _ in self.rets:
                    self.clo_ret_changes(av.held)
                self.rets = [(AV("O", (), (), self.closure_owned(av.held)), s) for av, s in self.rets]
        for av, _ in self.rets:
            if av.call and av.loans and av.own in ("L", "O"):
                # (handed back as a call lent it: not the parameter itself;
                # a join with a fresh arm lends it on its other arm)
                for lid in av.loans:
                    pl = self.param_loan(lid)
                    if pl and pl[2] == "handle":
                        calllends.add(pl[0])
            for hp, l in av.held:
                if isinstance(l, tuple) and len(l) == 2 and l[0] == "clo":
                    # the closure bodies the result may run
                    rclos.add((sum_held_path(hp, l), l[1]))
            if av.own in ("O", "P"):
                res = "own" if res in ("none", "own") else res
            elif av.own == "L":
                res = "lent"
            for lid in av.loans:
                pl = self.param_loan(lid)
                if pl:
                    # (what the value itself is: it has no place in the result to name a part for)
                    lends.add((pl[0], (), "held") if pl[2] == "held" else pl)
            for hp, lid in av.held:
                pl = self.param_loan(lid)
                if pl:
                    rholds.add((sum_held_path(hp),) + pl)
        mixed = False
        if res == "own" and lends:
            # its own on some paths, a lend of an argument on others: the
            # caller's result borrows that argument (answered per call,
            # MEMORY.md §7.6 "Call results")
            res = "lent"
        if res == "lent" and self.ret_fresh:
            # (…and is the caller's own on the calls that made it fresh:
            # what holds it releases it there)
            mixed = True
        if self.fn.ret is not None and self.T.is_scalar(self.fn.ret):
            res = "none"
        if res == "lent" and not lends:
            res = "own"
        stores = set()
        left_gone = set()
        # the parameters that go back, on some way out, still holding what
        # they held when the function was entered: one it gives a new value
        # on every path holds none of it
        keeps = set()
        for st in [s for _, s in self.rets] + self.exits:
            for vid, j in self.pidx.items():
                av = st.vals.get(vid)
                if av is not None and any(
                        l in self.loans and self.loans[l][1] == "held" and self.loans[l][0][0] == -1 - vid
                        for _, l in av.held):
                    keeps.add(j)
            for (gv, gp) in st.gone:
                if gv in self.pidx and (self.fn.modes[self.pidx[gv]] == "inout" or (
                        self.fn.modes[self.pidx[gv]] == "cap" and getattr(self.fn.vars[gv], "byref", False))):
                    # a part taken out of an `inout` parameter and not given
                    # a value again: the caller's binding goes back without it
                    left_gone.add((self.pidx[gv], tuple(gp)[:3]))
            for vid, j in self.pidx.items():
                av = st.vals.get(vid)
                if av is None:
                    continue
                if vid in self.stale_caps and av.own in ("M", "X"):
                    # (a capture taken by pointer that goes back moved on
                    # some way out: the body takes the binding's value over)
                    self.s_consumes.add(j)
                for hp, lid in av.held:
                    if isinstance(lid, tuple) and len(lid) == 2 and lid[0] == "clo":
                        sclos.add((j, sum_held_path(hp, lid), lid[1]))
                        continue
                    pl = self.param_loan(lid)
                    if pl and not (pl[2] in ("held", "heldin") and pl[0] == j
                                   and not self.moved_in(vid, hp, lid, pl)):
                        stores.add((j, sum_held_path(hp)) + self.store_said(j, lid, pl))
        stores |= self.s_unw_stores
        sclos |= self.s_unw_sclos
        consumes = set(self.s_consumes) | {k for k, m in enumerate(self.fn.modes) if m == "sink"}
        # (…and every parameter codegen takes over at the call: the inferred
        # `sink`s it compiled this function with - the walk's `sink=` answer,
        # a fact of the code that stands with its refusals off. An option
        # parameter's payload the body falls off with is one, AGORA-877)
        ncap = getattr(self.fn, "ncap", 0)
        ws = getattr(self.prog, "walk_sums", {}).get(self.fn.name, {})
        for w in re.findall(r"\d+", ws.get("sink", "")):
            k = int(w) + ncap
            if k < len(self.fn.modes) and self.fn.modes[k] != "cap":
                consumes.add(k)
        # the closure parameters of whose results this says something (rets_of; nurlc's __rets_named)
        np = len(self.fn.params)
        rets = ({k - np for k in self.s_invokes if k >= np} | {x[0] - np for x in self.s_cloargs if x[0] >= np}
                | {x[1] for x in rholds if of_ret(x[2])} | {x[2] for x in stores if of_ret(x[3])}
                | {x[0] for x in self.s_releases if of_ret(x[1])})
        return {"modes": list(self.fn.modes), "res": res, "lends": sorted(lends), "rholds": sorted(rholds),
                "twice": sorted(self.s_twice),
                "effects": sorted(self.s_effects), "stores": sorted(stores),
                "consumes": sorted(consumes), "elems": sorted(self.s_elems),
                "invokes": sorted(self.s_invokes), "cloargs": sorted(self.s_cloargs), "cloends": sorted(self.s_cloends), "rets": sorted(rets),
                "knot": sorted(self.s_knot), "given": sorted(self.s_given),
                "detaches": sorted(self.s_detaches), "shares": sorted(self.s_shares),
                "regions": sorted(self.s_regions), "selfholds": sorted(self.s_selfholds),
                "deep": sorted(self.s_deep, key=repr),
                "rclos": sorted(rclos), "sclos": sorted(sclos), "calllends": sorted(calllends),
                "gone": sorted(left_gone), "mixed": [1] if mixed else [], "stale": sorted(self.s_stale),
                "gives": sorted(self.s_gives),
                "credits": sorted(self.s_credits), "keeps": sorted(keeps), "catches": sorted(self.s_catches),
                "releases": sorted(self.s_releases), "after": sorted(self.s_after),
                "putback": sorted(self.putback_on_every_exit()), "rmoves": sorted(self.s_rmoves, key=repr)}


def initial_summary(prog, fn):
    T = Types(prog)
    # (a view - a raw string, a slice - is no value of its own until a
    # return says so: a string literal handed back is static, owned by
    # nobody; summaries only grow, so a body that returns an owned one
    # raises it)
    return {"modes": list(fn.modes), "res": "none" if fn.ret is None or T.is_scalar(fn.ret) or fn.ret[0] in VIEW_TYPES else "own",
            "lends": [], "rholds": [], "effects": [], "stores": [],
            "consumes": [k for k, m in enumerate(fn.modes) if m == "sink"], "elems": [], "invokes": [],
            "cloargs": [], "cloends": [], "rets": [], "knot": [], "given": [], "regions": [], "selfholds": [], "rclos": [], "sclos": [], "detaches": [], "shares": [],
            # (known to be none so far: a caller walked before it does not take it for a
            # declared one, callee_releases)
            "releases": []}


def callees_first(prog):
    """The functions of the program, each after those that it may run or whose body it makes a
    closure of: lists of those that go round together (Tarjan)."""
    def below(name):
        out, todo = {}, [prog.fns[name].body]
        while todo:
            x = todo.pop()
            if isinstance(x, tuple) and len(x) > 1 and x[0] in ("call", "closure") and isinstance(x[1], str):
                out.update(dict.fromkeys([x[1], *getattr(prog, "virt", {}).get(x[1], ())]))
            if isinstance(x, (tuple, list)):
                todo.extend(x)
        return [n for n in out if n in prog.fns]

    order, at, low, stack, on = [], {}, {}, [], set()
    for first in prog.fns:
        todo = [(first, None)] if first not in at else []
        while todo:
            name, rest = todo.pop()
            if rest is None:
                at[name] = low[name] = len(at)
                stack.append(name)
                on.add(name)
                rest = iter(below(name))
            for n in rest:
                if n not in at:
                    todo += [(name, rest), (n, None)]
                    break
                if n in on:
                    low[name] = min(low[name], low[n])
            else:
                if low[name] == at[name]:
                    i = stack.index(name)
                    order.append(stack[i:])
                    on.difference_update(stack[i:])
                    del stack[i:]
                if todo:
                    up = todo[-1][0]
                    low[up] = min(low[up], low[name])
    return order


def check_program(prog):
    if getattr(prog, "unknown_flags", 0):
        # (what the flag says of the ownership is not known here)
        from ir import Unsupported
        raise Unsupported(f"variable flag {prog.unknown_flags}: this nurlc is newer than tools/ncore")
    if getattr(prog, "old_ir", False):
        from ir import Unsupported
        raise Unsupported("the core IR of an older nurlc: build the one of this tree")
    PRIMS.clear()
    PRIMS.update(getattr(prog, "prims", {}))
    summ = {name: initial_summary(prog, fn) for name, fn in prog.fns.items()}
    # (until no summary changes: they only grow - AGORA-1448. So each function is walked after
    # those that it calls and the closures that it makes: what is not known of one yet is taken
    # for the worst, and stays said)
    def grow(name):
        merged = merge_summary(summ[name], FnCheck(prog, prog.fns[name], summ, final=False).check())
        changed, summ[name] = merged != summ[name], merged
        return changed

    order = callees_first(prog)
    for names in order:
        while any([grow(name) for name in names]) and len(names) > 1:
            pass
    while any([grow(name) for names in order for name in names]):
        pass
    errors = []
    T = Types(prog)
    trusted = getattr(prog, "trusted", ())
    for name, fn in prog.fns.items():
        if name in trusted:
            continue
        fc = FnCheck(prog, fn, summ, final=True)
        sm = fc.check()
        errors += fc.errors
        # (a lend of a whole plain parameter is that parameter handed back:
        # its flag says per run whether the caller gets it back owned, as
        # for `^ p`; a part of it, a view, a `sink` parameter or a closure
        # is a lend the caller could not keep, agora #876)
        def whole_back(k, path, kind):
            # the parameter itself, a plain by-value one (not `sink`, not a
            # closure), handed back as a handle: codegen answers per run by
            # its flag (`^ p`)
            ty = fn.vars[fn.params[k]].ty if k < len(fn.params) else None
            # (…or a `sink` one handed back whole - as a handle, or a raw
            # string or slice as the view it is: the function's own value,
            # owned by the caller once handed back, `@ keep sink [i a → [i
            # { ^ a }`; a part of it, a view into it, stays a lend)
            if (not path and k < len(fn.modes) and fn.modes[k] == "sink" and ty is not None
                    and ty[0] != "closure" and (kind == "handle" or (kind == "view" and ty[0] in VIEW_TYPES))):
                return True
            # (…or what a `sink` parameter holds, handed on whole - the raw
            # string a `sink ?s` holds: none of the parameter's own storage)
            if (not path and k < len(fn.modes) and fn.modes[k] == "sink" and ty is not None
                    and kind == "held"):
                return True
            return (not path and kind == "handle" and k < len(fn.modes) and fn.modes[k] != "sink"
                    and ty is not None and ty[0] not in VIEW_TYPES and ty[0] != "closure")
        lent = {k for (k, path, kind) in sm["lends"] if not whole_back(k, path, kind)} & set(sm["consumes"])
        kept = {k for k in sm.get("calllends", ()) if k in sm["consumes"] and fn.modes[k] != "sink"}
        # (A value that has a copy is copied where the function takes the
        # parameter over, as any part of it is: nurlc's ret_of_taken, AGORA-1577.)
        if (fn.ret is not None and fn.ret[0] not in VIEW_TYPES and T.owning(fn.ret) and T.copyable(fn.ret)
                and not prog.fn_flags.get(name, 0) & 1 and not getattr(fn, "is_closure", False)
                # (but for a payload out of a value with a destructor of its own)
                and not any(k in lent and path and str(path[0]).startswith("#") and k < len(fn.params)
                            and (fn.vars[fn.params[k]].ty or ("?",))[0] == "named"
                            and ("drop__" + str(fn.vars[fn.params[k]].ty[1])) in prog.fns
                            for (k, path, kind) in sm["lends"])):
            kept, lent = set(), set()
        if kept:
            # what a callee lent out of a parameter this function keeps on
            # another path: the parameter is released there, and no copy of
            # the lend was asked for (MEMORY.md §7.6)
            errors.append((name, fn.line, "hands back what a call lends out of a parameter it takes over on another path"))
        # (…and an ELEMENT of one, with or without a copy: a loop's element,
        # a payload of what `vec_get` lent - a field is copied back for the
        # struct's own destructor, an element is not; agora #765, #677)
        elif lent and fn.ret is not None and (not T.copyable(fn.ret) or any(
                k in sm["consumes"] and fn.modes[k] != "sink" and ("*" in path or (
                    # (…or a payload of a parameter whose type has a
                    # destructor of its own: handed back with no copy,
                    # agora #641)
                    path and str(path[0]).startswith("#") and k < len(fn.params)
                    and (fn.vars[fn.params[k]].ty or ("?",))[0] == "named"
                    and ("drop__" + str(fn.vars[fn.params[k]].ty[1])) in prog.fns))
                for (k, path, kind) in sm["lends"])):
            # the caller cannot both keep an argument the result borrows
            # and have handed it over
            errors.append((name, fn.line, "hands back what it may lend out of a parameter it takes over on another path"))
        if any(kind == "view" and k in sm["consumes"] and k < len(fn.modes) and fn.modes[k] == "sink"
               for (j, dp, k, p, kind) in sm["stores"]):
            # a view of a `sink` parameter kept in what the caller holds (a
            # raw string pushed into the caller's Vec of views): the
            # function releases the parameter on the way out, and the
            # caller reads the view after (MEMORY.md §2.13)
            errors.append((name, fn.line, "keeps, in storage the caller holds, a view of a sink parameter it releases"))
        if (name.endswith("_clone") or name.endswith("_share")) and sm["res"] == "lent":
            # a handle's copy hook makes a value of its own (§7.6)
            errors.append((name, fn.line, "a copy hook hands its argument back, whole or in part"))
        # (a closure value it captured, handed back whole, is that closure: a
        # copy of its handle, its environment the one it has, and the
        # caller's result is lent out of the capture - the call's rule
        # below, `ret_lends_capture`; agora #838)
        if (getattr(fn, "is_closure", False) and fn.ret is not None and not T.copyable(fn.ret)
                and fn.ret[0] != "closure"):
            ncap = getattr(fn, "ncap", 0)
            if any(k < ncap and kind == "handle" for (k, _, kind) in sm["lends"]):
                # a closure's result is its caller's own: what it lends out
                # of a capture has to be copied, and this cannot be
                # (MEMORY.md §7.5)
                errors.append((name, fn.line, "a closure hands back, out of what it captured, a value it cannot copy"))
        # (what an argument or a capture holds, handed on by value, is a
        # view only where its type has room for one)
        ncap_ = getattr(fn, "ncap", 0)
        # (…and what it leaves one ARGUMENT holding of another is followed
        # where the call that runs it is seen: closure_arg_effects. A
        # capture left holding something, or held by an argument, is not.)
        # (An `inout` argument - or a field of one - given a capture or
        # another argument whole is given a copy of it, where its type has
        # one: it holds nothing of where the value came from. A capture taken by pointer is given
        # the handle itself - agora #864.)
        real = [x for x in sm["stores"]
                if not (x[4] == "held" and x[2] < len(fn.params)
                        and not T.view_capable(fn.vars[fn.params[x[2]]].ty))
                # (…nor what a capture taken by value holds: that is known
                # where the closure is made, and judged there - make_closure,
                # by what the captured value holds then)
                and not (x[4] == "held" and x[2] < ncap_
                         and not getattr(fn.vars[fn.params[x[2]]], "byref", False))
                # (…nor where the place it is stored in has no room for one)
                and not (x[4] == "held" and x[0] < len(fn.params)
                         and not T.view_capable(T.at(fn.vars[fn.params[x[0]]].ty, x[1]), ()))
                # (…nor what it leaves a capture taken by pointer holding of
                # another capture: the closure points into the frame that
                # made it, and the binding is given it where it runs -
                # run_closures; the engine's cap_to_ref, agora #887)
                and not (x[0] < ncap_ and x[2] < ncap_ and (x[0] != x[2] or x[4] == "held")
                         and getattr(fn.vars[fn.params[x[0]]], "byref", False))
                # (…nor what an `inout` argument came with, moved about in it:
                # the caller of a closure it does not know takes it that it
                # was, opaque_changes)
                and not (x[4] == "held" and x[0] >= ncap_ and x[0] == x[2])
                and not (x[4] == "handle" and x[0] >= ncap_ and not x[3]
                         and T.at(fn.vars[fn.params[x[0]]].ty, x[1]) is not None
                         and T.at(fn.vars[fn.params[x[0]]].ty, x[1])[0] not in VIEW_TYPES
                         and T.copyable(T.at(fn.vars[fn.params[x[0]]].ty, x[1])))
                and (x[0] < ncap_ or x[2] < ncap_ or fn.modes[x[0]] == "inout")]
        if getattr(fn, "is_closure", False) and real:
            # a closure's type does not say what running it stores, so
            # nothing where it runs would follow a view it leaves in a
            # capture or in an argument (MEMORY.md §2.11)
            errors.append((name, fn.line, "a closure leaves a capture or an argument holding a view"))
    return errors, summ


def tuple_ify(x):
    if isinstance(x, (list, tuple)):
        return tuple(tuple_ify(i) for i in x)
    return x


def boxed_path(p, path):
    """Where part `path` of parameter `p` of a method of a boxed type is in the object that boxes
    it: for the receiver, in the box.  (nurlc's __boxed_path)"""
    path = tuple(path)
    return path if p != 0 or path[:1] == ANY_PART or of_ret(path) else (("*",) + path)[:PATH_MAX]


def boxed_facts(sm):
    """The summary `sm` of a method of a boxed type as of the object that boxes it.  (nurlc's
    __virt_facts)"""
    out = dict(sm)
    def at(key, n):
        return [x[:n + 1] + (boxed_path(x[n], x[n + 1]),) + x[n + 2:] for x in map(tuple, sm.get(key, ()))]
    for key in ("lends", "effects", "deep", "gone", "releases"):
        out[key] = at(key, 0)
    out["rholds"], out["cloargs"] = at("rholds", 1), at("cloargs", 2)
    out["stores"] = [(j, boxed_path(j, jp), k, boxed_path(k, kp), kind) for (j, jp, k, kp, kind) in sm.get("stores", ())]
    return out


def merge_summary(a, b):
    """Summaries only grow, so the fixpoint terminates."""
    order = {"none": 0, "own": 1, "lent": 2}
    out = {"modes": a["modes"], "res": a["res"] if order[a["res"]] >= order[b["res"]] else b["res"]}
    for key in ("lends", "rholds", "effects", "stores", "consumes", "elems", "invokes", "cloargs", "cloends", "rets", "knot", "given", "regions", "selfholds", "rclos", "sclos", "calllends", "detaches", "shares", "gone", "mixed", "stale", "credits", "keeps", "catches", "releases", "after", "putback", "twice", "deep", "rmoves", "gives"):
        out[key] = sorted(set(map(tuple_ify, a.get(key, ()))) | set(map(tuple_ify, b.get(key, ()))), key=repr)
    return out
