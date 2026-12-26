#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/import_cycle.sh — the file compiled is read once.
#
#  A module names its siblings, and they may name it back: compiled on its
#  own (`nurlc --check src/cpu.nu`, what `nurlpkg publish` asks of every
#  module a package ships), the first file is imported by a file it
#  imports. nurlc marked only what it had imported as read, so the main
#  file came round again under the importer's spelling of it, and each of
#  its functions was a duplicate (AGORA-1907). Every way to name the main
#  file, and every way back to it, is one file.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
[ -x "$NURLC" ] || { echo "import_cycle: $NURLC not found — run ./build.sh" >&2; exit 2; }
export NURL_STDLIB="${NURL_STDLIB:-$ROOT}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-56s %s\n' "$1" "$2"; }

mkdir -p "$WORK/src/sub"
cd "$WORK" || exit 2
printf '$ `sub/b.nu`\n: P { i x }\n@ a_one i x → i { ^ + x 1 }\n@ main → i { ^ ( b_two 1 ) }\n' > src/a.nu
printf '$ `../a.nu`\n@ b_two i x → i { : P p @ P { x } ^ ( a_one . p x ) }\n' > src/sub/b.nu
printf '$ `sub/n.nu`\n: P { i x }\n@ m_one i x → i { ^ + x 1 }\n@ main → i { ^ ( n_two 1 ) }\n' > src/m.nu
printf '$ `../m.nu` m\n@ n_two i x → i { : m::P p @ m::P { x } ^ ( m::m_one . p x ) }\n' > src/sub/n.nu
printf '$ `%s/src/abs.nu`\n@ main → i { ^ 0 }\n' "$WORK" > src/abs.nu
ln -s src link

check() {  # check <label> <file>
    if out="$("$NURLC" --check "$2" 2>&1)"; then note "$1" ok
    else note "$1" "FAIL"; printf '%s\n' "$out" | head -4 | sed 's/^/      /'; fails=$((fails + 1)); fi
}
for f in a m; do
    check "src/$f.nu" "src/$f.nu"
    check "./src/$f.nu" "./src/$f.nu"
    check "src/../src/$f.nu" "src/../src/$f.nu"
    check "an absolute path to $f.nu" "$WORK/src/$f.nu"
    check "$f.nu through a link to its directory" "link/$f.nu"
done
check "src/sub/b.nu, the cycle's other file" src/sub/b.nu
check "a file that imports itself by its absolute path" src/abs.nu

# Two declarations of one name in one file are still two.
printf '@ f → i { ^ 1 }\n@ f → i { ^ 2 }\n@ main → i { ^ ( f ) }\n' > src/dup.nu
out="$("$NURLC" --check src/dup.nu 2>&1)"; rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "^src/dup.nu:2:.*error: duplicate function '@ f'"; then
    note "a function declared twice in the main file" "ok: rejected"
else
    note "a function declared twice in the main file" "FAIL: exit $rc"
    printf '%s\n' "$out" | head -4 | sed 's/^/      /'; fails=$((fails + 1))
fi

if [ "$fails" -eq 0 ]; then echo "import_cycle: all assertions hold"; exit 0; fi
echo "import_cycle: $fails assertion(s) FAILED"; exit 1
