#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  bench/bench.sh — the one benchmark runner.
#
#  Every benchmark in bench/manifest.tsv is implemented in NURL, C and
#  Rust, and most also in Node and Python (the manifest's optional fourth
#  column names a row's languages); every implementation prints one line.
#  This script compiles what needs compiling, gates the row on all of its
#  implementations printing the *same* line, then times them and writes
#  two artefacts:
#
#    bench/results/latest.json   machine-readable; the landing page's
#                                table is generated from this file at
#                                publish time (tools/gen-bench-table.mjs)
#    bench/RESULTS.md            the same run rendered for humans, with
#                                the compile-time and correctness tables
#                                the web page deliberately leaves out
#
#  It replaces the previous pair of runners (run.sh, which timed three
#  benchmarks in four languages, and run_micro.sh, which timed ten u64
#  kernels in three) — same corpus, one protocol, no benchmark measured
#  twice.
#
#  Usage:
#      ./bench/bench.sh                     # full suite, write both files
#      ./bench/bench.sh --quick             # 1 rep/cell, for a smoke test
#      ./bench/bench.sh --bench lcg --bench sieve
#      ./bench/bench.sh --reps 9 --budget-ms 20000
#      ./bench/bench.sh --stdout            # print the report, touch nothing
#      ./bench/bench.sh --scale 100         # every benchmark does 100x the work
#
#  --scale N (default: $BENCH_SCALE, else 1) multiplies every benchmark's
#  workload by N before it is compiled: each NURL, C and Rust source
#  defines `BENCH_SCALE` once (1) and multiplies its iteration count by
#  it, or repeats its kernel that many times — the same rewrite
#  wasmbench.sh does. x1 is the published contract and compiles the
#  sources as they stand. Node and Python have no multiplier, so a xN run
#  is NURL / C / Rust only, and it writes RESULTS-xN.md and
#  results/xN.json beside the x1 report instead of replacing it.
#
#  Requires nurlc (./build.sh), clang, rustc, and node and python3 when a
#  selected row runs them (never at --scale N > 1). A missing toolchain is
#  a hard error: a table with a hole in it is worse than no
#  table, because the hole is invisible once the numbers are copied out.
# ============================================================
set -u

# $EPOCHREALTIME's decimal separator and awk's %f output both follow the
# locale; under e.g. fi_FI a comma where time_ms expects a dot turns
# compile times negative. Pin the whole run to C.
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BENCH="$ROOT/bench"
BUILD="$BENCH/_build"
MANIFEST="$BENCH/manifest.tsv"

# ── settings ─────────────────────────────────────────────────────
MAX_REPS=5            # timed runs per cell, at most
BUDGET_MS=8000        # per-cell time budget; a slow cell gets fewer reps
TIMEOUT_S=300         # per-run wall-clock cap
COMPILE_REPS=3        # timed compiles per compiled language
OPT="-O2"
JSON_OUT="$BENCH/results/latest.json"
MD_OUT="$BENCH/RESULTS.md"
WRITE=1
SELECTED=()

SCALE="${BENCH_SCALE:-1}"   # workload multiplier (--scale N): BENCH_SCALE in every source
JSON_SET=0; MD_SET=0

usage() { sed -n '4,52p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while (( $# > 0 )); do
    case "$1" in
        --bench)        SELECTED+=("$2"); shift 2 ;;
        --reps)         MAX_REPS="$2"; shift 2 ;;
        --budget-ms)    BUDGET_MS="$2"; shift 2 ;;
        --timeout)      TIMEOUT_S="$2"; shift 2 ;;
        --compile-reps) COMPILE_REPS="$2"; shift 2 ;;
        --json)         JSON_OUT="$2"; JSON_SET=1; shift 2 ;;
        --md)           MD_OUT="$2"; MD_SET=1; shift 2 ;;
        --scale)        SCALE="$2"; shift 2 ;;
        --stdout)       WRITE=0; shift ;;
        --quick)        MAX_REPS=1; BUDGET_MS=1; COMPILE_REPS=1; shift ;;
        -h|--help)      usage 0 ;;
        *)              echo "bench.sh: unknown argument '$1'" >&2; usage 2 ;;
    esac
done

if [[ ! "$SCALE" =~ ^[1-9][0-9]{0,8}$ ]]; then
    echo "bench.sh: --scale (or BENCH_SCALE) wants a positive integer below 10^9, got '$SCALE'" >&2
    exit 2
fi
# A xN run is its own report: the x1 table stays the published one.
if (( SCALE != 1 )); then
    (( JSON_SET )) || JSON_OUT="$BENCH/results/x$SCALE.json"
    (( MD_SET )) || MD_OUT="$BENCH/RESULTS-x$SCALE.md"
fi

mkdir -p "$BUILD"

