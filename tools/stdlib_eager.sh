#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/stdlib_eager.sh — every non-generic function of the standard
#  library compiles (AGORA-1114).
#
#  A program compiles only the library functions it reaches, so the
#  corpus compiles only those the tests reach. A library function with no
#  raw memory in it is safe code, held to every rule a program's is
#  (docs/MEMORY.md §6.4): one the tests never reach could break a rule,
#  or touch raw memory the scan that decides it did not see, and only the
#  first program that calls it would be told. This compiles each library
#  file with --no-dce, every function of it and of what it imports, and
#  fails on any refusal.
#
#  A generic function is not covered: nurlc keeps its body as a template
#  and compiles and checks it only once it is instantiated, here only at
#  the type arguments the library itself instantiates it with. Each
#  instantiation a program makes is checked when that program compiles,
#  so nothing unchecked is run; this check just does not report those
#  bodies ahead of the first program that uses them.
#
#  Whether a library function is safe code or raw follows from the function
#  and the files it can name, not from what else the program imports
#  (AGORA-1582): the class each file's functions get (--lib-classes) when it
#  is compiled alone is compared with the one they get in a program that
#  imports the whole library.
#
#  Usage: tools/stdlib_eager.sh [-j N]     (NURLC overrides build/nurlc)
#  Exit 0 iff every file compiles.
# ============================================================
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
JOBS="$(nproc 2>/dev/null || echo 4)"
[ "${1:-}" = "-j" ] && JOBS="$2"
[ -x "$NURLC" ] || { echo "stdlib_eager: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$ROOT" || exit 2
export NURLC NURL_STDLIB="$ROOT" WORK
find stdlib -name '*.nu' | sort | xargs -P "$JOBS" -I{} sh -c '
    out="$WORK/$(echo "{}" | tr / _).err"
    if ! "$NURLC" --no-dce --lib-classes "{}" > /dev/null 2> "$out.all"; then
        echo "{}" >> "$WORK/failed.$$"; grep -v "^lib-class " "$out.all" > "$out"
    fi
    grep "^lib-class " "$out.all" > "${out%.err}.cls"; rm -f "$out.all"
'
# (A refusal is a failed.* marker; anything else that stops the pipeline —
# xargs given a bad -j, a worker that could not start — fails it too.)
st=$?
[ $st -eq 0 ] || { echo "stdlib_eager: the compile pipeline failed (exit $st)" >&2; exit 2; }
if ls "$WORK"/failed.* > /dev/null 2>&1; then
    n=$(cat "$WORK"/failed.* | wc -l)
    echo "stdlib_eager: $n library file(s) do not compile with every function:"
    cat "$WORK"/*.err
    exit 1
fi
# One program with all of it. (Its exit code is not asked: a file over a
# library that is not installed here is refused at its imports, and the
# functions are classed all the same.)
{ find stdlib -name '*.nu' | sort | sed 's/.*/$ `&`/'; echo '@ main → i { ^ 0 }'; } > "$WORK/whole.nu"
"$NURLC" --no-dce --lib-classes "$WORK/whole.nu" 2>&1 > /dev/null | grep "^lib-class " > "$WORK/whole.cls"
[ "$(wc -l < "$WORK/whole.cls")" -gt 1000 ] || { echo "stdlib_eager: the whole library in one program was not classed" >&2; exit 2; }
# (A private name carries its file's number in the program: `__f__fp12`.)
two="$(cat "$WORK"/*.cls | sed -E 's/__fp[0-9a-f]+//' | sort -u | awk '{ k = $2 " " $3; if (k in c) print "  " k; c[k] = 1 }')"
if [ -n "$two" ]; then
    echo "stdlib_eager: safe code in one program and raw in another, by what else is imported:"
    echo "$two"
    exit 1
fi
echo "stdlib_eager: every library file compiles with every function, of one class in every program ($(find stdlib -name '*.nu' | wc -l) files)"
