#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# tools/fuzz/holes/open_check.sh — is every hole listed as open still open?
#
# tools/fuzz/holes/open/t<N>.md says what hole AGORA-N is and how to stay
# clear of it; t<N>.nu (and t<N>_2.nu, …) beside it is the hole as a safe
# program. docs/LIMITATIONS.md is written from the notes (open_list.py), so
# a note that outlives its hole, or one nobody can run, makes the published
# safety claim wrong. For each program:
#   OPEN       it compiles and a sanitizer stops it, or it prints something
#              else than its `// right:` line says (a destructor run twice
#              touches no memory; ` | ` stands for a line's end);
#   CLOSED     the compiler refuses it, or it runs clean and right: the change
#              that closed it deletes the program, and the note with the last
#              one, and adds its probe to tools/fuzz/holes/;
#   UNCHECKED  no verdict: the build failed with no compile error, or the
#              program did not run to its end (status 0) and no sanitizer
#              says why;
#   WITHHELD   a note that says "The program is withheld until the fix ships."
#              and has none: a way to corrupt memory in a release that people
#              run is not published before its mend. Whoever mends it has the
#              program, in the task; nothing here can tell that it is closed;
#   UNPAIRED   another note with no program, or a program with no note.
# Exit status 1 on any verdict but OPEN and WITHHELD, 2 on a setting it cannot use.
#
#   tools/fuzz/holes/open_check.sh             # every open hole
#   tools/fuzz/holes/open_check.sh 1503 1508   # some tasks'
#   HOLES_JOBS=N                               # programs at once
#
# Needs ./build.sh and a clang with the ASan runtime (NURL_SAN=1).
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OPEN="$ROOT/tools/fuzz/holes/open"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
limit="${HOLES_TIMEOUT:-60}"
# (`timeout` with a limit it cannot read runs nothing, and nothing printed
# is not what a `// right:` line says. The forms are timeout's, as check.sh
# takes them.)
if ! [[ "$limit" =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]] || ! [[ "$limit" =~ [1-9] ]]; then
    echo "open_check.sh: HOLES_TIMEOUT is a duration timeout(1) reads (60, 1.5m), not '$limit'" >&2; exit 2
fi
jobs="${HOLES_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

one() {
    local src="$1" n b out r rc right got
    n="$(basename "$src" .nu)"; b="$TMP/$n"
    out="$(cd "$ROOT" && NURL_SAN=1 ./nurl.sh "$src" "$b" 2>&1)"
    if [ ! -x "$b" ]; then
        if grep -qE '\.nu:[0-9]+:[0-9]+: error:' <<<"$out"; then
            echo "CLOSED    $n: refused: $(grep -m1 -oE 'error: .{0,100}' <<<"$out")"
        else
            echo "UNCHECKED $n: the build failed: $(grep -m1 -E 'error|ERROR' <<<"$out" | cut -c1-110)"
        fi
        return
    fi
    # (LSan without its stack and register scan, as check.sh runs it.)
    LSAN_OPTIONS=use_stacks=0:use_registers=0 ASAN_OPTIONS=detect_stack_use_after_return=1 \
        timeout "$limit" "$b" >"$TMP/$n.out" 2>"$TMP/$n.err" </dev/null; rc=$?
    r="$(grep -m1 -oE '(Address|Leak|UndefinedBehavior)Sanitizer: ?[a-zA-Z-]*|runtime error' "$TMP/$n.err")"
    if [ -n "$r" ]; then echo "OPEN      $n: $r"; return; fi
    if [ $rc -eq 124 ]; then echo "UNCHECKED $n: still running after $limit"; return; fi
    if [ $rc -ne 0 ]; then echo "UNCHECKED $n: ended with status $rc and no sanitizer report: $(head -1 "$TMP/$n.err" | cut -c1-90)"; return; fi
    right="$(sed -n '1s|^// right: ||p' "$src")"
    got="$(paste -sd'|' "$TMP/$n.out" | sed 's/|/ | /g')"
    if [ -n "$right" ] && [ "$got" != "$right" ]; then echo "OPEN      $n: prints \"$got\", right is \"$right\""; return; fi
    echo "CLOSED    $n: runs clean"
}
export -f one
export ROOT TMP limit

bad=0
srcs=()
if [ $# -gt 0 ]; then
    for a in "$@"; do for f in "$OPEN/t$a.nu" "$OPEN/t${a}"_*.nu; do [ -f "$f" ] && srcs+=("$f"); done; done
    [ ${#srcs[@]} -gt 0 ] || { echo "open_check.sh: no program for: $*" >&2; exit 1; }
else
    for f in "$OPEN"/t*.md; do
        [ -f "$f" ] || continue
        compgen -G "${f%.md}.nu" >/dev/null || compgen -G "${f%.md}_*.nu" >/dev/null \
            || { grep -qF "The program is withheld until the fix ships." "$f" && echo "WITHHELD  $(basename "$f")"; } \
            || { echo "UNPAIRED  $(basename "$f"): no program $(basename "${f%.md}.nu") beside it"; bad=$((bad+1)); }
    done
    for f in "$OPEN"/t*.nu; do
        [ -f "$f" ] || continue
        n="$(basename "$f" .nu)"
        [ -f "$OPEN/${n%%_*}.md" ] || { echo "UNPAIRED  $n.nu: no note ${n%%_*}.md beside it"; bad=$((bad+1)); }
        srcs+=("$f")
    done
fi
if [ ${#srcs[@]} -gt 0 ]; then
    printf '%s\0' "${srcs[@]}" | xargs -0 -P "$jobs" -n 1 bash -c 'one "$1" > "$TMP/$(basename "$1").verdict"' _
    for f in "${srcs[@]}"; do
        v="$(cat "$TMP/$(basename "$f").verdict" 2>/dev/null)"
        [ -n "$v" ] || v="UNCHECKED $(basename "$f"): the check printed no verdict"
        echo "$v"
        case "$v" in OPEN*) ;; *) bad=$((bad+1)) ;; esac
    done
fi
echo "open: $(( ${#srcs[@]} )) program(s) checked, $bad to act on"
[ $bad -eq 0 ]
