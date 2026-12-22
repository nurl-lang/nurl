#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/lib_root.sh — a package's own stdlib/ is not the
#  library (AGORA-1050).
#
#  The library is `stdlib/` under one selected root: $NURL_STDLIB, else
#  the working directory. nurlc used to try the working directory first
#  and trust it too. A package that shipped a `stdlib/` of its own, built
#  from its root as every build is, then replaced library functions for
#  itself and its dependencies. With a `stdlib/core/vec.nu` there, its
#  files also used raw memory unchecked and unlisted by --unsafe-report.
#
#  The package here has such a directory. Its files are poison (a syntax
#  error) where the library's would be read, and raw memory without
#  `unsafe` where it would be trusted. Every compile runs from the
#  package's root with $NURL_STDLIB naming the checkout.
#
#  Runs on Linux and on Windows (Git Bash, build\nurlc.exe).
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
WIN=0
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WIN=1 ;; esac
if [ -z "${NURLC:-}" ]; then
    NURLC="$ROOT/build/nurlc"
    [ "$WIN" = 1 ] && NURLC="$ROOT/build/nurlc.exe"
fi
[ -x "$NURLC" ] || { echo "lib_root: $NURLC not found — run ./build.sh" >&2; exit 2; }
# Absolute before any cd: a relative override (NURLC=build/nurlc) names the
# checkout's compiler, not a path inside the package.
NURLC="$(cd "$(dirname "$NURLC")" && pwd)/$(basename "$NURLC")"
# A native Windows nurlc reads its environment as Windows paths.
LIB="$ROOT"
[ "$WIN" = 1 ] && LIB="$(cygpath -m "$ROOT")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-64s %s\n' "$1" "$2"; }
ok() { note "$1" "ok"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

P="$WORK/pkg"
mkdir -p "$P/src" "$P/stdlib/core"
POISON='POISON-FROM-THE-PACKAGE ( ( ('
for f in core/vec.nu core/string.nu core/missing.nu; do
    printf '%s\n' "$POISON" > "$P/stdlib/$f"
done
# Raw memory without `unsafe`: program code may not do this.
printf '@ peek → i {\n    : *u p # *u 0\n    ^ # i . p 0\n}\n' > "$P/stdlib/raw.nu"
# Raw memory an `unsafe` function vouches for: --unsafe-report lists it.
printf 'unsafe @ seven → i {\n    : *u p # *u 0\n    ^ 7\n}\n' > "$P/stdlib/safe.nu"
# A stdlib/ beside the importer is no library either.
mkdir -p "$P/src/stdlib/core"
printf '%s\n' "$POISON" > "$P/src/stdlib/core/string.nu"
# The FFI sentinel nurlc checks before it accepts a foreign library.
: > "$P/stdlib/runtime.fakelib"

# nc <out> <args…>: nurlc from the package's root against the checkout's library.
nc() {
    local out="$1"; shift
    (cd "$P" && NURL_STDLIB="$LIB" "$NURLC" "$@") > "$WORK/$out.ll" 2> "$WORK/$out.err"
}
poisoned() { grep -q 'POISON-FROM-THE-PACKAGE' "$WORK/$1.err"; }

# 1. A library import reads the library's file, not the package's.
printf '$ `stdlib/core/string.nu`\n@ main → i {\n    : String s ( string_from `ok` )\n    ^ - ( string_len s ) 2\n}\n' > "$P/src/main.nu"
if nc lib src/main.nu && ! poisoned lib; then
    ok "stdlib/core/string.nu from the package's root: the library's"
else
    bad "stdlib/core/string.nu from the package's root: the library's" "$(head -2 "$WORK/lib.err")"
fi

# 2. The same with `./` in front, and from deeper in the package.
printf '$ `./stdlib/core/string.nu`\n@ main → i { ^ 0 }\n' > "$P/src/dot.nu"
nc dot src/dot.nu && ! poisoned dot && ok "./stdlib/core/string.nu: the library's" \
    || bad "./stdlib/core/string.nu: the library's" "$(head -2 "$WORK/dot.err")"

# 3. Run from src/, where the importer's own stdlib/ lies beside it.
(cd "$P/src" && NURL_STDLIB="$LIB" "$NURLC" main.nu) > "$WORK/src.ll" 2> "$WORK/src.err"
[ $? -eq 0 ] && ! poisoned src && ok "a stdlib/ beside the importer is not reached" \
    || bad "a stdlib/ beside the importer is not reached" "$(head -2 "$WORK/src.err")"

# 4. A library file the library lacks is a miss, not the package's file.
printf '$ `stdlib/core/missing.nu`\n@ main → i { ^ 0 }\n' > "$P/src/miss.nu"
if nc miss src/miss.nu; then
    bad "a library miss does not fall back to the package's file" "compiled"
elif poisoned miss; then
    bad "a library miss does not fall back to the package's file" "read the package's file"
elif grep -q 'no such file in the library' "$WORK/miss.err"; then
    ok "a library miss does not fall back to the package's file"
else
    bad "a library miss does not fall back to the package's file" "$(head -1 "$WORK/miss.err")"
fi

# 5. The package's stdlib/ is not trusted: with core/vec.nu there, its
#    raw memory used to compile as the library's. The default compile
#    builds the core IR, which stops first at the file's name (as in 6:
#    it would read as library code there); the walk alone
#    (`--walk-decides`) reaches the raw read and refuses it.
printf '$ `../stdlib/raw.nu`\n@ main → i { ^ ( peek ) }\n' > "$P/src/raw.nu"
if nc raw src/raw.nu; then
    bad "the package's stdlib/ is not trusted: raw memory refused" "compiled"
elif grep -qi 'unsafe' "$WORK/raw.err" || grep -q 'is not a file of the selected library' "$WORK/raw.err"; then
    ok "the package's stdlib/ is not trusted: raw memory refused"
else
    bad "the package's stdlib/ is not trusted: raw memory refused" "$(head -1 "$WORK/raw.err")"
fi
if nc raww --walk-decides src/raw.nu; then
    bad "--walk-decides: the package's stdlib/ is not trusted: raw memory refused" "compiled"
elif grep -qi 'unsafe' "$WORK/raww.err"; then
    ok "--walk-decides: the package's stdlib/ is not trusted: raw memory refused"
else
    bad "--walk-decides: the package's stdlib/ is not trusted: raw memory refused" "$(head -1 "$WORK/raww.err")"
fi

# 6. Nor named as the library where a compile names its files: such a
#    file would read as library code to the core IR's readers.
for flag in --emit-core --list-sources=t1050 --unsafe-report; do
    printf '$ `../stdlib/safe.nu`\n@ main → i { ^ ( seven ) }\n' > "$P/src/safe.nu"
    nc named "$flag" src/safe.nu
    rc=$?
    if [ $rc -eq 2 ] && grep -q 'is not a file of the selected library' "$WORK/named.err"; then
        ok "$flag: a stdlib/ of the package's is not named as the library"
    else
        bad "$flag: a stdlib/ of the package's is not named as the library" "rc $rc: $(head -1 "$WORK/named.err")"
    fi
done

# 7. A build-time FFI sentinel counts only in the library.
printf '& `fakelib` @ fake_fn → i\n@ main → i { ^ ( fake_fn ) }\n' > "$P/src/ffi.nu"
if nc ffi src/ffi.nu; then
    bad "an FFI sentinel shipped by the package does not count" "compiled"
elif grep -q "no build-time sentinel 'stdlib/runtime.fakelib'" "$WORK/ffi.err"; then
    ok "an FFI sentinel shipped by the package does not count"
else
    bad "an FFI sentinel shipped by the package does not count" "$(head -1 "$WORK/ffi.err")"
fi

# 8. The checkout's own compile is unchanged: from its root, $NURL_STDLIB
#    naming it (with or without a trailing separator) or unset, the same
#    IR byte for byte, library paths spelled `stdlib/…`.
T="compiler/tests/diag_import_missing.nu"
SRC8="tools/nurlpkg/main.nu"
(cd "$ROOT" && env -u NURL_STDLIB "$NURLC" "$SRC8") > "$WORK/u.ll" 2> "$WORK/u.err"
(cd "$ROOT" && NURL_STDLIB="$LIB" "$NURLC" "$SRC8") > "$WORK/e.ll" 2> "$WORK/e.err"
(cd "$ROOT" && NURL_STDLIB="$LIB/" "$NURLC" "$SRC8") > "$WORK/s.ll" 2> "$WORK/s.err"
if cmp -s "$WORK/u.ll" "$WORK/e.ll" && cmp -s "$WORK/u.ll" "$WORK/s.ll" && [ -s "$WORK/u.ll" ]; then
    ok "the checkout's root: the same IR, \$NURL_STDLIB set or not"
else
    bad "the checkout's root: the same IR, \$NURL_STDLIB set or not" "the IR differs"
fi
(cd "$ROOT" && NURL_STDLIB="$LIB" "$NURLC" "$T") > /dev/null 2> "$WORK/d.err"
grep -q "cannot open import 'stdlib/core/vek.nu'" "$WORK/d.err" \
    && ok "the checkout's root: library paths spelled stdlib/…" \
    || bad "the checkout's root: library paths spelled stdlib/…" "$(head -1 "$WORK/d.err")"

# 9. A $NURL_STDLIB that holds no library is no library: the working
#    directory's stdlib/ does not stand in for it.
NOWHERE="$WORK/nowhere"
[ "$WIN" = 1 ] && NOWHERE="$(cygpath -m "$NOWHERE")"
(cd "$P" && NURL_STDLIB="$NOWHERE" "$NURLC" src/main.nu) > /dev/null 2> "$WORK/nolib.err"
grep -q 'no such file in the library' "$WORK/nolib.err" && ! poisoned nolib \
    && ok "a \$NURL_STDLIB without a library: no fallback to ./stdlib" \
    || bad "a \$NURL_STDLIB without a library: no fallback to ./stdlib" "$(head -1 "$WORK/nolib.err")"

# 10. A library path is read as text: `.` and `..` inside stdlib/ resolve
#     there, and a path that climbs out of stdlib/ is no library import.
printf '$ `stdlib/std/../core/string.nu`\n@ main → i { ^ 0 }\n' > "$P/src/dd.nu"
nc dd src/dd.nu && ! poisoned dd && ok "stdlib/std/../core/string.nu: the library's" \
    || bad "stdlib/std/../core/string.nu: the library's" "$(head -2 "$WORK/dd.err")"
# What names stdlib/ once read as text is the library's, however spelled:
# from the package's root both would reach its poisoned stdlib/ otherwise.
printf '$ `src/../stdlib/core/string.nu`\n@ main → i { ^ 0 }\n' > "$P/src/up.nu"
nc up src/up.nu && ! poisoned up && ok "src/../stdlib/core/string.nu: the library's" \
    || bad "src/../stdlib/core/string.nu: the library's" "$(head -2 "$WORK/up.err")"
# …and beside the importer: src/foo/ exists and so does src/stdlib/.
mkdir -p "$P/src/foo"
printf '$ `foo/../stdlib/core/string.nu`\n@ main → i { ^ 0 }\n' > "$P/src/side.nu"
nc side src/side.nu && ! poisoned side && ok "foo/../stdlib/core/string.nu beside the importer: the library's" \
    || bad "foo/../stdlib/core/string.nu beside the importer: the library's" "$(head -2 "$WORK/side.err")"
printf '$ `.\\stdlib\\core\\string.nu`\n@ main → i { ^ 0 }\n' > "$P/src/dbs.nu"
nc dbs src/dbs.nu && ! poisoned dbs && ok ".\\stdlib\\core\\string.nu: the library's" \
    || bad ".\\stdlib\\core\\string.nu: the library's" "$(head -2 "$WORK/dbs.err")"
printf '$ `stdlib/../lib_root_nowhere.nu`\n@ main → i { ^ 0 }\n' > "$P/src/out.nu"
if nc out src/out.nu; then
    bad "stdlib/../x.nu climbs out of the library: not a library import" "compiled"
elif grep -q "cannot open import 'lib_root_nowhere.nu'" "$WORK/out.err" && ! grep -q 'in the library' "$WORK/out.err"; then
    ok "stdlib/../x.nu climbs out of the library: not a library import"
else
    bad "stdlib/../x.nu climbs out of the library: not a library import" "$(head -1 "$WORK/out.err")"
fi

# 11. On Windows a library import may be written with `\`.
if [ "$WIN" = 1 ]; then
    printf '$ `stdlib\\core\\string.nu`\n@ main → i { ^ 0 }\n' > "$P/src/bs.nu"
    nc bs src/bs.nu && ! poisoned bs && ok "stdlib\\core\\string.nu (Windows): the library's" \
        || bad "stdlib\\core\\string.nu (Windows): the library's" "$(head -2 "$WORK/bs.err")"
fi

# 12. The ownership engine knows the library's functions by the name the
#     core IR gives their file (`stdlib/…`), not by opening it: from a
#     package's root that name is no path to the library, and the engine
#     reading raw bodies (--engine-rawwalk) took the library's own for the
#     program's - a write guard's handle read as ended at the first push
#     through it (AGORA-869).
Q="$WORK/plain"
mkdir -p "$Q/src"
cp "$ROOT/tools/fuzz/holes/write_guard_payload_field_grown_twice_through_a_handle_runs_clean.nu" "$Q/src/wal.nu"
(cd "$Q" && NURL_STDLIB="$LIB" "$NURLC" --engine-rawwalk src/wal.nu) > /dev/null 2> "$WORK/rw.err"
[ $? -eq 0 ] && ! grep -q 'error' "$WORK/rw.err" \
    && ok "--engine-rawwalk from a package's root: the library's functions are its" \
    || bad "--engine-rawwalk from a package's root: the library's functions are its" "$(grep -m1 error "$WORK/rw.err")"

# 13. Without realpath (wasm32-wasi has none; here a preloaded one answers
#     nothing) a path is known by its text, byte for byte: only
#     `compiler/nurlc.nu` under the root is the compiler's own source, whose
#     `parse_type` hands back a fresh string. A program's file whose name
#     differs in case, or holds a `\`, was taken for it, and the literal its
#     `parse_type` returns was freed (AGORA-1436).
if [ "$(uname -s)" = Linux ] && command -v "${CC:-cc}" > /dev/null; then
    R="$WORK/noreal"
    mkdir -p "$R/compiler" "$R/a:compiler/compiler"
    ln -s "$ROOT/stdlib" "$R/stdlib"
    ln -s "$ROOT/stdlib" "$R/a:compiler/stdlib"
    # (It leaves a file behind: a preload that did not happen is seen.)
    cat > "$R/norp.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
char *realpath(const char *p, char *r) {
    (void)p; (void)r;
    FILE *f = fopen(getenv("NORP_ASKED"), "w");
    if (f) fclose(f);
    return NULL;
}
EOF
    printf '@ parse_type i a → s { ^ `text` }\n@ main → i {\n    : ~ s x ( parse_type 1 )\n    = x ( parse_type 2 )\n    ( nurl_print x )\n    ^ 0\n}\n' > "$R/prog.nu"
    # nr <root> <file> <out>: compiled, and realpath was asked and answered nothing.
    nr() {
        rm -f "$R/asked"
        (cd "$R" && NURL_STDLIB="$1" NORP_ASKED="$R/asked" LD_PRELOAD="$R/norp.so" "$NURLC" "$2") > "$WORK/$3.ll" 2> "$WORK/$3.err" \
            && [ -s "$WORK/$3.ll" ] && [ -e "$R/asked" ]
    }
    cp "$R/prog.nu" "$R/compiler/nurlc.nu"
    if ! "${CC:-cc}" -shared -fPIC -o "$R/norp.so" "$R/norp.c"; then
        bad "no realpath: the library that takes it away" "does not build"
    elif ! nr "" prog.nu nr; then
        bad "no realpath: a program compiles" "$(head -1 "$WORK/nr.err")"
    else
        # The control: at the compiler's own path the same text is its source.
        if nr "" compiler/nurlc.nu ctl && ! cmp -s "$WORK/ctl.ll" "$WORK/nr.ll"; then
            ok "no realpath: compiler/nurlc.nu is the compiler's own source"
        else
            bad "no realpath: compiler/nurlc.nu is the compiler's own source" "does not compile, or as a program's"
        fi
        for f in compiler/NURLC.nu 'compiler\nurlc.nu' 'a:compiler/compiler/NURLC.nu' 'a:compiler\compiler\nurlc.nu'; do
            case "$f" in a:*) lib=a:compiler ;; *) lib= ;; esac
            cp "$R/prog.nu" "$R/$f"
            if nr "$lib" "$f" alike && cmp -s "$WORK/alike.ll" "$WORK/nr.ll"; then
                ok "no realpath: $f is a program's"
            else
                bad "no realpath: $f is a program's" "does not compile, or as the compiler's own source"
            fi
        done
    fi
fi

if [ "$fails" -eq 0 ]; then echo "lib_root: all assertions hold"; exit 0; fi
echo "lib_root: $fails assertion(s) FAILED"; exit 1
