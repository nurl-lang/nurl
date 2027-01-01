#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
#
# coverage.sh — the coverage of the memory-safety certificate (AGORA-1015,
# spec.program-cert.2 §6 M2) over a corpus: every program certified one at
# a time, then `nurl-cert coverage` over the bundles.
#
#   packages/nurl-cert/tests/coverage.sh CORPUS... [--readme]
#
# CORPUS: certify (tools/ncore/certify), holes (the hole sweep,
# tools/fuzz/holes), rejected (its probes that nurlc rejects, what the guard
# below is asked of: a pull request's CI runs these), examples (examples/*.nu and examples/*/main.nu), tests
# (compiler/tests' programs that compile and run: no should_fail_, diag_,
# borrow_ or lint_ prefix, no `// fixture: module`), packages
# (packages/*/src/main.nu, nurl-cert's own aside), or all (the last four).
#
# Prints the Markdown tables. --readme also writes them into
# formal/README.md between its `coverage:begin` and `coverage:end` marks:
# the table there is generated, not edited by hand. With the hole sweep, or
# its rejected probes, it exits 1 when a probe nurlc rejects has M.safe or M.leak proved, or is
# accepted with only library functions assumed, or with the line nurlc rejects
# in a translated function, and names it (AGORA-1076, AGORA-1664, AGORA-1678).
#
#  Needs: build/nurlc, Lean, formal/ built (as nurl-cert_test.sh).
#  Env:   NURL_CERT  a built nurl-cert (default: build/nurl-cert)
#         JOBS       parallel certify runs (default: nproc, at most one per
#                    3 GB of available memory, 10 GB for tests)
#         COV_SHARD  `k/n`: the kth of n parts of `rejected`
#         COV_OUT    keep the bundles in COV_OUT/<toolchain>/<corpus> (default:
#                    a temporary directory); a program whose bundle is there
#                    already is not certified again, so a corpus can be run in
#                    parts and resumed. <toolchain> is a hash of what makes a
#                    bundle, so that none of another is taken for one of this:
#                    nurlc, nurl-cert, formal/ (its sources and its build's
#                    pins, as nurl-cert hashes it), and the checkout's NURL
#                    sources and capability table (a changed program or
#                    library is certified again), and where the checkout is:
#                    a package's root links into it
set -u
COV_SHARD="${COV_SHARD:-}"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"
export NURL_STDLIB="$ROOT"
NURLC="$ROOT/build/nurlc"
CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
# (jobs_for GB: no more runs at once than the available memory holds at GB
# each, Lean's peak for one program, nor than there are cores)
jobs_for() {
    [ -n "${JOBS:-}" ] && { echo "$JOBS"; return; }
    local n avail_kb by_mem
    n="$(nproc 2>/dev/null || echo 4)"
    avail_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)"
    if [ -n "$avail_kb" ]; then
        by_mem=$(( avail_kb / ($1 * 1024 * 1024) ))
        [ "$by_mem" -lt 1 ] && by_mem=1
        [ "$by_mem" -lt "$n" ] && n="$by_mem"
    fi
    echo "$n"
}
readme=0
corpora=()
for a in "$@"; do
    case "$a" in
        --readme) readme=1 ;;
        all) corpora+=(holes examples tests packages) ;;
        certify|holes|rejected|examples|tests|packages) corpora+=("$a") ;;
        *) echo "coverage.sh: unknown corpus: $a" >&2; exit 2 ;;
    esac
