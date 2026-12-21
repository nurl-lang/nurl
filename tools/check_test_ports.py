#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""No two corpus tests bind the same fixed local port.

compiler/tests runs its programs in parallel. A test that listens on a
fixed port fails with NetAddrInUse whenever another test holds the same
port at that moment, so whether it passes depends on scheduling. The way
to stay clear of that is to listen on port 0 and read the kernel's pick
back with `tcp_local_port` / `udp_local_port`; a test that keeps a fixed
port owns that number alone.

Each program is read as tokens (backtick strings and `//` comments are
skipped the way the lexer skips them, and a call may span lines). A bind
is a call whose name holds `listen` or `bind`, on a loopback host, with a
port expression after it:

  * a number (decimal, 0x or 0b), the constant a name resolves to where
    it is used (`: i port 18966`, a local before a global, as the
    language scopes names), a function of no parameters returning a
    number (`( port )`), or a sum or difference of those, wrapped at 64
    bits;
  * a parameter of the function the call sits in: then every call of that
    function hands the port, as one of the above, in that parameter's
    place (`( run_case `fiber` 18972 … )`);
  * a port read back from the system (`( tcp_local_port l )`, or a name
    bound to one): no fixed port.

A bind whose port is none of these is refused: a port this check cannot
read is reported, never skipped, so a misreading fails loudly instead of
hiding a clash.

The protocol is the bind call's (udp_*, quic_*, h3_* are UDP, also called
through an alias, `m::udp_bind`), so a UDP and a TCP socket may share a
number. A connect or a URL binds nothing. A port bound by two files under
one protocol is refused.

    python3 tools/check_test_ports.py [DIR]

