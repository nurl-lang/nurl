#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Every package's entry points compile, the way a consumer compiles them.

Nothing compiled packages/ on a PR. The compiler tightened under them —
a soundness rule (a frozen Arc payload handed to a writer, a view beside
the container a closure changes) rejects what it used to accept — and
lingbot-map, map-anything, onnx and benchmark stopped compiling with
nothing red: found only by building them by hand.

An entry point is `src/main.nu` (a program) and `src/<name>.nu` (the
library a consumer imports; `-` in the name spelled `_`). Each is run
through `nurlc --check --no-dce` — the whole frontend, borrow checker
included, no IR written, and every function body, not only those `main`
reaches (a library's entry wrapped in an empty `main` reaches none) —
from a scratch root laid out as an installed consumer's:
`deps/<name>` links every in-tree package under the name its manifest
gives it, so the entry is imported as `$ \\`deps/<pkg>/src/<entry>\\`` and
each `deps/…` and sibling import resolves as it does after
`nurlpkg install`. A program's entry (it defines `main`) is checked
as it is; a library's is wrapped with an empty `main`.

With --ir every entry is also LOWERED: nurlc writes its LLVM IR (every
function body, --no-dce) and clang parses, verifies and compiles it at
-O0. --check stops before code generation, so a compiler change that
emits IR clang rejects, for code the corpus does not have, passed it:
gpukit's GpuKit opens with a ( Locked T ), the field-identity check
compared that struct as a pointer, and nurllama stopped compiling with
the gate green (fixed in github#1620). A failure says which stage
refused it, nurlc or clang.

With --modules what is checked is every module a package ships (`src/**/*.nu`
and the package root's `*.nu`), each compiled by itself from the package's own
directory, as `nurlpkg publish` does before it uploads one: a module that uses
what a sibling happens to import, and compiles only beside it, is refused there.
Six packages and riscv-emulator's modules stood so, found at the release
(AGORA-1908).

An entry whose stdlib module needs an optional native library the
toolchain was built without ("… is required but no build-time
sentinel") is SKIPPED, not failed: that is the host, not the package.

Usage:  tools/check_package_entries.py [--ir | --modules] [-j N] [-v] [PKG…]
        NURL_PKGCHECK_JOBS=N (default min(4, cores)); CLANG (default clang)
Exit:   0 all compile (or skip) · 1 a failure · 2 no build/nurlc
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NO_SENTINEL = "is required but no build-time sentinel"
MAIN = re.compile(r"^(?:pub\s+)?(?:unsafe\s+)?@\s+main\b", re.M)


def manifest_name(pkg_dir):
    try:
        with open(os.path.join(pkg_dir, "nurl.toml"), encoding="utf-8") as f:
            m = re.search(r'^name\s*=\s*"([^"]+)"', f.read(), re.M)
    except OSError:
        return None
    return m.group(1) if m else None


def packages(root):
    """[(dir name, manifest name)] of every directory with a manifest."""
    base = os.path.join(root, "packages")
    out = []
    for d in sorted(os.listdir(base)):
        name = manifest_name(os.path.join(base, d))
        if name:
            out.append((d, name))
    return out


def entries(root, pkg_dir):
    """The package's entry files under src/, in check order."""
    src = os.path.join(root, "packages", pkg_dir, "src")
    name = manifest_name(os.path.join(root, "packages", pkg_dir)) or pkg_dir
    found = []
    for f in ("main.nu", name.replace("-", "_") + ".nu", name + ".nu"):
        if f not in found and os.path.isfile(os.path.join(src, f)):
            found.append(f)
    return found


# What `nurlpkg publish` leaves out of a package: the directories among
# __pack_ignored's names, and what a .gitignore names (stdlib/ext/pkg_publish.nu,
# whose rules these are: a name, a rooted name, `*.ext`; read in each directory
# on top of its parents'). A link is no file of the package either.
NOT_PACKED = {"deps", "target", "build", ".git", ".github", ".hg", ".svn", ".nurl-bin"}


def ignores(directory):
    try:
        with open(os.path.join(directory, ".gitignore"), encoding="utf-8", errors="replace") as f:
            lines = [ln.strip() for ln in f]
    except OSError:
        return []
    return [ln.removeprefix("/").removesuffix("/") for ln in lines if ln and ln[0] not in "#!"]


def ignored(patterns, name):
    return name in NOT_PACKED or any(
        name == p or (len(p) > 1 and p[0] == "*" and name.endswith(p[1:])) for p in patterns)


def modules(root, pkg_dir):
    """Every module the package ships, relative to its directory: the root's
    `*.nu` and those under src/."""
    found = []

    def walk(directory, rel, patterns):
        patterns = patterns + ignores(directory)
        for name in os.listdir(directory):
            if ignored(patterns, name):
                continue
            path = os.path.join(directory, name)
            if os.path.islink(path):
                continue
            if os.path.isdir(path):
                if rel or name == "src":
                    walk(path, rel + name + "/", patterns)
            elif name.endswith(".nu"):
                found.append(rel + name)

    walk(os.path.join(root, "packages", pkg_dir), "", [])
    return sorted(found)


def make_module_root(root, pkgs):
    """packages/<dir> as an install lays it out: its files, and deps/<name> for
    every package of the tree."""
    d = tempfile.mkdtemp(prefix="nurl-pkgmod-")
    for pkg_dir, _ in pkgs:
        at = os.path.join(d, pkg_dir)
        os.mkdir(at)
        for f in os.listdir(os.path.join(root, "packages", pkg_dir)):
            if f != "deps":
                os.symlink(os.path.join(root, "packages", pkg_dir, f), os.path.join(at, f))
        os.mkdir(os.path.join(at, "deps"))
        for other, name in pkgs:
            link = os.path.join(at, "deps", name)
            if not os.path.lexists(link):
                os.symlink(os.path.join(root, "packages", other), link)
    return d


def check_module(nurlc, cwd, root, pkg_dir, module):
    t0 = time.monotonic()
    try:
        p = subprocess.run([nurlc, "--check", module], cwd=os.path.join(cwd, pkg_dir),
                           env=dict(os.environ, NURL_STDLIB=root),
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           text=True, errors="replace", timeout=600)
        rc, err = p.returncode, p.stderr
    except subprocess.TimeoutExpired:
        rc, err = 124, "nurlc --check timed out after 600 s"
    return pkg_dir, module, classify(rc, err), err, time.monotonic() - t0


def make_root(root, pkgs):
    d = tempfile.mkdtemp(prefix="nurl-pkgcheck-")
    os.symlink(os.path.join(root, "stdlib"), os.path.join(d, "stdlib"))
    os.mkdir(os.path.join(d, "deps"))
    for pkg_dir, name in pkgs:
        link = os.path.join(d, "deps", name)
        if not os.path.lexists(link):
            os.symlink(os.path.join(root, "packages", pkg_dir), link)
    return d


def wrapper(name, entry, is_program):
    text = f"$ `deps/{name}/src/{entry}`\n"
    return text if is_program else text + "\n@ main → i { ^ 0 }\n"


def classify(rc, stderr):
    """'ok', 'skip' or 'fail' for one compile."""
    if rc == 0:
        return "ok"
    if NO_SENTINEL in stderr:
        return "skip"
    return "fail"


def lower(clang, ll, env):
    """rc and stderr of clang compiling the IR file `ll` at -O0."""
    try:
        p = subprocess.run([clang, "-c", "-O0", "-w", ll, "-o", os.devnull],
                           env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           text=True, errors="replace", timeout=900)
        return p.returncode, p.stderr
    except subprocess.TimeoutExpired:
        return 124, "clang timed out after 900 s"


def check_one(nurlc, cwd, root, pkg_dir, name, entry, clang=None):
    path = os.path.join(root, "packages", pkg_dir, "src", entry)
    with open(path, encoding="utf-8", errors="replace") as f:
        is_program = bool(MAIN.search(f.read()))
    unit = os.path.join(cwd, re.sub(r"[^\w]", "_", f"{name}_{entry}"))
    with open(unit, "w", encoding="utf-8") as f:
        f.write(wrapper(name, entry, is_program))
    t0 = time.monotonic()
    env = dict(os.environ, NURL_STDLIB=root)
    if clang is None:
        try:
            p = subprocess.run([nurlc, "--check", "--no-dce", unit], cwd=cwd, env=env,
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                               text=True, errors="replace", timeout=600)
            rc, err = p.returncode, p.stderr
        except subprocess.TimeoutExpired:
            rc, err = 124, "nurlc --check timed out after 600 s"
        return pkg_dir, entry, classify(rc, err), err, time.monotonic() - t0
    ll = unit + ".ll"
    try:
        with open(ll, "w", encoding="utf-8") as out:
            try:
                p = subprocess.run([nurlc, "--no-dce", unit], cwd=cwd, env=env,
                                   stdout=out, stderr=subprocess.PIPE,
                                   text=True, errors="replace", timeout=600)
                rc, err = p.returncode, p.stderr
            except subprocess.TimeoutExpired:
                rc, err = 124, "nurlc timed out after 600 s"
        if rc != 0:
            return pkg_dir, entry, classify(rc, err), "nurlc: " + err, time.monotonic() - t0
        rc, err = lower(clang, ll, env)
        if rc != 0:
            err = "clang rejected the IR nurlc wrote (a code generation bug): " + err
        return pkg_dir, entry, classify(rc, err), err, time.monotonic() - t0
    finally:
        try:
            os.remove(ll)
        except OSError:
            pass


def main(argv):
    jobs = int(os.environ.get("NURL_PKGCHECK_JOBS", min(4, os.cpu_count() or 1)))
    verbose = False
    ir = False
    mods = False
    only = []
    k = 0
    while k < len(argv):
        a = argv[k]
        if a in ("-j", "--jobs"):
            jobs = int(argv[k + 1])
            k += 2
            continue
        if a in ("-v", "--verbose"):
            verbose = True
        elif a == "--ir":
            ir = True
        elif a == "--modules":
            mods = True
        else:
            only.append(a.rstrip("/").split("/")[-1])
        k += 1
    nurlc = os.path.join(ROOT, "build", "nurlc")
    if not os.access(nurlc, os.X_OK):
        print("error: build/nurlc not built — run ./build.sh first", file=sys.stderr)
        return 2
    clang = None
    if ir:
        clang = os.environ.get("CLANG", "clang")
        if not shutil.which(clang):
            print(f"error: --ir needs clang ({clang} not found)", file=sys.stderr)
            return 2
    pkgs = packages(ROOT)
    unknown = [o for o in only if o not in {d for d, _ in pkgs}]
    if unknown:
        print(f"error: no such package: {', '.join(unknown)}", file=sys.stderr)
        return 2
    if ir and mods:
        print("error: --ir and --modules are two runs", file=sys.stderr)
        return 2
    cwd = make_module_root(ROOT, pkgs) if mods else make_root(ROOT, pkgs)
    work = [(d, n, e) for d, n in pkgs if not only or d in only
            for e in (modules(ROOT, d) if mods else entries(ROOT, d))]
    results = []
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as ex:
            futs = [ex.submit(check_module, nurlc, cwd, ROOT, d, e) if mods else
                    ex.submit(check_one, nurlc, cwd, ROOT, d, n, e, clang) for d, n, e in work]
            for fu in concurrent.futures.as_completed(futs):
                results.append(fu.result())
    finally:
        shutil.rmtree(cwd, ignore_errors=True)
    results.sort()
    fails = [r for r in results if r[2] == "fail"]
    skips = [r for r in results if r[2] == "skip"]
    at = "" if mods else "src/"
    for pkg_dir, entry, verdict, err, secs in results:
        if verdict == "fail":
            print(f"packages/{pkg_dir}/{at}{entry}: FAIL")
            lines = [l for l in err.splitlines() if l.strip()]
            for l in (lines if verbose else lines[:6]):
                print("    " + l)
        elif verdict == "skip":
            print(f"packages/{pkg_dir}/{at}{entry}: SKIP (an optional native library this build lacks)")
        elif verbose:
            print(f"packages/{pkg_dir}/{at}{entry}: ok ({secs:.1f} s)")
    what = "package modules, each by itself" if mods else "package entry points" + (" (lowered to IR)" if ir else "")
    print(f"\n{what}: PASS {len(results) - len(fails) - len(skips)} · "
          f"FAIL {len(fails)} · SKIP {len(skips)}  ({len({r[0] for r in results})} packages, jobs={jobs})")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
