#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/split_equivalence.sh — a program built from N
#  partitioned modules must be the same program.
#
#  `nurlc --split=N` (see "Partitioned emission" in compiler/nurlc.nu)
#  cuts the finished module into N independent ones so N clang
#  processes can lower them at once. It is a text-level partition of
#  the IR, so the things it could plausibly get wrong are structural:
#
#    * a function whose body lands in one part and whose callers land
#      in another (every part must DECLARE what it does not define);
#    * a string literal separated from the only function that reads it
#      (`private` globals are module-local — a part that names one
#      without holding it does not parse);
#    * a module-level global defined twice, or declared with the wrong
#      type, or left undeclared in the parts that read it;
#    * a `linkonce_odr` body turned into an illegal
#      `declare linkonce_odr`;
#    * a closure-typed signature mis-parsed when a `define`'s RETURN
#      type carries its own parentheses.
#
#  Each of those is a hard error at compile or link time rather than a
#  wrong answer, which is what makes the check cheap: build the same
#  source both ways and compare. The corpus below is chosen for
#  structural variety — dyn trait objects and vtables, generic
#  monomorphs, closures, `% Drop` glue, struct returns — and it ends
#  with the compiler itself, whose emitted IR is compared byte for
#  byte against what the one-module build of it emits.
#
#  Run from anywhere; it cd's to the repo root.
#
#  Exit codes:
#    0 — every program built both ways and behaved identically
#    1 — a mismatch, a part that would not compile, or a link failure
#    2 — environment problem (no nurlc / no runtime.o)
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT_DIR"

NURLC="${NURLC:-$ROOT_DIR/build/nurlc}"
[[ -x "$NURLC" ]] || NURLC="$ROOT_DIR/nurlc"
if [[ ! -x "$NURLC" ]]; then
    echo "ERROR: nurlc not found — run ./build.sh first." >&2
    exit 2
fi
if [[ ! -f "$ROOT_DIR/stdlib/runtime.o" ]]; then
    echo "ERROR: stdlib/runtime.o not found — run ./build.sh first." >&2
    exit 2
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# The toolchain build.sh resolved, when this runs under it. Standalone,
# fall back the same way build.sh does — every one of these was a bare
# literal here (`clang`, `-Wl,--as-needed`, `-ldl`) and all three are
# wrong on macOS: the system clang is an Apple clang that cannot parse
# nurlc's IR, ld64 errors on --as-needed rather than ignoring it, and
# there is no libdl. The failure was quiet in an instructive way — the
# one-module builds "skipped" and only the split leg reported, so the
# log read like a partial platform gap instead of a wrong compiler.
CLANG="${CLANG:-clang}"
OPAQUE_FLAGS="${OPAQUE_FLAGS-}"
if [[ -z "${AS_NEEDED+set}" ]]; then
    AS_NEEDED="-Wl,--as-needed"
    case "$(uname -s)" in Darwin) AS_NEEDED="-Wl,-dead_strip_dylibs" ;; esac
fi
if [[ -z "${DL_LIB+set}" ]]; then
    DL_LIB=""
    case "$(uname -s)" in Linux) DL_LIB="-ldl" ;; esac
fi

# Programs that print deterministically and exercise a different corner
# of the emitter each. `--split` is off below the size floor nurl.sh
# applies, so these are driven through nurlc directly with an explicit
# part count that every one of them exceeds.
PROGRAMS=(
    examples/test_06_torture_chamber.nu   # the kitchen sink
    examples/test_05_closures_and_capture.nu
    examples/showcase.nu
    examples/fizzbuzz.nu
    examples/wordcount.nu
    compiler/tests/simd_dispatch.nu       # `simd` clones + an unmarked callee
    compiler/tests/mask_extent_ir.nu      # a primitive that the writer changes, in its part
    compiler/tests/chacha20_simd_agree.nu # the stdlib's wide kernels
    compiler/tests/split_small_accessor.nu # small accessors, every part a copy
    compiler/tests/closure_gives_away_captured_struct.nu # what tells that a closure gave its capture away
    compiler/tests/closure_capture_assigned.nu # …and the constant it reads, in every part
    compiler/tests/wide_struct_recursive_from_simd.nu # a constant only a helper copied to every part reads
)
PARTS=${NURL_SPLIT_TEST_PARTS:-4}
fails=0

