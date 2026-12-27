#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  relink-toolchain-portable.sh — relink the shipped nurlc + nurlpkg
#  against an OLD glibc baseline using the bundled zig.
#
#  The release binaries are built on a modern CI runner (e.g. glibc 2.39),
#  so they reference recent versioned symbols (notably GLIBC_2.34, where
#  pthread folded into libc) and refuse to start on an older distro — e.g.
#  Raspberry Pi OS bullseye (glibc 2.31):
#      libc.so.6: version `GLIBC_2.34' not found (required by .../nurlpkg)
#  glibc is backward- but not forward-compatible, so the fix is to build
#  against a LOW glibc floor. zig ships versioned glibc stubs, so we can
#  build on the modern runner yet target an old floor — no old container,
#  no old clang.
#
#  clang makes each program and its runtime one native object, the runtime
#  inlined and everything but `main` internal, and zig only links that object
#  to the old glibc. zig's own `-flto` of nurlc's large module fails on the
#  arm64 release runner (silent exit after the frontend), and without LTO the
#  shipped nurlc ran a quarter more instructions than it does now, with its
#  profile (tools/profile-nurlc.sh, AGORA-1930). The runtime is compiled
#  against zig's headers for the target, so it asks for no newer symbol.
#  nurlpkg's runtime is built with ONLY the zlib/zstd back-ends
#  it actually uses (not curl/openssl/sqlite/pq), and nurlc's with none —
#  so each links against just what it needs. Floor lands ~glibc 2.25
#  (getrandom), which still covers the Pi (2.31) and beyond.
#
#  Usage:  relink-toolchain-portable.sh <x86_64|aarch64> [glibc_version]
#  Env:    NURL_BUNDLE_ZIG  dir containing the `zig` binary (default vendor/zig)
#          CLANG            the clang that built build/*.ll's toolchain (default clang)
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCH="${1:?usage: relink-toolchain-portable.sh <x86_64|aarch64> [glibc_version]}"
GLIBC_VER="${2:-2.28}"   # >= 2.25 (runtime uses getrandom); 2.28 covers Pi/ODROID with margin
TARGET="${ARCH}-linux-gnu.${GLIBC_VER}"
MULTIARCH="${ARCH}-linux-gnu"

ZIG="${NURL_BUNDLE_ZIG:-$ROOT/vendor/zig}/zig"
[[ -x "$ZIG" ]] || { echo "ERROR: zig not found at $ZIG (set NURL_BUNDLE_ZIG)" >&2; exit 1; }
[[ -f "$ROOT/build/nurlc_self2.ll" ]] || { echo "ERROR: build/nurlc_self2.ll missing — run ./build.sh first" >&2; exit 1; }
[[ -f "$ROOT/build/nurlpkg.ll" ]]     || { echo "ERROR: build/nurlpkg.ll missing — run ./tools/nurlpkg/build.sh first" >&2; exit 1; }
[[ -f "$ROOT/stdlib/runtime.c" ]]     || { echo "ERROR: stdlib/runtime.c missing" >&2; exit 1; }

CLANG="${CLANG:-clang}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# zig's libc headers for the target: what `zig cc` itself searches, but for its
# clang's builtin headers, for which this clang has its own.
INCLUDES=(-nostdinc -isystem "$("$CLANG" -print-resource-dir)/include")
while IFS= read -r d; do
    [[ -f "$d/stddef.h" && -f "$d/stdarg.h" ]] || INCLUDES+=(-isystem "$d")
done < <("$ZIG" cc -target "$TARGET" -E -v -x c /dev/null -o /dev/null 2>&1 \
    | sed -n '/^#include <...> search starts here/,/^End of search list/s/^ //p')