Exit 0 when every fixed port belongs to one file and every bind's port is
read; 1 with the clashes and the unread binds.
"""
import os
import posixpath
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOSTS = {"127.0.0.1", "0.0.0.0", "localhost", "::1"}
BIND = re.compile(r"listen|bind")
UDP = re.compile(r"^(?:udp_|quic_|h3_)")
# An integer literal (docs/spec.md §2): decimal, 0x hexadecimal, 0b binary.
INT = re.compile(r"^(?:\d+|0[xX][0-9a-fA-F]+|0[bB][01]+)$")


def int_of(t):
    """The value of integer literal `t` (a hex or binary one wraps modulo
    2^64, as the language reads it)."""
    if t[:2] in ("0x", "0X"):
        v = int(t[2:], 16)
    elif t[:2] in ("0b", "0B"):
        v = int(t[2:], 2)
    else:
        return int(t)
    v &= (1 << 64) - 1
    return v - (1 << 64) if v >= 1 << 63 else v
NAME = re.compile(r"^[A-Za-z_]\w*$")
TYPE_MODS = {"inout", "sink", "in", "~"}
# A port read back from the system (`tcp_local_port l`): no fixed one.
# The standard library's accessors only: a function of the program's own
# with a name like theirs is read like any other.
READBACK = re.compile(r"^(?:\w+::)?(?:tcp|udp)_local_port$")
DYN = object()
# The builtin types (docs/spec.md §4.1); a struct's or an enum's name is a
# type where its file, or a file it imports, declares it.
BUILTIN_TYPES = {"v", "i", "u", "f", "b", "s", "i8", "i16", "i32", "i64",
                 "u16", "u32", "u64", "f32", "v128", "v256", "v512"}


def tokens(text):
    """(kind, text, line): kind is 'str' for a backtick string, else 'w'."""
    out, i, n, line = [], 0, len(text), 1
    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            i += 1
        elif c in " \t\r":
            i += 1
        elif text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
        elif c == "`":
            j, start = i + 1, line
            buf = []
            while j < n and text[j] != "`":
                if text[j] == "\\" and j + 1 < n and text[j + 1] in "ntr\\":
                    buf.append(text[j:j + 2])
                    j += 2
                    continue
                if text[j] == "\n":
                    line += 1
                buf.append(text[j])
                j += 1
            out.append(("str", "".join(buf), start))
            i = j + 1
        elif c in "(){}":
            out.append(("w", c, line))
            i += 1
        else:
            # (a word ends where a comment starts: `18902//note` is 18902)
            j = i
            while j < n and text[j] not in " \t\r\n(){}`" and not text.startswith("//", j):
                j += 1
            out.append(("w", text[i:j], line))
            i = j
    return out


def tparams_at(toks, i):
    """The names of the type-parameter list at token i (`[T]`, `[A B]`,
    with trait bounds `[A: Ord]`, `[K: Hash V]`, `[A: Ord: Show]`) and the
    index after it, or (None, i) when token i starts none."""
    if i >= len(toks) or toks[i][0] != "w" or not toks[i][1].startswith("[") or toks[i][1] == "[":
        return None, i
    names, j, bound = [], i, False
    while j < len(toks) and toks[j][0] == "w":
        w = toks[j][1]
        core = w[1:] if j == i else w
        closing = core.endswith("]")
        if closing:
            core = core[:-1]
        # (every piece a name or a bound's `:`: a slice parameter
        # `[i xs i port →` runs into `→` before any `]`, and is none)
        for piece in re.split(r"(:)", core):
            if piece == "":
                continue
            if piece == ":":
                if bound or not names:
                    return None, i
                bound = True
            elif not NAME.match(piece):
                return None, i
            elif bound:
                bound = False  # (the trait, no parameter)
            else:
                names.append(piece)
        j += 1
        if closing:
            return (names, j) if names and not bound else (None, i)
    return None, i


def declared_types(toks):
    """The struct and enum names a file declares at its top level
    (`: Name {`, `: | Name {`, `: Name [T] {`)."""
    out, depth = set(), 0
    for i, (k, t, _) in enumerate(toks):
        if k != "w":
            continue
        if t == "{":
            depth += 1
        elif t == "}":
            depth -= 1
        elif t == ":" and depth == 0:
            j = i + 1
            if is_w(toks, j, "|"):
                j += 1
            if j < len(toks) and toks[j][0] == "w" and NAME.match(toks[j][1]):
                _, e = tparams_at(toks, j + 1)
                if is_w(toks, e, "{"):
                    out.add(toks[j][1])
    return out


def import_path(rel, importer):
    """The file `$ `rel`` names, as nurlc finds it. A path that names the
    library (`stdlib/…` once `\\`, `.` and `..` are resolved) is looked for
    in the library's root alone (the repository root), never beside the
    importer. Any other: beside the importing file, then from the working
    directory (the repository root, where the corpus runs), then under the
    library's root (the same root). Each again with `.nu` appended. None
    when there is none."""
    norm = posixpath.normpath(rel.replace("\\", "/"))
    lib = norm == "stdlib" or norm.startswith("stdlib/")
    if lib:
        rel = norm
    tries = [rel] if rel.endswith(".nu") else [rel, rel + ".nu"]
    for r in tries:
        for base in ((ROOT,) if lib else (os.path.dirname(importer), ROOT)):
            cand = os.path.join(base, r)
            if os.path.isfile(cand):
                return os.path.normpath(cand)
    return None


# Words the lexer reads as keywords, not identifiers: none is an alias.
KEYWORDS = {"pub", "inline", "unsafe", "break", "continue", "simd", "T", "F"} | BUILTIN_TYPES


def imports(path, toks):
    """(the files `path` imports without an alias, those it imports under
    one). An alias is the identifier after the path (`$ `p` m`: names are
    spelled `m::Name`), as nurlc reads it: any identifier, but not a `raw`
    that opens the next declaration (`raw @ …`, `raw : …`)."""
    plain, aliased = [], []
    for i, (k, t, _) in enumerate(toks):
        if k == "w" and t == "$" and i + 1 < len(toks) and toks[i + 1][0] == "str":
            nxt = toks[i + 2] if i + 2 < len(toks) else None
            alias = nxt is not None and nxt[0] == "w" and NAME.match(nxt[1]) \
                and nxt[1] not in KEYWORDS \
                and not (nxt[1] == "raw" and (is_w(toks, i + 3, "@") or is_w(toks, i + 3, ":")))
            q = import_path(toks[i + 1][1], path)
            if q:
                (aliased if alias else plain).append(q)
    return plain, aliased


_TYPES = {}


def registered_types(path, toks=None):
    """The type names the file at `path` sees: the builtins, and the
    structs and enums it and the files it imports without an alias declare,
    transitively (an import cycle included: the whole set, then cached)."""
    path = os.path.normpath(path)
    if path in _TYPES:
        return _TYPES[path]
    # (a file reached through unaliased imports only gives its names bare;
    # one under an alias gives none, but its own unaliased imports land in
    # the global namespace all the same)
    out, seen, todo = set(BUILTIN_TYPES), set(), [(path, toks, True)]
    while todo:
        p, tk, bare = todo.pop()
        if (p, bare) in seen:
            continue
        seen.add((p, bare))
        facts = file_facts(p, tk)
        if facts is None:
            continue
        if bare:
            out |= facts[0]
        todo.extend((q, None, True) for q in facts[1])
        todo.extend((q, None, False) for q in facts[2])
    _TYPES[path] = out
    return out


_FACTS = {}


def file_facts(path, toks=None):
    """(the types one file declares, the files it imports without an
    alias, those it imports under one), or None when it cannot be read:
    each file's own, so complete wherever it is reached from, and cached."""
    if path not in _FACTS:
        if toks is None:
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    toks = tokens(f.read())
            except OSError:
                _FACTS[path] = None
                return None
        _FACTS[path] = (declared_types(toks),) + imports(path, toks)
    return _FACTS[path]


