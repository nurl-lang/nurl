#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/split_units_ir.sh — what goes together in a program that is
#  written in parts (AGORA-1765).
#
#  A function that is reached only through another one belongs to that one's
#  part: the call graph's dominator tree says which (`__sp_find_units`). Here
#  libraries with random calls, rings of calls among them, are written in parts;
#  the tree is worked out again, from its definition (without the function `d`,
#  `f` is not reached), and what it joins has to be in one part.
#
#  And no copy may take what stands behind it into each part. A small function
#  that all call, before a long chain of larger ones, once made the parts of 45
#  processors fifteen times the module, and small ones that call each other in a
#  ring were in every part, all of them. How a copy is written says what becomes
#  of it: `internal` where one function of the part names it, which is inlined,
#  `available_externally` where more do, which leaves no code.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (A relative override names a path from where the script was started.)
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
[ -x "$NURLC" ] || { echo "split_units_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }
command -v python3 > /dev/null || { echo "split_units_ir: skipped, no python3"; exit 0; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$ROOT" && NURL_STDLIB="$ROOT" python3 - "$NURLC" "$WORK" <<'PY'
import collections, glob, os, random, re, subprocess, sys

NURLC, WORK = sys.argv[1:]
fails = 0


def say(what, wrong, right="ok"):
    global fails
    print(f"  {what:44} {'FAIL — ' + wrong if wrong else right}")
    fails += bool(wrong)


def body(lines):
    return "".join(f"    = x + * x {k + 3} ? > x {k * 7 + 1} y - y x\n    ? > x {k * 1000 + 5} {{ = y + y * x {k} }} {{ = y - y x }}\n" for k in range(lines))


def function(name, lines, calls):
    return f"@ {name} i a → i {{\n    : ~ i x a\n    : ~ i y 1\n{body(lines)}" + "".join(f"    = x + x ( {c} y )\n" for c in calls) + "    ^ + x y\n}\n"


def parts(library, called, n, least=None):
    """The program in parts, none smaller than `least`: of each part, its functions with their text."""
    with open(f"{WORK}/lib.nu", "w") as f:
        f.write(library)
    with open(f"{WORK}/p.nu", "w") as f:
        f.write(f"$ `{WORK}/lib.nu`\n@ main → i {{\n    : ~ i a ( nurl_argc )\n" + "".join(f"    = a + a ( {c} a )\n" for c in called) + "    ( nurl_println_int a )\n    ^ 0\n}\n")
    for f in glob.glob(f"{WORK}/p.*.ll"):
        os.remove(f)
    r = subprocess.run([NURLC, "--whole-program", f"--split={n}", *([f"--split-min={least}"] if least else []), f"--split-out={WORK}/p", f"{WORK}/p.nu"], capture_output=True, text=True)
    if r.returncode:
        sys.exit("split_units_ir: a program does not compile\n" + r.stderr[:2000])
    out = []
    for k in range(len(glob.glob(f"{WORK}/p.*.ll"))):
        text = open(f"{WORK}/p.{k}.ll").read()
        out.append({re.search(r"@([\w.$]+)\(", d)[1]: d for d in re.findall(r"^define .*?^}", text, re.M | re.S)})
    return out, len(r.stdout), [os.path.getsize(f"{WORK}/p.{k}.ll") for k in range(len(out))]


def reached(roots, calls, without):
    seen, todo = set(), [r for r in roots if r != without]
    while todo:
        f = todo.pop()
        if f not in seen:
            seen.add(f)
            todo += [g for g in calls[f] if g != without and g not in seen]
    return seen


def tree(seed):
    """A library whose functions name each other at random: its units are whole."""
    R = random.Random(seed)
    count = 260
    names = [f"u{i}" for i in range(count)]
    calls = {}
    for i, f in enumerate(names):
        # (Mostly what follows, as in a file; now and then what stands before, a ring.)
        near = [g for g in names[i + 1:i + 9]]
        calls[f] = sorted(set(R.sample(near, min(len(near), R.choice([0, 0, 1, 1, 2, 3]))) + ([R.choice(names)] if R.random() < 0.08 else [])))
    named = {g for c in calls.values() for g in c}
    called = [f for f in names if f not in named or R.random() < 0.04]
    # (None so small that it is copied: where a function is, it stands once.)
    library = "".join(function(f, 14, calls[f]) for f in names)
    P, _, _ = parts(library, called, 6)
    where, size = {}, {}
    for k, fs in enumerate(P):
        for f, d in fs.items():
            f = f.replace("__nurl_fn.", "")
            if f in calls:
                if f in where:
                    return f"{f} is there twice", 0
                where[f], size[f] = k, len(d)
    own = next(k for k, fs in enumerate(P) if "_nurl_main" in fs)
    if len(where) != count:
        return f"{count - len(where)} functions are nowhere", 0
    # The program's own part, and what that alone names, is outside of the tree.
    lib = [f for f in names if where[f] != own]
    inner = {f: [g for g in calls[f] if g in set(lib) and g != f] for f in lib}
    named = {g for f in lib for g in inner[f]}
    roots = [f for f in lib if f not in named]
    while True:
        left = [f for f in lib if f not in reached(roots, inner, None)]
        if not left:
            break
        roots.append(left[0])
    under = collections.defaultdict(set)  # of each function: those not reached without it
    everything = reached(roots, inner, None)
    for d in lib:
        for f in everything - reached(roots, inner, d) - {d}:
            under[f].add(d)
    top = {f: next(iter(d for d in under[f] | {f} if not under[d])) for f in lib}
    whole = collections.Counter()
    for f in lib:
        whole[top[f]] += size[f]
    share = sum(whole.values()) / (len(P) - 1)
    joined = 0
    for f in lib:
        if top[f] != f and whole[top[f]] < share * 0.4:
            joined += 1
            if where[f] != where[top[f]]:
                return f"seed {seed}: {f} is reached only through {top[f]}, and not in its part", joined
    # (The units are cut into runs in the order of the module, so one that was put under
    # a function that does not lead to it stands out of the order.)
    last = 0
    for f in lib:
        if top[f] == f:
            if where[f] < last:
                return f"seed {seed}: {f}, which is reached in several ways, is not where its turn is", joined
            last = where[f]
    return "", joined


joined = 0
for seed in range(12):
    wrong, k = tree(seed)
    joined += k
    if wrong:
        break
say("a function is where the one that leads to it is", wrong or ("" if joined > 300 else f"only {joined} functions to ask about"), f"ok ({joined} functions)")


def chain(length, n, least=None):
    """A small function that all call, and behind it alone a chain of larger ones."""
    library = "".join(function(f"g{k}", 24, [f"g{k + 1}"] if k + 1 < length else []) for k in range(length))
    library += "@ front i a → i { ^ ( g0 a ) }\n" + "".join(function(f"f{k}", 1, ["front"]) for k in range(400))
    return parts(library, [f"f{k}" for k in range(400)], n, least)


def ring(count, n, least):
    """Small functions that call each other in a ring, and one of them by the program."""
    return parts("".join(function(f"r{k}", 1, [f"r{(k + 1) % count}"]) for k in range(count)), ["r0"], n, least)


for what, (P, module, sizes) in (
    ("a long chain", chain(120, 4)),
    ("a long chain", chain(120, 16)),
    ("a long chain", chain(120, 64, 20000)),
):
    bad = "" if sum(sizes) < 1.35 * module else f"{sum(sizes)} bytes for a module of {module}"
    # (The chain hangs together as a whole, and is cut up all the same: no part has much more
    # than its share, but for the program's own, which has a copy of all that `main` calls.)
    most = max(z for z, fs in zip(sizes, P) if "_nurl_main" not in fs)
    bad = bad or ("" if most < 2.2 * module / (len(P) - 1) + 30000 else f"one of {len(P)} has {most} of {module} bytes")
    say(f"{len(P)} parts of {what}", bad, f"ok ({sum(sizes) / module:.2f} times the module)")
P, module, sizes = ring(1500, 64, 20000)
say(f"{len(P)} parts of a ring of small functions", "" if sum(sizes) < 2.6 * module else f"{sum(sizes)} bytes for a module of {module}", f"ok ({sum(sizes) / module:.2f} times the module)")

# 40 large functions in four parts, a helper that all of them name, one that the first and
# the last do, and a small function that only the program calls.
library = function("all", 3, []) + "".join(function(f"b{k}", 24, ["all"] + (["ends"] if k in (0, 39) else [])) for k in range(40)) + function("ends", 3, []) + function("mine", 2, [])
P, _, _ = parts(library, [f"b{k}" for k in range(40)] + ["mine"], 4)
own = next(k for k, fs in enumerate(P) if "_nurl_main" in fs)


def written(f):
    """How each part has `f`: by the first word behind `define`."""
    return {k: fs["__nurl_fn." + f].split()[1] for k, fs in enumerate(P) if "__nurl_fn." + f in fs}


def is_code(word):
    return word not in ("available_externally", "internal")


every = written("all")
homes = [k for k, w in every.items() if is_code(w)]
say("a copy that several functions name has no code", "" if len(every) == 4 and len(homes) == 1 and set(every.values()) - {every[homes[0]]} == {"available_externally"} else str(every))
twice = written("ends")
say("a copy that one function names is internal", "" if set(twice) == {k for k, fs in enumerate(P) if {"__nurl_fn.b0", "__nurl_fn.b39"} & set(fs)} and len(twice) == 2 and set(twice.values()) == {"internal"} else str(twice))
# (Twelve that only the program calls, 60 KB together: whichever of them it calls first,
# and how often, the other parts stay as they are, and come out of nurl.sh's cache.)
solo = [f"solo{k}" for k in range(12)]
library += "".join(function(f, 6, ["all"]) for f in solo)
called = [f"b{k}" for k in range(40)] + solo
texts = []
for order in (called, called[::-1], [solo[7]] + called):
    P2, _, _ = parts(library, order, 4)
    texts.append([open(f"{WORK}/p.{k}.ll").read() for k, fs in enumerate(P2) if "_nurl_main" not in fs])
say("no order of the calls moves a function", "" if len(texts[0]) == 4 and texts[0] == texts[1] == texts[2] else f"{[sum(a != b for a, b in zip(texts[0], x)) for x in texts]} parts differ")
say("what only the program names is in its part", "" if set(written("mine")) == {own} else f"{written('mine')}, and its part is {own}")

print("split_units_ir: all checks passed" if not fails else f"split_units_ir: {fails} check(s) failed")
sys.exit(1 if fails else 0)
PY
