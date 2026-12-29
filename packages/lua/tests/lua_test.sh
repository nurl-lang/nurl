#!/bin/bash
# ============================================================
#  packages/lua — test suite
#
#  Run from anywhere:  packages/lua/tests/lua_test.sh [--san]
#
#  What is asserted: the programs in tests/lua print what is recorded beside
#  them, which is what the reference implementation (PUC Lua 5.4.7) printed;
#  Lua inside a NURL program (tests/embed.nu); the official Lua 5.4.7 test
#  suite, run by `all.lua` in its full mode, each file a second time from a
#  binary dump, with the changes that official.py lists and gives the reason
#  of; random programs that print the same as the reference's; and what
#  scripts of n and of 4n parts cost (tests/scaling.sh).
#
#  --san builds with AddressSanitizer, UBSan and LeakSanitizer.
#
#  The official suite and the reference are fetched from www.lua.org, checked
#  by their SHA-256, and kept in $LUA_REFERENCE (default ~/.cache/nurl-lua).
#  LUA_ROUNDS is how many random programs of 200 calls are compared,
#  LUA_SEED which ones.
# ============================================================
set -u
cd "$(dirname "$0")/.."
PKG="$PWD"
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}"
else NURL=nurl; fi
if [ "${1:-}" = --san ]; then
    export NURL_SAN=1
    export ASAN_OPTIONS="detect_leaks=1:${ASAN_OPTIONS:-}"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
ok()  { echo "  PASS $1"; }
bad() { echo "  FAIL $1"; FAIL=1; }

echo "[1/6] build"
for p in src/main.nu:lua tests/embed.nu:embed; do
    # (One module: `inline` reaches everywhere in it.)
    if ! NURL_SPLIT=0 "$NURL" "${p%%:*}" "$WORK/${p##*:}" > "$WORK/build" 2>&1; then
        bad "${p%%:*}"; tail -20 "$WORK/build"; exit 1
    fi
done
LUA="$WORK/lua"
ok "src/main.nu, tests/embed.nu"

echo "[2/6] programs with a recorded output"
for f in tests/lua/*.lua; do
    n="$(basename "$f" .lua)"
    # What a program writes to the standard error is the sanitizers', or a shell's.
    (cd tests/lua && "$LUA" "$n.lua") > "$WORK/out" 2> "$WORK/err"
    rc=$?
    if [ $rc -eq 0 ] && diff "tests/lua/$n.out" "$WORK/out" > "$WORK/diff"; then ok "$n"
    else bad "$n (exit code $rc)"; head -20 "$WORK/diff"; tail -20 "$WORK/err"; fi
done

echo "[3/6] Lua inside a NURL program"
"$WORK/embed" > "$WORK/out" 2>&1 && diff tests/embed.out "$WORK/out" && ok embed || bad embed

REF="${LUA_REFERENCE:-$HOME/.cache/nurl-lua}"
mkdir -p "$REF"
fetch() { # url file sha256
    [ -f "$REF/$2" ] || curl -fsSL --retry 5 --retry-delay 5 -o "$REF/$2" "$1" || return 1
    echo "$3  $REF/$2" | sha256sum -c --quiet - || { rm -f "$REF/$2"; return 1; }
}
if ! fetch https://www.lua.org/ftp/lua-5.4.7.tar.gz lua-5.4.7.tar.gz 9fbf5e28ef86c69858f6d3d34eccc32e911c1a28b4120ff3e84aaa70cfbf1e30 ||
   ! fetch https://www.lua.org/tests/lua-5.4.7-tests.tar.gz lua-5.4.7-tests.tar.gz 8a4898ffe4c7613c8009327a0722db7a41ef861d526c77c5b46114e59ebf811e; then
    bad "the reference and its tests could not be fetched"; exit 1
fi

echo "[4/6] the official test suite"
tar xzf "$REF/lua-5.4.7-tests.tar.gz" -C "$WORK"
python3 tests/official.py "$WORK/lua-5.4.7-tests" || { bad "official.py"; exit 1; }
(cd "$WORK/lua-5.4.7-tests" && "$LUA" -W all.lua) > "$WORK/out" 2>&1
rc=$?
if [ $rc -eq 0 ] && grep -aq '^final OK !!!' "$WORK/out" && ! grep -aq 'ERROR: ' "$WORK/out"; then ok "all.lua"
else bad "all.lua (exit code $rc)"; tail -40 "$WORK/out"; fi

echo "[5/6] random programs, against the reference"
tar xzf "$REF/lua-5.4.7.tar.gz" -C "$WORK"
if ! make -s -C "$WORK/lua-5.4.7/src" linux MYLIBS= > "$WORK/build" 2>&1; then
    make -s -C "$WORK/lua-5.4.7/src" posix > "$WORK/build" 2>&1 || { bad "the reference does not build"; tail "$WORK/build"; exit 1; }
fi
if python3 tests/differential.py "$LUA" "$WORK/lua-5.4.7/src/lua" --rounds "${LUA_ROUNDS:-200}" --seed "${LUA_SEED:-1}" > "$WORK/out" 2>&1; then ok "$(tail -1 "$WORK/out")"
else bad "differential.py"; tail -40 "$WORK/out"; fi

echo "[6/6] what grows with the script"
# (The counter runs no sanitized program.)
if [ -n "${NURL_SAN:-}" ]; then echo "  skipped: --san"
elif OUT=$("$PKG/tests/scaling.sh" "$LUA"); then ok "$(echo "$OUT" | tail -1)"
else bad "scaling.sh"; echo "$OUT" | grep FAIL; fi

cd "$PKG"
[ $FAIL -eq 0 ] && echo "all passed" || echo "FAILED"
exit $FAIL