# The parts nurlc wrote, <prefix>.0.ll … <prefix>.<N-1>.ll, found by
# index, not by a glob (Agora #234). nurlc writes them in order, 0 to
# N-1, so the first missing index ends the list. A glob reads the
# directory, and every build here writes into $WORK at once: clang's temp
# files come and go beside the parts. On FreeBSD's UFS, an entry added to
# a directory block can move the block's other entries, so a readdir in
# progress skips one that existed the whole time (POSIX leaves readdir
# unspecified under concurrent changes). That is how simd_dispatch's part
# 0 went missing four times: step 2's record showed the compile loop never
# saw it, while the file was whole and identical to a rerun's.
parts_of() {  # parts_of <prefix> <ext>   → one path per line, in order
    local k=0
    while [[ -e "$1.$k.$2" ]]; do printf '%s\n' "$1.$k.$2"; k=$((k + 1)); done
}

build_one() {  # build_one <src> <out> <parts>   (parts=0 → one module)
    local src="$1" out="$2" n="$3" p objs=()
    if (( n == 0 )); then
        "$NURLC" "$src" > "$out.ll" 2>"$out.cerr" || return 1
        # shellcheck disable=SC2086
        "$CLANG" -O2 -flto $OPAQUE_FLAGS -Wno-override-module $AS_NEEDED "$out.ll" \
            stdlib/runtime.o -o "$out" -lm -lpthread $DL_LIB 2>"$out.lerr" || return 1
        return 0
    fi
    # --split-min=1 defeats the size floor nurlc applies by default:
    # what is under test is the partition's structure, not whether
    # partitioning this particular program would pay for itself.
    "$NURLC" "--split=$n" "--split-out=$out" --split-min=1 "$src" > "$out.ll" 2>"$out.cerr" || return 1
    local pids=() rcs=() rc=0 i o sz
    while IFS= read -r p; do
        # shellcheck disable=SC2086
        "$CLANG" -O2 -flto=thin $OPAQUE_FLAGS -Wno-override-module -c "$p" -o "${p%.ll}.o" 2>>"$out.lerr" &
        pids+=($!)
        objs+=("${p%.ll}.o")
    done < <(parts_of "$out" ll)
    for i in "${!pids[@]}"; do wait "${pids[$i]}"; rcs[i]=$?; done
    # Each compile's exit code and what its object holds as the link
    # starts, kept for split_diag (Agora #234): an object gone or empty
    # here with rc 0 lost its code in the compile, a full one here that
    # split_diag later finds missing lost it during or after the link.
    : > "$out.objs"
    for i in "${!objs[@]}"; do
        o="${objs[$i]}"
        if [[ -e "$o" ]]; then sz="$(wc -c < "$o" | tr -d ' ') bytes"; else sz="no object file"; fi
        printf '    %s rc %s, %s\n' "${o##*/}" "${rcs[$i]}" "$sz" >> "$out.objs"
        (( rcs[i] == 0 )) || rc=1
    done
    (( rc == 0 )) || return 1
    # shellcheck disable=SC2086
    "$CLANG" -O2 -flto=thin $OPAQUE_FLAGS -Wno-override-module $AS_NEEDED "${objs[@]}" \
        stdlib/runtime.o -o "$out" -lm -lpthread $DL_LIB 2>>"$out.lerr" || return 1
}

# Every build runs at once — each program one-module and split, and the
# compiler split — and the checks below read the results in order.
for src in "${PROGRAMS[@]}"; do
    name="$(basename "$src" .nu)"
    ( build_one "$src" "$WORK/$name.mono" 0 && : > "$WORK/$name.mono.built" ) &
    ( build_one "$src" "$WORK/$name.split" "$PARTS" && : > "$WORK/$name.split.built" ) &
done
( build_one compiler/nurlc.nu "$WORK/nurlc.split" "$PARTS" && : > "$WORK/nurlc.split.built" ) &
wait

