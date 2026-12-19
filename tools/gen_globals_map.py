#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/gen_globals_map.py — regenerate the globals appendix of
#  docs/dev/COMPILER_INTERNALS.md from compiler/nurlc.nu.
#
#  For every module-level mutable global (`: ~ <type> g_*`, any type) it
#  records the declaration line, the declaration comment (trailing, after
#  the initializer, or the comment block immediately above, section rules `// ──` left out,
#  task references removed), and the set of functions that WRITE it
#  (`= g_x …` in code, not in a comment or a string, excluding ==/!=/<=/>=
#  comparisons; a function starts at
#  `@ name`, also after `unsafe` / `inline` / `pub`). Rewrites the table
#  after the "## 6." heading (from its "| global |" header line to the
#  end of the file) in place.
# ============================================================
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "compiler/nurlc.nu"
DOC = ROOT / "docs/dev/COMPILER_INTERNALS.md"
MARK = "## 6."
# `: ~ <type> g_name <initializer>  // comment`: the type a word or a
# parenthesised type, the comment after the initializer (a backtick string
# in it may hold `//`).
DECL = re.compile(r": ~ (?:\S+|\((?:[^()]|\([^()]*\))*\)) (g_\w+)\b(?:[^`/]|`[^`]*`)*(?://\s*(.*))?$")
FN = re.compile(r"(?:(?:pub|unsafe|inline)\s+)*@ (\S+)")
# Task references in a comment: the table says what a global holds.
TASK = r"(?:AGORA-|[Aa]gora #|github#)\d+(?:\s+items?\s+\d+)?(?:,\s*#\d+)*"
TASK_ONLY = re.compile(rf"\s*\({TASK}(?:[,;]\s*{TASK})*\)")
TASK_AFTER = re.compile(rf"[,;]\s*{TASK}")
TASK_BEFORE = re.compile(rf"{TASK}[,;]\s*")
TASK_BARE = re.compile(rf"\s*{TASK}")

def clean(comment: str) -> str:
    c = TASK_ONLY.sub("", comment)
    c = TASK_AFTER.sub("", c)
    c = TASK_BEFORE.sub("", c)
    c = TASK_BARE.sub("", c)
    c = re.sub(r"\s{2,}", " ", c).strip()
    if len(c) > 110:
        c = c[:110].rsplit(" ", 1)[0] + " …"
    return c

def code_of(line: str) -> str:
    """The line without its `//` comment and with backtick strings blanked:
    a comment or a string that spells `= g_x` writes nothing."""
    out, in_str, i = [], False, 0
    while i < len(line):
        ch = line[i]
        if ch == "`":
            in_str = not in_str
            out.append(ch)
        elif in_str:
            out.append(" ")
        elif line.startswith("//", i):
            break
        else:
            out.append(ch)
        i += 1
    return "".join(out)

def build_table() -> str:
    src = SRC.read_text().splitlines()
    decl = {}
    for i, line in enumerate(src):
        g = DECL.match(line)
        if g:
            comment = g.group(2) or ""
            if not comment:
                j, cs = i - 1, []
                while j >= 0 and src[j].strip().startswith("//"):
                    text = src[j].strip()[2:].strip()
                    if not text.startswith("──"):
                        cs.insert(0, text)
                    j -= 1
                comment = " ".join(cs)
            decl[g.group(1)] = (i + 1, clean(comment))

    writes = {g: set() for g in decl}
    fn = None
    for line in src:
        m = FN.match(line)
        if m:
            fn = m.group(1)
        if fn is None:
            continue
        code = code_of(line)
        for g in set(re.findall(r"\bg_\w+\b", code)):
            # a write is `= g_x `, NOT the tail of ==/!=/<=/>=
            if g in decl and re.search(rf"(?<![=!<>])= {g}\b", code):
                writes[g].add(fn)

    out = ["| global | declared | written by | holds |", "|---|---|---|---|"]
    for g, (ln, c) in sorted(decl.items()):
        w = sorted(writes[g])
        ws = ", ".join(f"`{x}`" for x in w[:4]) + (f" +{len(w)-4}" if len(w) > 4 else "")
        out.append(f"| `{g}` | :{ln} | {ws or '(init only)'} | {c.replace('|', chr(92)+'|')} |")
    return "\n".join(out) + "\n"

def main() -> int:
    # No options: any argument is a mistake (this script REWRITES the doc
    # in place — `--help` must not trigger a silent write).
    if len(sys.argv) > 1:
        print(f"usage: {sys.argv[0]}   (no arguments; rewrites the appendix of {DOC} in place)")
        return 0 if sys.argv[1] in ("-h", "--help") else 2
    doc = DOC.read_text()
    idx = doc.find(MARK)
    if idx < 0:
        print(f"gen_globals_map: '{MARK}' heading not found in {DOC}", file=sys.stderr)
        return 1
    # keep the heading + its intro paragraph (everything up to the table)
    tbl = doc.find("| global |", idx)
    if tbl < 0:
        print("gen_globals_map: existing table not found after the heading", file=sys.stderr)
        return 1
    DOC.write_text(doc[:tbl] + build_table())
    print(f"gen_globals_map: rewrote the appendix in {DOC}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
