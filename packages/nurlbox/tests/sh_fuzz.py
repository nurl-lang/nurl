#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tests/sh_fuzz.py — what `sh` makes of a word, against two other shells.

    tests/sh_fuzz.py NURLBOX [--seed N] [--count N]

Random words of quotes, parameters, `${x#pattern}`, `${x:-word}`, `$( … )`,
arithmetic and wildcards, as arguments, in a `case`, a `for` and an assignment,
with values that hold blanks and wildcards and several settings of $IFS. Only
where dash and busybox agree does their answer count. The same seed gives the
same commands. Exit 1 when an answer differs, 0 also where one of the two
shells is missing.

Left out, because the two answer otherwise than POSIX asks: `.*`, which finds
`.` and `..` there, and a backslash that an expansion gave, which quotes a
wildcard there. Where a command has a wildcard, slashes side by side count as
one: a name that it finds has one here (`//b*` gives `/bin`). Where
the last parameter is empty and something unquoted and empty stands behind it,
`"$@"$2`, the two lose its field and bash keeps it, as `sh` here does: a random
command has it now and then (seed 3 does).
"""
import argparse
import concurrent.futures
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

NAMES = ["x", "y", "z", "u", "e"]
VALUES = ["'a b'", "'*'", "abab", "a.b.c", "'  a  b '", "/a/b", "''", "'a*b'", "a:b::c", "b"]

INSIDE = ["a", "b", "a-c", '"*"', "\\*", '"]"', "\\]", '"-"', '"!"', '"^"', "'?'", "/", '""', '""', "-"]


def one_slash(answer):
    return re.sub(rb"//+", b"/", answer[0]), answer[1]


class Words:
    def __init__(self, seed):
        self.r = random.Random(seed)

    def pattern(self):
        parts = ["a", "b", "*", "?", "[ab]", "[!a]", '"*"', "\\*", "'*'", "$x", '"$y"', "/", "c", '"a b"']
        # (a class with quoted bytes in it, which stand for themselves)
        parts += ["[" + self.r.choice(["", "!"]) + "".join(self.r.choice(INSIDE) for _ in range(self.r.randrange(1, 4))) + "]"] * 3
        return "".join(self.r.choice(parts) for _ in range(self.r.randrange(1, 4)))

    def word(self, depth, quoted):
        if depth > 0 and self.r.randrange(8) == 0:
            return ""
        return "".join(self.part(depth, quoted) for _ in range(self.r.randrange(1, 4)))

    def part(self, depth, quoted):
        r = self.r
        kind = r.randrange(16)
        if kind < 3:
            return r.choice(["a", "b", "ab", "-", "a.b", "/"])
        if kind == 3:
            return r.choice(["$%s", "${%s}"]) % r.choice(NAMES)
        if kind == 4 and not quoted:
            return '"' + self.word(depth + 1, True) + '"'
        if kind == 5 and not quoted:
            return "'" + r.choice(["a b", "$x", "*", '"']) + "'"
        if kind == 6:
            return "\\" + r.choice((["$", '"'] if quoted else ["$", '"', "a", "*", "{"]) + ["}"] * (depth > 0))
        if kind == 7 and depth < 3:
            return "${" + r.choice(NAMES) + r.choice(["#", "##", "%", "%%"]) + self.pattern() + "}"
        if kind == 8 and depth < 3:
            return "${" + r.choice(NAMES) + r.choice([":-", "-", ":+", "+"]) + self.word(depth + 1, quoted) + "}"
        if kind == 9:
            return r.choice(["$1", "$2", "$#", "${1}", "${#x}", "${3}"])
        if kind == 10:
            return r.choice(["$@", "$*", "${@}"])
        if kind == 11 and depth < 2:
            return "$(echo " + self.word(depth + 1, False) + ")"
        if kind == 12:
            return "$((%s))" % r.choice(["1+2", "n*2", "$n-1", "-n", "(n+1)*2", "n>2", "n%2", "7/2"])
        if kind == 13 and quoted:
            return " "
        if kind == 14 and depth < 2:
            return "`echo " + r.choice(["a", "$x", '"$y"']) + "`"
        return "c"

    def command(self):
        r = self.r
        head = "".join("%s=%s; " % (v, r.choice(VALUES)) for v in "xyz") + "e=; n=%d; " % r.randrange(5)
        head += r.choice(["", "", "", "IFS=:; ", "IFS=' :'; ", "IFS=; "])
        head += "set -- " + " ".join(r.choice(["a", '"b c"', "''", "d"]) for _ in range(r.randrange(4))) + "; "
        kind = r.randrange(7)
        if kind == 6:
            # an assignment before a command: a special builtin's stays
            first = r.choice([":", "true", "export q=1", "eval 'y=$x'", "eval 'x=in'", "set -- p q", "unset q", "echo", "f", "cd ."])
            head += r.choice(["", "export x; ", "export x=1 y; ", "export u; u=2; "])
            shown = "printf \"<%s>\" \"$x\" \"$y\" \"$q\" \"$u\""
            # (and what a shell in it does to its own names)
            tail = "sh -c '%s; %s'; %s; pwd; printenv x y q u; true" % (shown, r.choice(["x=5", "unset x", "export q=5", "y=5; export y", "u=5", "cd /"]), shown)
            return head + "f() { y=$x; x=in; }; x=%s %s; printf '<%%s>' \"$x\" \"$y\" $#; %s" % (self.word(0, False), first, tail)
        if kind < 3:
            return head + "printf '<%s>' " + " ".join(self.word(0, False) for _ in range(r.randrange(1, 3)))
        if kind == 3:
            arms = (self.word(0, False), self.pattern(), self.pattern(), self.pattern())
            return head + "case %s in %s) echo 1;; %s|%s) echo 2;; *) echo 3;; esac" % arms
        if kind == 4:
            return head + "v=" + self.word(0, False) + "; printf '<%s>' \"$v\""
        return head + "for i in " + self.word(0, False) + "; do printf '[%s]' \"$i\"; done"


def main():
    ap = argparse.ArgumentParser(description="sh's words against dash and busybox")
    ap.add_argument("nurlbox")
    ap.add_argument("--seed", type=int, default=2)
    ap.add_argument("--count", type=int, default=4000)
    args = ap.parse_args()
    if not (shutil.which("dash") and shutil.which("busybox")):
        print("sh_fuzz: skipped (needs dash and busybox)")
        return 0
    box = os.path.abspath(args.nurlbox)
    words = Words(args.seed)
    commands = [words.command() for _ in range(args.count)]
    # (what a child sees of the environment is asked too: nothing of ours in it)
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": "/h"}
    with tempfile.TemporaryDirectory() as work:
        for name in ("ab", "a.b"):
            with open(os.path.join(work, name), "w", encoding="utf-8"):
                pass

        def run(shell, command):
            try:
                p = subprocess.run(shell + ["-c", command], capture_output=True, timeout=20, cwd=work, env=env, check=False)
                return p.stdout, p.returncode
            except subprocess.TimeoutExpired:
                return b"", "no end"

        def compare(command):
            want = run(["dash"], command)
            if want[1] != 0 or want != run(["busybox", "sh"], command):
                return None
            got = run([box, "sh"], command)
            if got != want and re.search(r"[*?\[]", command):
                got, want = one_slash(got), one_slash(want)
            return got == want, command, want, got

        with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
            results = [r for r in pool.map(compare, commands) if r]
    wrong = [r for r in results if not r[0]]
    for _, command, want, got in wrong[:10]:
        print("  %s\n    want %s\n    got  %s" % (command, want, got))
    print("sh_fuzz: %d commands, dash and busybox agree on %d, %d differ" % (len(commands), len(results), len(wrong)))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
