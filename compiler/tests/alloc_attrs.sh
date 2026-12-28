#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/alloc_attrs.sh — what a module tells LLVM about the
#  runtime's allocator (emit_header in compiler/nurlc.nu; AGORA-1385).
#
#  A call LLVM makes while it links finds its function. With
#  "alloc-variant-zeroed" a block that is allocated and then cleared
#  becomes one nurl_zalloc. Where the clearing comes from another module,
#  the two meet only in the link's own optimisation, after the functions
#  nothing names have been left out of the runtime: nurl_zalloc has to be
#  there still, or a program that never called it does not link. The
#  control links the same modules with an allocator that tells the two
#  calls apart, so the case is known to reach the late one. (An LLVM before
#  21 does not know the attribute and never makes the call.)
#
#  LLVM (21 on) refuses a module where the function "alloc-variant-zeroed"
#  names does not say that it is of the allocator's family. A program's
#  declaration of nurl_zalloc says it, the runtime's definition cannot. So the
#  definition must never be brought into a program's module in the link (it is
#  noinline, which keeps it out), and the attribute is a declaration's alone: a
#  call that carries it keeps it where program and runtime are linked as one
#  module (wasm).
#
#  What is written to a block just before its release is written: a secret
#  is wiped, though nothing in the program reads the zeros. The case brings
#  a release of its own, which looks at what it is handed. LLVM drops the
#  wipe if it is told that nurl_free_nonnull is a release
#  (allockind("free")); the control tells it, and the release then sees the
#  secret.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
CLANG="${CLANG:-clang}"

[ -x "$NURLC" ] || { echo "alloc_attrs: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "alloc_attrs: FAIL — $1"; exit 1; }

printf '@ main → i { ^ 0 }\n' > "$WORK/empty.nu"
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/empty.nu") > "$WORK/empty.ll" 2> "$WORK/err" \
    || { cat "$WORK/err"; fail "an empty program does not compile"; }
grep -E '^declare .*@nurl_(alloc|free_nonnull)\(' "$WORK/empty.ll" > "$WORK/decls"
[ "$(wc -l < "$WORK/decls")" -eq 2 ] || { cat "$WORK/decls"; fail "expected the declarations of nurl_alloc and nurl_free_nonnull"; }

{ cat "$WORK/decls"; cat <<'IR'
declare void @wipe(i8*)
declare i32 @look(i8*)
define i32 @main() {
  %p = call i8* @nurl_alloc(i64 640)
  call void @wipe(i8* %p)
  %r = call i32 @look(i8* %p)
  call void @nurl_free_nonnull(i8* %p)
  ret i32 %r
}
IR
} > "$WORK/a.ll"
{ cat "$WORK/decls"; cat <<'IR'
declare void @fill(i8*)
declare i32 @sum(i8*)
declare void @wipe64(i8*)
declare i32 @left()
define internal i32 @use_secret() noinline {
  %p = call i8* @nurl_alloc(i64 64)
  call void @fill(i8* %p)
  %r = call i32 @sum(i8* %p)
  call void @wipe64(i8* %p)
  call void @nurl_free_nonnull(i8* %p)
  ret i32 %r
}
define i32 @main() {
  %a = call i32 @use_secret()
  %b = call i32 @use_secret()
  %s = add i32 %a, %b
  %ok = icmp eq i32 %s, 21120
  %n = call i32 @left()
  %x = select i1 %ok, i32 %n, i32 99
  ret i32 %x
}
IR
} > "$WORK/s.ll"
# The control: the same module, its release declared as one.
sed -E '/^declare .*@nurl_free_nonnull\(/s/.*/declare void @nurl_free_nonnull(i8* allocptr nocapture) allockind("free") "alloc-family"="nurl"/' "$WORK/s.ll" > "$WORK/sc.ll"
# The wipes are IR, like a NURL module's functions: clang's own functions name
# the target's CPU (always so on macOS), and LLVM inlines none of those into a
# function that does not.
cat > "$WORK/w.ll" <<'IR'
declare void @llvm.memset.p0i8.i64(i8*, i8, i64, i1)
define void @wipe(i8* %p) {
  call void @llvm.memset.p0i8.i64(i8* %p, i8 0, i64 640, i1 false)
  ret void
}
define void @wipe64(i8* %p) {
  call void @llvm.memset.p0i8.i64(i8* %p, i8 0, i64 64, i1 false)
  ret void
}
IR
cat > "$WORK/b.c" <<'C'
__attribute__((noinline)) int look(const char *p) {
    int s = 0;
    for (int i = 0; i < 640; i++) s |= p[i];
    return s != 0;
}
void fill(unsigned char *p) { __builtin_memset(p, 165, 64); }
int sum(const unsigned char *p) { int s = 0; for (int i = 0; i < 64; i++) s += p[i]; return s; }
C
# An allocator for the late call's control (-DLATE: a program that got its
# block from nurl_zalloc exits with 7) and for the wipe case, where left() is
# the number of a secret's bytes the releases so far were handed.
cat > "$WORK/c.c" <<'C'
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
void *nurl_alloc(long long n) { return memset(malloc((size_t)n), 1, (size_t)n); }
#ifdef LATE
void *nurl_zalloc(long long n) { (void)n; _exit(7); }
#else
void *nurl_zalloc(long long n) { return calloc(1, (size_t)n); }
#endif
static int seen;
void nurl_free_nonnull(void *p) {
    for (int i = 0; i < 64; i++) seen += ((unsigned char *)p)[i] == 165;
    free(p);
}
int left(void) { return seen; }
C

cc() { "$CLANG" -O2 -Wno-override-module "$@" 2> "$WORK/err"; }

cat > "$WORK/block.nu" <<'NU'
$ `stdlib/core/mem.nu`
unsafe @ last i n → i {
    : RawBlock b ( raw_block n )
    : *u p ( raw_block_ptr b )
    = . p - n 1 # u 7
    ^ # i . p - n 1
}
@ main → i { ^ - ( last 64 ) 7 }
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/block.nu") > "$WORK/block.ll" 2> "$WORK/err" \
    || { cat "$WORK/err"; fail "a program with a raw block does not compile"; }
grep -q '^define .*@nurl_block_alloc(' "$WORK/block.ll" || fail "the module does not define nurl_block_alloc"
grep -v '^declare ' "$WORK/block.ll" | grep -q 'alloc-variant-zeroed' \
    && fail "a call says \"alloc-variant-zeroed\""
read -r -a rtflags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)
cc "${rtflags[@]}" -S -emit-llvm -c "$ROOT/stdlib/runtime.c" -o "$WORK/rt.ll" \
    || { cat "$WORK/err"; fail "the runtime does not compile to IR"; }
