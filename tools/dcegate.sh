#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/dcegate.sh — dead-function elimination gate.
#
#  nurlc emits only the functions `main` can reach. The corpus already
#  proves the pass never drops something that IS reachable — 567 tests
#  compile, link and run, and a wrongly-dropped function is an undefined
#  symbol at link time, not a silent miscompile. What the corpus cannot
#  see is the other half of the contract: a pass that decided everything
#  was reachable would still be green everywhere while quietly costing
#  nothing but wall clock.
#
#  That has already happened once. An off-by-one in the block scanner
#  made a `define` that followed a closing brace with no blank line
#  invisible, its body counted as module scope, and every function it
#  called became a root — examples/static_server.nu went from 947
#  droppable functions to 0 with every test still passing. This gate is
#  what would have caught it.
#
#  Checks, on compiler/tests/dce_reachability.nu:
#    1. `dead_weight` — called by nothing — is absent with the pass on
#       and present with `--no-dce`, so the pass is demonstrably running.
#    2. The four indirect-reachability routes survive: the dyn method
#       thunks named only by a module-scope vtable, the `% Drop` impl
#       reached through auto-drop, the lifted closure, and the generic
#       monomorphisation.
#    3. Both IRs link, and the two binaries print the same thing — the
#       pass changes what is emitted, never what it means.
#    4. A library function nothing reaches is not compiled at all, a
#       type's drop and clone hooks among them. The pass would drop it
#       anyway, so the functions emitted cannot tell; the string constants
#       it made stay in the module and can: an empty `main` beside an
#       import has none that an empty `main` alone does not.
#    5. Programs that open plain connections hold no cipher: std/net.nu
#       reaches the TLS record layer through an object that a TLS connection
#       makes. A direct call of it there is back in every TCP client.
#
#  Usage:  tools/dcegate.sh [source.nu]
#  Exit:   0 = pass · 1 = gate failure · 2 = precondition unmet
# ============================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

NURLC="$ROOT/build/nurlc"
SRC="${1:-$ROOT/compiler/tests/dce_reachability.nu}"