# Structural invariants of the parts that a behavioural comparison
# cannot see, because breaking them costs speed or only fails on SOME
# programs:
#
#   * a `linkonce` / `linkonce_odr` global is replicated, never declared
#     `external` — a part allowed to discard it cannot be the one that
#     defines it for the others (`.nurl.peek.zero` went undefined at
#     link time in every part that read it);
#   * a `simd` function's wide clone lives in ONE part together with
#     every function of the module it calls — cut away from them, the
#     callees it exists to inline and vectorise stay calls (ML-DSA sign
#     measured 60% more instructions).
check_structure() {  # check_structure <name>
    local base="$WORK/$1.split" nm holder callee bad=0
    local parts=() x
    while IFS= read -r x; do parts+=("$x"); done < <(parts_of "$base" ll)
    for nm in $(grep -o '^@[^ ]* = linkonce' "$base.ll" | cut -d' ' -f1); do
        if grep -qF "$nm = external" "${parts[@]}"; then
            echo "FAIL $1 — $nm is linkonce but a part declares it external"
            bad=1
        fi
    done
    holder="$(grep -l '^define [^@]*@[^(]*\.x86v3(' "${parts[@]}" 2>/dev/null)"
    if [[ -n "$holder" ]]; then
        # Arithmetic, not a string compare: BSD wc (FreeBSD, macOS) pads
        # the count with spaces.
        if (( $(printf '%s\n' "$holder" | wc -l) != 1 )); then
            echo "FAIL $1 — simd clones are spread over several parts"
            return 1
        fi
        grep -o '^define [^@]*@[A-Za-z0-9_.$]*' "$base.ll" | sed 's/^[^@]*//' | LC_ALL=C sort -u > "$base.defs"
        grep -o '^define [^@]*@[A-Za-z0-9_.$]*' "$holder" | sed 's/^[^@]*//' | LC_ALL=C sort -u > "$base.held"
        for callee in $(awk '/^define [^@]*@[^(]*\.x86v3\(/ { f = 1 } f { print } f && /^}$/ { f = 0 }' "$holder" \
                        | grep -o '@[A-Za-z0-9_.$]*' | LC_ALL=C sort -u | LC_ALL=C comm -12 - "$base.defs" | LC_ALL=C comm -23 - "$base.held"); do
            echo "FAIL $1 — a wide clone calls $callee, defined in another part"
            bad=1
        done
    fi
    return "$bad"
}

