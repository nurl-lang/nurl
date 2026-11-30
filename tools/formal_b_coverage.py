#!/usr/bin/env python3
"""formal/B/COVERAGE.md: which functions of the library's raw code phase B names (AGORA-1072).

formal/README.md says of phase B that each library piece it names has a model
of its raw code. This makes the sentence checkable, the way formal/B/SUMMARIES.md
does for the certificate's library summaries: for every file of the standard
library that holds raw code, the functions it defines, and which of them a
model in formal/B/*.lean names.

  * A file is listed when its source has an `unsafe` block or calls the
    allocator (`nurl_alloc`, `nurl_realloc`, `nurl_free`), under stdlib/core
    and stdlib/std; or when a formal/B/*.lean file cites it by its path
    (`stdlib/std/channel.nu`: a model of code that is built on raw code
    elsewhere).
  * A function is one `@ name ...` definition at the start of a line,
    behind its modifiers if it has any (`unsafe @ name`, `inline @ name`,
    `raw`, `pub`, `simd`). A method inside a trait implementation's braces
    is not listed by itself.
  * A function is *named* when its name occurs as a whole word in the
    prose of a formal/B/*.lean file: a comment, a docstring or a string
    literal (or as the prefix of a generic's instances, `vec_push__`).
    That is where a model cites the library function it is of; an
    identifier of the Lean code does not count. It is a match of words,
    and says no more than that the word is there: a common word matches
    by chance (`alloc`, which the models' comments use for A2's allocation
    map, is listed as named for `stdlib/core/mem.nu`), it is not a claim
    that every path of the function is proven, and a function not named
    may still be built only of named ones. What the list does say for
    certain is the other half: a function that is not named is cited by
    no model.

  formal_b_coverage.py           write formal/B/COVERAGE.md
  formal_b_coverage.py --check   fail when the file is not what the sources say

Development tooling: nothing on a user's path reads it. formal.yml checks the
file when a change touches the proof; a change to the library alone does not
run the proof, so the list can lag such a change until the next one that does
(`--check` says so then).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "formal" / "B" / "COVERAGE.md"
RAW = re.compile(r"\bunsafe\b|\bnurl_alloc\b|\bnurl_realloc\b|\bnurl_free\b")
# a definition at the start of a line, behind any of the declaration's
# modifiers (`unsafe @ mem_replace`, `unsafe inline @ raw_block`, `pub @ f`)
FN = re.compile(r"^(?:(?:inline|raw|unsafe|pub|simd)[ \t]+)*@ ([A-Za-z_][A-Za-z0-9_]*)", re.M)


def strip_comments(src: str) -> str:
    """Drop `//` line comments (a mention of `unsafe` in prose is no raw code)."""
    out = []
    for line in src.splitlines():
        i = line.find("//")
        # a `//` inside a backquoted text literal is rare enough here to ignore:
        # the marker words are identifiers, and a literal holding one would only
        # add a file to the list, which a reader can see
        out.append(line if i < 0 else line[:i])
    return "\n".join(out)


def cited_files() -> set[str]:
    """The library files formal/B/*.lean cite by path."""
    cited: set[str] = set()
    for p in sorted((ROOT / "formal" / "B").glob("*.lean")):
        cited.update(re.findall(r"stdlib/(?:core|std)/[A-Za-z0-9_]+\.nu", p.read_text(encoding="utf-8")))
    return cited


def listed_files() -> list[tuple[Path, bool]]:
    """(file, has raw code) for every file with raw code or cited by a model."""
    cited = cited_files()
    files = []
    for d in ("stdlib/core", "stdlib/std"):
        for p in sorted((ROOT / d).glob("*.nu")):
            raw = bool(RAW.search(strip_comments(p.read_text(encoding="utf-8"))))
            if raw or p.relative_to(ROOT).as_posix() in cited:
                files.append((p, raw))
    return files


def lean_prose(src: str) -> str:
    """The text of a Lean file that is not code: its comments (`--` to the
    end of the line, `/- … -/` with its nesting, docstrings among them) and
    its string literals. A library function is cited there; an identifier
    of the code is the model's own name (`alloc`, a field of the heap, is
    not `stdlib/core/mem.nu`'s `alloc`)."""
    out: list[str] = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("--", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            out.append(src[i:j])
            i = j
        elif src.startswith("/-", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if src.startswith("/-", j):
                    depth += 1
                    j += 2
                elif src.startswith("-/", j):
                    depth -= 1
                    j += 2
                else:
                    j += 1
            out.append(src[i:j])
            i = j
        elif c == '"':
            j = i + 1
            while j < n and src[j] != '"':
                j += 2 if src[j] == "\\" else 1
            out.append(src[i:j + 1])
            i = j + 1
        else:
            i += 1
    return "\n".join(out)


def model_words() -> set[str]:
    """The words of the models' prose. (Asked of every model, not only of
    the ones that cite the function's file by path: a model cites
    `mem_replace` without naming `stdlib/core/mem.nu`, and the list's
    certain half, "not named: no model cites it", must not lose it.)"""
    words: set[str] = set()
    for p in sorted((ROOT / "formal" / "B").glob("*.lean")):
        for w in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", lean_prose(p.read_text(encoding="utf-8"))):
            words.add(w)
            # (`vec_push__`, the prefix of a generic function's instances, names `vec_push`)
            words.add(w.rstrip("_"))
    return words


def render() -> str:
    words = model_words()
    rows = []
    total = named_total = 0
    for p, raw in listed_files():
        fns = []
        for name in FN.findall(p.read_text(encoding="utf-8")):
            if name not in fns:
                fns.append(name)
        named = [f for f in fns if f in words]
        rest = [f for f in fns if f not in words]
        total += len(fns)
        named_total += len(named)
        rows.append((p.relative_to(ROOT).as_posix(), fns, named, rest, raw))
    with_model = [r for r in rows if r[2]]
    without = [r for r in rows if not r[2]]
    lines = [
        "# What phase B names of the library's raw code (`formal/B/`, AGORA-1072)",
        "",
        "Generated by `python3 tools/formal_b_coverage.py` from `stdlib/core/*.nu`, `stdlib/std/*.nu` and",
        "`formal/B/*.lean`. Do not edit by hand; `--check` says when it is stale.",
        "",
        "A file is listed when its source has an `unsafe` block or calls the allocator (`nurl_alloc`,",
        "`nurl_realloc`, `nurl_free`), or when a `formal/B/*.lean` file cites it by path (a model of code",
        "built on raw code elsewhere). A function is *named* when its name occurs as a word in the",
        "prose of a `formal/B/*.lean` file: a comment, a docstring or a string literal, where a model",
        "cites the library function it is of (an identifier of the Lean code does not count). That is",
        "a match of words and says no more than that the word is there: a common word matches by",
        "chance (`alloc`, the models' word for A2's allocation map, is listed as named for",
        "`stdlib/core/mem.nu`), it is no claim that every path of the function is proven, and a",
        "function not named may be built only of named ones. What the list says for certain is the",
        "other half: **a function that is not named is cited by no model**, and a file with no named",
        "function has no model at all.",
        "",
        f"- **Files listed**: {len(rows)}, of which {sum(1 for r in rows if r[4])} hold raw code; with at least one named function: {len(with_model)}; with none: {len(without)}.",
        f"- **Functions in those files**: {total}; named in `formal/B/`: {named_total}.",
        "",
        "| file | raw code | functions | named | not named |",
        "|---|---|---:|---:|---:|",
    ]
    for path, fns, named, rest, raw in rows:
        lines.append(f"| `{path}` | {'yes' if raw else 'no'} | {len(fns)} | {len(named)} | {len(rest)} |")
    lines.append("")
    for path, fns, named, rest, raw in rows:
        lines.append(f"## `{path}`")
        lines.append("")
        lines.append("Named: " + (", ".join(f"`{f}`" for f in named) if named else "none") + ".")
        lines.append("")
        lines.append("Not named: " + (", ".join(f"`{f}`" for f in rest) if rest else "none") + ".")
        lines.append("")
    return "\n".join(lines)


def main() -> int:
    text = render()
    if "--check" in sys.argv[1:]:
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != text:
            print(f"error: {OUT.relative_to(ROOT)} is out of date; regenerate with "
                  "`python3 tools/formal_b_coverage.py`", file=sys.stderr)
            return 1
        print(f"ok: {OUT.relative_to(ROOT)} matches the library and formal/B")
        return 0
    OUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