done
[ "${#corpora[@]}" -gt 0 ] || { echo "usage: coverage.sh CORPUS... [--readme]" >&2; exit 2; }
[ -x "$CERT" ] || { echo "coverage.sh: no nurl-cert at $CERT" >&2; exit 2; }
# (macOS has shasum, and no sha256sum)
if command -v sha256sum > /dev/null; then sha=(sha256sum); else sha=(shasum -a 256); fi
toolchain() (
    set -o pipefail
    { printf '%s\n' "$ROOT" && "${sha[@]}" < "$NURLC" && "${sha[@]}" < "$CERT" &&
      find formal -type f \( -name '*.lean' -o -name lean-toolchain -o -name lakefile.toml -o -name lake-manifest.json \) \
          -not -path '*/.lake/*' | LC_ALL=C sort | xargs "${sha[@]}" &&
      find stdlib packages examples tools compiler -type f \( -name '*.nu' -o -name nurl.toml -o -name nurl.lock -o -name caps.tsv \) \
          -not -path '*/build/*' -print0 | LC_ALL=C sort -z | xargs -0 "${sha[@]}"
    } | "${sha[@]}" | cut -c1-16
)
if [ -n "${COV_OUT:-}" ]; then
    tc="$(toolchain)" && [ "${#tc}" = 16 ] || { echo "coverage: the toolchain's files cannot be hashed (sha256sum or shasum)"; exit 1; }
    COV_OUT="$COV_OUT/$tc"; OUT="$(mkdir -p "$COV_OUT" && cd "$COV_OUT" && pwd)" || { echo "coverage: $COV_OUT cannot be made"; exit 1; }; else
    OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
fi

# The programs of a corpus, one per line: `<bundle name> <source>`.
programs() {
    case "$1" in
        certify)
            for f in tools/ncore/certify/*.nu; do echo "$(basename "$f" .nu) $f"; done ;;
        holes)
            for f in tools/fuzz/holes/*.nu; do echo "$(basename "$f" .nu) $f"; done ;;
        rejected)
            # (the third field of the first `// map:` line, as the guard below
            # reads it)
            awk -F'|' '!seen[FILENAME] && /^\/\/[ \t]*map:/ {
                seen[FILENAME] = 1; t = $3; gsub(/^[ \t\r]+|[ \t\r]+$/, "", t)
                if (t == "rejected") { b = FILENAME; sub(/.*\//, "", b); sub(/\.nu$/, "", b); print b, FILENAME }
            }' tools/fuzz/holes/*.nu | awk -v k="${COV_SHARD%%/*}" -v n="${COV_SHARD##*/}" '!n || NR % n == k % n' ;;
        examples)
            for f in examples/*.nu; do echo "$(basename "$f" .nu) $f"; done
            for f in examples/*/main.nu; do [ -f "$f" ] && echo "$(basename "$(dirname "$f")") $f"; done ;;
        tests)
            for f in compiler/tests/*.nu; do
                b="$(basename "$f" .nu)"
                case "$b" in should_fail_*|diag_*|borrow_*|lint_*) continue ;; esac
                grep -q '^// fixture: module' "$f" && continue
                echo "$b $f"
            done ;;
        packages)
            # (each from its own root, $OUT/roots/<name>, made by pkg_roots)
            # (AGORA-2183: nurllama, the longest, first, so that the end does
            # not wait for it alone; not nurl-cert, which has a job of its own
            # in certify-coverage.yml, with a verdict and its bundle verified:
            # beside the others Lean ran out of memory on it, half an hour for
            # no answer)
            echo "nurllama src/main.nu"
            for f in packages/*/src/main.nu; do
                b="$(basename "$(dirname "$(dirname "$f")")")"
                case "$b" in nurllama|nurl-cert) continue ;; esac
                echo "$b src/main.nu"
            done ;;
    esac
}

# Each package is certified from a root of its own.
. "$ROOT/tools/pkg_roots.sh"

