#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  profile-nurlc.sh — nurlc as one object, optimised with a profile of its own
#  work: what the release links (relink-toolchain-portable.sh).
#
#  The compiler is compiled twice. The first one counts how often each branch
#  and call is taken while it compiles itself and two programs; the second is
#  laid out and inlined by those counts. It runs a sixth fewer instructions than
#  one without (docs/BUILDING.md → "The compiler that is shipped"). As in a
#  build of nurl.sh the module is the whole program, and the runtime's short
#  functions go into it as bitcode, so no link-time optimisation is needed, and
#  any linker takes the object.
#
#  Usage:  profile-nurlc.sh OUT.o
#  Env:    CLANG (default clang; its llvm-profdata must be beside it or on PATH)
#  Needs a finished ./build.sh, about 2 GB of memory and a quarter of an hour.
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: profile-nurlc.sh OUT.o}"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
CLANG="${CLANG:-clang}"
command -v "$CLANG" >/dev/null || { echo "ERROR: $CLANG not found (tools/install-llvm.sh)" >&2; exit 1; }
PROFDATA="$(dirname "$(command -v "$CLANG")")/llvm-profdata"
[[ -x "$PROFDATA" ]] || PROFDATA="$(command -v llvm-profdata)" || { echo "ERROR: llvm-profdata not found (tools/install-llvm.sh)" >&2; exit 1; }
cd "$ROOT"
for f in build/nurlc build/nurlc_self2.ll; do
    [[ -f "$f" ]] || { echo "ERROR: $f missing — run ./build.sh first" >&2; exit 1; }
done
# (build.sh leaves none where clang cannot take the runtime's functions into a program)
[[ -f stdlib/runtime.hot.bc ]] || { echo "ERROR: stdlib/runtime.hot.bc missing — run ./build.sh with the LLVM of tools/install-llvm.sh" >&2; exit 1; }
export NURL_STDLIB="$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

build/nurlc --whole-program compiler/nurlc.nu > "$TMP/nurlc.ll"
# The same flags both times: the counts belong to the code as it was when they
# were put in. (A function that is another one the second time loses its own,
# with a warning; here that is an error.)
compile() { # FLAG OUT
    "$CLANG" -O3 -ffunction-sections -Xclang -mlink-builtin-bitcode -Xclang stdlib/runtime.hot.bc \
        -Wno-override-module -Werror=backend-plugin "$1" -c "$TMP/nurlc.ll" -o "$2"
}

echo "Compiling nurlc with counters"
compile -fprofile-generate "$TMP/counting.o"
# (nurlc is libc-only: a runtime with none of the libraries)
"$CLANG" -O2 -ffunction-sections -fdata-sections -c stdlib/runtime.c -o "$TMP/runtime.o"
"$CLANG" -fprofile-generate -Wl,--gc-sections "$TMP/counting.o" "$TMP/runtime.o" -lm -lpthread -o "$TMP/counting"

# Itself, whose IR is known, and two programs as nurl.sh has them compiled.
echo "Counting"
export LLVM_PROFILE_FILE="$TMP/%p.profraw"
"$TMP/counting" compiler/nurlc.nu | cmp - build/nurlc_self2.ll
for p in examples/http_basic.nu bench/additional/lib.nu; do
    "$TMP/counting" --whole-program "$p" > /dev/null
done
"$PROFDATA" merge -o "$TMP/nurlc.profdata" "$TMP"/*.profraw

echo "Compiling nurlc by the counts"
compile "-fprofile-use=$TMP/nurlc.profdata" "$OUT"
