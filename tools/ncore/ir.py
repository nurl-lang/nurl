# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The core IR as check.py reads it, and the program it belongs to
(AGORA-441 prototype). nurlc builds the IR (`nurlc --emit-core`,
docs/dev/CORE_IR.md); fromnurlc.py reads it into these forms. This reader
has no front end of its own: a second one, mirroring nurlc's, went in
AGORA-1046 (the owner's rule: no Python mirror of a NURL component).

Core IR
  operand  ('v', vid, path)   a place read      ('c', ty)  a constant
  rvalue   ('use', op) | ('call', fname, [op], site) | ('agg', ty, variant, [op], site)
           | ('scalar', [op]) | ('payload', op, variant, idx)
  stmt     ('let', vid, rv|None, ln)  ('assign', (vid, path), rv, ln)  ('eval', rv, ln)
           ('if', op, [stmt], [stmt], ln)   ('match', op, [(variant, [stmt])], ln)
           ('while', [stmt], op, [stmt], ln)  ('foreach', vid, op, [stmt], ln)
           ('ret', op|None, ln)  ('break', ln)  ('continue', ln)
           ('scope', [stmt], ln)  ('drop', vid, ln)
  path     a tuple of: field name | '*' (an element) | '#<variant><idx>' (a payload)
"""


class Unsupported(Exception):
    """A construct the checker does not model: the probe is skipped and named."""


def payload_ty(vs, step):
    """The type of payload step `step` (`#V0`: the variant and the payload's
    number) of an enum with the variants `vs`; None for one it has not. The
    number may have two digits (a variant of more than ten payloads)."""
    for k in range(1, len(step) - 1):
        num, var = step[-k:], step[1:-k]
        if not num.isdigit():
            break
        if var in vs and int(num) < len(vs[var]) and num == str(int(num)):
            return vs[var][int(num)]
    return None


class ParseError(Exception):
    """nurlc's core IR not in the form fromnurlc.py reads."""


# The buffers of a raw function's parameter are told apart up to this many
# (Types.buffers; nurlc's BUFS_MAX).
BUFS_MAX = 256
# …and looked for in this many of its parts (nurlc's BUFS_SEEN_MAX).
BUFS_SEEN_MAX = 4096

SCALARS = {"i", "u", "f", "b", "i8", "i16", "i32", "u16", "u32", "u64", "f32",
           "u8", "v"}


class Var:
    __slots__ = ("id", "name", "ty", "kind", "line", "depth", "mut", "blk", "byref", "carried",
                 "handon", "slot", "kept", "cpcopy", "taken", "agglend", "aggcopy", "aggpcopy", "aggdyn", "envown", "unlinked", "second", "given", "iocap", "flagcap")

    def __init__(self, vid, name, ty, kind, line, depth):
        self.id, self.name, self.ty, self.kind, self.line, self.depth = vid, name, ty, kind, line, depth
        self.mut = False
        self.blk = None       # the value block's temporary, for a binding the block made
        self.byref = False    # a closure body's capture taken by pointer
        self.carried = False  # a temporary of a join's arm that lives to the end of the join's statement
        self.handon = False   # the literal a `\` try hands its failure on in (nurlc's IR only)
        self.slot = False     # a call's option temporary whose payload codegen takes out of its slot (nurlc's IR only)
        self.second = False  # a closure binding given an owner's closure that stays that one's: a second name of it
        self.unlinked = False  # a binding of a call's result codegen linked to no owner (nurlc's IR only, AGORA-1005)
        self.cpcopy = False   # a value codegen copied into a by-pointer capture where its call lent (nurlc's IR only, agora #884)
        self.taken = False    # a capture the closure's env takes over (nurlc's IR only: capture flag 4, agora #868, #887)
        self.given = False    # a handle capture the body gives away, moved into the env where the closure is made (nurlc's IR only: capture flag 64, AGORA-1524)
        self.iocap = False    # a capture of an `inout` parameter that has a copy: what the body hands on of it is one (nurlc's IR only: capture flag 32768, AGORA-1526)
        self.aggcopy = False  # a literal codegen copied every field into that it was given lent (nurlc's IR only, AGORA-1577)
        self.aggpcopy = False  # …and the parameters it names whole
        self.aggdyn = False  # a returned literal over a parameter named whole and other lends: codegen copied those where the function takes that one over
        self.flagcap = False  # a capture with its binding's drop flag, of a closure that stays in the frame (nurlc's IR only: capture flag 8192, CORE_VF_FLAGCAP)
        self.agglend = False  # a returned literal codegen built without copying a field it was given lent (nurlc's IR only, agora #907)
        self.envown = False   # a handle capture a returned closure's env owns (nurlc's IR only: capture flag 2048, AGORA-978); the engine does not ask it

    def __repr__(self):
        return f"{self.name}#{self.id}"


def is_slc(ty):
    """An owned slice `[T`: a "vec" written as a literal of its elements."""
    return ty is not None and ty[0] == "vec" and len(ty) > 2


class FnIR:
    def __init__(self, name, line):
        self.name = name
        self.line = line
        self.params = []      # vids
        self.modes = []
        self.ret = None
        self.body = []
        self.vars = {}


class Program:
    def __init__(self):
        self.structs = {}     # name -> [(ty, fname)]
        self.enums = {}       # name -> [(variant, [ty])]
        self.sigs = {}        # user fn name -> (tparams, params, ret)
        self.fns = {}         # name -> FnIR
        self.lib_sigs = {}    # stdlib fn name -> (tparams, params, ret)
        self.clo_makers = {}  # closure literal -> the function it is written in
        self.clo_adopts = set()  # closures whose results are given copies of what they only viewed


# ---------------------------------------------------------------- types
def norm(ty):
    if ty is None:
        return None
    k = ty[0]
    if k == "named":
        if ty[1] == "String":
            return ("String",)
        if ty[1] == "Vec":
            return ("vec", norm(ty[2][0])) if ty[2] else ("vec", ("tvar", "?"))
        # (with a type argument: the library's; a program's own struct of
        # that name has none, and is a struct)
        if ty[1] == "Slice" and ty[2]:
            return ("slice", norm(ty[2][0]))
        if ty[1] == "Box" and ty[2]:
            return ("box", norm(ty[2][0]))
        return ("named", ty[1], tuple(norm(a) for a in ty[2]))
    if k in ("vec", "slice", "box", "opt", "ptr"):
        return (k, norm(ty[1])) + ty[2:]
    if k == "res":
        return ("res", norm(ty[1]), norm(ty[2]))
    return ty


def subst(ty, env):
    if ty is None:
        return None
    if ty[0] == "tvar":
        return env.get(ty[1], ty)
    if ty[0] == "named":
        if ty[1] in env and not ty[2]:
            return env[ty[1]]
        return ("named", ty[1], tuple(subst(a, env) for a in ty[2]))
    if ty[0] in ("vec", "slice", "box", "opt", "ptr"):
        return (ty[0], subst(ty[1], env)) + ty[2:]
    if ty[0] == "res":
        return ("res", subst(ty[1], env), subst(ty[2], env))
    return ty


def unify(pt, at, env, tparams):
    """Bind type variables of a parameter type pt from an argument type at."""
    if pt is None or at is None:
        return
    if pt[0] == "tvar" and pt[1] in tparams:
        env.setdefault(pt[1], at)
        return
    if pt[0] == "named" and pt[1] in tparams and not pt[2]:
        env.setdefault(pt[1], at)
        return
    if pt[0] == at[0] and pt[0] in ("vec", "slice", "box", "opt", "ptr"):
        unify(pt[1], at[1], env, tparams)


INF = float("inf")


class Types:
    def __init__(self, prog):
        self.prog = prog
        self._memo = {}
        self._low = INF

    def _named(self, q, name, seen, cyc, walk):
        """A named type's answer to the question q, asked inside of the
        named types `seen`: one met again answers `cyc`.  Where no type met
        again inside it was one of `seen` (the lowest place on the stack a
        type met again was at, `_low`, is its own or deeper), the answer is
        the one asked from outside, and kept: each named type is walked
        once per question, not once per path to it (a struct of eight
        fields eight deep was 8^8 walks).  An answer kept that way is the
        one the question asked inside reaches as well: the question is
        whether a leaf answering it is reachable from where it was asked,
        and a cycle through one of `seen` is reached from that type too."""
        if name in seen:
            i = seen.index(name)
            if i < self._low:
                self._low = i
            return cyc
        memo = self._memo.setdefault(q, {})
        if name in memo:
            return memo[name]
        was, self._low = self._low, INF
        r = walk(seen + (name,))
        d = len(seen)
        if self._low >= d:
            memo[name] = r
            self._low = was
        else:
            self._low = min(was, self._low)
        if not seen:
            self._low = was
        return r

    def is_scalar(self, ty, seen=()):
        if ty is None:
            return True
        k = ty[0]
        if k in SCALARS or k == "ptr":
            return True
        if k == "named" and self.drops(ty[1]):
            return False      # one that drops has an owner, numbers only or not (AGORA-1465)
        if k == "named":
            return self.all_scalar(ty[1], seen)
        if k == "opt":
            return self.is_scalar(ty[1], seen)
        if k == "tvar":
            return False
        return False

    def all_scalar(self, name, seen=()):
        """Are the fields (or the variants' payloads) of this type all numbers?"""
        if name in self.prog.enums:
            return self._named("scalar", name, seen, False, lambda ns: all(
                all(self.is_scalar(t, ns) for t in tys) for _, tys in self.prog.enums[name]))
        if name in self.prog.structs:
            return self._named("scalar", name, seen, False, lambda ns: all(
                self.is_scalar(t, ns) for t, _ in self.prog.structs[name]))
        return False

    def drops(self, name):
        """Has a value of this named type something to release?  nurlc's own
        answer; a type nurlc said nothing of has not."""
        known = getattr(self.prog, "clonable", ()), getattr(self.prog, "unclonable", ())
        return any(name in k for k in known) and name not in getattr(self.prog, "nodrop", ())

    def owns_itself(self, name):
        """Is a value of this named type something to release whatever its
        fields hold: a destructor of its own, which runs once per value?  It
        drops and has no copy, or its fields are numbers only (AGORA-1465)."""
        return self.drops(name) and (name in getattr(self.prog, "unclonable", ()) or self.all_scalar(name))

    def copyable(self, ty, seen=()):
        """May a lent value of this type be copied implicitly where it escapes
        its source (docs/MEMORY.md §2.2)?  Owning handles yes, raw views no."""
        if self.is_scalar(ty):
            return True
        k = ty[0]
        if k == "String":
            return True
        # nurlc's own answer for a named type (a library handle's copy is a
        # share of it, a struct's a copy of each field)
        if k == "named" and ty[1] in getattr(self.prog, "clonable", ()):
            return True
        if k == "named" and ty[1] in getattr(self.prog, "unclonable", ()):
            return False
        ans = getattr(self.prog, "copy_answer", None)
        if ans and k in ("vec", "box", "opt", "res") and ty in ans:
            return ans[ty]
        if k == "res":
            return self.copyable(ty[1], seen) and self.copyable(ty[2], seen)
        if k in ("vec", "box", "opt"):
            return self.copyable(ty[1], seen)
        # (a type that holds itself: as copyable as the rest of it)
        if k == "named" and ty[1] in self.prog.structs:
            return self._named("copyable", ty[1], seen, True, lambda ns: all(
                self.copyable(t, ns) for t, _ in self.prog.structs[ty[1]]))
        if k == "named" and ty[1] in self.prog.enums:
            return self._named("copyable", ty[1], seen, True, lambda ns: all(
                all(self.copyable(t, ns) for t in tys) for _, tys in self.prog.enums[ty[1]]))
        if k == "named" and ty[1] in seen:
            return True
        return False

    def nodrop(self, ty):
        """Is there nothing to release in a value of this type: a struct or
        an enum of views and numbers, an option or a result of such?"""
        if ty is None:
            return False
        if ty[0] == "named":
            return ty[1] in getattr(self.prog, "nodrop", ())
        if ty[0] in ("opt", "res"):
            ps = ty[1:2] if ty[0] == "opt" else ty[1:3]
            return (all(p is not None and (self.is_scalar(p) or self.nodrop(p)) for p in ps)
                    and not all(self.is_scalar(p) for p in ps))
        return False

    def wraps_text(self, ty):
        """Is this an option or a result of raw strings, or of one and of
        what owns nothing?"""
        if ty is None or ty[0] not in ("opt", "res"):
            return False
        ps = ty[1:2] if ty[0] == "opt" else ty[1:3]
        return (all(p is not None and (p[0] == "s" or self.is_scalar(p) or self.nodrop(p)) for p in ps)
                and any(p[0] == "s" for p in ps))

    def owning(self, ty, seen=()):
        """Does a value of this type own heap memory when it is an owner?"""
        if self.is_scalar(ty):
            return False
        k = ty[0]
        if k in ("String", "vec", "box", "slice"):
            return True
        if k == "s":
            return True   # an owned raw string (nurl_str_cat) owns; a view does not
        if k == "opt":
            return self.owning_part(ty[1], seen)
        if k == "res":
            # (a result whose success or error payload owns memory: as
            # `owns_handle` already reads it)
            return any(self.owning_part(t, seen) for t in ty[1:3])
        if k == "named" and ty[1] in getattr(self.prog, "nodrop", ()):
            return False      # nurlc's own answer: it has nothing to release
        if k == "named" and ty[1] in getattr(self.prog, "handle_elem", ()):
            return True       # a library handle owns its block
        if k == "named" and self.owns_itself(ty[1]):
            return True
        if k == "named" and ty[1] in self.prog.structs:
            return self._named("owning", ty[1], seen, False, lambda ns: any(
                self.owning_part(t, ns) for t, _ in self.prog.structs[ty[1]]))
        if k == "named" and ty[1] in self.prog.enums:
            return self._named("owning", ty[1], seen, False, lambda ns: any(
                any(self.owning_part(t, ns) for t in tys) for _, tys in self.prog.enums[ty[1]]))
        if k == "named" and str(ty[1]).startswith("dyn."):
            return True       # a trait object: its box is its own (AGORA-877)
        return False

    def owning_part(self, ty, seen=()):
        """...as a part of another value: a closure too, whose environment is
        released with the value that holds it (one by itself is a copy
        wherever a call or a name hands it on). AGORA-1823"""
        return ty is not None and (ty[0] == "closure" or self.owning(ty, seen))

    def owns_handle_part(self, ty, seen=()):
        return ty is not None and (ty[0] == "closure" or self.owns_handle(ty, seen))

    def has_empty(self, ty):
        """Is there a value of this type that drops nothing (nurlc's
        __empty_value)?  None of a type with a destructor and no copy; `F` of
        an option; of a result, one arm's."""
        if ty is None or self.is_scalar(ty) or ty[0] in ("opt", "slice", "s"):
            return True
        if ty[0] == "res":
            return self.has_empty(ty[1]) or self.has_empty(ty[2])
        return self.copyable(ty) or not self.owning(ty)

    def owns_handle(self, ty, seen=()):
        """Does a value of this type hold a handle of its own - not only
        views (`s`, a slice), which a copy shares?"""
        if ty is None or self.is_scalar(ty):
            return False
        k = ty[0]
        if k in ("s", "slice"):
            return False
        if k == "opt":
            return self.owns_handle_part(ty[1], seen)
        if k == "res":
            return self.owns_handle_part(ty[1], seen) or self.owns_handle_part(ty[2], seen)
        if k == "named" and ty[1] not in getattr(self.prog, "handle_elem", ()) and self.owns_itself(ty[1]):
            return True
        # (a type met again answers as an owner does)
        if k == "named" and ty[1] not in getattr(self.prog, "handle_elem", ()):
            cyc = self.owning(ty) if ty[1] in seen else False
            if ty[1] in self.prog.structs:
                return self._named("owns_handle", ty[1], seen, cyc, lambda ns: any(
                    self.owns_handle_part(t, ns) for t, _ in self.prog.structs[ty[1]]))
            if ty[1] in self.prog.enums:
                return self._named("owns_handle", ty[1], seen, cyc, lambda ns: any(
                    any(self.owns_handle_part(t, ns) for t in tys) for _, tys in self.prog.enums[ty[1]]))
        return self.owning(ty)

    def has_udrop(self, ty):
        """Does a value of this type run, where it is released, a destructor
        that may read the views it holds?  nurlc's own answer for a named
        type (the `d` flag: a `% Drop` of the program's own anywhere in it,
        a library handle asked by its type arguments), followed through the
        types this reader spells out."""
        if ty is None or self.is_scalar(ty):
            return False
        k = ty[0]
        if k in ("vec", "box", "opt"):
            return self.has_udrop(ty[1])
        if k == "res":
            return self.has_udrop(ty[1]) or self.has_udrop(ty[2])
        if k == "named" and any(self.has_udrop(a) for a in getattr(self.prog, "containers", {}).get(ty[1], ())):
            # (a container of the library's that is no handle, a HashMap, by what it is one of)
            return True
        return k == "named" and ty[1] in getattr(self.prog, "udrop", ())

    def shared_in(self, ty, seen=()):
        """The shared handle types (an Rc, an Arc, a program handle whose
        copy is a share) a value of this type may reach."""
        if ty is None or self.is_scalar(ty):
            return set()
        k = ty[0]
        if k in ("vec", "box", "opt", "slice"):
            return self.shared_in(ty[1], seen)
        if k == "res":
            return self.shared_in(ty[1], seen) | self.shared_in(ty[2], seen)
        if k != "named":
            return set()
        return set(self._named("shared_in", ty[1], seen, frozenset(), lambda ns: self._shared_named(ty[1], ns)))

    def _shared_named(self, name, seen):
        out = {name} if name in getattr(self.prog, "shared", ()) else set()
        he = getattr(self.prog, "handle_elem", {}).get(name)
        if he is not None:
            return frozenset(out | self.shared_in(he, seen))
        for t, _ in self.prog.structs.get(name, ()):
            out |= self.shared_in(t, seen)
        for _, tys in self.prog.enums.get(name, ()):
            for t in tys:
                out |= self.shared_in(t, seen)
        return frozenset(out)

    def view_capable(self, ty, seen=()):
        """Can a value of this type hold a view or a borrowed handle at all
        (a raw string, a slice, a closure, a pointer, anywhere in it)?"""
        if ty is None:
            return True
        # (the parts first, a number last: is_scalar counts a pointer - and
        # a struct or option of pointers - as a number, but what one points
        # at may be anyone's storage; nurlc's __ty_holds_view asks for a
        # pointer anywhere in the value)
        k = ty[0]
        if k in ("s", "slice", "closure", "ptr"):
            return True
        if k == "String":
            return False
        if k in ("vec", "box", "opt"):
            return self.view_capable(ty[1], seen)
        if k == "res":
            return self.view_capable(ty[1], seen) or self.view_capable(ty[2], seen)
        if k == "named":
            return self._named("view_capable", ty[1], seen, False, lambda ns: self._view_capable_named(ty[1], ns))
        if self.is_scalar(ty):
            return False
        return True

    def _view_capable_named(self, name, nseen):
        he = getattr(self.prog, "handle_elem", {}).get(name)
        if he is not None:
            return self.view_capable(he, nseen)
        if name in self.prog.structs:
            return any(self.view_capable(t, nseen) for t, _ in self.prog.structs[name])
        if name in self.prog.enums:
            return any(any(self.view_capable(t, nseen) for t in tys) for _, tys in self.prog.enums[name])
        return True

    def field(self, ty, name):
        if ty and ty[0] == "named" and ty[1] in self.prog.structs:
            for i, (fty, fname) in enumerate(self.prog.structs[ty[1]]):
                if fname == name:
                    return norm(fty), name
        return None, None

    def at(self, ty, path):
        """The type of the place `path` inside a value of type `ty`."""
        for p in path:
            if ty is None:
                return None
            if p == "*":
                ty = self.elem(ty)
            elif p.startswith("#"):
                vs = self.variants(ty)
                if not vs:
                    return None
                ty = payload_ty(dict(vs), p)
            elif ty[0] in ("slice", "String", "vec"):
                # (a container's own field is its length: a number)
                ty = ("i",)
            else:
                ty, _ = self.field(ty, p)
        return ty

    def buffers(self, ty, named):
        """The buffers a value of this type holds in itself, each by the path
        of its owner: a Vec's, a String's, a Box's, a handle's payload, in a
        field, an option, a variant, however deep. Not one inside an element
        of another; nor what a handle shares that two threads may use at
        once, which nothing changes under a borrow (an Arc's payload, a
        Locked's). Of those, the ones `named(path)`. An enum that holds itself
        has no end, and enums of enums have a buffer for each way through
        them: where a type comes again, from the BUFS_MAX'th buffer on, and
        from the BUFS_SEEN_MAX'th part looked at, the place itself stands for
        all it holds. nurlc's eng_buffers."""
        out = []
        looked = 0
        fixed = set(getattr(self.prog, "arcs", ())) | set(getattr(self.prog, "thread_share", ()))

        def walk(ty, path, seen):
            nonlocal looked
            if ty is None or self.is_scalar(ty) or (path and not named(path)):
                return
            if ty[0] == "named" and ty[1] in fixed:
                return
            if self.owns_block(ty):
                out.append(path)
                return
            looked += 1
            if len(out) >= BUFS_MAX or looked > BUFS_SEEN_MAX:
                out.append(path)
                return
            if ty[0] not in ("opt", "res", "named"):
                return
            if ty[0] == "named":
                if ty in seen:
                    out.append(path)
                    return
                seen = seen + (ty,)
                if ty[1] in self.prog.structs:
                    for fty, fname in self.prog.structs[ty[1]]:
                        walk(norm(fty), path + (fname,), seen)
                    return
            # (an option's `F` holds nothing)
            for v, tys in (self.variants(ty) or [])[:1 if ty[0] == "opt" else None]:
                for i, pt in enumerate(tys):
                    walk(pt, path + (f"#{v}{i}",), seen)

        walk(ty, (), ())
        return out

    def owns_block(self, ty):
        """Does a value of this type own the block its `*` names? nurlc's
        et_owns_block."""
        return ty is not None and (ty[0] in ("vec", "String", "box")
                                   or ty[0] == "named" and ty[1] in getattr(self.prog, "handle_elem", {}))

    def elem(self, ty):
        if ty and ty[0] in ("vec", "slice", "box"):
            return ty[1]
        # a library handle's payload (an Rc's, an Arc's): nurlc's type table
        if ty and ty[0] == "named":
            he = getattr(self.prog, "handle_elem", None)
            if he and ty[1] in he:
                return he[ty[1]]
        if ty and ty[0] == "String":
            return ("u",)
        # an enum of the program's whose container payloads (a Vec, a Slice,
        # a Box) all hold one element type (`Json`: `JArr ( Vec Json )`):
        # `*` is an element of one of them - what a walk down it reaches
        if ty and ty[0] == "named" and ty[1] in self.prog.enums:
            es = set()
            for _, tys in self.prog.enums[ty[1]]:
                for t in tys:
                    t = norm(t)
                    if t and t[0] in ("vec", "slice", "box"):
                        es.add(t[1])
            if len(es) == 1:
                return es.pop()
        return None

    def variants(self, ty):
        """[(variant, [payload types])] of an enum, option or bool."""
        if ty is None:
            return None
        if ty[0] == "opt":
            return [("T", [ty[1]]), ("F", [ty[1]])]
        if ty[0] == "res":
            return [("T", [ty[1]]), ("F", [ty[2]])]
        if ty[0] == "b":
            return [("T", []), ("F", [])]
        if ty[0] == "named" and ty[1] in self.prog.enums:
            return [(v, [norm(t) for t in tys]) for v, tys in self.prog.enums[ty[1]]]
        return None


# ------------------------------------------------------------- lowering
