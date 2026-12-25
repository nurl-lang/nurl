#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""nurlc's own table keys hold a `#`, which no name of a program can.

nurlc keeps what it knows of a binding `n` in the symbol table under
`n#ptr`, `n#mutable`, …, and what it knows of the function it compiles
under `#user_drops#`, `#last_call_guard#`, …, beside the program's own
names. A key spelled with `__` is a name a program may use, and
`: i n__ptr 5` then changes what nurlc knows of `n` (AGORA-1552).

  tools/table_keys.py               fail where a key is spelled with `__`
  tools/table_keys.py --fix [FILE]  spell them with `#`
  tools/table_keys.py --merge REF   in a merge of REF that stopped with
                                    conflicts in compiler/nurlc.nu, one side
                                    having the new spelling and the other the
                                    old: merge the two as if both had always
                                    had the new one
"""

import collections
import os
import re
import subprocess
import sys
import tempfile

SRC = "compiler/nurlc.nu"
# the calls that read or write a table
TABLE = re.compile(r"nurl_sym_|__recd|__park_append|__record_param_idx|origin_[gs]et|bck_save_expr|__sym_|"
                   r"__dsnap|__merge_impls|__vlj_get|__clo_run_attr|sym_list_has|__lazy|scan_method_sig")
# a name by itself, as a table's first word: a function's, not a key
WHOLE = re.compile(r"\( nurl_sym_\w+ \S+ ")
STR = re.compile(r"`([^`\n]*)`")
KEY = re.compile(r"__[A-Za-z0-9_]+")
WORD = re.compile(r"(?<![A-Za-z0-9_])__[A-Za-z0-9_]+")


def call_of(line, at):
    """The function called with what stands at `at`, and where the call starts."""
    depth, j = 0, at - 1
    while j >= 0:
        if line[j] == ")":
            depth += 1
        elif line[j] == "(":
            if depth == 0:
                break
            depth -= 1
        j -= 1
    m = re.match(r"\(\s*(\S+)", line[j:]) if j >= 0 else None
    return (m[1] if m else ""), j


def is_code(line):
    return not line.lstrip().startswith("//")


def comment_at(line):
    """Where the line's comment starts, or its length."""
    inside = False
    for i, c in enumerate(line):
        if c == "`":
            inside = not inside
        elif c == "/" and not inside and line[i:i + 2] == "//":
            return i
    return len(line)


def table_keys(lines):
    """Every `__` key a table call of these lines names: {key: first line}."""
    keys = {}
    for i, line in enumerate(lines):
        if not is_code(line) or "`" not in line:
            continue
        for m in STR.finditer(line):
            if not KEY.fullmatch(m[1]) or m[1] in keys:
                continue
            fn, j = call_of(line, m.start())
            if not m[1].endswith("__") and WHOLE.fullmatch(line[j:m.start()]):
                continue
            while fn.startswith("nurl_str_cat") and j >= 0:
                fn, j = call_of(line, j)
            if TABLE.search(fn):
                keys[m[1]] = i + 1
    return keys


def fixed(text):
    lines = text.split("\n")
    keys = set(table_keys(lines))
    # (a comment speaks of a function by its name)
    said = keys - set(re.findall(r"(?m)^(?:unsafe |inline |pub )*@ (__\w+)", text))

    def new(m):
        s = m[1]
        at = s.find("__")
        while at > 0 and s[at:] not in keys:
            at = s.find("__", at + 1)
        if at > 0 and re.fullmatch(r"[A-Za-z0-9_]+", s):    # a name and its key in one
            return "`" + s[:at] + s[at:].replace("__", "#") + "`"
        words = s.split(" ")
        if any(words) and all(w == "" or w in keys for w in words):
            return "`" + s.replace("__", "#") + "`"
        return m[0]

    def one(line):
        at = 0 if not is_code(line) else comment_at(line)
        return STR.sub(new, line[:at]) + WORD.sub(
            lambda m: m[0].replace("__", "#") if m[0] in said else m[0], line[at:])

    return "\n".join(one(line) for line in lines)


def merge(ref):
    def show(rev):
        return subprocess.run(["git", "show", f"{rev}:{SRC}"], check=True, capture_output=True, text=True,
                              encoding="utf-8").stdout
    base = subprocess.run(["git", "merge-base", "HEAD", ref], check=True, capture_output=True, text=True).stdout.strip()
    with tempfile.TemporaryDirectory() as d:
        names = []
        for name, text in (("this branch", fixed(show("HEAD"))), ("base", fixed(show(base))), (ref, fixed(show(ref)))):
            names.append(os.path.join(d, name.replace("/", "_")))
            with open(names[-1], "w", encoding="utf-8") as f:
                f.write(text)
        r = subprocess.run(["git", "merge-file", "-p", *names], capture_output=True, text=True, encoding="utf-8")
    if r.returncode < 0 or r.returncode > 127:
        sys.exit(r.stderr)
    with open(SRC, "w", encoding="utf-8") as f:
        f.write(r.stdout)
    print(f"{SRC}: {r.returncode} conflicts left" if r.returncode else f"{SRC}: merged")
    return 1 if r.returncode else 0


def main(argv):
    if argv[:1] == ["--merge"] and len(argv) == 2:
        return merge(argv[1])
    if argv[:1] == ["--fix"] and len(argv) <= 2:
        path = argv[1] if len(argv) == 2 else SRC
        with open(path, encoding="utf-8") as f:
            text = f.read()
        new = fixed(text)
        with open(path, "w", encoding="utf-8") as f:
            f.write(new)
        print(f"{path}: {sum(a != b for a, b in zip(text.split(chr(10)), new.split(chr(10))))} lines")
        return 0
    if argv:
        print(__doc__)
        return 2
    with open(SRC, encoding="utf-8") as f:
        keys = table_keys(f.read().split("\n"))
    for k, line in sorted(keys.items(), key=lambda x: x[1]):
        print(f"{SRC}:{line}: the table key `{k}` is a name a program may use. "
              f"Write `{k.replace('__', '#')}` (tools/table_keys.py --fix).")
    print(f"table_keys: {len(keys)} keys spelled as a name" if keys else "table_keys: OK")
    return 1 if keys else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
