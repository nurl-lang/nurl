#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Does a change touch any of the given paths? (AGORA-1070)

    tools/ci_touches.py --base SHA [--head REV] PATTERN...

Prints `true` or `false`. formal.yml and certify.yml start for every pull
request and every merge-queue group, so that their gate job always reports
and can be a required check; this decides whether the expensive jobs run. A
workflow filtered by `paths:` never starts for a change outside them, and a
required check that never reports holds the pull request forever, while one
that is skipped counts as passed with the proof never run.

The patterns are those of a workflow's `paths:`: a path, or `dir/**` for
everything under `dir/`, and `!pattern` to take paths out again; the last
pattern that matches a file decides, as GitHub reads them.

It errs towards running. A diff that cannot be computed (the base is not
fetched, git fails) answers `true`, with the reason on stderr.
"""
import argparse
import subprocess
import sys


def matches(pattern, path):
    if pattern.endswith("/**"):
        return path.startswith(pattern[:-2])
    return path == pattern


def touches(files, patterns):
    """True when some file's last matching pattern is a positive one."""
    for f in files:
        hit = False
        for p in patterns:
            neg = p.startswith("!")
            if matches(p[1:] if neg else p, f):
                hit = not neg
        if hit:
            return True
    return False


def changed(base, head):
    r = subprocess.run(["git", "diff", "--name-only", "-z", "--no-renames", base, head],
                       capture_output=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode(errors="replace").strip())
    return [f for f in r.stdout.decode(errors="surrogateescape").split("\0") if f]


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--base", required=True)
    ap.add_argument("--head", default="HEAD")
    ap.add_argument("patterns", nargs="+", metavar="PATTERN")
    a = ap.parse_args(argv)
    try:
        files = changed(a.base, a.head)
    except (RuntimeError, OSError) as e:
        print(f"ci_touches: cannot read the diff {a.base}..{a.head} ({e}); answering true", file=sys.stderr)
        print("true")
        return 0
    print("true" if touches(files, a.patterns) else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
