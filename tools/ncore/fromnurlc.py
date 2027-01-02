# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The core IR as nurlc prints it (`nurlc --emit-core`), read into the form
check.py checks (AGORA-858).

nurlc builds the IR as a by-product of its walk (compiler/nurlc.nu, "Core
IR"): this module runs it on a program and parses what it prints. Nothing
here looks at the source: every construct the language has reaches the
checker the way the compiler lowered it.

  fn    name  ret  nparams  line  file  flags  template
  v     id  kind  depth  flags  line  block  name  type   (one per variable)
  <statements, one a line>
  endfn
  ty    type  class  drops[c]  base  A n targ…  F n (name type)…  V n (variant npay ptype…)…
  virt  callee  impl…
"""
import os
import subprocess
import tempfile

from ir import Unsupported, FnIR, Program, Var, is_slc

# (NCORE_ROOT=<repository>: for a copy of this directory run from elsewhere)
# (absolute, a relative NCORE_ROOT too: it is both where the default
# compiler is looked for and the directory that compiler runs in)
ROOT = os.path.abspath(os.environ.get("NCORE_ROOT") or
                       os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))

SCALAR_NAMES = {"i64": "i", "i1": "b", "double": "f", "float": "f32", "void": "v", "": "v",
                "i8": "u", "u8": "u", "i16": "i16", "i32": "i32", "u16": "u16", "u32": "u32",
                "u64": "u64"}
# Library handles over one payload, and the ones whose copies share it.
SHARED_HANDLES = {"Rc", "Arc", "Shared"}
HANDLES_OF_ONE = SHARED_HANDLES | {"Channel", "Locked", "RwLocked", "Deque", "Set"}
KINDS = {0: "param", 1: "local", 2: "temp", 3: "param"}
VF_KNOWN = (1 << 16) - 1  # the flags of a variable docs/dev/CORE_IR.md lists
IR_VERSION = 4  # what the rules here are read off: the IR of an older nurlc says less


class TypeInfo:
    __slots__ = ("name", "cls", "drops", "clone", "udrop", "share", "tshare", "zmove", "hooked", "lib", "base", "targs", "fields", "variants")


def nurlc_binary():
    """The compiler every probe is run through, as an absolute path: NURLC
    (a relative one from the directory the run was started in), else the
    repository's build/nurlc. The check that it exists and the launch (with
    cwd=ROOT) then name the same file."""
    env = os.environ.get("NURLC")
    return os.path.abspath(env) if env else os.path.join(ROOT, "build", "nurlc")


def writes_old_ir(nurlc):
    """Is `nurlc` one of an older tree, whose core IR is not read here?
    Asked before a sweep, which would skip every probe and leave a results
    file of skips. (Not where the IR may come from NCORE_CACHE; and a nurlc
    that does not answer is each probe's own to report.)"""
    if os.environ.get("NCORE_CACHE"):
        return False
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "one.nu")
        with open(src, "w", encoding="utf-8") as f:
            f.write("@ main → i { ^ 0 }\n")
        try:
            r = subprocess.run([nurlc, "--emit-core", src], cwd=ROOT, capture_output=True, text=True,
                               encoding="utf-8", errors="replace", timeout=60)
        except (OSError, subprocess.TimeoutExpired):
            return False
    said = [int(l.split("\t")[1]) for l in r.stdout.splitlines() if l.startswith("version\t")]
    return r.returncode == 0 and (not said or said[-1] < IR_VERSION)


