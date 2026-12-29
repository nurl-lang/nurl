#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/runtime_baseline.sh OBJECT — does the x86-64 runtime in OBJECT run on
#  a processor without AVX?
#
#  stdlib/runtime.c built for the baseline has ymm and zmm registers only in
#  the functions that ask for them by a target attribute. Their names end in
#  `_v3`, and they are called after nurl_cpu_x86_v3() has said that the
#  processor has what they need. A runtime built for the processor of the
#  machine it was built on has such registers anywhere: it stops with an
#  illegal instruction on an older one.
#
#  Prints the functions at fault. Exit 0: none; 1: some; 2: OBJECT could not
#  be read; 3: no disassembler here (objdump or llvm-objdump).
# ============================================================
set -uo pipefail
[ $# = 1 ] || { echo "usage: tools/runtime_baseline.sh OBJECT" >&2; exit 2; }
DIS="$(command -v objdump || command -v llvm-objdump)" || { echo "runtime_baseline: no objdump / llvm-objdump"; exit 3; }
"$DIS" -d --no-show-raw-insn "$1" | awk '
    /^[0-9a-f]+ <.*>:$/ { fn = $2; gsub(/[<>:]/, "", fn); n++ }
    /%[yz]mm/ && fn !~ /_v3(\.|$)/ { wide[fn]++ }
    END {
        if (!n) { print "runtime_baseline: no function in the object"; exit 2 }
        for (f in wide) { print "runtime_baseline: " f " has " wide[f] " instruction(s) on ymm/zmm registers"; bad = 1 }
        exit bad
    }'