[ -x "$NURLC" ] || { echo "dcegate: $NURLC missing — run ./build.sh first" >&2; exit 2; }
[ -f "$SRC" ]   || { echo "dcegate: source not found: $SRC" >&2; exit 2; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$NURLC"          "$SRC" > "$tmp/dce.ll"  || { echo "dcegate: nurlc failed" >&2; exit 1; }
"$NURLC" --no-dce "$SRC" > "$tmp/full.ll" || { echo "dcegate: nurlc --no-dce failed" >&2; exit 1; }

fail=0
note() { echo "dcegate: FAIL — $1" >&2; fail=1; }

# Count `define`s whose function name contains $1.
count() { grep -c "^define[^@]*@[^ (]*$1" "$2" 2>/dev/null || true; }

n_full=$(grep -c '^define' "$tmp/full.ll" || true)
n_dce=$(grep -c '^define' "$tmp/dce.ll" || true)

# 1. The pass is running at all.
[ "$(count dead_weight "$tmp/full.ll")" -ge 1 ] || note "dead_weight missing from --no-dce output (fixture drifted?)"
[ "$(count dead_weight "$tmp/dce.ll")"  -eq 0 ] || note "unreachable dead_weight survived the pass"
[ "$n_dce" -lt "$n_full" ] || note "the pass dropped nothing ($n_full functions in, $n_dce out)"

# 2. The indirect routes survive. Each is reachable only through a
#    reference the pass has to find for itself.
for route in "__dynm:dyn method thunk (named only by a module-scope vtable)" \
             "drop__Tracked:user % Drop impl (called from auto-drop)" \
             "__closure:lifted closure body" \
             "twice__:generic monomorphisation"; do
    sym=${route%%:*}; what=${route#*:}
    [ "$(count "$sym" "$tmp/dce.ll")" -ge 1 ] || note "dropped a live function: $what"
done

# 3. Same program, either way.
for v in dce full; do
    clang -O2 -flto -Wl,--as-needed "$tmp/$v.ll" "$ROOT/stdlib/runtime.o" \
        -lm -lpthread $( [ "$(uname -s)" = Linux ] && echo -ldl ) \
        -o "$tmp/$v.bin" 2>"$tmp/$v.link" \
        || { note "$v.ll did not link"; sed -n '1,10p' "$tmp/$v.link" >&2; }
done
if [ -x "$tmp/dce.bin" ] && [ -x "$tmp/full.bin" ]; then
    "$tmp/dce.bin"  > "$tmp/dce.out"  2>&1
    "$tmp/full.bin" > "$tmp/full.out" 2>&1
    cmp -s "$tmp/dce.out" "$tmp/full.out" || {
        note "the two binaries print different things"
        diff "$tmp/full.out" "$tmp/dce.out" >&2
    }
fi

# 4. What nothing reaches is not compiled.
printf '@ main → i { ^ 0 }\n' > "$tmp/alone.nu"
"$NURLC" "$tmp/alone.nu" > "$tmp/alone.ll" || { echo "dcegate: nurlc failed" >&2; exit 1; }
n_alone=$(grep -c '^@.*private' "$tmp/alone.ll" || true)
# (`simd` functions and `%` blocks are compiled where something reaches them, too:
#    std/hash_sha512 to std/mlkem hold some of the first, std/thread to
#    ext/http_server of the second.)
for lib in core/vec core/string std/hashmap std/set ext/regex std/encode std/hash_sha512 std/chacha20poly1305 std/mlkem std/thread std/channel std/tls std/net ext/http_server; do
    printf '$ `stdlib/%s.nu`\n@ main → i { ^ 0 }\n' "$lib" > "$tmp/beside.nu"
    "$NURLC" "$tmp/beside.nu" > "$tmp/beside.ll" || { echo "dcegate: nurlc failed beside $lib" >&2; exit 1; }
    n_beside=$(grep -c '^@.*private' "$tmp/beside.ll" || true)
    [ "$n_beside" -eq "$n_alone" ] || note "an empty main beside stdlib/$lib.nu compiled library functions it does not reach ($((n_beside - n_alone)) constants of theirs in the module)"
done

#    (A private name is its own file's where that file defines it: `__fail` here is
#    not the one of std/tls.nu, which reaches the record layer.)
printf '@ __fail → i { ^ 0 }\n@ main → i { ^ ( __fail ) }\n' > "$tmp/own.nu"
{ printf '$ `stdlib/std/tls.nu`\n'; cat "$tmp/own.nu"; } > "$tmp/own_beside.nu"
for prog in own own_beside; do
    "$NURLC" "$tmp/$prog.nu" > "$tmp/$prog.ll" || { echo "dcegate: nurlc failed on $prog.nu" >&2; exit 1; }
done
n_own=$(grep -c '^@.*private' "$tmp/own.ll" || true)
n_beside=$(grep -c '^@.*private' "$tmp/own_beside.ll" || true)
[ "$n_beside" -eq "$n_own" ] || note "a program's own private '__fail' reached the one in stdlib/std/tls.nu ($((n_beside - n_own)) constants of theirs in the module)"

# 5. A plain connection brings no TLS.
cat > "$tmp/plain_client.nu" <<'NU'
$ `stdlib/std/net.nu`
$ `stdlib/std/bytes.nu`
@ talk TcpConn c → !i NetErr {
    ( tcp_set_timeout c 100 )
    : i _w \ ( tcp_write_all c ( bytes_from_str `hello` ) )
    : ( Vec u ) got \ ( tcp_read_chunk c 100 )
    : ( Vec u ) buf ( vec_new [u] )
    : i n \ ( tcp_read_into c buf 100 )
    ( tcp_close_conn c )
    ^ @ !i NetErr { T + n ( vec_len [u] got ) }
}
@ main → i { ^ ?? ( tcp_connect `127.0.0.1` 1 ) { T c → ?? ( talk c ) { T n → n F _ → 1 } F _ → 1 } }
NU
cp "$ROOT/examples/async_http_server.nu" "$tmp/plain_server.nu"
for prog in plain_client plain_server; do
    "$NURLC" "$tmp/$prog.nu" > "$tmp/$prog.ll" || { note "$prog.nu did not compile"; continue; }
    held=$(grep '^define' "$tmp/$prog.ll" | grep -oE '@__nurl_fn\.[A-Za-z_0-9]*(aes|gcm|chacha|poly1305|x25519|p256|mlkem|mldsa|record1[23]|srv_hs)[A-Za-z_0-9]*' | sort -u)
    [ -z "$held" ] || note "$prog, which has no TLS, holds $(echo "$held" | wc -l) functions of it: $(echo "$held" | head -3 | tr '\n' ' ')"
done

if [ "$fail" -ne 0 ]; then exit 1; fi
echo "dcegate: OK — $n_full functions emitted, $n_dce reachable from main; both builds behave identically"
