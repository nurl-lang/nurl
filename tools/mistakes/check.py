#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/mistakes/check.py - do nurlc's messages mend a program on their own?

Each `*.txt` beside this file is a small program written with the habits of
another language: `if (a == b) {`, `xs[0]`, `let x = 5;`. (Not `.nu`: nurlfmt
would space them as NURL.) The check does what
a reader does who knows nothing of NURL but the message: it compiles, takes
the first error, puts what the message says to write (`Write 'X' for 'Y'.`,
`Write 'X' behind this '}'`, `leave it out`) at the place it names, and
compiles again, until the program compiles. A program that does not get there
is a message that does not say enough, and fails the check.

    tools/mistakes/check.py [--nurlc PATH] [-v] [--update] [--errors DIR] [FILE...]

`-v` prints every step. The steps are recorded in `steps.record`, so a change
of a message shows in review: `--update` writes it anew. `--errors` keeps what
the compiler printed, for tools/check_diag_coverage.sh. A file whose first
line is `// stops: <words>` is one
whose mistake nobody can mend without knowing the program's intent: its first
error has to contain the words instead.
"""
import argparse
import difflib
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
ERR = re.compile(r"^.*?:(\d+):(\d+): error: (.*)$")
FOR = re.compile(r"Write '((?:[^'`]|`[^`]*`)+)' for '((?:[^'`]|`[^`]*`)+)'(?: on line (\d+))?")
ALONE = re.compile(r"Write '((?:[^'`…]|`[^`]*`)+)'(?! behind| for)")
LINE = re.compile(r"add this line at the top of the file:\s+(\$ `[^`]+`)")
BEHIND = re.compile(r"Write '([^']+)' behind this '}'")
OUT = re.compile(r"[Ll]eave (?:it|the ';'|this '}') out")
STEPS = 60


def operand_end(s, i):
    """Where the NURL operand that starts at `i` of `s` ends."""
    while i < len(s) and s[i] == " ":
        i += 1
    if i >= len(s):
        return i
    if s[i] in "([":
        depth = 0
        while i < len(s):
            depth += (s[i] in "([{") - (s[i] in ")]}")
            i += 1
            if not depth:
                return i
        return i
    if s[i] == "`":
        return s.find("`", i + 1) + 1 or len(s)
    m = re.match(r"-?\w[\w.]*", s[i:])
    if m:
        return i + m.end()
    m = re.match(r"==|!=|<=|>=|<<|>>|&&|\|\||\^\^|[-+*/%<>&|.]|[!#]", s[i:])
    if not m:
        return i + 1
    i = operand_end(s, i + m.end())
    return i if m.group(0) == "!" else operand_end(s, i)


def mended(src, line, col, msg):
    """The source with the message's cure in it, or None."""
    rows = src.split("\n")
    if (m := LINE.search(msg)):
        return m.group(1) + "\n" + src
    if line > len(rows):
        return None
    row = rows[line - 1].encode()
    at = col - 1
    head, rest = row[:at].decode("utf-8", "replace"), row[at:].decode("utf-8", "replace")
    if (m := FOR.search(msg)) and m.group(3):
        n = int(m.group(3)) - 1
        if n >= len(rows) or m.group(2) not in rows[n]:
            return None
        rows[n] = rows[n].replace(m.group(2), m.group(1), 1)
    elif m:
        # (the text stands at the caret, or on its line)
        if rest.startswith(m.group(2)):
            rows[line - 1] = head + m.group(1) + rest[len(m.group(2)):]
        elif m.group(2) in rows[line - 1]:
            rows[line - 1] = rows[line - 1].replace(m.group(2), m.group(1), 1)
        else:
            return None
    elif (m := ALONE.search(msg)) and re.match(r"[-+*/%<>=!&|]", rest):
        # (an operator's cure is the whole expression)
        rows[line - 1] = head + m.group(1) + rest[operand_end(rest, 0):]
    elif (m := BEHIND.search(msg)) and rest.startswith("}"):
        rows[line - 1] = head + "} " + m.group(1) + rest[1:]
    elif "write it behind this '}'" in msg and rest.startswith("}"):
        # (the next line that is not empty)
        n = next((k for k in range(line, len(rows)) if rows[k].strip()), None)
        if n is None:
            return None
        rows[line - 1:n + 1] = [head + "} " + rows[n].strip()]
    elif OUT.search(msg) and rest[:1] in "};":
        rows[line - 1] = head + rest[1:]
    else:
        return None
    return "\n".join(rows)