table="$OUT/table.md"
: > "$table"
for c in "${corpora[@]}"; do
    mkdir -p "$OUT/$c"
    roots=""
    [ "$c" = packages ] && { pkg_roots "$OUT" || { echo "coverage: the packages' roots could not be made"; exit 1; }; roots="$OUT/roots"; }
    # (the net_* tests take up to 9.8 GB each, and sort side by side)
    gb=3; [ "$c" = tests ] && gb=10
    # (xargs appends `<name> <source>` as $6 and $7: names of the checkout's
    # files, with no space. A program is certified from $5/<name> when $5 is
    # given (a package's own root), else from the checkout, $4. The
    # directories are fixed arguments, so a space in them stays in one.)
    programs "$c" | xargs -P "$(jobs_for "$gb")" -L 1 sh -c \
        '[ -f "$1/$6.cert/manifest.json" ] || { if [ -n "$5" ]; then cd "$5/$6"; else cd "$4"; fi && "$0" certify "$7" --core-only --out "$1/$6.cert" --nurlc "$2" --formal "$3"; } > "$1/$6.log" 2>&1; :' \
        "$CERT" "$OUT/$c" "$NURLC" "$ROOT/formal" "$ROOT" "$roots" 2>/dev/null || true
    "$CERT" coverage "$OUT/$c" | sed "1s|^### .*|### $c|" >> "$table"
    # A program with no bundle is counted and named, not left out: nurl-cert
    # stopped before its manifest (it does not compile, say); its log is
    # COV_OUT/<toolchain>/<corpus>/<name>.log.
    nprog=0; missing=""
    while read -r name src; do
        nprog=$((nprog + 1))
        [ -f "$OUT/$c/$name.cert/manifest.json" ] || missing="$missing $name"
    done < <(programs "$c")
    nmiss=$(echo $missing | wc -w)
    if [ "$nmiss" -gt 0 ]; then
        # (the first 20 named; every log is kept)
        names="$(echo $missing | tr ' ' '\n' | head -20 | paste -sd, - | sed 's/,/, /g')"
        [ "$nmiss" -gt 20 ] && names="$names and $((nmiss - 20)) more"
        printf '\n%d of the %d programs have no bundle (nurl-cert stopped before the manifest: the program does not compile, or certify failed): %s.\n' \
            "$nmiss" "$nprog" "$names" >> "$table"
    fi
    echo >> "$table"
done
# (what compiles can differ by host: a library a program links, say)
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) host=Windows ;;
    *) host="$(uname -s)" ;;
esac
printf 'Certified on %s.\n' "$host" >> "$table"

# AGORA-1076: a hole probe nurlc rejects (its `// map:` line's third field
# is `rejected`) must have no memory claim proved. One would mean the model
# says something else than the code nurlc generates (a closure handed back
# over a local raw string, a fresh one kept by `vec_push [s]`): the
# certificate would not catch nurlc getting that shape wrong. The run fails
# and names them.
guard=0
for c in "${corpora[@]}"; do
    case "$c" in holes|rejected) ;; *) continue ;; esac
    # (a guard over no bundles would pass whatever they said)
    n_probes="$(programs "$c" | wc -l)"
    n_bundles="$(find "$OUT/$c" -name manifest.json | wc -l)"
    if [ "$n_bundles" -lt $((n_probes * 9 / 10)) ] || [ "$n_probes" = 0 ]; then
        guard=1
        printf '\nOnly %d of the %d probes of %s have a bundle: nurl-cert did not run, and nothing is said of them.\n' "$n_bundles" "$n_probes" "$c" >> "$table"
    fi
    proved_rejected="$(NURLC="$NURLC" python3 - "$OUT/$c" tools/fuzz/holes <<'EOF2'