group="$(sed -nE 's/^define .*@nurl_zalloc\(.* #([0-9]+).*/\1/p' "$WORK/rt.ll")"
grep -E "^attributes #${group:-none} = " "$WORK/rt.ll" | grep -qw noinline \
    || fail "nurl_zalloc may be inlined into a program, where it stands for a declaration LLVM reads"
major="$(echo __clang_major__ | "$CLANG" -E -P -x c - 2>/dev/null | tr -d '[:space:]')"
libs=(-lm -lpthread)
[ "$(uname -s)" = Linux ] && libs+=(-ldl)
if [ -f "$ROOT/stdlib/runtime.sqlite3" ]; then
    # With the library's search path, where pkg-config knows one, as build.sh
    # links it.
    read -r -a sqlite < <(pkg-config --libs sqlite3 2>/dev/null || echo -lsqlite3)
    libs+=("${sqlite[@]}")
fi
read -r -a flags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)

for lto in thin full; do
    cc -flto=$lto -c "$WORK/a.ll" -o "$WORK/a.o" && cc -flto=$lto -c "$WORK/b.c" -o "$WORK/b.o" \
        && cc -flto=$lto -c "$WORK/w.ll" -o "$WORK/w.o" \
        || { cat "$WORK/err"; fail "the modules do not compile (-flto=$lto)"; }
    cc -DLATE -c "$WORK/c.c" -o "$WORK/late.o" && cc -c "$WORK/c.c" -o "$WORK/c.o" \
        && cc -flto=$lto "$WORK/a.o" "$WORK/w.o" "$WORK/b.o" "$WORK/late.o" -o "$WORK/control" \
        || { cat "$WORK/err"; fail "the control does not link (-flto=$lto)"; }
    "$WORK/control"; got=$?
    if [ "${major:-0}" -ge 21 ]; then
        [ $got = 7 ] || fail "the control never reached nurl_zalloc (-flto=$lto, exit $got): the case no longer tests the late call"
    fi
    # A runtime of this compiler's own: stdlib/runtime.o may be bitcode of
    # another LLVM.
    cc -flto=$lto "${flags[@]}" -c "$ROOT/stdlib/runtime.c" -o "$WORK/rt.o" \
        || { cat "$WORK/err"; fail "the runtime does not compile (-flto=$lto)"; }
    cc -flto=$lto "$WORK/a.o" "$WORK/w.o" "$WORK/b.o" "$WORK/rt.o" -o "$WORK/prog" "${libs[@]}" \
        || { cat "$WORK/err"; fail "the program does not link (-flto=$lto)"; }
    "$WORK/prog" || fail "the block was not clear (-flto=$lto, exit $?)"
    for m in s sc; do
        cc -flto=$lto -c "$WORK/$m.ll" -o "$WORK/$m.o" && cc -flto=$lto "$WORK/$m.o" "$WORK/w.o" "$WORK/b.o" "$WORK/c.o" -o "$WORK/$m" \
            || { cat "$WORK/err"; fail "the wipe case does not build (-flto=$lto)"; }
    done
    "$WORK/s" || fail "a secret wiped just before its block is released is left in it (-flto=$lto, exit $?)"
    "$WORK/sc"; got=$?
    # (Under full LTO the drop does not come about: thin LTO is the control.)
    [ $lto = full ] || [ $got = 128 ] || fail "the control kept the wipe (-flto=$lto, exit $got): the case no longer tests it"
done
echo "alloc_attrs: ok (LLVM ${major:-?})"
