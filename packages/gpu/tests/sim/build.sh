#!/usr/bin/env bash
# tests/sim/build.sh <dir> — build the stand-in for the CUDA driver
# (cuda_sim.cc) into <dir> and print the settings a build and a run take it
# from:   eval "$(tests/sim/build.sh "$WORK")"; $NURL prog.nu "$WORK/prog"; "$WORK/prog"
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
out="$(cd "$1" && pwd)"
# (the build driver splits $NURL_EXTRA_OBJS at blanks)
case "$out" in *[[:space:]]*) echo "tests/sim/build.sh: a directory without blanks, please: $out" >&2; echo "exit 1"; exit 1 ;; esac
# the CPU backend's kernel header: the texts of these functions of src/cpu.nu
awk '
    BEGIN { n = 0 }
    /^@ (cpu_detmath|__cpu_detmath_cxx|__cpu_header) → s \{/ { in_fn = 1; next }
    in_fn && !in_text { if (match($0, /\^ `/)) { in_text = 1; $0 = substr($0, RSTART + RLENGTH) } else next }
    in_text { p = index($0, "`"); if (p) { t[n] = t[n] substr($0, 1, p - 1) "\n"; in_text = 0; in_fn = 0; n++ } else t[n] = t[n] $0 "\n" }
    END { printf "%s%s%s", t[2], t[0], t[1] }
' "$here/../../src/cpu.nu" > "$out/cuda_sim.h"
c++ -std=c++17 -O1 -g -fPIC -c -o "$out/cuda_sim.o" "$here/cuda_sim.cc"
echo "export NURL_EXTRA_OBJS='$out/cuda_sim.o -Wl,-z,muldefs -lstdc++ -ldl'"
echo "export NURL_GPU_STUBS=1"
echo "export CUDA_SIM_HEADER='$out/cuda_sim.h'"
echo "export NURL_GPU_CACHE=off"