def is_w(toks, i, text):
    """Is token i the word `text` (not a string holding it)?"""
    return i < len(toks) and toks[i][0] == "w" and toks[i][1] == text


def skip_group(toks, i):
    """Index after the parenthesised group or the atom at i."""
    if not is_w(toks, i, "("):
        return i + 1
    depth = 0
    while i < len(toks):
        if toks[i][0] == "w":
            if toks[i][1] == "(":
                depth += 1
            elif toks[i][1] == ")":
                depth -= 1
                if depth == 0:
                    return i + 1
        i += 1
    return i


def skip_braces(toks, i):
    """Index after the `{ … }` block at i (i itself when there is none)."""
    if not is_w(toks, i, "{"):
        return i
    depth = 0
    while i < len(toks):
        if toks[i][0] == "w":
            if toks[i][1] == "{":
                depth += 1
            elif toks[i][1] == "}":
                depth -= 1
                if depth == 0:
                    return i + 1
        i += 1
    return i


BINARY = {"+", "-", "*", "/", "%", "==", "!=", "<", ">", "<=", ">=", "&", "|",
          "^", "<<", ">>", "&&", "||"}


def expr_end(toks, i):
    """Index after the one complete prefix expression at i."""
    if i >= len(toks):
        return i
    k, t, _ = toks[i]
    if k != "w":
        return i + 1
    if t == "(":
        return skip_group(toks, i)
    if t in BINARY:
        return expr_end(toks, expr_end(toks, i + 1))
    if t == "!":
        return expr_end(toks, i + 1)
    if t == "?":  # `? c a b`
        return expr_end(toks, expr_end(toks, expr_end(toks, i + 1)))
    if t == ".":  # `. value field`
        return expr_end(toks, i + 1) + 1
    if t == "#":  # `# type value`
        j = skip_type(toks, i + 1)
        return expr_end(toks, j) if j is not None else i + 1
    if t == "@":  # `@ Type { … }`
        j = skip_type(toks, i + 1)
        return skip_braces(toks, j) if j is not None else i + 1
    return i + 1


def skip_type(toks, i):
    """Index after one parameter type at i, or None when it is not one."""
    while i < len(toks) and toks[i][0] == "w" and toks[i][1] in TYPE_MODS:
        i += 1
    if i >= len(toks) or toks[i][0] != "w":
        return None
    t = toks[i][1]
    if t == "(":
        return skip_group(toks, i)
    if t == "!":
        j = skip_type(toks, i + 1)
        return None if j is None else skip_type(toks, j)
    if t.startswith("!"):
        return skip_type(toks, i + 1)
    if t in ("?", "*", "%", "&", "["):
        return skip_type(toks, i + 1)
    return i + 1 if NAME.match(t.lstrip("?*%&[")) else None


