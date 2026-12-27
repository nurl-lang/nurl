#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  profile-nurlc.sh — what the compiler does most, for the one that is shipped.
#
#  Builds build/nurlc_self2.ll (./build.sh's) with counters, lets it compile
#  compiler/nurlc.nu and an example, and writes build/nurlc.profdata. A nurlc
#  linked with that profile and the runtime inlined runs a quarter fewer
#  instructions than one linked with neither (AGORA-1930).
#
#  The compiler with the counters must write nurlc_self2.ll again, so a profile
#  is of the compiler that is shipped, or there is none.
#
#  Usage:  profile-nurlc.sh [RUNTIME.o]     (LLVM bitcode; default stdlib/runtime.o)
#          profile-nurlc.sh --link          also links build/nurlc with it, natively
#  Env:    CLANG  (default clang); its own llvm-profdata reads the counters
# ============================================================
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
CLANG="${CLANG:-clang}"
LINK=0
[[ "${1:-}" == "--link" ]] && { LINK=1; shift; }
RT="${1:-stdlib/runtime.o}"
IR=build/nurlc_self2.ll
[[ -f "$IR" ]] || { echo "profile-nurlc: $IR missing — run ./build.sh first" >&2; exit 1; }
[[ -f "$RT" ]] || { echo "profile-nurlc: $RT missing" >&2; exit 1; }
PROFDATA="$("$CLANG" -print-prog-name=llvm-profdata)"
command -v "$PROFDATA" >/dev/null || { echo "profile-nurlc: no llvm-profdata beside $CLANG" >&2; exit 1; }
DL=""; [[ "$(uname -s)" == "Linux" ]] && DL="-ldl"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT
link() { "$CLANG" -O2 -flto=full -fuse-ld=lld -Wno-override-module "$@" "$IR" "$RT" -Wl,--as-needed -lm -lpthread $DL; }
# (its own source again, byte for byte: the fixed point of build.sh)
fixed_point() { NURL_STDLIB="$ROOT" "$1" compiler/nurlc.nu > "$TMP/out.ll" && cmp "$TMP/out.ll" "$IR"; }

echo "Profiling nurlc"
link -fprofile-generate -o "$TMP/nurlc"
export LLVM_PROFILE_FILE="$TMP/%p.profraw"
fixed_point "$TMP/nurlc" || { echo "profile-nurlc: the compiler with counters does not write $IR" >&2; exit 1; }
NURL_STDLIB="$ROOT" "$TMP/nurlc" examples/http_basic.nu > /dev/null
"$PROFDATA" merge -o "$TMP/nurlc.profdata" "$TMP"/*.profraw
mv "$TMP/nurlc.profdata" build/nurlc.profdata

if (( LINK == 1 )); then
    echo "Linking nurlc with its profile"
    link -fprofile-use=build/nurlc.profdata -o "$TMP/shipped"
    fixed_point "$TMP/shipped" || { echo "profile-nurlc: the compiler linked with the profile does not write $IR" >&2; exit 1; }
    cp "$TMP/shipped" build/.nurlc.shipped && mv -f build/.nurlc.shipped build/nurlc
fi
