#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/fattn_tc_test.sh — prefill attention on the tensor cores
#  (lk_fattn_tc) against lk_fattn on random rows: heads of 64, 128 and 256,
#  one to sixteen query heads a kv head, f16 and q4 rows, causal or not, a
#  window or none. The text of the kernels for heads of 256 is held to a
#  hash: a change to the pieces that is meant for others shows here.
#
#  Needs a CUDA device with tensor cores (sm_80 on); SKIPs without one.
#
#  Run from the package dir:  ./tests/fattn_tc_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-fattn.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! env -u LD_LIBRARY_PATH $NURL tests/fattn_tc_test.nu "$WORK/fa" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/fattn_tc_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi
ok() { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }
out=$(env -u LD_LIBRARY_PATH -u NURLLAMA_FA_TC -u NURLLAMA_TC "$WORK/fa" 2>&1); rc=$?
echo "$out" | sed 's/^/    /'
grep -q '^text f16 8bc7ca8b3eebba33b91774c885aee9057a77211af0dff97329da800c20c11d65$' <<<"$out" && ok "heads of 256, f16 rows: the same text" || bad "heads of 256, f16 rows: another text"
grep -q '^text q4 2070b115a3adc979eeea933b7e3830c630328ec67dd69d418a7b795fae9d2bf4$' <<<"$out" && ok "heads of 256, q4 rows: the same text" || bad "heads of 256, q4 rows: another text"
if grep -q '^no tensor cores' <<<"$out"; then echo "  SKIP the comparison (no tensor cores)"
elif [ $rc -eq 0 ] && grep -q '^105 of 105 within the bound' <<<"$out"; then ok "105 cases as lk_fattn"; else bad "cases that differ (exit $rc)"; fi
echo "== fattn_tc tests: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
