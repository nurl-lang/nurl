#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The core IR's `sum` lines against the ownership engine (AGORA-1830).

nurl-cert reads a function's effect on what it is lent from the `sum` line of
`nurlc --emit-core`; nurlc itself refuses programs by the engine's summary
(`--engine-trace`). Where the engine says that a function takes a parameter
over, changes one, or hands back a view of one, and the `sum` line does not, a
certificate rests on a premise the function does not meet.

  python3 tools/ncore/sumcmp.py [FILE.nu ...] [--jobs N]
        (default: the hole probes, the compiler's tests, the certify corpus
        and examples/, whether nurlc accepts them or not)

Env: NURLC (default build/nurlc). Exit 1 where a word is missing, a run of
nurlc gave no answer, or nothing was compared.
"""
import collections, concurrent.futures, glob, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NURLC = os.environ.get("NURLC", os.path.join(ROOT, "build", "nurlc"))
SCALAR = {"i64", "i1", "i32", "i16", "i8", "u64", "u32", "u16", "u8", "double", "float", "void", "f64", "f32"}
RAW = {"i8*", "{ i1, i8* }"}
REALLOC, DROP, REPLACE, TAKE = 1, 2, 3, 4   # EF_* in compiler/nurlc.nu
SHARE, HELD, HELDIN, CLO = 4, 5, 6, 8                           # LK_SHARE, LK_CLO (it and above: no view)


def run(flag, path):
    r = subprocess.run([NURLC, flag, path], capture_output=True, timeout=300, cwd=ROOT,
                       env={**os.environ, "NURL_STDLIB": os.environ.get("NURL_STDLIB", ROOT)})
    if r.returncode < 0:
        raise OSError(f"nurlc {flag} ended by signal {-r.returncode}")
    return r.stdout.decode("utf8", "replace"), r.stderr.decode("utf8", "replace")


def words(sm, *keys):
    return {w for k in keys for w in sm.get(k, "").split()}


def names(sm, p, *keys):
    """does one of `keys` name parameter `p`, or a part of it?"""
    return any(w == str(p) or w.startswith(f"{p}.") for w in words(sm, *keys))


def read_core(text):
    sums, params, ret, types, cur = {}, {}, {}, {}, None
    for line in text.split("\n"):
        w = line.split("\t")
        if w[0] == "sum":
            sums[w[1]] = dict(x.split("=", 1) for x in w[3:] if "=" in x)
        elif w[0] == "fn":
            cur = w[1]
            ret[cur], params[cur] = w[2], []
        elif w[0] == "ty":
            types[w[1]] = read_type(w)
        elif w[0] == "v" and cur and w[2] in ("0", "3"):
            params[cur].append((w[2] == "3", w[8], int(w[4] or 0)))
        elif w[0] == "endfn":
            cur = None
    return sums, params, ret, types


def read_type(w):
    """ty <type> <class> <drops><flags> <base> A <n> … F <n> … V <n> …"""
    i = 6
    args = w[i + 1:i + 1 + int(w[i])]
    i += 1 + len(args) + 1
    n = int(w[i])
    flds = {w[i + 1 + 2 * q]: w[i + 2 + 2 * q] for q in range(n)}
    i += 1 + 2 * n + 1
    pay, n, i = {}, int(w[i]), i + 1
    for _ in range(n):
        k = int(w[i + 1])
        pay[w[i]] = w[i + 2:i + 2 + k]
        i += 2 + k
    return dict(closed=bool({"s", "o"} & set(w[3])), drops=w[3][:1] == "1", args=args, fields=flds, variants=pay)


def is_closure(t):
    return re.fullmatch(r"\{ .* \(i8\*.*\)\*, i8\* \}", t) is not None


def part(types, t, path):
    """the type at `path` below `t`; "?" where the path is not followed"""
    for step in re.findall(r"\.[^.\[#]+|\[\*\]|#[A-Za-z_]\w*", path):
        ty = types.get(t)
        if not ty:
            return "?"
        if step == "[*]":
            m = re.match(r"\{ (.*)\*, i64 \}$", t)
            t = m[1] if m else ty["args"][0] if len(ty["args"]) == 1 else ty["fields"].get("*", "?")
        elif step[0] == ".":
            t = ty["fields"].get(step[1:], "?")
        else:
            m = re.match(r"#(.*?)(\d+)$", step)
            pays = ty["variants"].get(m[1], []) if m else []
            t = pays[int(m[2])] if m and int(m[2]) < len(pays) else "?"
    return t


def holds_views(types, t, seen=None):
    """may a value of type `t` hold a view, or a closure, at any depth?"""
    seen = set() if seen is None else seen
    if t in SCALAR or t in seen:
        return False
    seen.add(t)
    if t in RAW or t.endswith("*") or t.startswith("{ ") and not t.startswith("{ i1, ") or t.startswith(("%dyn.", "[")):
        return True
    ty = types.get(t)
    if not ty:
        return True
    if ty["closed"]:   # (a handle whose state keeps no view: nurlc's flags `s` and `o`)
        return False
    inside = [f for n, f in ty["fields"].items() if not (n == "ctl" and f == "i8*")]
    return any(holds_views(types, x, seen) for x in ty["args"] + inside + [p for v in ty["variants"].values() for p in v])


def read_trace(text):
    eng, g = {}, None
    for line in text.split("\n"):
        m = re.match(r"esum (\S+)(?: \(trusted\))? res=(\d+)", line)
        if m:
            g = eng[m[1]] = dict(consumes=set(), effects=set(), views=set())
            continue
        if g is None:
            continue
        if m := re.match(r"   consumes (\d+)", line):
            g["consumes"].add(int(m[1]))
        elif m := re.match(r"   effects (\d+) \((.*)\) (\d+)", line):
            g["effects"].add((int(m[1]), m[2], int(m[3])))
        elif m := re.match(r"   lends (\d+) \((.*)\) (\d+)", line):
            g["views"].add((int(m[1]), int(m[3])))
        elif m := re.match(r"   rholds \(.*?\) (\d+) \((.*)\) (\d+)", line):
            g["views"].add((int(m[1]), int(m[3])))
    return eng


def compare(path):
    try:
        out, _ = run("--emit-core", path)
        _, err = run("--engine-trace", path)
    except (subprocess.TimeoutExpired, OSError) as e:
        return path, 0, [f"no answer: {type(e).__name__} {e}"]
    sums, params, ret, types = read_core(out)
    eng, bad, n = read_trace(err), [], 0
    for f, e in eng.items():
        if f not in sums or f not in params:
            continue
        sm, ps, n = sums[f], params[f], n + 1
        nc = sum(c for c, _, _ in ps)

        def ty(k):
            return ps[k][1] if k < len(ps) else "?"

        def drops(t):
            """does a value of this type release something when it is replaced?"""
            return t not in SCALAR and types.get(t, {"drops": True})["drops"]

        for k in e["consumes"]:
            # (a closure handed over is shared, a count of its environment: the
            # caller keeps its own)
            if k >= nc and ty(k) not in SCALAR | RAW and not is_closure(ty(k)) and not names(sm, k - nc, "sink", "keeps", "drops", "replaces", "thru"):
                bad.append(f"{f}: takes over parameter {k - nc} ({ty(k)})")
        for k, p, eff in e["effects"]:
            if k in e["consumes"] or eff not in (REALLOC, DROP, REPLACE, TAKE) or not drops(part(types, ty(k), p)):
                continue
            said = names(sm, k, "capmut") or ps[k][2] & 8 if k < nc else names(
                sm, k - nc, "sink", "keeps", "reallocs", "ireallocs", "mutates", "drops", "replaces", "thru")
            if not said:
                bad.append(f"{f}: changes {'capture' if k < nc else 'parameter'} {k if k < nc else k - nc} ({ty(k)}) at ({p}), effect {eff}")
        if ret[f] in SCALAR or sm.get("retdyn"):
            continue
        lent = any(sm.get(q) for q in ("ret_alias", "retlend", "ret_borrow"))
        lk = sm.get("lkind", "")
        for k, kind in e["views"]:
            if kind == SHARE or kind >= CLO or ty(k) in SCALAR or kind in (HELD, HELDIN) and not holds_views(types, ty(k)):
                continue
            p, viewed = k - nc, set(re.findall(r"\d+", sm.get("rviews", "")))
            if k < nc:
                said = f"^{k}" in words(sm, "rlend")
            else:
                said = str(p) in viewed or names(sm, p, "retptr", "retclo", "rlend") or kind in (HELD, HELDIN) and names(sm, p, "vcopies") or (lent and lk[p:p + 1] not in ("", "0"))
            if not said:
                bad.append(f"{f}: the result views {'capture' if k < nc else 'parameter'} {k if k < nc else p} ({ty(k)}), kind {kind}")
    return path, n, sorted(set(bad))


def main():
    args, jobs = sys.argv[1:], os.cpu_count() or 1
    if "--jobs" in args:
        i = args.index("--jobs")
        jobs = int(args[i + 1])
        del args[i:i + 2]
    files = args or sorted(f for d in ("tools/fuzz/holes", "compiler/tests", "tools/ncore/certify", "examples")
                           for f in glob.glob(os.path.join(ROOT, d, "*.nu")))
    total, missing = 0, collections.Counter()
    with concurrent.futures.ThreadPoolExecutor(jobs) as ex:
        for path, n, bad in ex.map(compare, files):
            total += n
            for b in bad:
                missing[b] += 1
                if missing[b] == 1:
                    print(f"{os.path.relpath(path, ROOT)}: {b}")
    print(f"sumcmp: {len(files)} programs, {total} functions compared, {len(missing)} words missing")
    return 1 if missing or not total else 0


if __name__ == "__main__":
    sys.exit(main())
