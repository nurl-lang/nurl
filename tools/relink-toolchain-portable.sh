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
#  We deliberately DON'T use `-flto` here: monolithic/thin LTO of nurlc's
#  large module fails on the arm64 release runner (silent exit after the
#  frontend). nurlc comes as an object that clang optimised by a profile, with
#  the runtime's short functions in it (profile-nurlc.sh); what is linked must
#  compile nurlc.nu to the bytes of the fixed point. The others are compiled by
#  zig, and runtime.c for all of them, at the old target. To stay lean without LTO's dead-code
#  elimination, nurlpkg's runtime is built with ONLY the zlib/zstd back-ends
#  it actually uses (not curl/openssl/sqlite/pq), and nurlc's with none —
#  so each links against just what it needs. Floor lands ~glibc 2.25
#  (getrandom), which still covers the Pi (2.31) and beyond.
#
#  Usage:  relink-toolchain-portable.sh <x86_64|aarch64> [glibc_version]
#  Env:    NURL_BUNDLE_ZIG  dir containing the `zig` binary (default vendor/zig)
#          CLANG            the clang that compiles nurlc (default clang)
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

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# nurlc is libc-only: recompile runtime.c with no back-end defines, link
# without LTO straight to the old floor. (The object names no version of a libc
# symbol: zig binds each to the old one, or fails to link.)
"$ROOT/tools/profile-nurlc.sh" "$TMP/nurlc.o"
echo "Relinking nurlc → $TARGET"
"$ZIG" cc -O2 -ffunction-sections -fdata-sections -target "$TARGET" -c "$ROOT/stdlib/runtime.c" -o "$TMP/rt-nurlc.o"
"$ZIG" cc -target "$TARGET" -Wl,--as-needed -Wl,--gc-sections \
    "$TMP/nurlc.o" "$TMP/rt-nurlc.o" -lm -lpthread \
    -o "$TMP/nurlc"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$TMP/nurlc" compiler/nurlc.nu) | cmp - "$ROOT/build/nurlc_self2.ll" \
    || { echo "ERROR: the relinked nurlc does not compile nurlc.nu to the bytes of the fixed point" >&2; exit 1; }
install -m755 "$TMP/nurlc" "$ROOT/build/nurlc"

# nurlpkg uses zlib + zstd (gzip/zstd of package tarballs) and nothing else
# native. Build its runtime with ONLY those back-ends so the link stays lean
# (no curl/openssl/sqlite/pq) without needing LTO's DCE. zig ignores system
# libc headers by default; `-idirafter` only supplies the missing zlib.h /
# zstd.h, without overriding zig's own target libc headers. zlib + zstd are
# linked statically (full path — zig doesn't search system lib dirs in target
# mode); their symbols are ancient, so they don't raise the floor.
# (-Wno-override-module: the IR names the build host's triple, and another is
# what the relink is for)
echo "Relinking nurlpkg → $TARGET"
"$ZIG" cc -O2 -target "$TARGET" -DNURL_HAVE_ZLIB -DNURL_HAVE_ZSTD \
    -idirafter /usr/include -idirafter "/usr/include/$MULTIARCH" \
    -c "$ROOT/stdlib/runtime.c" -o "$TMP/rt-nurlpkg.o"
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
"$ZIG" cc -O2 -target "$TARGET" -Wno-override-module -Wl,--as-needed \
    "$ROOT/build/nurlpkg.ll" "$TMP/rt-nurlpkg.o" -lm -lpthread "${ZA[@]}" \
    -o "$ROOT/build/nurlpkg"

# nurlfmt is libc-only like nurlc (a source formatter, no FFI back-ends).
# Best-effort: build.sh builds it best-effort, so it may be absent — only
# relink it when its IR is present, otherwise install-toolchain.sh ships
# whatever build/nurlfmt exists (or nothing). Without this, a nurlfmt shipped
# in the release tarball would carry the CI runner's high glibc floor and fail
# on the same old distros the relink exists to support.
HAVE_NURLFMT=0
if [[ -f "$ROOT/build/nurlfmt.ll" ]]; then
    echo "Relinking nurlfmt → $TARGET"
    "$ZIG" cc -O2 -target "$TARGET" -c "$ROOT/stdlib/runtime.c" -o "$TMP/rt-nurlfmt.o"
    "$ZIG" cc -O2 -target "$TARGET" -Wno-override-module -Wl,--as-needed \
        "$ROOT/build/nurlfmt.ll" "$TMP/rt-nurlfmt.o" -lm -lpthread \
        -o "$ROOT/build/nurlfmt"
    HAVE_NURLFMT=1
else
    echo "Note: build/nurlfmt.ll absent — not relinking nurlfmt."
fi

# nurl-cert is libc-only too: it starts nurlc and Lean as processes and hashes
# files, in NURL. Built separately (tools/nurl-cert/build.sh), so relinked only
# when its IR is there.
HAVE_NURL_CERT=0
if [[ -f "$ROOT/build/nurl-cert.ll" ]]; then
    echo "Relinking nurl-cert → $TARGET"
    "$ZIG" cc -O2 -target "$TARGET" -Wno-override-module -Wl,--as-needed \
        "$ROOT/build/nurl-cert.ll" "$TMP/rt-nurlc.o" -lm -lpthread \
        -o "$ROOT/build/nurl-cert"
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