import json, os, re, subprocess, sys
out, src = sys.argv[1], sys.argv[2]
# (AGORA-2016) A probe that is right to be accepted, though nurlc refuses it,
# and why. Its memory claims are assumed, never proved: that is still asked.
right = {
    # nurlc refuses a second run that it can see will panic. The binary of such a
    # run (one it can not see: `@ twice ( @ i ) f → i { ^ + ( f ) ( f ) }`) stops
    # with "a closure that gave away a value it captured was run again" and reads
    # nothing released; the closure is among the functions that are assumed.
    'closure_local_hands_a_captured_payload_to_a_sink_twice',
    # The filter is checked code since AGORA-2003: over a call of the predicate it
    # keeps row numbers and no pointer, asks the table's length after each, and
    # reads the index afresh, with a bounds check. nurlc refuses the call for the
    # table that the predicate changes, whatever the filter does with it. The
    # same loop, sorting the table in each round, runs clean under
    # AddressSanitizer; one that shortens it stops at the bounds check.
    'csv_filter_predicate_frees_the_rows_it_walks',
    # One thread writes a number over a number, in memory that is there: nothing
    # is released, lost or read late. nurlc's rule, that what an Arc shares is
    # not written, is for the other threads, of which this program has none. With
    # one it is a race that the model does not see: AGORA-2245, which takes this
    # line out again. (certify without --core-only accepts neither.)
    'arc_payload_changed_by_a_word_store_refused',
    # The same by a foreign function, `read` into what an Arc shares, in a program
    # of one thread (AGORA-2245, which takes this line out as well).
    'foreign_write_into_a_frozen_view',
}
bad = []
def error_line(path):
    r = subprocess.run([os.environ['NURLC'], path], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    m = re.search(re.escape(path) + r':(\d+):\d+: error: ', r.stderr.decode('utf-8', 'replace'))
    return int(m[1]) if m else 0
for f in sorted(os.listdir(src)):
    if not f.endswith('.nu'):
        continue
    tag = None
    with open(os.path.join(src, f), encoding='utf-8') as fh:
        for line in fh:
            m = re.match(r'//\s*map:(.*)', line)
            if m:
                parts = [x.strip() for x in m.group(1).split('|')]
                tag = parts[2] if len(parts) > 2 else None
                break
    if tag != 'rejected':
        continue
    mp = os.path.join(out, f[:-3] + '.cert', 'manifest.json')
    if not os.path.exists(mp):
        continue
    with open(mp, encoding='utf-8') as fh:
        man = json.load(fh)
    claims = {c['id']: c['status'] for c in man.get('claims', [])}
    hit = [k for k in ('M.safe', 'M.leak') if claims.get(k) == 'proved']
    # (AGORA-1664: or accepted with every function of its own translated: only
    # library functions are assumed, so one of their stubs says too much - a
    # lent result as the caller's own, say)
    # (AGORA-1870: one no run enters is no part of what is claimed)
    fns = [x for x in man.get('coverage', {}).get('functions', []) if x['status'] != 'unreached']
    if not hit and man['program']['verdict'] == 'accepted' and fns \
            and all(x['status'] in ('proved', 'conditional') for x in fns) and f[:-3] not in right:
        hit = ['accepted, only library functions assumed']
    # (AGORA-1678: or accepted, and the function nurlc's error is in is
    # translated, neither it nor one around it assumed: a stub it calls says
    # less than its summary, or the term says something else than the code)
    if not hit and man['program']['verdict'] == 'accepted':
        ln = error_line(os.path.join(src, f))
        if ln:
            ir = open(os.path.join(out, f[:-3] + '.cert', 'Program.core'), encoding='utf-8', errors='replace').read()
            st = {x['name']: x['status'] for x in fns}
            around = []
            # (error_line's error is in the probe's own file, so only its functions)
            for m in re.finditer(r'^fn\t([^\t]+)\t.*?^endfn$', ir, re.S | re.M):
                if os.path.basename((m[0].split('\n', 1)[0].split('\t') + [''] * 6)[5]) != f:
                    continue
                ls = [int(x) for x in re.findall(r'^line (\d+)', m[0], re.M)]
                if m[1] in st and ls and min(ls) <= ln <= max(ls):
                    around.append(st[m[1]])
            if around and 'unsupported' not in around and f[:-3] not in right:
                hit = ['accepted, with the rejected line in a translated function']
    if hit:
        bad.append(f[:-3] + ' (' + ', '.join(hit) + ')')
print('; '.join(bad))
EOF2
)" || { echo "coverage.sh: the scan of the rejected probes' claims did not run (python3, or a manifest it could not read)" >&2; exit 1; }
    if [ -n "$proved_rejected" ]; then
        guard=1
        printf '\nA hole probe nurlc rejects has a memory claim proved, or is accepted with only library functions assumed, or with the rejected line in a translated function (the model, or a stub, says something else than the code): %s.\n' \
            "$proved_rejected" >> "$table"
    fi
done
cat "$table"

if [ "$readme" = 1 ]; then
    f="$ROOT/formal/README.md"
    grep -q '^<!-- coverage:begin -->$' "$f" && grep -q '^<!-- coverage:end -->$' "$f" \
        || { echo "coverage.sh: formal/README.md has no coverage:begin / coverage:end marks" >&2; exit 1; }
    awk -v t="$table" '
        /^<!-- coverage:begin -->$/ { print; while ((getline l < t) > 0) print l; skip = 1; next }
        /^<!-- coverage:end -->$/ { skip = 0 }
        !skip { print }
    ' "$f" > "$OUT/README.md" && cp "$OUT/README.md" "$f" \
        || { echo "coverage.sh: formal/README.md could not be written" >&2; exit 1; }
fi
exit "$guard"
