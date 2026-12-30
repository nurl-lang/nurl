#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""tools/metamorph/library_alias.py — an import alias of a standard library
module changes no answer.

nurlc's rules know the library's types and functions by name (an `Rc` stays on
its thread, `rc_set` ends the views of a payload). So a program must get the
same answer when it imports the library under an alias. Every program given is
compiled twice, as it is and with an alias on each of its library imports and
`zq::` before each library name it uses:

  - accepted: the two modules are the same but for the places a message names;
  - refused:  both are, with the same diagnostics.

Usage:
  tools/metamorph/library_alias.py                 # probes, corpus, examples
  tools/metamorph/library_alias.py --shard K/N [--base SHA]
                                                   # one part in N of them, and
                                                   # those that differ from SHA
  tools/metamorph/library_alias.py FILE.nu …       # some
  NURLC=path                                       # another compiler

A file's part is by its name, so a new file moves no other into the part that
runs: a program that differs fails the change that brings it.

Exit: 0 = every answer is the same, 1 = one differs, 2 = nothing was compared.
"""

import collections
import concurrent.futures
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
NURLC = os.environ.get("NURLC", str(ROOT / "build" / "nurlc"))
ALIAS = "zq"
SKIPPED = "skipped"

DECL_FN = re.compile(r"(?:(?:pub|unsafe|inline|simd(?: v4)?) )*@ ([A-Za-z]\w*)")
DECL_TYPE = re.compile(r"(?:pub )?: (?:\| )?([A-Z]\w*)\s*[\[{]")
OWN = re.compile(r"(?:^|\n)\s*(?:(?:pub|unsafe|inline) )*(?:@|: \||:) ([A-Za-z_]\w*)")
IMPORT = re.compile(r"^(\s*\$ `stdlib/[^`]*`)[ \t]*$", re.M)
ALIASED = re.compile(r"^\s*\$ `[^`]*`[ \t]+[A-Za-z_]", re.M)
BESIDE = re.compile(r"^\s*\$ `([^`/\n]+)`", re.M)
TOKEN = re.compile(r"`[^`]*`|//[^\n]*|::|[A-Za-z_]\w*|\s+|.", re.S)
TEXT = re.compile(r'^(@\S+) = .*? c"(.*)"', re.M)


def library_names():
    names = set()
    for path in (ROOT / "stdlib").rglob("*.nu"):
        for line in path.read_text(errors="replace").splitlines():
            m = DECL_FN.match(line) or DECL_TYPE.match(line)
            if m:
                names.add(m[1])
    return names


def aliased(src, names):
    own = set(OWN.findall(src))
    out, before = [], ""
    for tok in TOKEN.findall(IMPORT.sub(lambda m: m[1] + " " + ALIAS, src)):
        # (after a `.` a word may be a field's name, which no alias stands before)
        if tok in names and tok not in own and before not in (".", "::"):
            out.append(ALIAS + "::")
        out.append(tok)
        if not tok.isspace() and not tok.startswith("//"):
            before = tok
    return "".join(out)


def compile_one(path):
    r = subprocess.run([NURLC, path], cwd=ROOT, capture_output=True, text=True,
                       errors="replace", timeout=300)
    return r.returncode, r.stdout, r.stderr


def errors(text, path):
    """The diagnostics, whole, by text: the columns are what an alias moves, and
    the directory is the comparison's own (a sibling module stands there too)."""
    text = text.replace(os.path.dirname(path) + os.sep, "")
    # (the whole name: `x.nu` is no part of `prefix.nu`)
    own = r"(?<![^\s'\"`(])" + re.escape(os.path.basename(path)) + r"(?::\d+:\d+|(?![\w.]))"
    found = re.findall(r"error: (.*)", re.sub(own, "HERE", text))
    return sorted(e.replace(ALIAS + "::", "") for e in found
                  if not re.match(r"(aborting due to|compilation aborted)", e))