# What a failed split build consumed, so one failure names the step
# that lost code (Agora #234: three times on FreeBSD the link of
# simd_dispatch's parts reported only "undefined symbol: main" or one
# of part 3's functions, nurlc exited 0 and printed nothing, and the
# rerun passed). Each part is printed with its size, checksum and
# `define` count. Each object is printed twice: with clang's exit code and
# its size as the link started (build_one's record), and with its size and
# defined-symbol count now. Then the same nurlc command runs again into a fresh prefix and
# is compared part by part with what was consumed, followed by the disk
# and the kernel log. An empty part with an identical rerun points at
# nurlc's write; a full part whose object defines nothing points at the
# compile; a part that differs from its rerun means something changed
# it between the write and the read.
split_diag() {  # split_diag <src> <out> <parts>
    local src="$1" out="$2" n="$3" f again nmtool syms
    nmtool="$(command -v llvm-nm || command -v nm || true)"
    echo "  parts nurlc wrote (bytes, cksum, defines):"
    [[ -e "$out.0.ll" ]] || echo "    none"
    for f in $(parts_of "$out" ll); do
        printf '    %s %s %s %s\n' "${f##*/}" "$(wc -c < "$f" | tr -d ' ')" \
            "$(cksum < "$f" | cut -d' ' -f1)" "$(grep -c '^define ' "$f")"
    done
    echo "  objects as the link started (clang exit code, bytes):"
    if [[ -s "$out.objs" ]]; then cat "$out.objs"; else echo "    not recorded (nurlc failed)"; fi
    echo "  objects now (bytes, defined symbols):"
    [[ -e "$out.0.o" ]] || echo "    none (no part 0 object)"
    for f in "$out".[0-9]*.o; do
        [[ -e "$f" ]] || break
        if [[ -n "$nmtool" ]] && syms="$("$nmtool" --defined-only "$f" 2>/dev/null)"; then
            syms="$(printf '%s' "$syms" | grep -c .)"
        else
            syms="unreadable"
        fi
        printf '    %s %s %s\n' "${f##*/}" "$(wc -c < "$f" | tr -d ' ')" "$syms"
    done
    again="$(mktemp -d)"
    "$NURLC" "--split=$n" "--split-out=$again/p" --split-min=1 "$src" > "$again/p.ll" 2>"$again/p.cerr"
    echo "  the same nurlc command again: rc $?, against what was consumed:"
    for f in $(parts_of "$out" ll); do
        if cmp -s "$f" "$again/p.${f##*.split.}"; then
            echo "    ${f##*/} identical"
        else
            echo "    ${f##*/} DIFFERS (rerun: $(wc -c < "$again/p.${f##*.split.}" 2>/dev/null | tr -d ' ') bytes)"
        fi
    done
    rm -rf "$again"
    echo "  disk: $(df -k "$WORK" | tail -1)"
    dmesg 2>/dev/null | tail -3 | sed 's/^/  kernel: /'
}

for src in "${PROGRAMS[@]}"; do
    name="$(basename "$src" .nu)"
    if [[ ! -f "$WORK/$name.mono.built" ]]; then
        echo "SKIP $name — the one-module build does not link here"
        continue
    fi
    if [[ ! -f "$WORK/$name.split.built" ]]; then
        echo "FAIL $name — split build failed"
        tail -5 "$WORK/$name.split.cerr" "$WORK/$name.split.lerr" 2>/dev/null
        split_diag "$src" "$WORK/$name.split" "$PARTS"
        fails=$((fails + 1))
        continue
    fi
    # The whole module still reaches stdout under --split; that is what
    # nurl.sh's FFI-symbol greps read, so it must not drift.
    if ! cmp -s "$WORK/$name.mono.ll" "$WORK/$name.split.ll"; then
        echo "FAIL $name — --split changed the module written to stdout"
        fails=$((fails + 1))
        continue
    fi
    a="$("$WORK/$name.mono" 2>&1)"; ra=$?
    b="$("$WORK/$name.split" 2>&1)"; rb=$?
    if [[ "$a" != "$b" || "$ra" != "$rb" ]]; then
        echo "FAIL $name — split binary behaves differently (rc $ra vs $rb)"
        diff <(printf '%s\n' "$a") <(printf '%s\n' "$b") | head -20
        fails=$((fails + 1))
        continue
    fi
    if ! check_structure "$name"; then
        fails=$((fails + 1))
        continue
    fi
    echo "ok   $name ($PARTS parts)"
done

# The compiler itself: 500-odd functions, every construct the language
# has, and a self-check no other program offers — the split-built nurlc
# must emit, byte for byte, what the one-module nurlc emits.
if [[ -f "$WORK/nurlc.split.built" ]]; then
    "$WORK/nurlc.split" compiler/nurlc.nu > "$WORK/from_split.ll" 2>/dev/null &
    "$NURLC" compiler/nurlc.nu > "$WORK/from_mono.ll" 2>/dev/null &
    wait
    if cmp -s "$WORK/from_split.ll" "$WORK/from_mono.ll"; then
        echo "ok   nurlc self-compile ($PARTS parts, IR byte-identical)"
    else
        echo "FAIL nurlc built from $PARTS parts emits different IR"
        fails=$((fails + 1))
    fi
else
    echo "FAIL nurlc — split build failed"
    tail -5 "$WORK/nurlc.split.cerr" "$WORK/nurlc.split.lerr" 2>/dev/null
    split_diag compiler/nurlc.nu "$WORK/nurlc.split" "$PARTS"
    fails=$((fails + 1))
fi

# A part, or the one module on stdout, that does not fully reach the disk
# fails the compile (agora #101). Unchecked, a full disk left a short part
# that still compiled — an empty one is a valid module — and the build
# failed only at link time, naming a symbol the lost text defined. With
# every file capped at 8 KiB (SIGXFSZ ignored, so the write just fails),
# both legs must exit nonzero.
if ( trap '' XFSZ; ulimit -f 8
     "$NURLC" "--split=$PARTS" "--split-out=$WORK/short" --split-min=1 \
         compiler/tests/simd_dispatch.nu > /dev/null 2>"$WORK/short.err" ); then
    echo "FAIL a split part that could not be written did not fail the compile"
    fails=$((fails + 1))
elif ( trap '' XFSZ; ulimit -f 8
     "$NURLC" compiler/tests/simd_dispatch.nu > "$WORK/short.ll" 2>"$WORK/short.err" ); then
    echo "FAIL a module that could not be written did not fail the compile"
    fails=$((fails + 1))
else
    echo "ok   a write that falls short fails the compile (split and stdout)"
fi

# The cut itself (#235). Every part defines a function of its own — a part
# that only repeats declarations and module scope costs a clang process
# and helps nothing — and the compiler's parts are balanced: none holds
# more than 1.25× the mean of the function bytes the parts own, unless
# one function on its own is that big. (The cut used to close a run only
# after a function crossed a target sized from bytes every part repeats:
# 12 ways, one part was 1.5× the mean and the last two nearly empty.)
own_bytes() {  # own_bytes <part.ll>: bytes of the functions it defines alone
    awk '/^define / && !/^define linkonce_odr/ {p=1} p {b += length($0) + 1} /^}/ {p=0} END {print b + 0}' "$1"
}
big_fn() {  # big_fn <part.ll>: bytes of its largest such function
    awk '/^define / && !/^define linkonce_odr/ {p=1; c=0} p {c += length($0) + 1} /^}/ {if (p && c > m) m = c; p=0} END {print m + 0}' "$1"
}
empty=""
for src in "${PROGRAMS[@]}" compiler/nurlc.nu; do
    name="$(basename "$src" .nu)"
    for p in "$WORK/$name.split".[0-9]*.ll; do
        [[ -f "$p" ]] || continue
        (( $(own_bytes "$p") > 0 )) || empty="$empty ${name}:$(basename "$p")"
    done
done
if [[ -n "$empty" ]]; then
    echo "FAIL parts that define nothing:$empty"
    fails=$((fails + 1))
else
    echo "ok   every part of every split defines a function of its own"
fi
sizes=() total=0 nparts=0
for p in "$WORK/nurlc.split".[0-9]*.ll; do
    b=$(own_bytes "$p"); sizes+=("$b:$(big_fn "$p")"); total=$((total + b)); nparts=$((nparts + 1))
done
if (( nparts > 0 )); then
    mean=$((total / nparts)) over=""
    for e in "${sizes[@]}"; do
        b=${e%%:*} f=${e##*:}
        (( b * 4 > mean * 5 && f * 4 <= mean * 5 )) && over="$over $b"
    done
    if [[ -n "$over" ]]; then
        echo "FAIL the compiler's $nparts parts are unbalanced: mean $mean bytes, over 1.25x:$over"
        fails=$((fails + 1))
    else
        echo "ok   the compiler's $nparts parts are balanced (mean $mean bytes, none over 1.25x)"
    fi
fi

# A small function a part calls is that part's to inline (Agora #527).
# ThinLTO cannot inline one it imports (the IR mover remaps its struct
# types, and a call whose type differs from its callee's is never
# inlined), so a part that calls a small function and holds no copy of it
# pays a call where the one-module build has none: a JPEG codec's IDCT made
# 24 calls to `vec_get` a block, and decoded 1.6x slower split. The copy is
# decided by the function's size, and that size was measured with the
# padding and drop-flag bookkeeping the writer folds away: a 16-instruction
# accessor came out "big". Here, every part of split_small_accessor.nu that
# calls `vec_get` or `vec_put_loc` must define it.
sa="$WORK/split_small_accessor.split"
missing=""
for p in $(parts_of "$sa" ll); do
    for f in $(grep -o 'call [^@]*@__nurl_fn\.vec_\(get\|put_loc\)__[A-Za-z0-9_]*(' "$p" | sed 's/.*@//; s/($//' | sort -u); do
        grep -q "^define [^@]*@$f(" "$p" || missing="$missing $(basename "$p"):$f"
    done
done
if [[ ! -e "$sa.0.ll" ]]; then
    echo "FAIL split_small_accessor.nu did not split (see $sa.cerr)"
    fails=$((fails + 1))
elif [[ -n "$missing" ]]; then
    echo "FAIL a part calls a small accessor it holds no copy of:$missing"
    fails=$((fails + 1))
else
    echo "ok   every part that calls a small accessor holds a copy of it"
fi

if (( fails )); then
    echo "FAIL split_equivalence — $fails failure(s)"
    exit 1
fi
echo "PASS split_equivalence"
