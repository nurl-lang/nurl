#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/wide_align_ir.sh — every load and store of a type
#  aligned above 16 says `align 16`, and nothing else claims it
#  (AGORA-1066).
#
#  NURL's storage — a heap block, a Vec's buffer, the runtime's scratch —
#  is aligned to 16. A type that holds a v256 or a v512 by value is
#  aligned to 32 or 64 by LLVM's layout, and an access written without
#  `align` claims that, so an AVX body may use an aligned move that
#  faults on a block ≡ 16 mod 32. overaligned_values_through_every_glue.nu
#  runs the values through every kind of glue (its golden); this reads
#  its IR, and the two hole probes': no such access may be left without
#  an alignment — in a function body or in any glue thunk — and no
#  pointer or scalar access may claim 16 (a word's slot is 8-aligned:
#  claiming more is what the alignment rule forbids).
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"

[ -x "$NURLC" ] || { echo "wide_align_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

srcs=("$SCRIPT_DIR/overaligned_values_through_every_glue.nu"
      "$ROOT/tools/fuzz/holes/overaligned_payload_in_a_shared_handle_reads_back_runs_clean.nu"
      "$ROOT/tools/fuzz/holes/overaligned_elements_in_a_collection_read_back_runs_clean.nu")
lls=()
for s in "${srcs[@]}"; do
    o="$WORK/$(basename "$s" .nu).ll"
    (cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$s") > "$o" 2> "$WORK/err" \
        || { echo "wide_align_ir: compiling $s failed:"; cat "$WORK/err"; exit 1; }
    lls+=("$o")
done

python3 - "${lls[@]}" <<'PY'
import re, sys

def split_top(s):
    d = 0
    for i, c in enumerate(s):
        if c in '<{[(': d += 1
        elif c in '>}])': d -= 1
        elif c == ',' and d == 0: return s[:i], s[i + 1:]
    return s, ''

def store_type(seg):
    d = 0; sp = -1
    for i, c in enumerate(seg):
        if c in '<{[(': d += 1
        elif c in '>}])': d -= 1
        elif c == ' ' and d == 0: sp = i
    return seg[:sp]

fails = 0; wide_seen = 0
for fn in sys.argv[1:]:
    txt = open(fn).read()
    defs = {m.group(1): m.group(2) for m in re.finditer(r'^%([\w.$-]+) = type (.*)$', txt, re.M)}
    memo = {}
    def fields(body):
        body = body.strip()
        if not body.startswith('{'): return [body]
        out = []; d = 0; st = 1
        for i, c in enumerate(body[1:-1], 1):
            if c in '<{[(': d += 1
            elif c in '>}])': d -= 1
            elif c == ',' and d == 0: out.append(body[st:i]); st = i + 1
        out.append(body[st:-1])
        return out
    def over(t):
        t = t.strip()
        if not t or t.endswith('*') or t == 'ptr': return False
        if t in ('<4 x i64>', '<8 x i64>'): return True
        if t.startswith('{'): return any(over(f) for f in fields(t))
        if t.startswith('['):
            m = re.match(r'\[\d+ x (.*)\]$', t)
            return bool(m) and over(m.group(1))
        if t.startswith('%'):
            n = t[1:]
            if n not in memo:
                memo[n] = False
                memo[n] = n in defs and any(over(f) for f in fields(defs[n]))
            return memo[n]
        return False
    fname = ''; allocas = set()
    for line in txt.split('\n'):
        if line.startswith('define'):
            fname = re.sub(r'.*@([^(]*)\(.*', r'\1', line); allocas = set()
        am = re.match(r'\s+(%[\w.]+) = alloca', line)
        if am: allocas.add(am.group(1))
        m = re.search(r'= load (?!atomic)(.*)$', line)
        if m: ty = split_top(m.group(1))[0]
        elif line.startswith('  store ') and 'atomic' not in line: ty = store_type(split_top(line[8:])[0])
        else: continue
        ty = ty.strip()
        if over(ty):
            wide_seen += 1
            if 'align' in line: continue
            pm = re.search(r'(%[\w.]+)\s*(,\s*!.*)?$', line.rstrip())
            if pm and pm.group(1) in allocas: continue  # a local: its alloca's own alignment
            print(f'  FAIL — {fname}: a wide access claims its type\'s alignment: {line.strip()[:150]}')
            fails += 1
        elif 'align 16' in line and (ty.endswith('*') or ty == 'ptr' or re.fullmatch(r'i(1|8|16|32|64)|double|float', ty)):
            print(f'  FAIL — {fname}: a word access claims 16: {line.strip()[:150]}')
            fails += 1
if wide_seen < 50:
    print(f'  FAIL — only {wide_seen} wide accesses read: the sources no longer reach the glue')
    fails += 1
print(f'  wide accesses read: {wide_seen}, failures: {fails}')
sys.exit(1 if fails else 0)
PY