def module(text, path):
    """The module without the places in `path` that its messages name: the line
    and column in each such text, and the length of that text's type. The
    directory is the comparison's own, for a sibling module as well."""
    text = text.replace(os.path.dirname(path) + os.sep, "DIR/")
    path = "DIR/" + os.path.basename(path)
    place = re.compile(re.escape(path) + r":\d+:\d+")
    moved = {name for name, value in TEXT.findall(text) if place.search(value)}
    text = place.sub("HERE", text).replace(path, "HERE")

    def lengths(line):
        # (a name inside a text is part of the program, not a use of one)
        code = re.sub(r'"[^"]*"', '""', line)
        if not any(name in moved for name in re.findall(r"@[\w.$]+", code)):
            return line
        return re.sub(r"\[\d+ x i8\]", "[N x i8]", line)

    return "\n".join(map(lengths, text.split("\n"))) if moved else text


def compare(path, names):
    """(kind, detail) of one program; kind `same` or `refused` is right."""
    src = pathlib.Path(path).read_text(errors="replace")
    if not IMPORT.search(src) or ALIASED.search(src):
        return SKIPPED, ""
    answers = []
    with tempfile.TemporaryDirectory() as tmp:
        for which, text in (("a", src), ("b", aliased(src, names))):
            # (paths of one length, so that the texts that hold them are too)
            f = pathlib.Path(tmp, which, os.path.basename(path))
            f.parent.mkdir()
            f.write_text(text)
            # (what it imports from beside itself is found there)
            for name in set(BESIDE.findall(src)):
                beside = pathlib.Path(path).resolve().parent / name
                if beside.is_file() and name != f.name:
                    (f.parent / name).symlink_to(beside)
            try:
                rc, out, err = compile_one(str(f))
            except subprocess.TimeoutExpired:
                return "timeout", which
            answers.append((rc, out, err, str(f)))
    (rc1, out1, err1, f1), (rc2, out2, err2, f2) = answers
    e1, e2 = errors(err1, f1), errors(err2, f2)
    if rc1 < 0 or rc2 < 0:
        return "crash", f"exit {rc1} and {rc2}"
    if (rc1 == 0) != (rc2 == 0):
        said = "only under the alias" if rc2 else "only without the alias"
        return "verdict", f"refused {said}: {e2 or e1}"
    if rc1 == 0:
        return ("same", "") if module(out1, f1) == module(out2, f2) else ("module", "")
    if not e1 or not e2:
        return "failure", f"exit {rc1} and {rc2} with no diagnostic"
    return ("refused", "") if e1 == e2 else ("message", f"{e1} / {e2}")


def main():
    args = sys.argv[1:]
    shard = (1, 1)
    if args[:1] == ["--shard"]:
        k, _, n = "".join(args[1:2]).partition("/")
        if not (k.isdigit() and n.isdigit() and 1 <= int(k) <= int(n)):
            print("library_alias.py: --shard K/N, with 1 <= K <= N", file=sys.stderr)
            return 2
        shard, args = (int(k), int(n)), args[2:]
    changed = set()
    if args[:1] == ["--base"] and len(args) > 1:
        r = subprocess.run(["git", "-c", "safe.directory=*", "diff", "--no-renames", "--name-only", args[1], "HEAD"],
                           cwd=ROOT, capture_output=True, text=True)
        if r.returncode:
            print(f"library_alias.py: cannot read what differs from {args[1]}: {r.stderr.strip()}", file=sys.stderr)
            return 2
        changed, args = set(r.stdout.splitlines()), args[2:]
    files = args or [
        str(p) for d in ("tools/fuzz/holes", "compiler/tests", "examples")
        for p in sorted((ROOT / d).glob("*.nu"))]
    if not args:
        rel = {f: os.path.relpath(f, ROOT) for f in files}
        files = [f for f in files
                 if zlib.crc32(rel[f].encode()) % shard[1] == shard[0] - 1 or rel[f] in changed]
    names = library_names()
    count = collections.Counter()
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        for f, (kind, detail) in zip(files, pool.map(lambda f: compare(f, names), files)):
            count[kind] += 1
            if kind not in ("same", "refused", SKIPPED):
                print(f"DIFFERS {f}: {kind} {detail}")
    right = count["same"] + count["refused"]
    wrong = sum(count.values()) - right - count[SKIPPED]
    print(f"library alias: {right} answers the same ({count['same']} accepted, "
          f"{count['refused']} refused), {wrong} differ, "
          f"{count[SKIPPED]} import no library or have aliases already")
    if wrong:
        return 1
    return 0 if right else 2


if __name__ == "__main__":
    sys.exit(main())
