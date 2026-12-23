#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/copy_hook_on_demand.sh — a library handle's copy hook
#  (`X_clone`, `X_share`) is compiled only for a program that copies one
#  (AGORA-1459).
#
#  An enum declared with a handle in a payload needs the handle's drop.
#  The copy, and every function it calls, is compiled where a value is
#  copied, and nowhere else. What is compiled is read off the compiler's
#  own trace (NURL_LAZY_TRACE), which names a library function when it
#  compiles one the reference graph did not find: a hook's callees.
#
#  POSITIVE half: a program that does copy one still gets the hook, and
#  the module defines it. (That the enum's copy is what the hook makes is
#  enum_payload_copied_by_its_hook.nu.)
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
case "$NURLC" in /*) ;; *) NURLC="$PWD/$NURLC" ;; esac

[ -x "$NURLC" ] || { echo "copy_hook_on_demand: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-58s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

# (`deps/`: library code, which compiles on demand)
mkdir -p "$WORK/deps/tally/src"
cat > "$WORK/deps/tally/src/tally.nu" <<'EOF'
$ `stdlib/core/vec.nu`

// Tally[T]: a list whose copy marks itself with one more element.
: Tally [T] { ( Vec T ) items }

@ tally_new [T] → ( Tally T ) { ^ @ ( Tally T ) { ( vec_new [T] ) } }

@ tally_len [T] ( Tally T ) t → i { ^ ( vec_len [T] . t items ) }

@ tally_dropped i n → v { ? < n 0 { ( nurl_print `never\n` ) } {} }

@ tally_copied i n → i { ^ + n 1 }

@ Tally_drop [T] sink ( Tally T ) t → v { ( tally_dropped ( vec_len [T] . t items ) ) }

@ Tally_clone [T] ( Tally T ) t → ( Tally T ) {
    : ( Vec T ) v ( vec_new [T] )
    : ~ i k ( tally_copied ( vec_len [T] . t items ) )
    ~ > k 0 {
        ( vec_push [T] v # T 0 )
        = k - k 1
    }
    ^ @ ( Tally T ) { v }
}
EOF
cat > "$WORK/unused.nu" <<'EOF'
$ `deps/tally/src/tally.nu`

: | Val { Num i List ( Tally i ) }

@ main → i { ^ 0 }
EOF
cat > "$WORK/copies.nu" <<'EOF'
$ `deps/tally/src/tally.nu`

: | Val { Num i List ( Tally i ) }

@ main → i {
    : Val a @ Val { List ( tally_new [i] ) }
    : Val b ( mem_dup a )
    ?? b { List t → { ^ - ( tally_len [i] t ) 1 } Num _ → { ^ 9 } }
}
EOF

trace() {
    (cd "$WORK" && NURL_STDLIB="$ROOT" NURL_LAZY_TRACE=1 "$NURLC" "$1.nu") > "$WORK/$1.ll" 2> "$WORK/$1.err" \
        || { echo "copy_hook_on_demand: compiling $1.nu failed:"; cat "$WORK/$1.err"; exit 1; }
}
compiled() { grep -q "compiled late.*: $2\$" "$WORK/$1.err"; }

trace unused
if compiled unused tally_dropped; then note "never made: the drop hook is there" "ok"
else bad "never made: the drop hook is there" "$(cat "$WORK/unused.err")"; fi
if compiled unused tally_copied; then bad "never copied: no copy hook" "tally_copied was compiled"
else note "never copied: no copy hook" "ok"; fi

trace copies
if compiled copies tally_copied || grep -q '^define .*tally_copied' "$WORK/copies.ll"; then note "copied: the copy hook is there" "ok"
else bad "copied: the copy hook is there" "tally_copied was not compiled"; fi
if grep -q '^define .*Tally_clone__i64' "$WORK/copies.ll"; then note "copied: the module defines it" "ok"
else bad "copied: the module defines it" "no Tally_clone__i64"; fi

if [ "$fails" -eq 0 ]; then echo "copy_hook_on_demand: OK"; exit 0; fi
echo "copy_hook_on_demand: $fails check(s) failed"
exit 1
