#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/engine_state_scaling.sh — the ownership engine's work on
#  its states grows linearly with a function's size, not with its square.
#
#  Three generated functions, each at n and 4n:
#    ifs    n variables, each followed by an `if` that may change another;
#    loops  the same with a `~` loop;
#    match  an n-variant enum, matched by one function whose n arms each
#           bind their payload and return.
#  A state's variables are a persistent tree (st_*): a branch copies no
#  word per variable, a join walks only what the two paths changed, and a
#  way out passes the variables that hold nothing a node at a time. The
#  engine counts the state words it copies, compares and walks past
#  (NURL_ENGOPS=1 prints the count on stderr): a count, not a clock, so
#  the gate does not depend on the machine. At 4n a linear engine does
#  about 4x the work; a word per variable at each branch or way out is 16x.
#
#  Exit 0 iff every shape stays under 6x.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"

[ -x "$NURLC" ] || { echo "engine_state_scaling: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-58s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

# gen KIND N: the shape's source on stdout.
gen() {
    local kind=$1 n=$2 k
    case "$kind" in
        ifs|loops)
            echo '@ f i a → i {'
            echo '    : ~ i t 0'
            for ((k = 0; k < n; k++)); do
                echo "    : ~ i j$k a"
                if [ "$kind" = ifs ]; then
                    echo "    ? < j$k 3 { = t + t j$k } {}"
                else
                    echo "    ~ < j$k 3 { = t + t j$k = j$k + j$k 1 }"
                fi
            done
            echo '    ^ t'
            echo '}'
            echo '@ main → i { ^ ( f 1 ) }'
            ;;
        match)
            printf ': | E {'
            for ((k = 0; k < n; k++)); do printf ' V%d i' "$k"; done
            echo ' }'
            printf '@ ev E e → i { ?? e {'
            for ((k = 0; k < n; k++)); do printf ' V%d x → { ^ + x %d }' "$k" "$k"; done
            echo ' } }'
            echo '@ main → i { ^ ( ev @ E { V0 1 } ) }'
            ;;
    esac
}

# ops KIND N: the engine's state words for the shape at N.
ops() {
    gen "$1" "$2" > "$WORK/$1_$2.nu"
    (cd "$ROOT" && NURL_STDLIB="$ROOT" NURL_ENGOPS=1 "$NURLC" "$WORK/$1_$2.nu") > /dev/null 2> "$WORK/$1_$2.err" || {
        echo "compile failed:" >&2; head -5 "$WORK/$1_$2.err" >&2; echo -1; return
    }
    sed -nE 's/^engops: state words ([0-9]+)$/\1/p' "$WORK/$1_$2.err" | tail -1
}

# (n and 4n both need a tree of two levels - 64 < n, 4n's variables under
# 64² - so the ratio is the work's, not a level more)
N=400
for kind in ifs loops match; do
    a=$(ops "$kind" "$N")
    b=$(ops "$kind" $((4 * N)))
    if [ -z "$a" ] || [ -z "$b" ] || [ "$a" -le 0 ] || [ "$b" -le 0 ]; then
        bad "$kind: n=$N and 4n" "no count (a=$a b=$b)"
        continue
    fi
    # ratio × 100, integer
    r=$(( b * 100 / a ))
    if [ "$r" -lt 600 ]; then
        note "$kind: state words at 4n / at n" "ok ($a → $b, ×$((r / 100)).$(printf '%02d' $((r % 100))))"
    else
        bad "$kind: state words at 4n / at n" "×$((r / 100)).$(printf '%02d' $((r % 100))) ($a → $b): superlinear"
    fi
done

if [ "$fails" -ne 0 ]; then
    echo "engine_state_scaling: $fails shape(s) scale superlinearly"
    exit 1
fi
echo "engine_state_scaling: all shapes linear"
