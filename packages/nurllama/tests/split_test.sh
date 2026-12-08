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

# (a fresh checkout has no deps/ links: made as the other tests make them,
# an existing one kept)
for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/3] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"
# (the devices this process can open — the driver's count, as nurllama's
# --gpus checks it, CUDA_VISIBLE_DEVICES honoured — not nvidia-smi's list
# of the machine's)
cat > "$WORK/ndev.nu" <<'EOF'
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `deps/gpu/src/gpu.nu`
@ main → i {
    : String s ( string_from `` )
    ( string_push_int s ( gpu_device_count ) )
    ( nurl_println ( string_data s ) )
    ^ 0
}
EOF
if ! $NURL "$WORK/ndev.nu" "$WORK/ndev" >/dev/null 2>"$WORK/ndev.err"; then
    echo "FAIL: could not build the device counter:"; tail -5 "$WORK/ndev.err"; exit 1
fi
NDEV=$("$WORK/ndev" 2>/dev/null) || NDEV=0
case "$NDEV" in ''|*[!0-9]*) NDEV=0 ;; esac
if [ "$NDEV" -lt 1 ] || [ "${NURL_GPU:-}" = cpu ]; then
    echo "  SKIP (no CUDA device)"; exit 0
fi

MODELS=()
STORE_Q35="ggml-org/Qwen3.5-0.8B-GGUF@main/Qwen3.5-0.8B-Q8_0.gguf"
# (in the shared model cache already: nothing is downloaded for it — its
# root as the hub's store finds it: NURL_MODELS, HUB_HOME, ~/.nurl/models)
STORE_ROOT="${NURL_MODELS-${HUB_HOME-${HOME-.}/.nurl/models}}"
[ -f "$STORE_ROOT/manifests/ggml-org_Qwen3.5-0.8B-GGUF_main_Qwen3.5-0.8B-Q8_0.gguf" ] && MODELS+=("$STORE_Q35")
for g in ${SPLIT_GGUFS:-}; do MODELS+=("$g"); done
if [ "${NURL_NET_TESTS:-0}" = 1 ] && command -v curl >/dev/null 2>&1; then
    if curl -sfL -o "$WORK/smollm.gguf" https://huggingface.co/QuantFactory/SmolLM-135M-GGUF/resolve/main/SmolLM-135M.Q4_K_M.gguf; then MODELS+=("$WORK/smollm.gguf"); fi
    if curl -sfL -o "$WORK/gemma3.gguf" https://huggingface.co/unsloth/gemma-3-270m-it-GGUF/resolve/main/gemma-3-270m-it-Q8_0.gguf; then MODELS+=("$WORK/gemma3.gguf"); fi
fi
if [ ${#MODELS[@]} -eq 0 ]; then
    echo "  SKIP (no model: pull $STORE_Q35, set SPLIT_GGUFS, or NURL_NET_TESTS=1)"; exit 0
fi

# gen <nurllama args…>: the greedy text without the [run] lines; fails when
# nurllama does (pipefail: its status, not grep's), stderr in gen.err
gen() { ( set -o pipefail; "$NL" "$@" 2>"$WORK/gen.err" | grep -v '^\[run\]' ); }

P="The quick brown fox jumps over the lazy dog, and then the dog"
G="Write a short poem about the sea."
echo "[2/3] split on one device, and across two"
for M in "${MODELS[@]}"; do
    n=$(basename "$M")
    # (the baseline on device 0, as the splits below: auto would take the
    # best device, or split a model that does not fit on it. Every run must
    # succeed — two failed runs can leave matching output)
    if ! "$NL" --gpus 0 logits "$M" "$P" > "$WORK/a.logits" 2>"$WORK/a.err" || [ ! -s "$WORK/a.logits" ]; then
        bad "$n: the unsplit logits run failed"; tail -3 "$WORK/a.err"; continue
    fi
    if "$NL" --gpus 0,0,0 --split 1,1,2 logits "$M" "$P" > "$WORK/b.logits" 2>"$WORK/b.err" && cmp -s "$WORK/a.logits" "$WORK/b.logits"; then ok "$n: split on one device — logits bit-identical"
    else bad "$n: split on one device — logits differ (or the run failed)"; tail -3 "$WORK/b.err"; fi
    A=""; B=""
    if A=$(gen --gpus 0 run "$M" "$G" -n 40 --temp 0) && B=$(gen --gpus 0,0,0 --split 1,1,2 run "$M" "$G" -n 40 --temp 0) && [ -n "$A" ] && [ "$A" = "$B" ]; then ok "$n: split on one device — greedy text identical"
    else bad "$n: split on one device — greedy text differs (or a run failed)"; echo "    one:   [$A]"; echo "    split: [$B]"; tail -3 "$WORK/gen.err"; fi
    if [ "$NDEV" -ge 2 ]; then
        if "$NL" --gpus 0,1 --split 1,1 logits "$M" "$P" > "$WORK/c.logits" 2>"$WORK/c.err" && python3 - "$WORK/a.logits" "$WORK/c.logits" <<'PY'
import sys, numpy as np
a = np.loadtxt(sys.argv[1]); c = np.loadtxt(sys.argv[2])
r = np.corrcoef(a, c)[0, 1]
print(f"    corr {r:.6f}, max |d| {np.abs(a - c).max():.3g} of span {a.max() - a.min():.3g}, top-1 {a.argmax()} / {c.argmax()}")
sys.exit(0 if r > 0.999 and a.argmax() == c.argmax() else 1)
PY
        then ok "$n: across two devices — logits agree (cross-generation tolerance)"
        else bad "$n: across two devices — logits disagree (or the run failed)"; tail -3 "$WORK/c.err"; fi
        C=""; A8=""
        if C=$(gen --gpus 0,1 --split 1,1 run "$M" "$G" -n 8 --temp 0) && A8=$(gen --gpus 0 run "$M" "$G" -n 8 --temp 0) && [ -n "$C" ] && [ "$A8" = "$C" ]; then ok "$n: across two devices — the first greedy tokens match"
        else bad "$n: across two devices — greedy tokens differ (or a run failed)"; echo "    one:   [$A8]"; echo "    split: [$C]"; tail -3 "$WORK/gen.err"; fi
    fi
done

echo "[3/3] settings it cannot honour"
M="${MODELS[0]}"
# refused <label> <the reason expected> <nurllama args…>: the run must fail,
# and say why
refused() {
    local label="$1" want="$2" E
    shift 2
    if E=$("$NL" "$@" 2>&1 >/dev/null); then bad "$label: accepted (exit 0) [$E]"
    elif grep -q "$want" <<<"$E"; then ok "$label"
    else bad "$label: [$E]"; fi
}
refused "--gpus naming a missing device is refused" "there is no CUDA device 99" --gpus 99 run "$M" "hi" -n 1
refused "--gpus that is not a list is refused" "comma-separated list of device numbers" --gpus 0,x run "$M" "hi" -n 1
refused "--split with too few shares is refused" "one share per device" --gpus 0,0 --split 1 run "$M" "hi" -n 1

echo "== nurllama split tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