def emit_core(path):
    """nurlc's core IR of the program at `path`, and what it could not lower.
    With NCORE_CACHE set to a directory, what nurlc printed is kept there
    and read back (delete the directory when nurlc changes)."""
    cache = os.environ.get("NCORE_CACHE")
    key = None
    if cache:
        os.makedirs(cache, exist_ok=True)
        key = os.path.join(cache, os.path.basename(path))
        if os.path.exists(key + ".rc"):
            with open(key + ".core", encoding="utf-8") as f:
                out = f.read()
            with open(key + ".err", encoding="utf-8") as f:
                err = f.read()
            with open(key + ".rc") as f:
                rc = int(f.read())
            return out, [l for l in err.splitlines() if l.startswith("core-gap\t")], rc, err
    r = subprocess.run([nurlc_binary(), "--emit-core", os.path.abspath(path)], cwd=ROOT,
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    if key:
        with open(key + ".core", "w", encoding="utf-8") as f:
            f.write(r.stdout)
        with open(key + ".err", "w", encoding="utf-8") as f:
            f.write(r.stderr)
        with open(key + ".rc", "w") as f:
            f.write(str(r.returncode))
    gaps = [l for l in r.stderr.splitlines() if l.startswith("core-gap\t")]
    return r.stdout, gaps, r.returncode, r.stderr


# A `prim` line's fields after the name and the result, in order, and the
# shape of each entry: n a parameter's number, p a path (`-` the empty one,
# its steps joined by `/`), k / e a kind or an effect (eng_prim's own).
PRIM_FIELDS = (("lends", "npk"), ("rholds", "pnpk"), ("effects", "npe"), ("stores", "npnpk"),
               ("consumes", "n"), ("elems", "n"), ("detaches", "n"), ("invokes", "n"),
               ("cloargs", "nnnp"), ("shares", "n"), ("catches", "n"))


def _prim_word(w, c):
    if c == "n":
        return int(w)
    if c == "p":
        return () if w == "-" else tuple(w.split("/"))
    return w


def parse_prim(f):
    """A declared summary as nurlc's engine holds it (eng_prim, printed by
    `--emit-core`), in the form check.py reads: modes, res, and each field a
    list of entries, a one-word shape's entries bare."""
    sm = {"modes": f[2].split(), "res": f[3]}
    if f[3] == "mixed":
        # a lend, and the caller's own on some calls (`__nurl_ret_copyif`)
        sm["res"] = "lent"
        sm["mixed"] = True
    for (key, shape), text in zip(PRIM_FIELDS, f[4:]):
        ws = text.split()
        k = len(shape)
        ents = [tuple(_prim_word(w, c) for w, c in zip(ws[i:i + k], shape)) for i in range(0, len(ws), k)]
        sm[key] = [e[0] for e in ents] if k == 1 else ents
    return sm


class Reader:
    def __init__(self, text):
        self.prog = Program()
        self.prog.fn_flags = {}        # name -> flags (bit 0: raw memory allowed)
        self.prog.unknown_flags = 0    # variable flags of a newer nurlc
        self.prog.old_ir = True        # until the `version` line says otherwise
        self.prog.fn_tmpl = {}         # name -> the generic it is an instance of
        self.prog.fn_file = {}
        self.prog.clonable = set()     # named types nurlc can copy a value of
        self.prog.unclonable = set()   # …and the ones it cannot
        self.prog.nodrop = set()       # named types with nothing to release
        self.prog.slots = set()        # types an enum keeps in its slot: a handle that is one pointer (AGORA-1707)
        self.prog.zmove = set()        # named types a returned literal takes whole out of a local's field, zeroing it (h264)
        self.prog.hooked = set()       # handles of the program's own whose hook does something
        self.prog.udrop = set()        # named types whose drop is a use of the views they hold (§2.14)
        self.prog.handle_elem = {}     # a one-payload handle type -> its payload's type
        self.prog.containers = {}      # any other generic type of the library's -> its type arguments (a HashMap)
        self.prog.shared = set()       # …the ones whose copies share the payload
        self.prog.share_handles = set()  # library handles whose copy is a share of one object (`h`)
        self.prog.thread_share = set() # handles a thread's closure captures as a share of its own (§6.5)
        self.prog.copy_answer = {}     # a Vec / Box / option / result type -> can a copy of it be made
        self.prog.arcs = set()         # …and the ones other threads may hold a copy of
        self.prog.virt = {}            # a `dyn` method's virtual callee -> the impls it may run
        self.prog.walk_sums = {}       # a function -> the answers the walk's summaries hold for it (`sum` lines)
        self.prog.prims = {}           # a library function -> its declared summary, nurlc's own table (`prim` lines)
        self.types = {}                # type string -> TypeInfo
        self.conv_memo = {}
        self.raw_fns = []
        self._drop_fns = None
        self.all_fns = self.prog.fns
        self.parse(text)
        for fn in self.raw_fns:
            self.finish_fn(fn)

    # -- parsing ---------------------------------------------------------
    def parse(self, text):
        cur = None
        for line in text.split("\n"):
            if not line:
                continue
            if line.startswith("fn\t"):
                f = line.split("\t")
                cur = {"name": f[1], "ret": f[2], "nparams": int(f[3]), "line": int(f[4]),
                       "file": f[5], "flags": int(f[6]) if len(f) > 6 else 0,
                       "tmpl": f[7] if len(f) > 7 else "", "vars": [], "stmts": []}
            elif line.startswith("v\t") and cur is not None:
                f = line.split("\t")
                cur["vars"].append((int(f[1]), int(f[2]), int(f[3]), int(f[4]), int(f[5]), int(f[6]),
                                    f[7], f[8] if len(f) > 8 else ""))
            elif line == "endfn":
                self.raw_fns.append(cur)
                cur = None
            elif line.startswith("ty\t"):
                self.parse_type(line.split("\t"))
            elif line.startswith("version\t"):
                self.prog.old_ir = int(line.split("\t")[1]) < IR_VERSION
            elif line.startswith("virt\t"):
                f = line.split("\t")
                self.prog.virt[f[1]] = f[2:]
            elif line.startswith("prim\t"):
                f = line.split("\t")
                self.prog.prims[f[1]] = parse_prim(f)
            elif line.startswith("sum\t"):
                f = line.split("\t")
                self.prog.walk_sums[f[1]] = dict(kv.split("=", 1) for kv in f[3:])
            elif cur is not None:
                cur["stmts"].append(line)

    def parse_type(self, f):
        t = TypeInfo()
        t.name, t.cls, t.drops, t.base = f[1], int(f[2]), f[3].startswith("1"), f[4]
        t.clone = "c" in f[3]              # a copy of a value of it can be made
        t.udrop = "d" in f[3]              # its drop runs the program's code, which may read its views
        t.share = "h" in f[3]              # its copy is a share of one object
        t.tshare = "t" in f[3]             # …that two threads may use at once
        t.lib = "l" in f[3]                # a type of the standard library's
        t.hooked = "k" in f[3]             # a handle of the program's own with a hook
        t.zmove = "z" in f[3]              # a field of it moves whole out of a local into a returned literal, zeroed
        i = 5
        assert f[i] == "A"
        n = int(f[i + 1])
        t.targs = f[i + 2:i + 2 + n]
        i += 2 + n
        assert f[i] == "F"
        n = int(f[i + 1])
        t.fields = [(f[i + 2 + 2 * k], f[i + 3 + 2 * k]) for k in range(n)]
        i += 2 + 2 * n
        assert f[i] == "V"
        n = int(f[i + 1])
        i += 2
        t.variants = []
        for _ in range(n):
            vname, pn = f[i], int(f[i + 1])
            t.variants.append((vname, f[i + 2:i + 2 + pn]))
            i += 2 + pn
        self.types[t.name] = t

    # -- types -----------------------------------------------------------
    def conv(self, t):
        """A nurlc type as check.py's type tuple."""
        if t in self.conv_memo:
            return self.conv_memo[t]
        info = self.types.get(t)
        if (t.startswith("%") and not t.endswith("*") and info is not None
                and not (info.base == "String" and not info.targs and self.librarys(info))
                and not (info.base in ("Vec", "Box", "Slice") and len(info.targs) == 1 and self.librarys(info))):
            # a struct, an enum or a handle that holds itself meets itself
            # on the way down: by its name, which is what it will be. (A
            # container met again is read again: a name stands for a named
            # type only.)
            self.conv_memo[t] = ("named", t[1:], ())
        r = self.conv1(t)
        self.conv_memo[t] = r
        info = self.types.get(t)
        if info is not None and r[0] in ("vec", "box", "opt", "res"):
            # nurlc's own answer to "can a copy of it be made" (a Vec of
            # views is copied view by view)
            self.prog.copy_answer[r] = info.clone
        if self.one_pointer(t):
            self.prog.slots.add(r)
        return r

    def one_pointer(self, t):
        """Is a type a handle that consists of one pointer (nurlc's __one_ptr_path)?
        An enum keeps such a payload in its slot, any other struct in a box. Not
        one with a destructor of the program's own on the way."""
        info = self.types.get(t)
        if info is None or not t.startswith("%") or t.endswith("*"):
            return False
        while not t.endswith("*"):
            info = self.types.get(t)
            if info is None or not t.startswith("%") or info.variants or len(info.fields) != 1 or info.udrop or info.hooked:
                return False
            t = info.fields[0][1]
        return True

    @staticmethod
    def librarys(info):
        """Is a type named `String`, `Vec` or `Box` the library's, by the one field
        that has? A program's own of that name is a struct like any other
        (AGORA-1740)."""
        field = {"String": "ctl", "Vec": "ctl", "Box": "ptr"}.get(info.base)
        return field is None or [n for n, _ in info.fields] == [field]

    def conv1(self, t):
        if t in SCALAR_NAMES:
            return (SCALAR_NAMES[t],)
        if t == "i8*":
            return ("s",)
        if t.endswith("*"):
            return ("ptr", self.conv(t[:-1]))
        if t.startswith("<") or t.startswith("[") or t.endswith(")"):
            # (a vector, an array, a function's type: nothing to follow)
            return ("i",)
        info = self.types.get(t)
        if t.startswith("{"):
            fs = [ft for _, ft in info.fields] if info else []
            if len(fs) == 2 and fs[0] == "i1":
                return ("opt", self.conv(fs[1]))
            if len(fs) == 3 and fs[0] == "i1":
                return ("res", self.conv(fs[1]), self.conv(fs[2]))
            if len(fs) == 2 and fs[0].endswith("*") and fs[1] == "i64":
                # (`[T` owns its buffer and its elements, as a `( Vec T )` does:
                # one, of a spelling of its own; ("slice", T) is the view
                # `( Slice T )`)
                return ("vec", self.conv(fs[0][:-1]), "[")
            return ("closure", t)
        if t.startswith("%"):
            name = t[1:]
            if info is None:
                return ("named", name, ())
            if info.base == "String" and not info.targs and self.librarys(info):
                return ("String",)
            if info.base == "Vec" and len(info.targs) == 1 and self.librarys(info):
                return ("vec", self.conv(info.targs[0]))
            if info.base == "Box" and len(info.targs) == 1 and self.librarys(info):
                return ("box", self.conv(info.targs[0]))
            if info.base == "Slice" and len(info.targs) == 1:
                return ("slice", self.conv(info.targs[0]))
            # nurlc's own answer: a library handle's copy is a share of it, a
            # struct's a copy of each field - and a value with a `% Drop` of
            # its own and no clone has none
            if getattr(info, "udrop", False):
                self.prog.udrop.add(name)
            if getattr(info, "hooked", False):
                self.prog.hooked.add(name)
            if not info.drops:
                # (nothing to release: a struct of views and numbers)
                self.prog.nodrop.add(name)
            if getattr(info, "tshare", False):
                self.prog.thread_share.add(name)
            if getattr(info, "zmove", False):
                self.prog.zmove.add(name)
            if getattr(info, "share", False):
                self.prog.share_handles.add(name)
            if getattr(info, "clone", False):
                self.prog.clonable.add(name)
            else:
                self.prog.unclonable.add(name)
            # (a handle over one payload: the ones listed, and any other
            # library handle with one type argument - a guard, a pool; of the
            # program's own generics, the ones with an `S_drop` and a raw pointer that it
            # releases, AGORA-2263, AGORA-2274)
            if len(info.targs) == 1 and (info.base in HANDLES_OF_ONE
                                         or info.cls == 0 and not self.plain_pair(info)
                                         and (getattr(info, "lib", True) or self.has_drop_fn(info.base) and self.hides_raw(info))):
                # a handle over one payload: `*` is the payload
                self.prog.handle_elem[name] = self.conv(info.targs[0])
                if info.base in SHARED_HANDLES:
                    self.prog.shared.add(name)
                if info.base == "Arc":
                    self.prog.arcs.add(name)
                return ("named", name, ())
            if info.targs and self.librarys(info):
                self.prog.containers[name] = [self.conv(a) for a in info.targs]
            if info.variants:
                self.prog.enums[name] = [(v, list(pts)) for v, pts in info.variants]
                self.prog.enums[name] = [(v, [self.conv(p) for p in pts]) for v, pts in info.variants]
            elif info.fields:
                self.prog.structs[name] = [(("named", name, ()), fn) for fn, _ in info.fields]
                self.prog.structs[name] = [(self.conv(ft), fn) for fn, ft in info.fields]
            return ("named", name, ())
        return ("i",)

    def hides_raw(self, info):
        # is a raw pointer among its fields?
        return any(ft.endswith("*") or ft == "ptr" for _, ft in info.fields)

    def has_drop_fn(self, base):
        # does a function `S_drop` of the program, or an instance of it, release
        # the type with this base name (which may have `__` in it)?
        if self._drop_fns is None:
            self._drop_fns = {n for n in [fn["name"] for fn in self.raw_fns] + list(self.prog.walk_sums) if "_drop" in n}
        d = base + "_drop"
        return any(n == d or n.startswith(d + "__") for n in self._drop_fns)

    def plain_pair(self, info):
        # a library struct that is no handle: the payload itself beside numbers
        # and Strings (`DictEntry V`: a key, a link, a value)
        fts = [ft for _, ft in info.fields]
        pay = info.targs[0]
        return pay in fts and len(fts) > 1 and all(
            ft == pay or ft == "%String" or ft in SCALAR_NAMES for ft in fts)

    # -- one function ----------------------------------------------------
    def operand(self, tok, fn):
        if tok == "c":
            return ("c", ("i",))
        if len(tok) > 1 and tok[0] == "c" and tok[1:].isdigit():
            # `c<n>`: the literal number an element read's index is (IR
            # version 3, AGORA-1120)
            return ("c", ("i",), int(tok[1:]))
        if tok == "-":
            return None
        if tok == "?":
            raise Unsupported("operand nurlc did not name")
        parts = tok.split("/")
        root = parts[0]
        if root.startswith("g:"):
            # a module global: safe code reads only one set at start, which
            # nothing replaces or releases - a value with nothing to track
            return ("c", ("i",))
        vid = int(root[1:])
        ty = fn.vars[vid].ty
        path = []
        for p in parts[1:]:
            if p.startswith("#"):
                idx = int(p[1:])
                if ty is not None and ty[0] == "opt":
                    if idx != 1:
                        # (its flag: a number)
                        return ("c", ("i",))
                    p = "#T0"
                    ty = ty[1]
                elif ty is not None and ty[0] == "res":
                    if idx == 1:
                        p, ty = "#T0", ty[1]
                    elif idx == 2:
                        p, ty = "#F0", ty[2]
                    else:
                        return ("c", ("i",))
                elif ty is not None and ty[0] in ("slice", "vec"):
                    # (an element named by its position: an element)
                    p = "*"
                    ty = self.T.elem(ty)
                else:
                    raise Unsupported("positional member of " + (ty[0] if ty else "?"))
            elif p == "*":
                ty = self.T.elem(ty)
            else:
                if ty is not None and ty[0] == "box":
                    # (a field read through a Box is a field of what it holds)
                    path.append("*")
                    ty = self.T.elem(ty)
                nty, _ = self.T.field(ty, p)
                if nty is None and ty is not None and ty[0] in ("slice", "String", "vec") and p in ("length", "len", "cap"):
                    # a slice's length, a handle's size: a number, and a
                    # read of it (AGORA-1587)
                    nty = ("i",)
                if nty is None and ty is not None and (ty[0] == "slice" or is_slc(ty)) and p == "ptr":
                    # (a slice's `ptr` is the view the slice is)
                    continue
                if nty is None and ty is not None and ty[0] not in ("named",):
                    raise Unsupported(f"field {p} of {ty[0]}")
                ty = nty
            path.append(p)
        return ("v", vid, tuple(path))

    def rvalue(self, toks, rest_ty, fn, site):
        k = toks[0]
        if k == "none":
            return None
        if k == "use":
            return ("use", self.operand(toks[1], fn))
        if k == "call":
            n = int(toks[2])
            callee = self.all_fns.get(toks[1])
            if callee is not None and len(callee.params) != n:
                raise Unsupported(f"arity: {toks[1]} takes {len(callee.params)}, the call has {n}")
            return ("call", toks[1], [self.operand(t, fn) for t in toks[3:3 + n]], site)
        if k == "agg":
            n = int(toks[2])
            variant = None if toks[1] == "-" else toks[1]
            ty = self.conv(rest_ty)
            return ("agg", ty, variant, [self.operand(t, fn) for t in toks[3:3 + n]], site)
        if k == "scalar":
            n = int(toks[1])
            return ("scalar", [self.operand(t, fn) for t in toks[2:2 + n]])
        if k == "payload":
            return ("payload", self.operand(toks[1], fn), toks[2], int(toks[3]))
        if k == "closure":
            n = int(toks[2])
            return ("closure", toks[1], [self.operand(t, fn) for t in toks[3:3 + n]], site)
        if k == "callind":
            n = int(toks[1])
            return ("callind", [self.operand(t, fn) for t in toks[2:2 + n]], site)
        if k == "opaque":
            raise Unsupported(f"construct nurlc did not lower (token {toks[1]})")
        raise Unsupported("rvalue " + k)

    def finish_fn(self, raw):
        from ir import Types
        self.T = Types(self.prog)
        fn = FnIR(raw["name"], raw["line"])
        fn.ncap = 0
        fn.is_closure = raw["name"].startswith("__closure_")
        fn.ret = self.conv(raw["ret"])
        for vid, kind, depth, flags, line, blk, name, ty in raw["vars"]:
            self.prog.unknown_flags |= flags & ~VF_KNOWN  # (check_program judges no such program)
            v = Var(vid, name or f"%t{vid}", self.conv(ty) if ty else None, KINDS.get(kind, "local"),
                    line, depth)
            v.mut = bool(flags & 1)
            v.blk = blk if blk >= 0 else None
            v.byref = bool(flags & 8)      # a capture taken by pointer
            v.carried = bool(flags & 16)   # a join arm's temporary the enclosing statement releases
            v.handon = bool(flags & 128)   # the literal a `\` try hands its failure on in (codegen hands it on whole)
            v.agglend = bool(flags & 1024)  # a returned literal codegen made without copying a lent field: a lend of what it borrows (agora #907)
            if kind == 2:  # (on a capture, these three bits say something else)
                v.aggcopy = bool(flags & 64)     # a literal codegen copied every field into that it was given lent (AGORA-1577)
                v.aggpcopy = bool(flags & 2048)  # …and the parameters it names whole
                v.aggdyn = bool(flags & 8192)    # a returned literal over a parameter named whole and other lends, copied where the function takes that one over
            v.unlinked = bool(flags & 4096)  # a binding of a call's result codegen linked to no owner: no store hands it an old value (AGORA-1005)
            v.kept = bool(flags & 16384)   # a call's temporary codegen keeps to the end of the scope: a field with no copy read out of it is a lend of it (AGORA-1475); a raw string binding whose string codegen owns on every run (AGORA-1757)
            v.cpcopy = bool(flags & 512)   # a value codegen copied into a by-pointer capture where its call lent (agora #872, #884); a raw string binding codegen gave a copy of its own (AGORA-953)
            v.slot = bool(flags & 256)     # a call's option temporary whose payload codegen takes out of the slot it read (vec_get)
            v.envown = kind != 2 and bool(flags & 2048)  # a handle capture of a closure returned where it is made: its env owns the value (moved in, or a copy where the binding borrows); the engine does not ask it (AGORA-978)
            fn.vars[vid] = v
            if kind == 3:
                # a closure body's capture: a parameter the closure itself hands it
                fn.params.append(vid)
                fn.modes.append("cap")
                fn.ncap += 1
                v.taken = bool(flags & 4)   # its env takes the value over (agora #868, #887)
                v.given = bool(flags & 64)  # …a handle, which the body gives away (AGORA-1524)
                v.flagcap = bool(flags & 8192)  # …only where the body moves it out: the frame releases it otherwise (AGORA-877, AGORA-1575)
                v.iocap = bool(flags & 32768)  # an `inout` parameter of the maker: handed on as a copy (AGORA-1526)
            elif kind == 0:
                fn.params.append(vid)
                fn.modes.append("inout" if flags & 2 else "sink" if flags & 4 else "in")
        fn.raw = raw
        self.prog.fns[fn.name] = fn
        self.prog.fn_flags[fn.name] = raw["flags"]
        self.prog.fn_tmpl[fn.name] = raw["tmpl"]
        self.prog.fn_file[fn.name] = raw["file"]

    def lower_body(self, fn):
        """The function's statements as check.py's tuples; raises Unsupported
        where the IR holds something the checker has no rule for yet."""
        from ir import Types
        self.T = Types(self.prog)
        lines = fn.raw["stmts"]
        self.pos = 0
        self.ln = fn.line
        self.site = 0
        body = self.block(lines, fn, ("endfn",))
        fn.body = body
        return fn

    def next_site(self, fn):
        self.site += 1
        return (fn.name, self.site)

    def block(self, lines, fn, stop):
        """Statements up to (not including) a line in `stop`."""
        out = []
        while self.pos < len(lines):
            line = lines[self.pos]
            head = line.split(" ", 1)[0]
            if head in stop:
                return out
            self.pos += 1
            if "\t" in line:
                line, rest_ty = line.split("\t", 1)
            else:
                rest_ty = None
            toks = line.split(" ")
            k = toks[0]
            ln = self.ln
            if k == "line":
                self.ln = int(toks[1])
            elif k == "nop":
                pass
            elif k == "let":
                vid = int(toks[1])
                out.append(("let", vid, self.rvalue(toks[2:], rest_ty, fn, self.next_site(fn)), ln))
            elif k == "assign":
                rv = self.rvalue(toks[2:], rest_ty, fn, self.next_site(fn))
                if toks[1] == "c":
                    # a store into a global of numbers: nothing to track
                    out.append(("eval", rv, ln))
                elif toks[1].startswith("g:"):
                    # a store into a module global: what it is given outlives
                    # every frame
                    out.append(("gstore", toks[1][2:].split("/")[0], rv, ln))
                else:
                    op = self.operand(toks[1], fn)
                    out.append(("assign", (op[1], op[2]), rv, ln))
            elif k == "eval":
                out.append(("eval", self.rvalue(toks[1:], rest_ty, fn, self.next_site(fn)), ln))
            elif k == "drop":
                out.append(("drop", int(toks[1]), ln))
            elif k == "ret":
                out.append(("ret", self.operand(toks[1], fn), ln))
            elif k == "break":
                out.append(("break", ln))
            elif k == "continue":
                out.append(("continue", ln))
            elif k == "defer":
                inner = self.block(lines, fn, ("end",))
                self.pos += 1
                out.append(("defer", inner, ln))
            elif k == "scope":
                inner = self.block(lines, fn, ("end",))
                self.pos += 1
                out.append(("scope", inner, ln))
            elif k == "if":
                # (`T` / `F`: a literal condition, the code branches on it
                # alone - nurlc's core_if_begin, AGORA-1196; a number here)
                cop = ("c", ("i",)) if toks[1] in ("T", "F") else self.operand(toks[1], fn)
                a = self.block(lines, fn, ("else", "end"))
                b = []
                if lines[self.pos] == "else":
                    self.pos += 1
                    b = self.block(lines, fn, ("end",))
                self.pos += 1
                out.append(("if", cop, a, b, ln))
            elif k == "match":
                sop = self.operand(toks[1], fn)
                arms = []
                while lines[self.pos].startswith("arm "):
                    vname = lines[self.pos][4:]
                    self.pos += 1
                    arms.append((vname, self.block(lines, fn, ("arm", "end"))))
                self.pos += 1
                out.append(("match", sop, arms, ln))
            elif k == "loop":
                cond = self.block(lines, fn, ("loopcond",))
                ctok = lines[self.pos].split(" ")[1]
                # (`T`: a literal that is true - the loop ends only by a
                # `break` or a return)
                cop = ("c", ("b",), "always") if ctok == "T" else self.operand(ctok, fn)
                self.pos += 1
                body = self.block(lines, fn, ("end",))
                self.pos += 1
                out.append(("while", cond, cop, body, ln))
            elif k == "foreach":
                vid = int(toks[1])
                sop = self.operand(toks[2], fn)
                body = self.block(lines, fn, ("end",))
                self.pos += 1
                out.append(("foreach", vid, sop, body, ln))
            else:
                raise Unsupported("statement " + k)
        return out


def read_program(path):
    """The program at `path` as nurlc lowers it: (Reader, gaps, exit code)."""
    text, gaps, rc, err = emit_core(path)
    return Reader(text), gaps, rc, err
