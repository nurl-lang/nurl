#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""No file calls another file's private function (`__name`).

nurlc refuses such a call, but only in a function the program reaches: a
library function no test calls would keep one until a user's program did.
This reads every .nu file of the tree instead.

    tools/check_private_calls.py            # exit 1 and a line for each
"""
import re
import subprocess
import sys

# Programs that make the call on purpose, to be refused.
REFUSED = re.compile(r"^compiler/tests/(diag|should_fail)_|(^tools/fuzz|/tests)/holes/")
# The compiler and its snapshot are one file each.
ALONE = re.compile(r"^compiler/nurlc(_lastgood)?\.nu$")


def code(text):
    """`text` without its comments and string literals (a backtick always ends one)."""
    return re.sub(r"//[^\n]*|`[^`]*`", " ", text)


def main():
    files = subprocess.run(["git", "ls-files", "*.nu"], check=True, capture_output=True, text=True).stdout.split("\n")
    calls, owners = set(), {}
    for f in filter(None, files):
        if ALONE.match(f):
            continue
        with open(f, encoding="utf-8", errors="replace") as src:
            text = code(src.read())
        own = set(re.findall(r"@\s+(__\w+)", text))
        for name in own:
            owners.setdefault(name, f)
        if REFUSED.search(f):
            continue
        # A declaration at a time: a parameter or a closure bound to such a
        # name comes first in the function that has it, and only there.
        for decl in re.split(r"\n(?=[^\s}])", text):
            local = set()
            for head in re.findall(r"[@\\]([^{}→]*)→", decl):
                local |= set(re.findall(r"(?<!\()(?<!\(\s)\b(__\w+)", head))
            local |= set(re.findall(r":\s*~?\s*(?:\((?:[^()]|\([^()]*\))*\)|[^\s()]+)\s+(__\w+)", decl))
            # (`~ __f fs { … }`, and the names a match arm gives its payload)
            local |= set(re.findall(r"~\s+(__\w+)\s", decl))
            for arm in re.findall(r"((?:\b\w+\s+)+)→", decl):
                local |= set(re.findall(r"\b(__\w+)", arm))
            calls |= {(f, name) for name in set(re.findall(r"\(\s*(__\w+)", decl)) - own - local}
    found = sorted((f, name) for f, name in calls if name in owners)
    for f, name in found:
        print(f"{f}: calls {name}, which is private to {owners[name]}: name it with one underscore where both use it")
    if not found:
        print("private calls: OK")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