def first_error(nurlc, src, work, keep=None):
    path = os.path.join(work, "p.nu")
    with open(path, "w") as f:
        f.write(src)
    r = subprocess.run([nurlc, path], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
                       timeout=60, env=dict(os.environ, NURL_STDLIB=ROOT))
    if keep:
        with open(keep, "w") as f:
            f.write(r.stderr)
    if r.returncode == 0:
        return None
    for row in r.stderr.splitlines():
        if (m := ERR.match(row)):
            return int(m.group(1)), int(m.group(2)), m.group(3)
    return 0, 0, r.stderr.strip()[:300] or f"exit status {r.returncode}"


def follow(nurlc, path, steps, errors=None):
    """None when the program compiles in the end, else what is wrong. The
    messages on the way go into `steps`."""
    name = os.path.splitext(os.path.basename(path))[0]
    with open(path) as f:
        src = f.read()
    stops = re.match(r"// stops: (.*)", src)
    seen = {src}
    with tempfile.TemporaryDirectory() as work:
        for step in range(STEPS):
            err = first_error(nurlc, src, work, errors and os.path.join(errors, f"mistake_{name}_{step}.err"))
            if err is None:
                return "compiles, and its first line says it stops" if stops else None
            line, col, msg = err
            steps.append(f"  {line}:{col}: {msg}")
            if stops:
                return None if stops.group(1) in msg else f"{line}:{col}: {msg}"
            new = mended(src, line, col, msg)
            if new is None:
                return f"{line}:{col}: {msg}\n    | {(src.splitlines() + [''] * line)[line - 1].strip()}"
            if new in seen:
                return f"{line}:{col}: the same cure again: {msg}"
            seen.add(new)
            src = new
    return f"not mended after {STEPS} steps"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--nurlc", default=os.path.join(ROOT, "build", "nurlc"))
    ap.add_argument("-v", action="store_true", help="print every step")
    ap.add_argument("--update", action="store_true", help="write steps.record anew")
    ap.add_argument("--errors", help="keep what the compiler printed in this directory")
    ap.add_argument("files", nargs="*")
    a = ap.parse_args()
    every = sorted(os.path.join(HERE, f) for f in os.listdir(HERE) if f.endswith(".txt"))
    files = a.files or every
    bad, said = 0, []
    for path in files:
        steps = []
        why = follow(os.path.abspath(a.nurlc), path, steps, a.errors)
        said += [os.path.basename(path)] + steps
        if a.v:
            print("\n".join([os.path.basename(path)] + steps))
        if why:
            bad += 1
            print(f"NOT MENDED {os.path.basename(path)}: {why}")
    print(f"mistakes: {len(files) - bad} of {len(files)} programs mended by the messages alone")
    record = os.path.join(HERE, "steps.record")
    text = "\n".join(said) + "\n"
    if a.update and not a.files:
        with open(record, "w") as f:
            f.write(text)
    elif not a.files:
        with open(record) as f:
            old = f.read()
        if old != text:
            bad += 1
            sys.stdout.writelines(difflib.unified_diff(old.splitlines(True), text.splitlines(True), "steps.record", "now"))
            print("mistakes: the messages are not the recorded ones: read them, then tools/mistakes/check.py --update")
    return 1 if bad or not files else 0


if __name__ == "__main__":
    sys.exit(main())