(( ${#INCLUDES[@]} > 3 )) || { echo "ERROR: $ZIG cc names no libc headers for $TARGET" >&2; exit 1; }
CC=("$CLANG" -O2 -flto=full -target "${ARCH}-linux-gnu")

# runtime OUT.o [FLAG...]: the runtime as bitcode
runtime() {
    local out="$1"; shift
    "${CC[@]}" "${INCLUDES[@]}" "-D__GLIBC_MINOR__=${GLIBC_VER#*.}" "$@" \
        -c "$ROOT/stdlib/runtime.c" -o "$out"
}
# relink NAME PROGRAM.ll RUNTIME.o [FLAG or library...]: build/NAME. The link by
# clang is for its LTO object; the program it writes is this machine's.
relink() {
    local name="$1" ir="$2" rt="$3"; shift 3
    local libs=() flags=() a
    for a in "$@"; do case "$a" in -*) flags+=("$a") ;; *) libs+=("$a") ;; esac; done
    echo "Relinking $name → $TARGET"
    "${CC[@]}" -fuse-ld=lld -Wno-override-module ${flags[@]+"${flags[@]}"} "$ir" "$rt" \
        ${libs[@]+"${libs[@]}"} -lm -lpthread -ldl -Wl,--lto-obj-path="$TMP/$name.o" -o "$TMP/$name.here"
    "$ZIG" cc -O2 -target "$TARGET" -Wl,--as-needed "$TMP/$name.o" \
        ${libs[@]+"${libs[@]}"} -lm -lpthread -o "$TMP/$name"
}
install_built() { cp "$TMP/$1" "$ROOT/build/.$1.relinked" && mv -f "$ROOT/build/.$1.relinked" "$ROOT/build/$1"; }

# nurlc is libc-only: no back-end defines. What it is shipped with is its own
# profile, and it must compile its source to the IR it was linked from.
runtime "$TMP/rt-nurlc.o"
CLANG="$CLANG" "$ROOT/tools/profile-nurlc.sh" "$TMP/rt-nurlc.o"
relink nurlc "$ROOT/build/nurlc_self2.ll" "$TMP/rt-nurlc.o" "-fprofile-use=$ROOT/build/nurlc.profdata"
( cd "$ROOT" && NURL_STDLIB="$ROOT" "$TMP/nurlc" compiler/nurlc.nu ) > "$TMP/nurlc.ll"
cmp "$TMP/nurlc.ll" "$ROOT/build/nurlc_self2.ll" \
    || { echo "ERROR: the relinked nurlc does not write build/nurlc_self2.ll" >&2; exit 1; }
install_built nurlc

# nurlpkg uses zlib + zstd (gzip/zstd of package tarballs) and nothing else
# native. Build its runtime with ONLY those back-ends so the link stays lean
# (no curl/openssl/sqlite/pq) without needing LTO's DCE. zig ignores system
# libc headers by default; `-idirafter` only supplies the missing zlib.h /
# zstd.h, without overriding zig's own target libc headers. zlib + zstd are
# linked statically (full path — zig doesn't search system lib dirs in target
# mode); their symbols are ancient, so they don't raise the floor.
runtime "$TMP/rt-nurlpkg.o" -DNURL_HAVE_ZLIB -DNURL_HAVE_ZSTD \
    -idirafter /usr/include -idirafter "/usr/include/$MULTIARCH"
# Search only directories that exist: on arm64 there is no /usr/lib64, and
# `find` over a missing dir exits non-zero — which under `set -o pipefail`
# + `set -e` would kill this script *silently* (the bug that made every
# arm64 attempt die here). `|| true` is a second guard.
ZA=()
search_dirs=()
for d in /usr/lib /usr/lib64 /lib /lib64; do [[ -d "$d" ]] && search_dirs+=("$d"); done
for n in libz.a libzstd.a; do
    p="$(find "${search_dirs[@]}" -name "$n" 2>/dev/null | head -1 || true)"
    [[ -n "$p" ]] && ZA+=("$p")
done
relink nurlpkg "$ROOT/build/nurlpkg.ll" "$TMP/rt-nurlpkg.o" ${ZA[@]+"${ZA[@]}"}
install_built nurlpkg

# nurlfmt is libc-only like nurlc (a source formatter, no FFI back-ends).
# Best-effort: build.sh builds it best-effort, so it may be absent — only
# relink it when its IR is present, otherwise install-toolchain.sh ships
# whatever build/nurlfmt exists (or nothing). Without this, a nurlfmt shipped
# in the release tarball would carry the CI runner's high glibc floor and fail
# on the same old distros the relink exists to support.
HAVE_NURLFMT=0
if [[ -f "$ROOT/build/nurlfmt.ll" ]]; then
    relink nurlfmt "$ROOT/build/nurlfmt.ll" "$TMP/rt-nurlc.o"
    install_built nurlfmt
    HAVE_NURLFMT=1
else
    echo "Note: build/nurlfmt.ll absent — not relinking nurlfmt."
fi

# nurl-cert is libc-only too: it starts nurlc and Lean as processes and hashes
# files, in NURL. Built separately (tools/nurl-cert/build.sh), so relinked only
# when its IR is there.
HAVE_NURL_CERT=0
if [[ -f "$ROOT/build/nurl-cert.ll" ]]; then
    relink nurl-cert "$ROOT/build/nurl-cert.ll" "$TMP/rt-nurlc.o"
    install_built nurl-cert
    HAVE_NURL_CERT=1
else
    echo "Note: build/nurl-cert.ll absent — not relinking nurl-cert."
fi

# Report the resulting glibc floor (highest versioned symbol referenced).
echo "Resulting glibc floors:"
RELINKED="nurlc nurlpkg"
[[ "$HAVE_NURLFMT" == "1" ]] && RELINKED="$RELINKED nurlfmt"
[[ "$HAVE_NURL_CERT" == "1" ]] && RELINKED="$RELINKED nurl-cert"
for b in $RELINKED; do
    v="$(readelf -V "$ROOT/build/$b" 2>/dev/null | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -V | tail -1)"
    echo "  $b: ${v:-none}"
done
echo "Done."
