#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/cuda_stubs_check.sh — every CUDA driver and NVRTC function a
#  package declares has a fallback stub.
#
#  nurl.sh links stdlib/cuda_stubs.o and stdlib/nvrtc_stubs.o in place of
#  -lcuda / -lnvrtc on a host without them, so a program using
#  packages/gpu still links and falls back to the CPU backend. A function
#  declared `& \`cuda\` @ cuX …` with no stub links on a CUDA host and
#  fails to link everywhere else (AGORA-1146: cuMemcpyPeer).
#
#  Usage: tools/cuda_stubs_check.sh   (after build.sh built the stubs)
#  Exit 0 iff every declared function has a stub.
# ============================================================
set -u -o pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2
miss=0
# (a Mach-O symbol carries C's leading underscore — macOS's nm lists cuInit
# as _cuInit — so it is stripped there, to compare with the C names)
upfx=""
[ "$(uname -s)" = Darwin ] && upfx="_"
# The symbol lister: binutils' nm, else LLVM's llvm-nm (same output). An
# image with only the pinned LLVM toolchain (nurlapi/Dockerfile,
# tools/install-llvm.sh) has llvm-nm and no binutils. $NM overrides.
NM="${NM:-$(command -v nm || command -v llvm-nm || true)}"
[ -n "$NM" ] || { echo "cuda_stubs_check: neither nm nor llvm-nm is on PATH" >&2; exit 2; }
for lib in cuda nvrtc; do
    obj="stdlib/${lib}_stubs.o"
    [ -f "$obj" ] || { echo "cuda_stubs_check: $obj not built — run ./build.sh" >&2; exit 2; }
    have="$("$NM" "$obj" | awk -v p="$upfx" '$2 == "T" { s = $3; if (p != "" && substr(s, 1, 1) == p) s = substr(s, 2); print s }')" || exit 2
    for f in $(grep -rhoE "^& \`$lib\` @ [A-Za-z0-9_]+" packages --include='*.nu' | awk '{print $4}' | sort -u); do
        if ! grep -qx "$f" <<< "$have"; then
            echo "cuda_stubs_check: $f is declared from \`$lib\` but stdlib/${lib}_stubs.c has no stub" >&2
            miss=1
        fi
    done
done
[ $miss -eq 0 ] && echo "cuda_stubs_check: every declared CUDA and NVRTC function has a stub"
exit $miss