def functions(toks):
    """name -> (param names, body start, body end, type parameters) for
    each `@` function with a body. A foreign declaration (`& `c` @ getpid
    → i32`) has none."""
    fns = {}
    for i, (k, t, _) in enumerate(toks):
        if k != "w" or t != "@" or i + 1 >= len(toks) or not NAME.match(toks[i + 1][1]):
            continue
        if i >= 2 and toks[i - 1][0] == "str" and is_w(toks, i - 2, "&"):
            continue
        name = toks[i + 1][1]
        tps, j = tparams_at(toks, i + 2)
        params = []
        while j < len(toks) and not is_w(toks, j, "→"):
            e = skip_type(toks, j)
            if e is None or e >= len(toks) or toks[e][0] != "w" or not NAME.match(toks[e][1]):
                params = None
                break
            params.append(toks[e][1])
            j = e + 1
        if params is None or j >= len(toks):
            continue
        # (the body follows the result type at once: its `{`)
        b = skip_type(toks, j + 1)
        if b is None or not is_w(toks, b, "{"):
            continue
        fns[name] = (params, b, skip_braces(toks, b) - 1, set(tps or ()))
    return fns


def block_of(toks):
    """For each token, the `{ … }` block it is in, innermost: (start, end)
    indices, or None at the top level."""
    out, stack = [], []
    ends = {}
    for i, (k, t, _) in enumerate(toks):
        if k == "w" and t == "{":
            stack.append(i)
        elif k == "w" and t == "}" and stack:
            ends[stack.pop()] = i
    stack = []
    for i, (k, t, _) in enumerate(toks):
        if k == "w" and t == "}" and stack:
            stack.pop()
        out.append((stack[-1], ends.get(stack[-1], len(toks))) if stack else None)
        if k == "w" and t == "{":
            stack.append(i)
    return out


class Names:
    """The bindings of one file, each in its block, and the name a use at
    a place resolves to: the latest binding before it in its innermost
    enclosing block (a function's parameters first), else the file's
    top-level one. A binding is a constant where its value is one number
    and no assignment anywhere in the file resolves to it."""

    def __init__(self, toks, fns, types):
        self.toks, self.fns, self.blk = toks, fns, block_of(toks)
        self.by_name = {}  # name -> [[at, block, value, const]]
        for i, (k, t, _) in enumerate(toks):
            if k != "w" or t != ":":
                continue
            j = i + 1
            if is_w(toks, j, "~"):
                j += 1
            # (`: T name value`, or `: name value` with the type inferred:
            # a plain word is the annotation only where it names a
            # registered type, docs/spec.md §5.1, or a type parameter of
            # the generic function it is in)
            owner = self.owner(i)
            tps = fns[owner][3] if owner else ()
            if j < len(toks) and toks[j][0] == "w" and NAME.match(toks[j][1]) \
                    and toks[j][1] not in types and toks[j][1] not in tps:
                e = j
            else:
                e = skip_type(toks, j)
            if e is None or e + 1 >= len(toks) or toks[e][0] != "w" or not NAME.match(toks[e][1]):
                continue
            val = None
            if toks[e + 1][0] == "w" and INT.match(toks[e + 1][1]) and expr_end(toks, e + 1) == e + 2:
                val = int_of(toks[e + 1][1])
            elif is_w(toks, e + 1, "(") and e + 2 < len(toks) and toks[e + 2][0] == "w" \
                    and READBACK.match(toks[e + 2][1]):
                val = DYN  # (a port read back from the system: no fixed one)
            self.by_name.setdefault(toks[e][1], []).append([e, self.blk[i], val, val is not None])
        for i, (k, t, _) in enumerate(toks):
            if k == "w" and t == "=" and i + 1 < len(toks) and toks[i + 1][0] == "w":
                r = self.resolve(toks[i + 1][1], i)
                if r is not None and r[0] == "bind":
                    r[1][3] = False

    def owner(self, i):
        return next((n for n, (_, b, e, _t) in self.fns.items() if b < i < e), None)

    def resolve(self, name, i):
        """What `name` at token i names: ("bind", binding), ("param",
        index) or None. A local declared before i in an enclosing block
        shadows the function's parameter of that name."""
        best = None
        for b in self.by_name.get(name, []):
            blk = b[1]
            if blk is None:
                continue
            if blk[0] < i <= blk[1] and b[0] < i and (best is None or (blk[0], b[0]) > (best[1][0], best[0])):
                best = b
        if best is not None:
            return "bind", best
        owner = self.owner(i)
        if owner and name in self.fns[owner][0]:
            return "param", self.fns[owner][0].index(name)
        # (else the top-level binding, outside every block; a name bound
        # there twice is no constant)
        tops = [b for b in self.by_name.get(name, []) if b[1] is None]
        if len(tops) == 1:
            return "bind", tops[0]
        return ("bind", [0, None, None, False]) if tops else None


