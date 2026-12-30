#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/heap_rounds.sh — a loop that builds and drops buffers does
#  not buy their memory again each round (AGORA-2003).
#
#  glibc gives a large block back to the system when it is freed, and the
#  next round takes a fault for each 4 KiB of it. The runtime has it keep
#  what a round gave back (runtime_core.c, "glibc's heap, between the rounds
#  of a loop"). Asked for here with the page faults of a round once a few have
#  gone by: of Vecs that grow and go, and of such as are made to fit before,
#  whose size at the end says too little of what the next one asks for.
#  Only where the runtime does it: glibc, and no sanitizer.
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

[ -x "$ROOT/build/nurlc" ] || { echo "heap_rounds: build/nurlc not found — run ./build.sh" >&2; exit 2; }
if [ "$(uname -s)" != Linux ] || ! getconf GNU_LIBC_VERSION >/dev/null 2>&1 || [ ! -r /proc/self/stat ]; then
    echo "heap_rounds: skipped — no glibc here"; exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0

cat > "$WORK/h.nu" <<'NU'
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`

// The page faults the process has taken: the tenth field of /proc/self/stat.
@ faults → i {
    : String text ( opt_or_empty ( read_file `/proc/self/stat` ) )
    : ( Vec String ) f ( string_split text ` ` )
    ^ ( nurl_str_to_int ( string_data ( vec_at [String] f 9 ) ) )
}

@ opt_or_empty !String IoErr r → String { ^ ?? r { T x → x F _ → ( string_new ) } }

@ round i columns i n b fit → i {
    : ( Vec ( Vec i ) ) all ( vec_new [( Vec i )] )
    : ~ i c 0
    ~ < c columns {
        : ( Vec i ) v ( vec_new [i] )
        : ~ i k 0
        ~ < k n { ( vec_push [i] v + k c ) = k + k 1 }
        ? fit { ( vec_shrink_to_fit [i] v ) } {}
        ( vec_push [( Vec i )] all v )
        = c + c 1
    }
    ^ ( vec_at [i] ( vec_at [( Vec i )] all - columns 1 ) - n 1 )
}

@ main → i {
    : i n ( nurl_str_to_int ( nurl_argv 1 ) )
    : b fit != 0 ( nurl_str_eq ( nurl_argv 2 ) `fit` )
    : ~ i sum 0
    : ~ i r 0
    ~ < r 5 { = sum + sum ( round 8 n fit ) = r + r 1 }
    : i before ( faults )
    ~ < r 15 { = sum + sum ( round 8 n fit ) = r + r 1 }
    ( nurl_println_int / - ( faults ) before 10 )
    ^ ? > sum 0 0 1
}
NU
(cd "$ROOT" && ./nurl.sh "$WORK/h.nu" "$WORK/h") > "$WORK/build.log" 2>&1 \
    || { echo "heap_rounds: the build failed:"; cat "$WORK/build.log"; exit 1; }

# eight columns of n numbers: `pages` of them, and a tenth is what a round may take
for how in go fit; do
    for n in 4000 40000 300000; do
        pages=$((8 * n * 8 / 4096))
        got=$("$WORK/h" "$n" "$how") || { echo "  $how $n: the program failed"; fails=$((fails + 1)); continue; }
        if [ "$got" -le $((pages / 10 + 8)) ]; then printf '  %-3s %7d numbers: %5d faults a round, %5d pages   ok\n' "$how" "$n" "$got" "$pages"
        else printf '  %-3s %7d numbers: %5d faults a round, %5d pages   FAIL\n' "$how" "$n" "$got" "$pages"; fails=$((fails + 1)); fi
    done
done

[ "$fails" -eq 0 ] && echo "heap_rounds: all checks passed" || { echo "heap_rounds: $fails check(s) failed"; exit 1; }
