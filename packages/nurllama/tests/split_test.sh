#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/split_test.sh — one model across several devices (--gpus/--split).
#
#  For every model at hand:
#    1. split on ONE device (--gpus 0,0,0 --split 1,1,2): the same kernels
#       as unsplit, so the final logits are BIT-IDENTICAL and the greedy
#       text (prefill, decode, and an MTP model's speculative steps, each
#       segment its own CUDA graph) is the same text — the boundaries, the
#       residual's copies and the per-device scratch prove themselves here
#    2. with two CUDA devices, split across both (--gpus 0,1 --split 1,1):
#       the second device may be another generation (an sm_52 card beside
#       an sm_89 one runs other kernel paths), so the logits agree to
#       within that tolerance (correlation, same top-1) and the greedy
#       text's first tokens match
#    3. settings it cannot honour are refused with a reason
#
#  Models: the store's Qwen3.5-0.8B when it is there (qwen35: DeltaNet
#  states, MTP), $SPLIT_GGUFS (space-separated paths), and with
#  NURL_NET_TESTS=1 SmolLM-135M (llama) and gemma-3-270m (gemma3).
#  CUDA only (a split is a CUDA feature): SKIP without a device.
#
#  Run from the package dir:  ./tests/split_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t nurllama-split.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

echo "[1/3] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"
if ! command -v nvidia-smi >/dev/null 2>&1 || ! nvidia-smi -L >/dev/null 2>&1 || [ "${NURL_GPU:-}" = cpu ]; then
    echo "  SKIP (no CUDA device)"; exit 0
fi
NDEV=$(nvidia-smi -L | wc -l)

MODELS=()
STORE_Q35="ggml-org/Qwen3.5-0.8B-GGUF@main/Qwen3.5-0.8B-Q8_0.gguf"
# (in the shared model cache already: nothing is downloaded for it)
[ -f "$HOME/.nurl/models/manifests/ggml-org_Qwen3.5-0.8B-GGUF_main_Qwen3.5-0.8B-Q8_0.gguf" ] && MODELS+=("$STORE_Q35")
for g in ${SPLIT_GGUFS:-}; do MODELS+=("$g"); done
if [ "${NURL_NET_TESTS:-0}" = 1 ] && command -v curl >/dev/null 2>&1; then
    if curl -sfL -o "$WORK/smollm.gguf" https://huggingface.co/QuantFactory/SmolLM-135M-GGUF/resolve/main/SmolLM-135M.Q4_K_M.gguf; then MODELS+=("$WORK/smollm.gguf"); fi
    if curl -sfL -o "$WORK/gemma3.gguf" https://huggingface.co/unsloth/gemma-3-270m-it-GGUF/resolve/main/gemma-3-270m-it-Q8_0.gguf; then MODELS+=("$WORK/gemma3.gguf"); fi
fi
if [ ${#MODELS[@]} -eq 0 ]; then
    echo "  SKIP (no model: pull $STORE_Q35, set SPLIT_GGUFS, or NURL_NET_TESTS=1)"; exit 0
fi

P="The quick brown fox jumps over the lazy dog, and then the dog"
G="Write a short poem about the sea."
echo "[2/3] split on one device, and across two"
for M in "${MODELS[@]}"; do
    n=$(basename "$M")
    "$NL" logits "$M" "$P" > "$WORK/a.logits" 2>/dev/null
    "$NL" --gpus 0,0,0 --split 1,1,2 logits "$M" "$P" > "$WORK/b.logits" 2>"$WORK/b.err"
    if [ -s "$WORK/a.logits" ] && cmp -s "$WORK/a.logits" "$WORK/b.logits"; then ok "$n: split on one device — logits bit-identical"
    else bad "$n: split on one device — logits differ"; tail -3 "$WORK/b.err"; fi
    A=$("$NL" run "$M" "$G" -n 40 --temp 0 2>/dev/null | grep -v '^\[run\]')
    B=$("$NL" --gpus 0,0,0 --split 1,1,2 run "$M" "$G" -n 40 --temp 0 2>/dev/null | grep -v '^\[run\]')
    if [ -n "$A" ] && [ "$A" = "$B" ]; then ok "$n: split on one device — greedy text identical"
    else bad "$n: split on one device — greedy text differs"; echo "    one:   [$A]"; echo "    split: [$B]"; fi
    if [ "$NDEV" -ge 2 ]; then
        "$NL" --gpus 0,1 --split 1,1 logits "$M" "$P" > "$WORK/c.logits" 2>"$WORK/c.err"
        if python3 - "$WORK/a.logits" "$WORK/c.logits" <<'PY'
import sys, numpy as np
a = np.loadtxt(sys.argv[1]); c = np.loadtxt(sys.argv[2])
r = np.corrcoef(a, c)[0, 1]
print(f"    corr {r:.6f}, max |d| {np.abs(a - c).max():.3g} of span {a.max() - a.min():.3g}, top-1 {a.argmax()} / {c.argmax()}")
sys.exit(0 if r > 0.999 and a.argmax() == c.argmax() else 1)
PY
        then ok "$n: across two devices — logits agree (cross-generation tolerance)"
        else bad "$n: across two devices — logits disagree"; tail -3 "$WORK/c.err"; fi
        C=$("$NL" --gpus 0,1 --split 1,1 run "$M" "$G" -n 8 --temp 0 2>/dev/null | grep -v '^\[run\]')
        A8=$("$NL" run "$M" "$G" -n 8 --temp 0 2>/dev/null | grep -v '^\[run\]')
        if [ -n "$C" ] && [ "$A8" = "$C" ]; then ok "$n: across two devices — the first greedy tokens match"
        else bad "$n: across two devices — greedy tokens differ"; echo "    one:   [$A8]"; echo "    split: [$C]"; fi
    fi
done

echo "[3/3] settings it cannot honour"
M="${MODELS[0]}"
E=$("$NL" --gpus 99 run "$M" "hi" -n 1 2>&1 >/dev/null)
grep -q "there is no CUDA device 99" <<<"$E" && ok "--gpus naming a missing device is refused" || { bad "--gpus 99: [$E]"; }
E=$("$NL" --gpus 0,x run "$M" "hi" -n 1 2>&1 >/dev/null)
grep -q "comma-separated list of device numbers" <<<"$E" && ok "--gpus that is not a list is refused" || { bad "--gpus 0,x: [$E]"; }
E=$("$NL" --gpus 0,0 --split 1 run "$M" "hi" -n 1 2>&1 >/dev/null)
grep -q "one share per device" <<<"$E" && ok "--split with too few shares is refused" || { bad "--split 1: [$E]"; }

echo "== nurllama split tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
