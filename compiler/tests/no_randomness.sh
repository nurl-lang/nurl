#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/no_randomness.sh — a Dict, a JSON object and a TOML document
#  with it, a zip archive and the TCP stack in a process that gets no randomness
#  from its operating system.
#
#  The chains of a Dict need the process's hash key (std/hash_keyed.nu). With
#  no randomness for one it has no chains and finds a key by comparing all;
#  with randomness that comes later it has them from its next rebuild on. So do
#  the names of a zip archive, from when it is opened, and the connections of a TCP
#  stack. The corpus programs of the list below print the same in every case:
#  with every draw failing, and with the first 1, 2, 3, 7 and 40 failing.
#
#  Linux with clang; elsewhere it says so and passes.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CLANG="${CLANG:-clang}"
NURLC="${NURLC:-$ROOT/build/nurlc}"

[ -x "$NURLC" ] || { echo "no_randomness: no nurlc — run ./build.sh" >&2; exit 2; }
if [ "$(uname -s)" != Linux ] || ! command -v "$CLANG" > /dev/null; then
    echo "no_randomness: skipped (needs Linux and clang)"; exit 0
fi

WORK="$(mktemp -d)" && [ -n "$WORK" ] || { echo "no_randomness: no temporary directory" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT
fails=0

cat > "$WORK/rand.c" <<'EOF'
#include <stdlib.h>
long long __real_nurl_rand_try(unsigned char *buf, long long n);
long long __real_nurl_rand_fill(unsigned char *buf, long long n);
static int trying;
static long long fails(void) { const char *f = getenv("RAND_FAILS"); return f ? atoll(f) : 0; }
long long __wrap_nurl_rand_try(unsigned char *buf, long long n) {
    static long long asked;
    if (fails() < 0 || asked < fails()) { asked++; return 0; }
    trying = 1;
    long long r = __real_nurl_rand_try(buf, n);
    trying = 0;
    return r;
}
/* A draw that must not fail ends a machine without a source: none of these
 * programs makes one. (Some linkers wrap the call in nurl_rand_try too.) */
long long __wrap_nurl_rand_fill(unsigned char *buf, long long n) {
    if (!trying && fails() != 0) abort();
    return __real_nurl_rand_fill(buf, n);
}
EOF
"$CLANG" -O1 -c "$WORK/rand.c" -o "$WORK/rand.o" || exit 1
libs=(-lm -lpthread -ldl)
printf 'int main(void){return 0;}\n' > "$WORK/probe.c"
for f in "sqlite3 -lsqlite3" "pq -lpq"; do
    read -r feature lib <<< "$f"
    [ -f "$ROOT/stdlib/runtime.$feature" ] && "$CLANG" "$WORK/probe.c" "$lib" -o "$WORK/probe" > /dev/null 2>&1 && libs+=("$lib")
done
read -r -a flags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)
cc() { "$CLANG" -O1 -Wno-override-module "$@" 2> "$WORK/err" || { echo "no_randomness: a program does not build"; head -5 "$WORK/err"; exit 1; }; }
cc "${flags[@]}" -c "$ROOT/stdlib/runtime.c" -o "$WORK/rt.o"

for t in dict_basic json_object_many_members toml_basic zip_find_many_entries net_many_connections; do
    NURL_STDLIB="$ROOT" "$NURLC" "$SCRIPT_DIR/$t.nu" > "$WORK/$t.ll" 2> "$WORK/err" || {
        echo "no_randomness: $t does not compile"; head -5 "$WORK/err"; exit 1
    }
    cc "$WORK/$t.ll" "$WORK/rand.o" "$WORK/rt.o" -Wl,--wrap=nurl_rand_fill,--wrap=nurl_rand_try -o "$WORK/$t" "${libs[@]}"
    RAND_FAILS=0 "$WORK/$t" > "$WORK/want" 2>&1 || { echo "  $t FAIL — with randomness"; fails=$((fails + 1)); continue; }
    for n in -1 1 2 3 7 40; do
        if ! RAND_FAILS=$n "$WORK/$t" > "$WORK/got" 2>&1 || ! cmp -s "$WORK/want" "$WORK/got"; then
            echo "  $t FAIL — draws that fail: $n"
            diff "$WORK/want" "$WORK/got" | head -5
            fails=$((fails + 1))
        fi
    done
done

if [ "$fails" -ne 0 ]; then echo "no_randomness: $fails FAILED"; exit 1; fi
echo "no_randomness: OK"
