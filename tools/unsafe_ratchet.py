#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The code the compiler does not check, by area: it may only shrink.

An `unsafe` or a `raw` function's body is vouched for by its author
(docs/spec.md §3.3d, §3.3e). This counts those functions, the lines inside
them and the `unsafe % Send` / `% Sync` promises, by area: a top-level
directory, or one package, example or unikernel part. Tests are not counted.
Such a promise needs `// SAFETY:` as a function does. The standard library makes
its own without the word; they are not bound in number, but each needs the
comment too (core/marker.nu's, for the built-in types, apart).

  tools/unsafe_ratchet.py                 the table for the working tree
  tools/unsafe_ratchet.py --against REV   fail where a number of an area is
                                          higher than at REV, the commit a
                                          change is based on
  tools/unsafe_ratchet.py --list AREA     each function: file:line, lines, name
  tools/unsafe_ratchet.py --unreviewed    each function or promise whose comment has no
                                          `// SAFETY:`

There is no list of allowed numbers to keep: the base commit is the bound, so a
change that removes some lowers it for every later one, and two changes never
conflict over it. `unsafe` and `raw` count together, so writing one for the
other changes nothing. An area REV does not have (a new package) has no bound;
each of its functions must carry `// SAFETY:`.
"""
from bisect import bisect_left
import re
import subprocess
import sys

WORDS = r"(?:pub|inline|simd|v4|unsafe|raw)"
# A declaration, however it is laid out: NURL reads a line end as a space.
# (A name may be spelled `raw`: `( f raw@Pair { 1 } )` has no `→` ahead of its
# brace. Nor is `a::unsafe` the word.)
DECL = re.compile(r"(?<![\w`:])((?:" + WORDS + r"\s+)*" + WORDS
                  + r")\s*@\s*([A-Za-z_]\w*)(?=[^{}]*→)")
MARK = re.compile(r"(?<![\w:])unsafe\s*(?:\bpub\s*)?%\s*(?:Send|Sync)\b[^{}]*\{")
LIBRARY = re.compile(r"(?<![\w:])(?:unsafe\s*)?(?:\bpub\s*)?%\s*(?:Send|Sync)\b[^{}]*\{")
TEST = re.compile(r"(^|/)tests?/|^tools/fuzz/|/nurlc_lastgood\.nu$")
SPLIT = {"packages", "examples", "unikernel"}
# Areas where the lines are shown and not bound: a line anybody adds to one of
# the compiler's thousand-line gen_* functions would count.
LINES_FREE = {"compiler"}


def area(path):
    parts = path.split("/")
    if parts[0] in SPLIT and len(parts) > 2:
        return "/".join(parts[:2])
    return parts[0]


def code(text):
    """`text` with every comment blanked, and every string but its marks: a
    line inside one has a `"` for each character, so it is no empty line."""
    def hide(m):
        w = m[0]
        if w[0] == "/":
            return " " * len(w)
        return "\n".join('"' * len(x) for x in w.split("\n"))
    return re.sub(r"`[^`]*`|//[^\n]*", hide, text)


def explained(raw, lines, i):
    """Has the comment right above line `i` a `// SAFETY:`? (Lines with no code
    in them, `//` in each. What a string holds is no comment: `code` leaves its
    marks.)"""
    k = i - 1
    while k >= 0 and not lines[k].strip() and raw[k].lstrip().startswith("//"):
        k -= 1
    return any(re.match(r"\s*//\s*SAFETY:", c) for c in raw[k + 1:i])


def promises(path, text):
    """(line, words, reviewed) of each `% Send` / `% Sync` the compiler takes on
    trust."""
    if path == "stdlib/core/marker.nu":
        return []
    raw, blank = text.split("\n"), code(text)
    lines = blank.split("\n")
    what = LIBRARY if path.startswith("stdlib/") else MARK
    out = []
    for m in what.finditer(blank):
        i = blank.count("\n", 0, m.start())
        out.append((i + 1, " ".join(m[0][:-1].split()), explained(raw, lines, i)))
    return out


def functions(text):
    """(line, lines, name, reviewed) of each unsafe or raw function."""
    raw, blank = text.split("\n"), code(text)
    lines, out = blank.split("\n"), []
    ends = [m.start() for m in re.finditer("\n", blank)]
    braces = re.compile(r"[{}]")
    for m in DECL.finditer(blank):
        if not re.search(r"\b(unsafe|raw)\b", m[1]):
            continue
        i = bisect_left(ends, m.start())
        depth, end = 0, len(blank) - 1
        for b in braces.finditer(blank, m.end()):
            depth += 1 if b[0] == "{" else -1
            if depth == 0:
                end = b.start()
                break
        reviewed = explained(raw, lines, i)
        out.append((i + 1, bisect_left(ends, end) - i + 1, m[2], reviewed))
    return out


def tree(rev):
    """path -> text of every first-party .nu file with one of the words, at `rev`
    (None: the working tree)."""
    git = lambda *a: subprocess.run(["git", *a], capture_output=True, check=True).stdout
    cmd = ["grep", "-lzE", r"\b(unsafe|raw|Send|Sync)\b"] + ([rev] if rev else []) + ["--", "*.nu"]
    r = subprocess.run(["git", *cmd], capture_output=True)
    if r.returncode > 1:
        sys.exit(r.stderr.decode())
    names = [n for n in r.stdout.decode().split("\0") if n]
    if rev:
        names = [n[len(rev) + 1:] for n in names]
    names = [n for n in names if not TEST.search(n)]
    if not rev:
        return {n: open(n, encoding="utf-8", errors="replace").read() for n in names}
    ask = "".join(f"{rev}:{n}\n" for n in names).encode()
    data = subprocess.run(["git", "cat-file", "--batch"], input=ask,
                          capture_output=True, check=True).stdout
    out, at = {}, 0
    for n in names:
        nl = data.index(b"\n", at)
        size = int(data[at:nl].split()[-1])
        out[n] = data[nl + 1:nl + 1 + size].decode("utf-8", "replace")
        at = nl + 2 + size
    return out


def count(files):
    t = {}
    for path, text in files.items():
        row = t.setdefault(area(path), [0, 0, 0, 0])
        for _, lines, _, reviewed in functions(text):
            row[0] += 1
            row[1] += lines
            row[2] += not reviewed
        for _, words, reviewed in promises(path, text):
            row[2] += not reviewed
            row[3] += words.startswith("unsafe")
    return {a: r for a, r in t.items() if any(r)}


def main(argv):
    root = subprocess.run(["git", "rev-parse", "--show-toplevel"],
                          capture_output=True, text=True, check=True).stdout.strip()
    import os
    os.chdir(root)
    here = tree(None)
    if argv[:1] == ["--list"] and len(argv) == 2:
        for p in sorted(here):
            if area(p) == argv[1]:
                for line, lines, name, _ in functions(here[p]):
                    print(f"{p}:{line} {lines} {name}")
        return 0
    if argv == ["--unreviewed"]:
        n = 0
        for p in sorted(here):
            named = [(line, name, ok) for line, _, name, ok in functions(here[p])]
            for line, name, reviewed in sorted(named + promises(p, here[p])):
                if not reviewed:
                    n += 1
                    print(f"{p}:{line} {name}")
        print(f"unsafe_ratchet: {n} without '// SAFETY:'")
        return 1 if n else 0
    now = count(here)
    if not argv:
        print(f"{'area':32}{'functions':>10}{'lines':>8}{'unreviewed':>12}{'promises':>10}")
        for a, r in sorted(now.items(), key=lambda x: -x[1][0]):
            print(f"{a:32}{r[0]:>10}{r[1]:>8}{r[2]:>12}{r[3]:>10}")
        s = [sum(r[i] for r in now.values()) for i in range(4)]
        print(f"{'all':32}{s[0]:>10}{s[1]:>8}{s[2]:>12}{s[3]:>10}")
        return 0
    if argv[0] != "--against" or len(argv) != 2:
        print(__doc__)
        return 2
    base_files = tree(argv[1])
    base = count(base_files)
    known = subprocess.run(["git", "ls-tree", "-r", "--name-only", argv[1]],
                           capture_output=True, text=True, check=True).stdout.split("\n")
    known = {area(p) for p in known if p.endswith(".nu")}
    bad = []
    for a, r in sorted(now.items()):
        b = base.get(a, [0, 0, 0, 0])
        if a not in known:
            if r[2]:
                bad.append(f"{a}: new, and {r[2]} of its functions and promises have no '// SAFETY:'")
            continue
        for i, what in ((0, "unsafe or raw functions"), (1, "lines inside them"),
                        (2, "of them without '// SAFETY:'"), (3, "unsafe % Send / % Sync promises")):
            if r[i] > b[i] and not (i == 1 and a in LINES_FREE):
                bad.append(f"{a}: {r[i]} {what}, {b[i]} at the base")
    for line in bad:
        print(line)
    if bad:
        print("unsafe_ratchet: FAILED: code the compiler does not check may only shrink. "
              "Write it safe, or take as much out of the same area.")
        return 1
    print(f"unsafe_ratchet: no area grew ({sum(r[0] for r in now.values())} functions, "
          f"{sum(r[1] for r in now.values())} lines; at the base "
          f"{sum(r[0] for r in base.values())}, {sum(r[1] for r in base.values())})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