def wrap64(v):
    """`v` as a 64-bit integer: NURL's `+` and `-` wrap (docs/spec.md)."""
    v &= (1 << 64) - 1
    return v - (1 << 64) if v >= 1 << 63 else v


def port_expr(toks, i, resolve, params=True, fconst=None):
    """(value, param index or None, end) of the port expression at i, or
    None when it cannot be read. The value is DYN for a port read back
    from the system. `resolve(name)` is what a name names there
    (Names.resolve); a parameter counts only where `params` is true;
    `fconst` maps a function of no parameters whose body is `^ <literal>`
    to its value."""
    if i >= len(toks) or toks[i][0] != "w":
        return None
    t = toks[i][1]
    if INT.match(t):
        return int_of(t), None, i + 1
    if t == "(" and i + 2 < len(toks) and toks[i + 1][0] == "w":
        f = toks[i + 1][1]
        if READBACK.match(f):
            return DYN, None, skip_group(toks, i)
        if fconst and f in fconst and is_w(toks, i + 2, ")"):
            return fconst[f], None, i + 3
        return None
    if NAME.match(t):
        r = resolve(t)
        if r is None:
            return None
        if r[0] == "param":
            return (0, r[1], i + 1) if params else None
        return (r[1][2], None, i + 1) if r[1][3] else None
    if t in ("+", "-"):
        a = port_expr(toks, i + 1, resolve, params, fconst)
        if a is None:
            return None
        b = port_expr(toks, a[2], resolve, params, fconst)
        # (a parameter may be on one side only, and not subtracted)
        if b is None or (a[1] is not None and b[1] is not None) or (t == "-" and b[1] is not None):
            return None
        if a[0] is DYN or b[0] is DYN:
            return DYN, None, b[2]
        v = wrap64(a[0] + b[0] if t == "+" else a[0] - b[0])
        return v, a[1] if a[1] is not None else b[1], b[2]
    return None


def targs_end(toks, j):
    """The index after an explicit type-argument list at j, or j when there
    is none. A type argument (docs/spec.md, generics) is a name, a pointer
    or option of one (`*T`, `?T`, `??T`, `*?T`), a trait object (`%Show`)
    or a group (`( Pair i s )`, `( @ i i )`, `?( @ v )`): `[i]`, `[A B]`,
    `[*Point]`, `[( Pair i s )]`. A slice value (`[i | 1]`) is a value."""
    if j >= len(toks) or toks[j][0] != "w" or not toks[j][1].startswith("["):
        return j
    k, first, seen = j, True, 0
    while k < len(toks):
        if is_w(toks, k, "(") and not first:
            k = skip_group(toks, k)
            seen += 1
            continue
        if toks[k][0] != "w":
            return j
        w = toks[k][1]
        if first:
            w, first = w[1:], False
        closing = w.endswith("]")
        if closing:
            w = w[:-1]
        base = w.lstrip("*?%")
        if base and not NAME.match(base):
            return j
        if w:
            seen += 1
        k += 1
        if not base and w and is_w(toks, k, "("):
            # (a prefix before a group, `?( @ v )`)
            k = skip_group(toks, k)
            closing = closing or is_w(toks, k, "]")
            if is_w(toks, k, "]"):
                k += 1
        elif closing or is_w(toks, k, "]"):
            if not closing:
                k += 1
            closing = True
        if closing:
            return k if seen else j
    return j


