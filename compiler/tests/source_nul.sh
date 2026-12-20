#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/source_nul.sh — a NUL byte in a source file is refused
#  at its line and column (AGORA-1383).
#
#  nurlc reads a source as a C string, so whatever followed a NUL byte
#  was dropped without a word: `@ main → i { ^ 0 }` then a NUL and junk
#  compiled. The source is now read whole (stdlib/std/source.nu) and a NUL
#  is an error where it stands, for a file, an imported file and --stdin.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
[ -x "$NURLC" ] || { echo "source_nul: $NURLC not found — run ./build.sh" >&2; exit 2; }
# Absolute before the cd below: a relative override (NURLC=build/nurlc)
# names the checkout's compiler, not a path inside the work directory.
NURLC="$(cd "$(dirname "$NURLC")" && pwd)/$(basename "$NURLC")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-60s %s\n' "$1" "$2"; }
ok() { note "$1" "ok"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

# expect <label> <rc> <stderr text>: the last run's exit status, and its
# stderr holds the text (an empty text asks nothing of stderr).
expect() {
    if [ "$rc" -ne "$2" ]; then bad "$1" "rc=$rc (want $2): $(head -1 "$WORK/err")"
    elif [ -n "$3" ] && ! grep -qF -- "$3" "$WORK/err"; then bad "$1" "stderr: $(head -1 "$WORK/err")"
    else ok "$1"; fi
}

cd "$WORK" || exit 2
printf '@ main → i {\n    ^ 0\n}\n' > clean.nu
printf '@ main → i {\n    ^ 0 \0junk\n}\n' > nul.nu
printf '$ `nul.nu`\n' > imports.nu

"$NURLC" --check clean.nu > /dev/null 2> err; rc=$?
expect "a source with no NUL compiles" 0 ""

"$NURLC" --check nul.nu > /dev/null 2> err; rc=$?
expect "a NUL in a file is refused at its line and column" 1 "nul.nu:2:9: error: a NUL byte (0x00) in the source"
grep -qF -- "    ^ 0 " err && ok "the diagnostic quotes the line up to the NUL" \
    || bad "the diagnostic quotes the line up to the NUL" "$(sed -n 2p err)"

# (a tab is quoted as one space, so the caret under the NUL's byte column
# stands under it)
printf '@ main → i {\n\t^ 0 \0x\n}\n' > tab.nu
"$NURLC" --check tab.nu > /dev/null 2> err; rc=$?
expect "a NUL after a tab is refused at its byte column" 1 "tab.nu:2:6: error: a NUL byte"
if [ "$(sed -n 2p err)" = " ^ 0 " ] && [ "$(sed -n 3p err)" = "     ^" ]; then ok "a tab in the quoted line is one space, the caret under the NUL"
else bad "a tab in the quoted line is one space, the caret under the NUL" "$(sed -n 2,3p err | tr '\n' '|')"; fi

printf '@ main → i {\n  ^ 0\r \0x\n}\n' > cr.nu
"$NURLC" --check cr.nu > /dev/null 2> err; rc=$?
expect "a NUL after a stray carriage return is refused" 1 "cr.nu:2:8: error: a NUL byte"
if [ "$(sed -n 2p err)" = "  ^ 0  " ]; then ok "a stray carriage return in the quoted line is one space"
else bad "a stray carriage return in the quoted line is one space" "$(sed -n 2p err | od -c | head -2 | tr '\n' ' ')"; fi

printf '@ main → i {\n  \033[2J\010\177 \0x\n}\n' > ctl.nu
"$NURLC" --check ctl.nu > /dev/null 2> err; rc=$?
expect "a NUL after control bytes is refused" 1 "ctl.nu:2:10: error: a NUL byte"
if [ "$(sed -n 2p err)" = "   [2J   " ] && [ "$(sed -n 3p err)" = "         ^" ]; then
    ok "control bytes in the quoted line print as spaces"
else bad "control bytes in the quoted line print as spaces" "$(sed -n 2,3p err | od -c | head -3)"; fi

printf '@ main → i {\n  \303\251 \0x\n}\n' > utf8.nu
"$NURLC" --check utf8.nu > /dev/null 2> err; rc=$?
expect "a NUL after UTF-8 text is refused at its byte column" 1 "utf8.nu:2:6: error: a NUL byte"
if [ "$(sed -n 3p err)" = "    ^" ]; then ok "the caret after UTF-8 text stands under the NUL"
else bad "the caret after UTF-8 text stands under the NUL" "$(sed -n 3p err | od -c | head -1)"; fi

"$NURLC" --check imports.nu > /dev/null 2> err; rc=$?
expect "a NUL in an imported file is refused" 1 "nul.nu:2:9: error: a NUL byte"

"$NURLC" --check --stdin logical.nu < nul.nu > /dev/null 2> err; rc=$?
expect "a NUL on --stdin is refused under the logical name" 1 "logical.nu:2:9: error: a NUL byte"

"$NURLC" --check --stdin logical.nu < clean.nu > /dev/null 2> err; rc=$?
expect "--stdin with no NUL compiles" 0 ""

if [ "$fails" -eq 0 ]; then echo "source_nul: all checks passed"; exit 0; fi
echo "source_nul: $fails check(s) failed"
exit 1
