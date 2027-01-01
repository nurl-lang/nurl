#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  profile-nurlc.sh — nurlc as one object, optimised with a profile of its own
#  work: the compiler of the release's archives.
#
#  The compiler is compiled twice. The first one counts how often each branch
#  and call is taken while it compiles itself and two programs; the second is
#  laid out and inlined by those counts. It runs a sixth fewer instructions than
#  one without (docs/BUILDING.md → "The compiler that is shipped"). As in a
#  build of nurl.sh the module is the whole program, and the runtime's short
#  functions go into it as bitcode, so no link-time optimisation is needed, and
#  any linker takes the object.
#
#  Usage:  profile-nurlc.sh OUT.o       the object: relink-toolchain-portable.sh
#                                       links it for an old glibc
#          profile-nurlc.sh --install   links it for this system and puts it in
#                                       the place of build/nurlc. It must compile
#                                       nurlc.nu to the bytes of the fixed point
#  Env:    CLANG (default clang; its llvm-profdata must be beside it or on PATH)
#  Needs a finished ./build.sh or, on Windows, build.bat and Git's bash; about
#  2 GB of memory and a quarter of an hour.
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: profile-nurlc.sh OUT.o | --install}"
case "$OUT" in /*|--install) ;; *) OUT="$PWD/$OUT" ;; esac
CLANG="${CLANG:-clang}"
command -v "$CLANG" >/dev/null || { echo "ERROR: $CLANG not found (tools/install-llvm.sh)" >&2; exit 1; }
PROFDATA="$(dirname "$(command -v "$CLANG")")/llvm-profdata"
[[ -x "$PROFDATA" ]] || PROFDATA="$(command -v llvm-profdata)" || { echo "ERROR: llvm-profdata not found (tools/install-llvm.sh)" >&2; exit 1; }
cd "$ROOT"

# What build.sh and build.bat link nurlc with, and how they name its source:
# the messages of its own checks have that name in them.
SRC=compiler/nurlc.nu
EXE=
LINK=(-Wl,--gc-sections)
LIBS=(-lm -lpthread)
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
        SRC='compiler\nurlc.nu'
        EXE=.exe
        LINK=(-Wl,/OPT:REF -Wl,/STACK:8388608)
        LIBS=(-lwinhttp) ;;
esac
for f in "build/nurlc$EXE" build/nurlc_self2.ll; do
    [[ -f "$f" ]] || { echo "ERROR: $f missing — build the toolchain first" >&2; exit 1; }
done
export NURL_STDLIB="$ROOT"

# (A relative path: clang on Windows knows no other of this shell's.)
TMP="$(mktemp -d build/profile-nurlc.XXXXXX)"
trap 'rm -rf "$ROOT/$TMP"' EXIT

# (nurlc is libc-only: a runtime with none of the libraries)
"$CLANG" -O2 -ffunction-sections -fdata-sections -c stdlib/runtime.c -o "$TMP/runtime.o"
HOT=stdlib/runtime.hot.bc
if [[ -n "$EXE" ]]; then
    # build.bat makes none: programs are not compiled in one pass there.
    HOT="$TMP/runtime.hot.bc"
    "$CLANG" -O2 -g0 -flto=thin -c stdlib/runtime_hot.c -o "$HOT"
elif [[ ! -f "$HOT" ]]; then
    # (build.sh leaves none where clang cannot take the runtime's functions into a program)
    echo "ERROR: $HOT missing — run ./build.sh with the LLVM of tools/install-llvm.sh" >&2; exit 1
fi

"build/nurlc$EXE" --whole-program "$SRC" > "$TMP/nurlc.ll"
# The same flags both times: the counts belong to the code as it was when they
# were put in. (A function that is another one the second time loses its own,
# with a warning; here that is an error.)
compile() { # FLAG OUT
    "$CLANG" -O3 -ffunction-sections -Xclang -mlink-builtin-bitcode -Xclang "$HOT" \
        -Wno-override-module -Werror=backend-plugin "$1" -c "$TMP/nurlc.ll" -o "$2"
}

echo "Compiling nurlc with counters"
compile -fprofile-generate "$TMP/counting.o"
"$CLANG" -fprofile-generate "${LINK[@]}" "$TMP/counting.o" "$TMP/runtime.o" "${LIBS[@]}" -o "$TMP/counting$EXE"

# Itself, whose IR is known, and two programs as nurl.sh has them compiled.
echo "Counting"
export LLVM_PROFILE_FILE="$TMP/%p.profraw"
"$TMP/counting$EXE" "$SRC" | cmp - build/nurlc_self2.ll
for p in examples/http_basic.nu bench/additional/lib.nu; do
    "$TMP/counting$EXE" --whole-program "$p" > /dev/null
done
"$PROFDATA" merge -o "$TMP/nurlc.profdata" "$TMP"/*.profraw

echo "Compiling nurlc by the counts"
if [[ "$OUT" != --install ]]; then
    compile "-fprofile-use=$TMP/nurlc.profdata" "$OUT"
    exit 0
fi
compile "-fprofile-use=$TMP/nurlc.profdata" "$TMP/nurlc.o"
"$CLANG" "${LINK[@]}" "$TMP/nurlc.o" "$TMP/runtime.o" "${LIBS[@]}" -o "$TMP/nurlc$EXE"
"$TMP/nurlc$EXE" "$SRC" | cmp - build/nurlc_self2.ll \
    || { echo "ERROR: the profiled nurlc does not compile nurlc.nu to the bytes of the fixed point" >&2; exit 1; }
cp "$TMP/nurlc$EXE" "build/nurlc$EXE.new"
chmod 755 "build/nurlc$EXE.new"
mv -f "build/nurlc$EXE.new" "build/nurlc$EXE"
echo "build/nurlc$EXE is the profiled one"