def binds(toks):
    """(index, proto, port expression index) of each loopback bind. A call
    through an aliased import (`m::udp_bind`) is read by its own name."""
    out = []
    for i, (k, t, _) in enumerate(toks):
        name = t.rsplit("::", 1)[-1]
        if k == "w" and BIND.search(name) and i + 2 < len(toks) \
                and toks[i + 1][0] == "str" and toks[i + 1][1] in HOSTS:
            out.append((i, "udp" if UDP.match(name) else "tcp", i + 2))
    return out


def const_functions(toks, fns):
    """The functions of no parameters whose body is `^ <literal>` (`@ port
    → i { ^ 47931 }`), with that value."""
    out = {}
    for name, (params, b, e, _t) in fns.items():
        if not params and e == b + 3 and is_w(toks, b + 1, "^") and toks[b + 2][0] == "w" \
                and INT.match(toks[b + 2][1]):
            out[name] = int_of(toks[b + 2][1])
    return out


def ports_of(path):
    """((port, proto) -> first line number, [(line, proto)] of the binds
    whose port cannot be read), for one file."""
    with open(path, encoding="utf-8", errors="replace") as f:
        toks = tokens(f.read())
    fns, found, unread = functions(toks), {}, []
    names = Names(toks, fns, registered_types(path, toks))
    fconst = const_functions(toks, fns)
    owner_of = names.owner

    def add(port, proto, line):
        if port is not DYN and 1024 <= port <= 65535:
            found.setdefault((port, proto), line)

    helpers = {}  # function name -> [(param index, offset, proto)]
    for i, proto, at in binds(toks):
        owner = owner_of(i)
        v = port_expr(toks, at, lambda n, i=i: names.resolve(n, i), True, fconst)
        if v is None:
            unread.append((toks[i][2], proto))
        elif v[1] is None:
            add(v[0], proto, toks[i][2])
        else:
            helpers.setdefault(owner, []).append((v[1], v[0], proto))
    for i, (k, t, line) in enumerate(toks):
        if k == "w" and t == "(" and i + 1 < len(toks) and toks[i + 1][0] == "w" \
                and toks[i + 1][1] in helpers:
            # (explicit type arguments take no value position)
            args, j = [], targs_end(toks, i + 2)
            while j < len(toks) and not is_w(toks, j, ")"):
                args.append(j)
                j = expr_end(toks, j)
            for p, off, proto in helpers[toks[i + 1][1]]:
                if p < len(args):
                    v = port_expr(toks, args[p], lambda n, i=i: names.resolve(n, i), False, fconst)
                    if v is None:
                        unread.append((line, proto))
                    elif v[0] is not DYN:
                        add(wrap64(v[0] + off), proto, line)
    return found, unread


def main(argv):
    d = argv[1] if len(argv) > 1 else os.path.join(ROOT, "compiler", "tests")
    owners, unread = {}, []
    for name in sorted(os.listdir(d)):
        if name.endswith(".nu"):
            found, un = ports_of(os.path.join(d, name))
            for key, line in found.items():
                owners.setdefault(key, []).append((name, line))
            unread.extend((name, line, proto) for line, proto in un)
    # (a bind whose port this check cannot read is refused: a misread must
    # fail loudly, never hide a clash)
    for name, line, proto in unread:
        print(f"{os.path.join(d, name)}:{line}: the port of this {proto} bind cannot be read: give it as a"
              " literal, a constant, a function returning one, or a helper's parameter, or listen on"
              " port 0 and read the port back (tcp_local_port, udp_local_port)")
    bad = {k: v for k, v in owners.items() if len(v) > 1}
    for (port, proto), where in sorted(bad.items()):
        print(f"{proto} port {port} is fixed in {len(where)} tests (they run in parallel):")
        for name, line in where:
            print(f"  {os.path.join(d, name)}:{line}")
    if bad:
        print("Listen on port 0 and read the port back with tcp_local_port or"
              " udp_local_port, or give each test a number no other test binds.")
    return 1 if bad or unread else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
