#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Is a change one of packages alone that nothing outside packages/ uses?

    tools/ci_package_only.py --base SHA [--head REV]

Prints `true` or `false`. ci.yml asks it of a pull request and of a
merge-queue group. For `true` it runs the two gate jobs, which compile the
packages, and leaves out the jobs that compile no package: the corpus, the
sanitizer corpus, FreeBSD, the unikernel.

`true` needs every changed file to be
  * under packages/<name>/, where <name> is not used by the rest of the
    tree: no NURL source outside packages/ imports it, no script there names
    it in a line that is not a comment, and no package that is used so
    depends on it;
  * a changelog fragment (changes/), or Markdown; or
  * the workflow of a package, which ci.yml does not run.

It errs towards running: a diff that cannot be read, a manifest that cannot
be parsed, an empty change, or a file it does not know answers `false`.
"""
import argparse
import os
import re
import subprocess
import sys

PACKAGE_WORKFLOWS = {".github/workflows/%s.yml" % w
                     for w in ("dnsd", "lua", "nwasm", "otel", "psql", "riscv-emulator", "video")}
# This script and its controls name packages as examples, and use none.
OWN = {"tools/ci_package_only.py", "tools/tests/test_ci_package_only.py"}
IMPORT = re.compile(r"^\s*\$\s*`packages/([A-Za-z0-9_-]+)/", re.M)
NAMED = re.compile(r"packages/([A-Za-z0-9_-]+)")
DEP = re.compile(r"path\s*=\s*\"\.\./([A-Za-z0-9_-]+)\"")


def git(*args):
    r = subprocess.run(["git"] + list(args), capture_output=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode(errors="replace").strip())
    return [f for f in r.stdout.decode(errors="surrogateescape").split("\0") if f]


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def used_packages(root="."):
    """The packages something outside packages/ uses, and what those depend on."""
    used = set()
    for f in git("-C", root, "ls-files", "-z"):
        if f in OWN or f.startswith(("packages/", "changes/", ".github/")):
            continue
        path = os.path.join(root, f)
        if not os.path.isfile(path):
            continue
        if f.endswith(".nu"):
            used.update(IMPORT.findall(read(path)))
        elif f.endswith((".sh", ".py", ".mjs", ".cjs", ".ps1", ".bat")):
            for line in read(path).splitlines():
                if not line.lstrip().startswith(("#", "//", "::", "REM ")):
                    used.update(NAMED.findall(line))
    todo = list(used)
    while todo:
        manifest = os.path.join(root, "packages", todo.pop(), "nurl.toml")
        if os.path.isfile(manifest):
            for dep in DEP.findall(read(manifest)):
                if dep not in used:
                    used.add(dep)
                    todo.append(dep)
    return used


def package_only(files, used):
    packages = False
    for f in files:
        parts = f.split("/")
        if parts[0] == "packages" and len(parts) > 2:
            if parts[1] in used:
                return False
            packages = True
        elif not (parts[0] == "changes" or f.endswith(".md") or f in PACKAGE_WORKFLOWS):
            return False
    return packages


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--base", required=True)
    ap.add_argument("--head", default="HEAD")
    ap.add_argument("--list-used", action="store_true", help="print the packages in use to stderr")
    a = ap.parse_args(argv)
    try:
        files = git("diff", "--name-only", "-z", "--no-renames", a.base, a.head)
        used = used_packages()
    except (RuntimeError, OSError) as e:
        print(f"ci_package_only: {e}; answering false", file=sys.stderr)
        print("false")
        return 0
    if a.list_used:
        print("used: " + " ".join(sorted(used)), file=sys.stderr)
    print("true" if package_only(files, used) else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
