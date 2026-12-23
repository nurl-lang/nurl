#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/native_types_test.sh — the GGUF types that stay as they are on the
#  device, by name (tests/native_types_test.nu); and nurlc has nothing to
#  warn about in the sources the model is run by. (A `|` too few made one of
#  the types f32 for eleven versions: the answers were right, the prompts
#  four times as slow, and a warning was all there was to see.)
#
#  Needs nothing outside the repository, and no device.
#
#  Run from the package dir:  ./tests/native_types_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-native.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/2] build the test, with everything the model is run by"
if ! env -u LD_LIBRARY_PATH $NURL tests/native_types_test.nu "$WORK/nt" >"$WORK/build.err" 2>&1; then
    echo "FAIL: could not build tests/native_types_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi
if grep -q 'warning:' "$WORK/build.err"; then
    echo "  FAIL nurlc warns:"; grep -A2 'warning:' "$WORK/build.err" | cut -c1-200; FAIL=$((FAIL+1))
else
    echo "  PASS nurlc warns about nothing"; PASS=$((PASS+1))
fi

echo "[2/2] every type"
if out=$("$WORK/nt" 2>&1) && grep -q "types: 65 of 65" <<<"$out"; then
    echo "  PASS $out"; PASS=$((PASS+1))
else
    echo "$out" | sed 's/^/    /'; echo "  FAIL"; FAIL=$((FAIL+1))
fi
echo "== native_types tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