# ── roster ───────────────────────────────────────────────────────
# The optional fourth manifest column names a row's languages; without it
# a row is all five. Node and Python have no BENCH_SCALE multiplier, so at
# xN they drop out of every row — a x1 cell in a xN table would be
# invisible once the numbers are read.
names=(); blurbs=(); shapes=(); has_node=(); has_python=()
while IFS=$'\t' read -r name blurb shape langs; do
    [[ -z "${name:-}" || "$name" == \#* ]] && continue
    if (( ${#SELECTED[@]} > 0 )); then
        selected_hit=0
        for s in "${SELECTED[@]}"; do [[ "$s" == "$name" ]] && selected_hit=1; done
        (( selected_hit )) || continue
    fi
    langs="${langs:-nurl c rust node python}"
    hn=0; hp=0
    if (( SCALE == 1 )); then
        [[ " $langs " == *" node "* ]] && hn=1
        [[ " $langs " == *" python "* ]] && hp=1
    fi
    names+=("$name"); blurbs+=("$blurb"); shapes+=("$shape")
    has_node+=("$hn"); has_python+=("$hp")
done < "$MANIFEST"

if (( ${#names[@]} == 0 )); then
    echo "bench.sh: no benchmarks selected" >&2
    exit 2
fi
NEED_NODE=0; NEED_PYTHON=0
for idx in "${!names[@]}"; do
    (( has_node[idx] )) && NEED_NODE=1
    (( has_python[idx] )) && NEED_PYTHON=1
done

# ── toolchain detection ──────────────────────────────────────────
NURLC="$ROOT/build/nurlc"
RUNTIME="$ROOT/stdlib/runtime.o"
missing=()
[[ -x "$NURLC" && -f "$RUNTIME" ]] || missing+=("nurlc (run ./build.sh)")
command -v clang   >/dev/null || missing+=("clang")
command -v rustc   >/dev/null || missing+=("rustc")
(( NEED_NODE ))   && { command -v node    >/dev/null || missing+=("node"); }
(( NEED_PYTHON )) && { command -v python3 >/dev/null || missing+=("python3"); }
if (( ${#missing[@]} > 0 )); then
    printf 'bench.sh: missing toolchain: %s\n' "${missing[*]}" >&2
    exit 1
fi

# Optional FFI libs the NURL runtime may have been built against — the
# same detection compiler/tests/run_tests.sh does, so the link line here
# matches a normal `nurl.sh` build byte for byte.
EXTRA_LIBS=""

# The ThinLTO codegen cache in the linker's own spelling, asked the way
# nurl.sh asks (its LTO_PLUGIN_OPT probe): GNU ld / gold through
# LLVMgold take `-plugin-opt,cache-dir=`, lld takes `--thinlto-cache-dir=`
# and refuses the plugin spelling. LLVM's release archive (the clang CI
# installs, tools/install-llvm.sh) links through lld.
LTO_CACHE_OPT="-plugin-opt,cache-dir="
if [[ "$(uname -s)" == Linux ]]; then
    _lp="$(mktemp -d)"
    printf 'int main(void){return 0;}\n' > "$_lp/m.c"
    if ! clang -flto=thin -Wl,-plugin-opt,O3 -Wl,-plugin-opt,cache-dir="$_lp/c" "$_lp/m.c" -o "$_lp/m" >/dev/null 2>&1 \
       && clang -flto=thin -Wl,-plugin-opt,O3 -Wl,--thinlto-cache-dir="$_lp/c" "$_lp/m.c" -o "$_lp/m" >/dev/null 2>&1; then
        LTO_CACHE_OPT="--thinlto-cache-dir="
    fi
    rm -rf "$_lp"
fi
for pair in "runtime.curl:libcurl" "runtime.openssl:openssl" "runtime.sqlite3:sqlite3" \
            "runtime.pq:libpq" "runtime.z:zlib" "runtime.zstd:libzstd"; do
    marker="${pair%%:*}"; pc="${pair##*:}"
    [[ -f "$ROOT/stdlib/$marker" ]] && EXTRA_LIBS="$EXTRA_LIBS $(pkg-config --libs "$pc" 2>/dev/null)"
done

NURL_VERSION="$("$NURLC" --version 2>/dev/null | head -1)"
[[ -n "$NURL_VERSION" ]] || NURL_VERSION="$(git -C "$ROOT" describe --tags --always --dirty 2>/dev/null)"
CLANG_VERSION="$(clang --version | head -1)"
RUSTC_VERSION="$(rustc --version)"
NODE_VERSION="n/a"; PYTHON_VERSION="n/a"
(( NEED_NODE ))   && NODE_VERSION="$(node --version)"
(( NEED_PYTHON )) && PYTHON_VERSION="$(python3 --version 2>&1)"

HOST_KERNEL="$(uname -srm)"
HOST_CPU="$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | sed 's/.*: //')"
[[ -n "$HOST_CPU" ]] || HOST_CPU="$(uname -p)"
HOST_CORES="$(nproc 2>/dev/null || echo 0)"
HOST_MEM_KB="$(grep -m1 MemTotal /proc/meminfo 2>/dev/null | awk '{print $2}')"
[[ -n "$HOST_MEM_KB" ]] || HOST_MEM_KB=0
HOST_LABEL="${BENCH_HOST_LABEL:-$(uname -s) $(uname -m)}"
COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
RUN_URL="${BENCH_RUN_URL:-}"

# ── timing helpers ───────────────────────────────────────────────
# One wall-clock reading in milliseconds, three decimals. Uses bash 5's
# $EPOCHREALTIME rather than forking `date` twice, which would add ~3 ms
# of fork+exec to every reading — larger than several of the cells.
# Prints FAIL on a non-zero exit and TIMEOUT when the cap is hit.
#
# Set TIME_STDOUT to capture the command's stdout into a file instead of
# discarding it — `nurlc` writes its LLVM IR there, so the compile stage
# has to keep it while still being timed.
time_ms() {
    local t0 t1 ec
    t0=$EPOCHREALTIME
    if [[ -n "${TIME_STDOUT:-}" ]]; then
        timeout --foreground "${TIMEOUT_S}s" "$@" >"$TIME_STDOUT" 2>/dev/null
    else
        timeout --foreground "${TIMEOUT_S}s" "$@" >/dev/null 2>&1
    fi
    ec=$?
    t1=$EPOCHREALTIME
    if [[ $ec -eq 124 ]]; then echo TIMEOUT; return; fi
    if [[ $ec -ne 0 ]];   then echo FAIL;    return; fi
    local sa=${t0%.*} ua=${t0#*.} sb=${t1%.*} ub=${t1#*.}
    awk -v us=$(( (sb * 1000000 + 10#$ub) - (sa * 1000000 + 10#$ua) )) \
        'BEGIN { printf "%.3f", us / 1000 }'
}

median() {
    local a
    for a in "$@"; do
        [[ "$a" == FAIL    ]] && { echo FAIL; return; }
        [[ "$a" == TIMEOUT ]] && { echo TIMEOUT; return; }
    done
    printf '%s\n' "$@" | sort -g | awk '{ v[NR]=$1 } END {
        if (NR % 2) printf "%.3f", v[(NR+1)/2]; else printf "%.3f", (v[NR/2] + v[NR/2+1]) / 2 }'
}

# Time a cell adaptively: one run first, then as many more as fit in
# BUDGET_MS, capped at MAX_REPS. A 6 ms cell gets the full 5 runs for
# 30 ms; a 25-second Python cell gets one, because a second run buys
# noise reduction the reader cannot use and costs another 25 seconds.
# Echoes "<median_ms> <reps>".
time_cell() {
    local first rest reps runs=()
    first="$(time_ms "$@")"
    if [[ "$first" == FAIL || "$first" == TIMEOUT ]]; then echo "$first 1"; return; fi
    runs=("$first")
    reps="$(awk -v b="$BUDGET_MS" -v f="$first" -v m="$MAX_REPS" \
        'BEGIN { n = (f > 0) ? int(b / f) : m; if (n < 1) n = 1; if (n > m) n = m; print n }')"
    while (( ${#runs[@]} < reps )); do
        rest="$(time_ms "$@")"
        [[ "$rest" == FAIL || "$rest" == TIMEOUT ]] && { echo "$rest ${#runs[@]}"; return; }
        runs+=("$rest")
    done
    echo "$(median "${runs[@]}") ${#runs[@]}"
}

# ── compile helpers ──────────────────────────────────────────────
# nurlc resolves `$ "stdlib/..."` imports relative to its working
# directory, so every compile and every run happens from $ROOT.
compile_nurl() {           # <src.nu> <outbase> -> "<frontend_ms> <total_ms> <warm_total_ms>" or FAIL
    local src="$1" ll="$2.ll" obj="$2.nurl.o" bin="$2.nurl.bin"
    local fe=() tot=() wtot=() r f c l w cachedir="$BUILD/.ltocache" WHOLE=""
    if [[ "$(uname -s)" == Linux && -f "${RUNTIME%.o}.hot.bc" && -f "${RUNTIME%.o}.native.o" ]]; then WHOLE="--whole-program"; fi
    for ((r = 0; r < COMPILE_REPS; r++)); do
        f="$(cd "$ROOT" && TIME_STDOUT="$ll" time_ms "$NURLC" $WHOLE "$src")"
        [[ "$f" == FAIL || "$f" == TIMEOUT ]] && { echo FAIL; return 1; }
        if [[ -n "$WHOLE" ]]; then
            # Driver parity: `nurl.sh` compiles a program of this size once,
            # to machine code, and links it with the runtime's
            # (docs/BUILDING.md → One pass). WARM is the link again: what a
            # rebuild costs, whose object the driver's cache has.
            # shellcheck disable=SC2086
            c="$(cd "$ROOT" && time_ms clang -O3 -ffunction-sections -mllvm -align-all-functions=6 -mllvm -cold-callsite-rel-freq=0 \
                     -Xclang -mlink-builtin-bitcode -Xclang "${RUNTIME%.o}.hot.bc" -Wno-override-module -c "$ll" -o "$obj")"
            [[ "$c" == FAIL || "$c" == TIMEOUT ]] && { echo FAIL; return 1; }
            # shellcheck disable=SC2086
            l="$(cd "$ROOT" && time_ms clang -Wl,--as-needed -Wl,--gc-sections "$obj" "${RUNTIME%.o}.native.o" \
                     -lm -lpthread $EXTRA_LIBS -o "$bin")"
            [[ "$l" == FAIL || "$l" == TIMEOUT ]] && { echo FAIL; return 1; }
            # shellcheck disable=SC2086
            w="$(cd "$ROOT" && time_ms clang -Wl,--as-needed -Wl,--gc-sections "$obj" "${RUNTIME%.o}.native.o" \
                     -lm -lpthread $EXTRA_LIBS -o "$bin")"
            [[ "$w" == FAIL || "$w" == TIMEOUT ]] && { echo FAIL; return 1; }
            fe+=("$f")
            tot+=("$(awk -v a="$f" -v b="$c" -v d="$l" 'BEGIN { printf "%.3f", a + b + d }')")
            wtot+=("$(awk -v a="$f" -v b="$w" 'BEGIN { printf "%.3f", a + b }')")
        elif [[ "$(uname -s)" == Linux ]]; then
            # A tree without what one pass takes: thin bitcode, then a link
            # with a ThinLTO O3 backend and a codegen cache. COLD is measured
            # against a wiped cache — that is what the C and Rust columns mean
            # too, so the totals stay comparable. WARM is the same link again
            # with the cache populated. Its total is frontend + link, no -c
            # step — the driver's object cache serves the unchanged bitcode by
            # content hash on a rebuild.
            rm -rf "$cachedir" && mkdir -p "$cachedir"
            # shellcheck disable=SC2086
            c="$(cd "$ROOT" && time_ms clang $OPT -flto=thin -c "$ll" -o "$obj")"
            [[ "$c" == FAIL || "$c" == TIMEOUT ]] && { echo FAIL; return 1; }
            # shellcheck disable=SC2086
            l="$(cd "$ROOT" && time_ms clang $OPT -flto=thin -Wl,-plugin-opt,O3 \
                     -Wl,"$LTO_CACHE_OPT$cachedir" -Wl,--as-needed "$obj" "$RUNTIME" \
                     -lm -lpthread $EXTRA_LIBS -o "$bin")"
            [[ "$l" == FAIL || "$l" == TIMEOUT ]] && { echo FAIL; return 1; }
            # shellcheck disable=SC2086
            w="$(cd "$ROOT" && time_ms clang $OPT -flto=thin -Wl,-plugin-opt,O3 \
                     -Wl,"$LTO_CACHE_OPT$cachedir" -Wl,--as-needed "$obj" "$RUNTIME" \
                     -lm -lpthread $EXTRA_LIBS -o "$bin")"
            [[ "$w" == FAIL || "$w" == TIMEOUT ]] && { echo FAIL; return 1; }
            fe+=("$f")
            tot+=("$(awk -v a="$f" -v b="$c" -v d="$l" 'BEGIN { printf "%.3f", a + b + d }')")
            wtot+=("$(awk -v a="$f" -v b="$w" 'BEGIN { printf "%.3f", a + b }')")
        else
            # Non-Linux fallback: the plugin-opt spellings above are
            # GNU-ld/gold/lld; match the driver's full-LTO path instead.
            # shellcheck disable=SC2086
            l="$(cd "$ROOT" && time_ms clang $OPT -flto -Wl,--as-needed "$ll" "$RUNTIME" \
                     -lm -lpthread $EXTRA_LIBS -o "$bin")"
            [[ "$l" == FAIL || "$l" == TIMEOUT ]] && { echo FAIL; return 1; }
            fe+=("$f"); tot+=("$(awk -v a="$f" -v b="$l" 'BEGIN { printf "%.3f", a + b }')")
            wtot+=("n/a")
        fi
    done
    echo "$(median "${fe[@]}") $(median "${tot[@]}") $(median "${wtot[@]}")"
}

# The C and Rust columns get the same optimisation pipeline the NURL
# column gets, not a nominally-equal `-O2`. The NURL driver compiles at
# $OPT but runs the ThinLTO *backend* at O3 (`-plugin-opt,O3`, see
# compile_nurl above), and that backend pass is where LLVM makes its
# biggest run-time decisions — e.g. on `nbody` it is what fully unrolls
# the five-body loops and keeps the system state in registers, worth
# 1.7x. So: C goes through the identical clang ThinLTO pipeline, and
# Rust runs `-C opt-level=3` — rustc has no separate prelink/backend
# knob, and opt-level 3 is what `cargo build --release` ships, so it is
# both the closest equivalent and Rust's standard release setting.
compile_c() {              # <src.c> <outbase> -> "<ms>" or FAIL
    local src="$1" obj="$2.c.o" bin="$2.c.bin" out=() r t l
    for ((r = 0; r < COMPILE_REPS; r++)); do
        if [[ "$(uname -s)" == Linux ]]; then
            # shellcheck disable=SC2086
            t="$(cd "$ROOT" && time_ms clang $OPT -flto=thin -c "$src" -o "$obj")"
            [[ "$t" == FAIL || "$t" == TIMEOUT ]] && { echo FAIL; return 1; }
            # shellcheck disable=SC2086
            l="$(cd "$ROOT" && time_ms clang $OPT -flto=thin -Wl,-plugin-opt,O3 \
                     -Wl,--as-needed "$obj" -lm -o "$bin")"
            [[ "$l" == FAIL || "$l" == TIMEOUT ]] && { echo FAIL; return 1; }
            out+=("$(awk -v a="$t" -v b="$l" 'BEGIN { printf "%.3f", a + b }')")
        else
            # Non-Linux fallback: full LTO, matching compile_nurl's.
            # shellcheck disable=SC2086
            t="$(cd "$ROOT" && time_ms clang $OPT -flto "$src" -lm -o "$bin")"
            [[ "$t" == FAIL || "$t" == TIMEOUT ]] && { echo FAIL; return 1; }
            out+=("$t")
        fi
    done
    median "${out[@]}"
}

compile_rust() {           # <src.rs> <outbase> -> "<ms>" or FAIL
    local src="$1" bin="$2.rs.bin" out=() r t
    for ((r = 0; r < COMPILE_REPS; r++)); do
        t="$(cd "$ROOT" && time_ms rustc -C opt-level=3 "$src" -o "$bin")"
        [[ "$t" == FAIL || "$t" == TIMEOUT ]] && { echo FAIL; return 1; }
        out+=("$t")
    done
    median "${out[@]}"
}

# ── workload scale ───────────────────────────────────────────────
# Every NURL, C and Rust source defines its workload multiplier on one
# line — `: u64 BENCH_SCALE 1`, `#define BENCH_SCALE 1ULL`,
# `const BENCH_SCALE: u64 = 1;` — the same contract wasmbench.sh rewrites.
# x1 compiles the sources as they stand; xN compiles copies with that one
# number rewritten, so every implementation of a row does the same N times
# the work and the gate still compares like with like. A source without
# exactly one such line stops the run.
SRC_DIR="$BUILD/src-x$SCALE"
scale_pattern() {   # <ext> -> "<ERE matching the definition>|<replacement>"
    case "$1" in
        nu) printf '%s|%s' '^([[:space:]]*: u64 BENCH_SCALE )1$' "\\1$SCALE" ;;
        c)  printf '%s|%s' '^(#define BENCH_SCALE )1ULL$' "\\1${SCALE}ULL" ;;
        rs) printf '%s|%s' '^(const BENCH_SCALE: u64 = )1;$' "\\1$SCALE;" ;;
    esac
}
src_for() {         # <bench> <ext> -> the source to compile at this scale
    local in="$BENCH/$1.$2" pr pat new out
    if (( SCALE == 1 )); then printf '%s' "$in"; return 0; fi
    pr="$(scale_pattern "$2")"; pat="${pr%%|*}"; new="${pr#*|}"
    out="$SRC_DIR/$1.$2"
    sed -E "s/$pat/$new/" "$in" > "$out"
    printf '%s' "$out"
}
if (( SCALE != 1 )); then
    mkdir -p "$SRC_DIR"
    bad=()
    for b in "${names[@]}"; do
        for ext in nu c rs; do
            pr="$(scale_pattern "$ext")"
            [[ "$(grep -cE "${pr%%|*}" "$BENCH/$b.$ext")" == 1 ]] || bad+=("$b.$ext")
        done
    done
    if (( ${#bad[@]} > 0 )); then
        echo "bench.sh: --scale $SCALE needs exactly one BENCH_SCALE definition in: ${bad[*]}" >&2
        exit 2
    fi
fi

# json_parse reads a generated fixture; make sure it exists before the
# gate runs, or four languages fail identically and the row looks fine.
if [[ ! -f "$BENCH/data.json" ]]; then
    command -v python3 >/dev/null || { echo "bench.sh: bench/data.json is missing and python3 (gen_data.py) is not installed" >&2; exit 1; }
    python3 "$BENCH/gen_data.py"
fi

# ── process-start-up floor ───────────────────────────────────────
# What each language costs for a program that does nothing. Subtract it
# from a cell to see the marginal cost of the benchmark itself; a row
# under ~10 ms is mostly this.
floor_dir="$BUILD/floor"
mkdir -p "$floor_dir"
printf '@ main → i {\n    ^ 0\n}\n'      > "$floor_dir/floor.nu"
printf 'int main(void) { return 0; }\n'  > "$floor_dir/floor.c"
printf 'fn main() {}\n'                  > "$floor_dir/floor.rs"
: > "$floor_dir/floor.py"
: > "$floor_dir/floor.js"

# The same compile path the benchmarks take, so the compile-time table
# has a floor to subtract too: for NURL that floor is the LTO link
# against stdlib/runtime.o, which every NURL binary pays whatever it does.
read -r floor_cc_nurl_fe floor_cc_nurl floor_cc_nurl_warm <<<"$(compile_nurl "$floor_dir/floor.nu" "$floor_dir/floor")"
floor_cc_c="$(compile_c "$floor_dir/floor.c" "$floor_dir/floor")"
floor_cc_rust="$(compile_rust "$floor_dir/floor.rs" "$floor_dir/floor")"

read -r floor_nurl _   <<<"$(cd "$ROOT" && time_cell "$floor_dir/floor.nurl.bin")"
read -r floor_c _      <<<"$(cd "$ROOT" && time_cell "$floor_dir/floor.c.bin")"
read -r floor_rust _   <<<"$(cd "$ROOT" && time_cell "$floor_dir/floor.rs.bin")"
floor_node=n/a; floor_python=n/a
(( NEED_NODE ))   && read -r floor_node _   <<<"$(cd "$ROOT" && time_cell node "$floor_dir/floor.js")"
(( NEED_PYTHON )) && read -r floor_python _ <<<"$(cd "$ROOT" && time_cell python3 "$floor_dir/floor.py")"

# ── measure ──────────────────────────────────────────────────────
# Per-benchmark results, collected as parallel arrays (bash 3 has no
# nested structures and the report needs them in manifest order anyway).
r_checksum=(); r_verified=(); r_detail=(); r_langs=()
r_nurl=(); r_c=(); r_rust=(); r_node=(); r_python=()
r_nurl_reps=(); r_c_reps=(); r_rust_reps=(); r_node_reps=(); r_python_reps=()
r_cc_nurl_fe=(); r_cc_nurl=(); r_cc_nurl_warm=(); r_cc_c=(); r_cc_rust=()

progress() { printf '\r\033[K  %-18s %s' "$1" "$2" >&2; }

for idx in "${!names[@]}"; do
    b="${names[$idx]}"

    progress "$b" "compiling…"
    read -r cc_fe cc_nurl cc_nurl_warm <<<"$(compile_nurl "$(src_for "$b" nu)" "$BUILD/$b")"
    cc_c="$(compile_c "$(src_for "$b" c)" "$BUILD/$b")"
    cc_rust="$(compile_rust "$(src_for "$b" rs)" "$BUILD/$b")"
    r_cc_nurl_fe+=("${cc_fe:-FAIL}"); r_cc_nurl+=("${cc_nurl:-FAIL}")
    r_cc_nurl_warm+=("${cc_nurl_warm:-FAIL}")
    r_cc_c+=("$cc_c"); r_cc_rust+=("$cc_rust")

    progress "$b" "verifying…"
    out_nurl="$(cd "$ROOT" && timeout "${TIMEOUT_S}s" "$BUILD/$b.nurl.bin" 2>/dev/null)"
    out_c="$(cd "$ROOT" && timeout "${TIMEOUT_S}s" "$BUILD/$b.c.bin" 2>/dev/null)"
    out_rust="$(cd "$ROOT" && timeout "${TIMEOUT_S}s" "$BUILD/$b.rs.bin" 2>/dev/null)"
    pairs=("NURL:$out_nurl" "C:$out_c" "Rust:$out_rust")
    if (( has_node[idx] )); then
        out_node="$(cd "$ROOT" && timeout "${TIMEOUT_S}s" node "$BENCH/$b.js" 2>/dev/null)"
        pairs+=("Node:$out_node")
    fi
    if (( has_python[idx] )); then
        out_python="$(cd "$ROOT" && timeout "${TIMEOUT_S}s" python3 "$BENCH/$b.py" 2>/dev/null)"
        pairs+=("Python:$out_python")
    fi
    r_langs+=("${#pairs[@]}")

    verified=true; detail=""
    for pair in "${pairs[@]}"; do
        lang="${pair%%:*}"; got="${pair#*:}"
        [[ "$got" == "$out_nurl" ]] || verified=false
        [[ -n "$got" ]] || verified=false
        detail="$detail${detail:+, }$lang=${got:-<empty>}"
    done
    r_checksum+=("$out_nurl"); r_verified+=("$verified"); r_detail+=("$detail")

    if [[ "$verified" != true ]]; then
        printf '\r\033[K  %-18s MISMATCH — %s\n' "$b" "$detail" >&2
        r_nurl+=(SKIPPED); r_c+=(SKIPPED); r_rust+=(SKIPPED); r_node+=(SKIPPED); r_python+=(SKIPPED)
        r_nurl_reps+=(0); r_c_reps+=(0); r_rust_reps+=(0); r_node_reps+=(0); r_python_reps+=(0)
        continue
    fi

    progress "$b" "timing NURL…";   read -r ms reps <<<"$(cd "$ROOT" && time_cell "$BUILD/$b.nurl.bin")"
    r_nurl+=("$ms"); r_nurl_reps+=("$reps")
    progress "$b" "timing C…";      read -r ms reps <<<"$(cd "$ROOT" && time_cell "$BUILD/$b.c.bin")"
    r_c+=("$ms"); r_c_reps+=("$reps")
    progress "$b" "timing Rust…";   read -r ms reps <<<"$(cd "$ROOT" && time_cell "$BUILD/$b.rs.bin")"
    r_rust+=("$ms"); r_rust_reps+=("$reps")
    if (( has_node[idx] )); then
        progress "$b" "timing Node…";   read -r ms reps <<<"$(cd "$ROOT" && time_cell node "$BENCH/$b.js")"
        r_node+=("$ms"); r_node_reps+=("$reps")
    else
        r_node+=(n/a); r_node_reps+=(0)
    fi
    if (( has_python[idx] )); then
        progress "$b" "timing Python…"; read -r ms reps <<<"$(cd "$ROOT" && time_cell python3 "$BENCH/$b.py")"
        r_python+=("$ms"); r_python_reps+=("$reps")
    else
        r_python+=(n/a); r_python_reps+=(0)
    fi

    printf '\r\033[K  %-18s nurl %9s  c %9s  rust %9s  node %9s  python %9s\n' \
        "$b" "${r_nurl[$idx]}" "${r_c[$idx]}" "${r_rust[$idx]}" "${r_node[$idx]}" "${r_python[$idx]}" >&2
done
printf '\r\033[K' >&2

# ── emit ─────────────────────────────────────────────────────────
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
jstr() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
jnum() { [[ "$1" =~ ^[0-9.]+$ ]] && printf '%s' "$1" || printf 'null'; }

emit_json() {
    printf '{\n'
    printf '  "schema": 1,\n'
    printf '  "generated_utc": "%s",\n' "$(jstr "$NOW")"
    printf '  "commit": "%s",\n' "$(jstr "$COMMIT")"
    printf '  "run_url": "%s",\n' "$(jstr "$RUN_URL")"
    printf '  "host": {\n'
    printf '    "label": "%s",\n'  "$(jstr "$HOST_LABEL")"
    printf '    "kernel": "%s",\n' "$(jstr "$HOST_KERNEL")"
    printf '    "cpu": "%s",\n'    "$(jstr "$HOST_CPU")"
    printf '    "cores": %s,\n'    "$(jnum "$HOST_CORES")"
    printf '    "mem_kb": %s\n'    "$(jnum "$HOST_MEM_KB")"
    printf '  },\n'
    printf '  "toolchains": {\n'
    printf '    "nurl": "%s",\n'   "$(jstr "$NURL_VERSION")"
    printf '    "c": "%s",\n'      "$(jstr "$CLANG_VERSION")"
    printf '    "rust": "%s",\n'   "$(jstr "$RUSTC_VERSION")"
    printf '    "node": "%s",\n'   "$(jstr "$NODE_VERSION")"
    printf '    "python": "%s"\n'  "$(jstr "$PYTHON_VERSION")"
    printf '  },\n'
    printf '  "settings": {\n'
    printf '    "opt": "%s",\n' "$(jstr "$OPT")"
    printf '    "max_reps": %s,\n' "$MAX_REPS"
    printf '    "budget_ms": %s,\n' "$BUDGET_MS"
    printf '    "timeout_s": %s,\n' "$TIMEOUT_S"
    printf '    "compile_reps": %s,\n' "$COMPILE_REPS"
    printf '    "workload_scale": %s\n' "$SCALE"
    printf '  },\n'
    printf '  "floor_ms": { "nurl": %s, "c": %s, "rust": %s, "node": %s, "python": %s },\n' \
        "$(jnum "$floor_nurl")" "$(jnum "$floor_c")" "$(jnum "$floor_rust")" \
        "$(jnum "$floor_node")" "$(jnum "$floor_python")"
    printf '  "floor_compile_ms": { "nurl_frontend": %s, "nurl": %s, "nurl_warm": %s, "c": %s, "rust": %s },\n' \
        "$(jnum "$floor_cc_nurl_fe")" "$(jnum "$floor_cc_nurl")" \
        "$(jnum "$floor_cc_nurl_warm")" \
        "$(jnum "$floor_cc_c")" "$(jnum "$floor_cc_rust")"
    printf '  "benchmarks": [\n'
    local i last=$(( ${#names[@]} - 1 ))
    for i in "${!names[@]}"; do
        printf '    {\n'
        printf '      "name": "%s",\n'     "$(jstr "${names[$i]}")"
        printf '      "blurb": "%s",\n'    "$(jstr "${blurbs[$i]}")"
        printf '      "measures": "%s",\n' "$(jstr "${shapes[$i]}")"
        printf '      "languages": %s,\n' "$(langs_json "$i")"
        printf '      "checksum": "%s",\n' "$(jstr "${r_checksum[$i]}")"
        printf '      "verified": %s,\n'   "${r_verified[$i]}"
        printf '      "run_ms": { "nurl": %s, "c": %s, "rust": %s, "node": %s, "python": %s },\n' \
            "$(jnum "${r_nurl[$i]}")" "$(jnum "${r_c[$i]}")" "$(jnum "${r_rust[$i]}")" \
            "$(jnum "${r_node[$i]}")" "$(jnum "${r_python[$i]}")"
        printf '      "reps": { "nurl": %s, "c": %s, "rust": %s, "node": %s, "python": %s },\n' \
            "${r_nurl_reps[$i]}" "${r_c_reps[$i]}" "${r_rust_reps[$i]}" \
            "${r_node_reps[$i]}" "${r_python_reps[$i]}"
        printf '      "compile_ms": { "nurl_frontend": %s, "nurl": %s, "nurl_warm": %s, "c": %s, "rust": %s }\n' \
            "$(jnum "${r_cc_nurl_fe[$i]}")" "$(jnum "${r_cc_nurl[$i]}")" \
            "$(jnum "${r_cc_nurl_warm[$i]}")" \
            "$(jnum "${r_cc_c[$i]}")" "$(jnum "${r_cc_rust[$i]}")"
        printf '    }%s\n' "$( (( i < last )) && echo ',' )"
    done
    printf '  ]\n'
    printf '}\n'
}

# The row's measured languages as a JSON array.
langs_json() {
    local i="$1" out='"nurl", "c", "rust"'
    (( has_node[i] ))   && out="$out, \"node\""
    (( has_python[i] )) && out="$out, \"python\""
    printf '[%s]' "$out"
}

# Markdown cell: bold when this language is the fastest in its row.
mdcell() {
    local val="$1" best="$2"
    if [[ "$val" == "$best" ]]; then printf '**%s**' "$val"; else printf '%s' "$val"; fi
}

fastest_of() {
    printf '%s\n' "$@" | awk 'BEGIN { best = "" } /^[0-9.]+$/ { if (best == "" || $1 + 0 < best + 0) best = $1 } END { print best }'
}

emit_md() {
    printf '# Benchmark results — NURL vs C vs Rust vs Node vs Python\n\n'
    printf 'Generated `%s` by `bench/bench.sh`. **Do not edit by hand** — the next\n' "$NOW"
    if (( SCALE == 1 )); then
        printf 'run overwrites it. The machine-readable form of this same run is\n'
        printf '[`results/latest.json`](results/latest.json), which is what the landing\n'
        printf 'page renders its table from.\n\n'
    else
        printf 'run at this scale overwrites it. The machine-readable form of this same\n'
        printf 'run is [`results/x%s.json`](results/x%s.json).\n\n' "$SCALE" "$SCALE"
        printf '**Workload ×%s.** Every benchmark below does %s times its published\n' "$SCALE" "$SCALE"
        printf 'work (`BENCH_SCALE` in each source: the iteration count, or the number of\n'
        printf 'kernel repetitions), so start-up is a smaller share of every cell. Node and\n'
        printf 'Python have no multiplier and are not run; the x1 table is\n'
        printf '[`RESULTS.md`](RESULTS.md).\n\n'
    fi

    printf '## Environment\n\n| Item | Value |\n|---|---|\n'
    printf '| Host | `%s` |\n' "$HOST_LABEL"
    printf '| Kernel | `%s` |\n' "$HOST_KERNEL"
    printf '| CPU | %s (%s logical cores) |\n' "$HOST_CPU" "$HOST_CORES"
    printf '| Memory | %s KiB |\n' "$HOST_MEM_KB"
    printf '| Commit | `%s` |\n' "$COMMIT"
    [[ -n "$RUN_URL" ]] && printf '| CI run | %s |\n' "$RUN_URL"
    printf '| NURL | `%s` |\n' "$NURL_VERSION"
    printf '| C | %s |\n' "$CLANG_VERSION"
    printf '| Rust | %s |\n' "$RUSTC_VERSION"
    printf '| Node | %s |\n' "$NODE_VERSION"
    printf '| Python | %s |\n' "$PYTHON_VERSION"
    printf '\n'
    printf '| Setting | Value |\n|---|---|\n'
    printf '| NURL flags | `nurlc` → LLVM IR; `clang %s -flto=thin -c`; link `clang %s -flto=thin -Wl,-plugin-opt,O3` (ThinLTO backend at O3 — the standard `nurl.sh` release pipeline) |\n' "$OPT" "$OPT"
    printf '| C flags | `clang %s -flto=thin -c`; link `clang %s -flto=thin -Wl,-plugin-opt,O3` — the identical pipeline, so neither column gets a backend the other lacks |\n' "$OPT" "$OPT"
    printf '| Rust flags | `rustc -C opt-level=3` — rustc has no prelink/backend split; opt-level 3 is the `cargo build --release` default |\n'
    printf '| Node / Python | `node` / `python3`, no flags |\n'
    printf '| Timed runs per cell | up to %s, adaptive: as many as fit in %s ms |\n' "$MAX_REPS" "$BUDGET_MS"
    printf '| Timed compiles per cell | %s (median) |\n' "$COMPILE_REPS"
    printf '| Per-run timeout | %s s |\n' "$TIMEOUT_S"
    printf '| Workload scale | ×%s%s |\n' "$SCALE" "$( (( SCALE == 1 )) && echo ' — the published contract (`--scale N` / `BENCH_SCALE=N` multiplies it)' || echo " — every benchmark's work multiplied by $SCALE before compilation" )"
    printf '\n'

    printf '## 1. Run time (median wall clock, ms — lower is better)\n\n'
    printf 'Whole-process wall clock, start-up included. Every implementation of a\n'
    printf 'row prints the same line (section 3), so a row'"'"'s cells are timings of the\n'
    printf 'same computation. **Bold** is the fastest cell in the row; `n/a` is a\n'
    printf 'language the row is not implemented in (bench/manifest.tsv).\n\n'
    printf '| Benchmark | NURL | C | Rust | Node | Python |\n|---|---:|---:|---:|---:|---:|\n'
    printf '| _(floor: empty program)_ | _%s_ | _%s_ | _%s_ | _%s_ | _%s_ |\n' \
        "$floor_nurl" "$floor_c" "$floor_rust" "$floor_node" "$floor_python"
    local i best
    for i in "${!names[@]}"; do
        best="$(fastest_of "${r_nurl[$i]}" "${r_c[$i]}" "${r_rust[$i]}" "${r_node[$i]}" "${r_python[$i]}")"
        printf '| `%s` | %s | %s | %s | %s | %s |\n' "${names[$i]}" \
            "$(mdcell "${r_nurl[$i]}" "$best")" "$(mdcell "${r_c[$i]}" "$best")" \
            "$(mdcell "${r_rust[$i]}" "$best")" "$(mdcell "${r_node[$i]}" "$best")" \
            "$(mdcell "${r_python[$i]}" "$best")"
    done
    printf '\n'

    printf '## 2. Compile time (median, ms)\n\n'
    printf "NURL's compile is two stages: \`nurlc\` emits LLVM IR, then \`clang\`\n"
    printf 'lowers and links it against `stdlib/runtime.o`. **NURL total** is the\n'
    printf 'number comparable to the C and Rust columns: a cold compile, measured\n'
    printf 'against a wiped cache exactly as C and Rust pay their full cost every\n'
    printf 'time. **NURL rebuild** is the same compile again with the ThinLTO\n'
    printf "cache warm — \`nurl.sh\`'s default on Linux (docs/BUILDING.md → The\n"
    printf 'ThinLTO cache) — which is what every build after the first costs; C\n'
    printf 'and Rust have no default equivalent (`ccache`/`sccache` are opt-in\n'
    printf 'add-ons). The floor row is what each toolchain costs for a program\n'
    printf 'that does nothing — for NURL that is dominated by the LTO link every\n'
    printf 'NURL binary pays for, so subtract it to read the marginal cost of the\n'
    printf 'benchmark itself. Node and Python have no column here: they compile\n'
    printf 'at run time, inside their own cells above.\n\n'
    printf '| Benchmark | NURL `nurlc` | NURL `clang` | **NURL total** | NURL rebuild | C `clang` | Rust `rustc` |\n'
    printf '|---|---:|---:|---:|---:|---:|---:|\n'
    printf '| _(floor: empty program)_ | _%s_ | _%s_ | _**%s**_ | _%s_ | _%s_ | _%s_ |\n' \
        "$floor_cc_nurl_fe" \
        "$(awk -v t="$floor_cc_nurl" -v f="$floor_cc_nurl_fe" \
            'BEGIN { if (t ~ /^[0-9.]+$/ && f ~ /^[0-9.]+$/) printf "%.3f", t - f; else print "n/a" }')" \
        "$floor_cc_nurl" "$floor_cc_nurl_warm" "$floor_cc_c" "$floor_cc_rust"
    for i in "${!names[@]}"; do
        local link
        link="$(awk -v t="${r_cc_nurl[$i]}" -v f="${r_cc_nurl_fe[$i]}" \
            'BEGIN { if (t ~ /^[0-9.]+$/ && f ~ /^[0-9.]+$/) printf "%.3f", t - f; else print "n/a" }')"
        printf '| `%s` | %s | %s | **%s** | %s | %s | %s |\n' "${names[$i]}" \
            "${r_cc_nurl_fe[$i]}" "$link" "${r_cc_nurl[$i]}" "${r_cc_nurl_warm[$i]}" \
            "${r_cc_c[$i]}" "${r_cc_rust[$i]}"
    done
    printf '\n'

    printf '## 3. Correctness gate\n\n'
    printf 'Each row is timed only when all of its implementations print the same\n'
    printf 'line. A speed number for a program computing something else is worthless,\n'
    printf 'so a mismatch drops the row out of the tables above rather than being\n'
    printf 'reported as a fast cell.\n\n'
    printf '| Benchmark | Output | Verdict |\n|---|---|---|\n'
    for i in "${!names[@]}"; do
        if [[ "${r_verified[$i]}" == true ]]; then
            printf '| `%s` | `%s` | identical across %s languages |\n' "${names[$i]}" "${r_checksum[$i]}" "${r_langs[$i]}"
        else
            printf '| `%s` | — | **MISMATCH** — %s |\n' "${names[$i]}" "${r_detail[$i]}"
        fi
    done
    printf '\n'

    printf '## 4. Reading the numbers\n\n'
    printf '* A cell near the floor row is mostly process start-up, dynamic linking\n'
    printf '  and page faults rather than the benchmark. The rows worth comparing are\n'
    printf '  the ones in the tens of milliseconds and up.\n'
    printf '* All three compiled back ends are LLVM-based and all three are allowed to\n'
    printf '  be clever: LLVM will fold an affine recurrence or unroll a loop by a\n'
    printf '  different factor in each language. A cell measures optimised throughput\n'
    printf '  of the same algorithm, not the source-level iteration count.\n'
    printf '* Nine of the original fifteen benchmarks are defined over 64-bit unsigned integers.\n'
    printf '  Python has arbitrary-precision integers and masks; JS has no 64-bit\n'
    printf '  integer at all, so those rows use `BigInt` where the algorithm genuinely\n'
    printf '  needs 64 bits and Numbers with `Math.imul` where 32 bits suffice. Each\n'
    printf '  file says which and why. That gap *is* part of what this table reports.\n'
    printf '* `nbody` is the counterweight to the row above, and the only row defined\n'
    printf "  over IEEE-754 doubles rather than integers. That is the type JavaScript\n"
    printf '  does have — its one numeric type is the double — so Node runs the same\n'
    printf '  arithmetic as the compiled backends with no representation tax, and lands\n'
    printf '  near 2x C instead of the 30-50x the BigInt rows cost it. It is also the\n'
    printf "  only row whose critical path runs through the FPU's long-latency sqrt and\n"
    printf '  divide units rather than the integer ALU. All five ports use the same\n'
    printf '  operation order and the same struct-of-arrays layout, so the checksum —\n'
    printf "  the final energy's bit pattern — is exact across all five.\n"
    printf '* `json_parse` is the one row whose gate is "every parser accepted the\n'
    printf '  document" rather than a structural checksum: each language uses the\n'
    printf '  parser in its own box (Python `json`, Node `JSON.parse`, NURL\n'
    printf "  \`stdlib/ext/json.nu\`), and C and Rust — whose boxes are empty — carry a\n"
    printf '  small hand-written recursive-descent parser in the benchmark file.\n'
    printf '* `chacha20`, `poly1305`, `blake2b`, `sha512` and `x25519` are NURL / C /\n'
    printf '  Rust only. Their NURL file is a driver around the standard library'"'"'s own\n'
    printf '  implementation (stdlib/std/chacha20poly1305.nu, hash_blake2b.nu,\n'
    printf '  hash_sha512.nu, x25519.nu) — the row measures the stdlib a NURL program\n'
    printf '  actually gets. C and Rust, whose standard libraries have none of the\n'
    printf '  five, carry the same formulation written out by hand: Poly1305 at\n'
    printf '  radix 2^64 and the donna-c64 X25519 field at radix 2^51, both with\n'
    printf '  native 128-bit products. ChaCha20 is the one deliberate difference: C\n'
    printf '  and Rust run the scalar RFC rounds, while the stdlib runs it on `v128`\n'
    printf '  lanes (`v256` lanes in its x86-64-v3 clone). Each source names its\n'
    printf '  RFC/FIPS test vector; x25519 at x1 reproduces RFC 7748'"'"'s 1000-iteration\n'
    printf '  value.\n'
    printf '* `safe_record_array`, `payload_state_machine`, `captured_closure_queue`,\n'
    printf '  `dynamic_method_mix` and `csv_table_pipeline` are NURL / C / Rust only.\n'
    printf '  Each measures one language mechanism — by-value records in a checked\n'
    printf '  Vec, payload-bearing enums and results, the closure ABI, trait-object\n'
    printf '  dispatch, and the stdlib CSVTable parser with its zero-copy views — and\n'
    printf '  is written in safe NURL (no `unsafe`). C spells closures and trait\n'
    printf '  objects as the { code, environment } pairs they lower to, and carries\n'
    printf '  the CSVTable layout by hand; see bench/README.md for what differs.\n'
    printf '* Wall clock on a machine that was not quiesced drifts a few per cent\n'
    printf '  between runs, and more on a shared CI runner. Compare deltas between\n'
    printf '  runs of the same workflow, not absolutes across machines.\n'
}

if (( WRITE )); then
    mkdir -p "$(dirname "$JSON_OUT")" "$(dirname "$MD_OUT")"
    emit_json > "$JSON_OUT"
    emit_md   > "$MD_OUT"
    echo "wrote $JSON_OUT"
    echo "wrote $MD_OUT"
else
    emit_md
fi

# A mismatched row is a failure of the suite, not a slow benchmark.
for v in "${r_verified[@]}"; do
    [[ "$v" == true ]] || { echo "bench.sh: at least one row failed the correctness gate" >&2; exit 1; }
done
