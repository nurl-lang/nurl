#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/qwen35moe_test.sh — proof of the qwen35moe architecture (HF
#  `qwen3_5_moe_text`: Qwen3.5/3.6-35B-A3B and the larger MoE ones).
#
#  qwen35moe is the qwen35 hybrid — Gated DeltaNet layers and every fourth
#  one gated full attention — with a MoE block in place of the dense FFN on
#  every layer: a softmax router picking expert_used_count of expert_count
#  experts, their weights renormalised, beside a shared expert scaled by the
#  sigmoid of its own gate; the MTP block is a full-attention layer with
#  that MoE. Any of it can be wrong while the model still produces text, so
#  the reference is HF transformers' own Qwen3_5MoeForCausalLM in float32,
#  on a tiny random checkpoint (tests/qwen35moe_ref.py) that llama.cpp's
#  converter turns into the GGUF nurllama reads:
#    1. final-position logits — a short prompt, a longer one and one past a
#       prefill chunk (512 positions) — on the default backend and on the
#       CPU backend: same argmax, same top-5, delta small against the span
#    2. greedy continuations, text-identical, on both backends
#    3. the same checkpoint at q8_0 against transformers running the weights
#       as q8_0 stores them, on the float path (NURLLAMA_G8=0) and the
#       default one (CUDA's int8 prefill GEMM rounds x)
#    4. the routed experts streamed through the expert cache
#       (NURLLAMA_EXPERT_SLOTS — fewer slots than a token picks, so a
#       position's experts go through in rounds): the logits and the greedy
#       text of the all-resident run, byte for byte
#    5. a checkpoint of 300 experts, 8 a token (more than the 256 the
#       router once held): logits and greedy text as in 1 and 2
#    6. the MTP block (in the file, as the published GGUFs carry it), on
#       CUDA: it loads; its logits after a short prompt, a longer one and
#       one past a prefill chunk match a torch forward of the block
#       (`nurllama mtplogits`, `qwen35moe_ref.py mtplogits`); and drafting
#       1 and 3 a step the greedy text is the plain decode's — the tiny
#       block's drafts are random, every one rejected and its positions
#       rolled back. QWEN35MOE_MODEL=<a real qwen35moe GGUF> adds the
#       accepting side: the same identity with most drafts kept. On a host
#       backend (NURL_GPU=cpu, or no CUDA device) the block is not loaded
#       — drafting is CUDA-only — and the test holds that instead.
#    7. --ctx max on a device the routed experts do not fit (a smaller one
#       made of the real one, NURLLAMA_DEVICE_MIB), on CUDA: the context is
#       reserved first — 32768 positions, or down to 4096 — and the expert
#       cache takes the rest, the greedy text unchanged; where not even 4096
#       positions fit beside a token's experts the load is refused, not
#       made with a 256-position context
#
#  Needs python3 (PYTHON=…) with torch + transformers >= 5.17
#  (Qwen3_5Moe), the llama.cpp source tree for its converter
#  (LLAMA_CPP=/path/to/llama.cpp), and Qwen3.5's tokenizer files
#  (QWEN35_TOKENIZER_DIR — or QWEN4_TOKENIZER_DIR, the same split — with
#  tokenizer.json and tokenizer_config.json, or NURL_NET_TESTS=1 to fetch
#  them). SKIPs without them.
#
#  Run from the package dir:  ./tests/qwen35moe_test.sh
# ============================================================
set -u
# (a PYTHON with a slash in it is a path from the caller's directory: made
# absolute before the cd below and the converter's cd into LLAMA_CPP; a
# bare name stays a PATH lookup)
PY="${PYTHON:-python3}"
case "$PY" in
    /*) ;;
    */*) if PYD="$(cd "$(dirname -- "$PY")" 2>/dev/null && pwd)"; then PY="$PYD/$(basename -- "$PY")"; fi ;;
esac
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t nurllama-qwen35moe.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! "$PY" -c 'import numpy, torch; from transformers import Qwen3_5MoeForCausalLM' >/dev/null 2>&1; then
    echo "  SKIP (python3 with numpy, torch and transformers with Qwen3_5Moe required — PYTHON=…)"; exit 0
fi
if [ -z "${LLAMA_CPP:-}" ] || [ ! -f "$LLAMA_CPP/convert_hf_to_gguf.py" ]; then
    echo "  SKIP (set LLAMA_CPP to a llama.cpp source tree, for its converter)"; exit 0
fi
TOK="${QWEN35_TOKENIZER_DIR:-${QWEN4_TOKENIZER_DIR:-}}"
if [ -z "$TOK" ]; then
    if [ "${NURL_NET_TESTS:-0}" != 1 ] || ! command -v curl >/dev/null 2>&1; then
        echo "  SKIP (set QWEN35_TOKENIZER_DIR, or NURL_NET_TESTS=1 with curl)"; exit 0
    fi
    TOK="$WORK/tok"; mkdir -p "$TOK"
    for f in tokenizer.json tokenizer_config.json; do
        curl -sfL --max-time 600 -o "$TOK/$f" "https://huggingface.co/Qwen/Qwen3.6-35B-A3B/resolve/main/$f" \
            || { echo "  SKIP tokenizer download failed"; exit 0; }
    done
fi

echo "[1/8] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"

echo "[2/8] the tiny checkpoint, through llama.cpp's converter"
HF="$WORK/hf"
if ! "$PY" tests/qwen35moe_ref.py make "$HF" "$TOK" >"$WORK/make.log" 2>&1 || ! "$PY" tests/qwen35moe_ref.py mtp "$HF" >>"$WORK/make.log" 2>&1; then
    echo "FAIL: could not make the checkpoint:"; tail -5 "$WORK/make.log"; exit 1
fi
for t in f32 q8_0; do
    if ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$HF" --outtype "$t" --outfile "$WORK/tiny-$t.gguf") >"$WORK/conv-$t.log" 2>&1; then
        echo "FAIL: llama.cpp could not convert ($t):"; tail -5 "$WORK/conv-$t.log"; exit 1
    fi
done
M="$WORK/tiny-f32.gguf"
Q="$WORK/tiny-q8_0.gguf"
ok "made and converted (f32, q8_0, the MTP block in the file)"

# logits_close <ours> <ref> <tolerance, of the span>
logits_close() {
    "$PY" - "$1" "$2" "$3" <<'PYEOF'
import sys, numpy as np
# (explicit checks, not assert: python -O would strip those and pass)
def fail(m):
    print("    " + m); sys.exit(1)
a = np.loadtxt(sys.argv[1], ndmin=1); b = np.loadtxt(sys.argv[2], ndmin=1); tol = float(sys.argv[3])
if a.ndim != 1 or b.ndim != 1 or a.size == 0 or a.shape != b.shape:
    fail("logits shapes: ours %s, reference %s (want one non-empty vector each, of one length)" % (a.shape, b.shape))
span = b.max() - b.min()
d = np.abs(a-b).max()
print("    max delta %.3g (span %.3g)" % (d, span))
if a.argmax() != b.argmax(): fail("argmax differs")
if list(np.argsort(-a)[:5]) != list(np.argsort(-b)[:5]): fail("top-5 differ")
if not d < span*tol: fail("max delta %g vs span %g" % (d, span))
PYEOF
}
ntok() { "$NL" tokenize "$M" "$1" | wc -w; }
# (float32 against float32 through 8 layers: 2e-5 of the span — the
# result is within a few 1e-7)
parity() {
    local label="$1" prompt="$2" n="$3" ids ref_ids ref_txt our_txt be
    ids=$("$NL" tokenize "$M" "$prompt")
    "$PY" tests/qwen35moe_ref.py logits "$HF" "$ids" > "$WORK/ref.logits" 2>/dev/null
    "$NL" logits "$M" "$prompt" --ctx 2048 > "$WORK/ours.logits"
    logits_close "$WORK/ours.logits" "$WORK/ref.logits" 2e-5 && ok "$label: logits match transformers" || bad "$label: logits parity"
    NURL_GPU=cpu "$NL" logits "$M" "$prompt" --ctx 2048 > "$WORK/cpu.logits"
    logits_close "$WORK/cpu.logits" "$WORK/ref.logits" 2e-5 && ok "$label: logits match transformers (CPU backend)" || bad "$label: logits parity (CPU backend)"
    [ "$n" -gt 0 ] || return 0
    # (each step must succeed and give text: two empty strings, from two
    # failed runs, would compare equal)
    if ! ref_ids=$("$PY" tests/qwen35moe_ref.py greedy "$HF" "$ids" "$n" 2>"$WORK/greedy.err") || [ -z "$ref_ids" ]; then
        bad "$label: transformers' greedy run failed"; tail -3 "$WORK/greedy.err"; return 0
    fi
    # (word splitting wanted: the ids are separate arguments)
    # shellcheck disable=SC2086
    if ! ref_txt=$("$NL" detok "$M" $ref_ids) || [ -z "$ref_txt" ]; then
        bad "$label: detok of transformers' ids failed or gave no text"; return 0
    fi
    for be in default cpu; do
        if ! our_txt=$(set -o pipefail; if [ "$be" = cpu ]; then export NURL_GPU=cpu; fi
                "$NL" run "$M" "$prompt" -n "$n" --temp 0 --ctx 2048 --draft 0 | grep -v '^\[run\]') || [ -z "$our_txt" ]; then
            bad "$label: our greedy run failed or gave no text ($be backend)"; continue
        fi
        if [ "$our_txt" = "$ref_txt" ]; then ok "$label: $n-token greedy text == transformers' ($be backend)"; else
            bad "$label: greedy parity ($be backend)"; echo "    ours: $our_txt"; echo "    ref : $ref_txt"; fi
    done
}

echo "[3/8] a short prompt, a longer one, one past a prefill chunk"
SHORT="The capital of France is"
parity "short prompt" "$SHORT" 16
LONG="In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion, on special relativity, and on the equivalence of mass and energy. Each of them answered a question that had puzzled physicists for years. A century later, the photoelectric effect underlies every digital camera, Brownian motion is the basis of how we model diffusion in cells and markets, and special relativity is corrected for in every GPS receiver. The fourth paper gave us the most famous equation in science, and together they"
parity "long prompt ($(ntok "$LONG") tokens)" "$LONG" 12
BIG=""
for i in 1 2 3 4 5 6 7 8 9; do BIG="$BIG Section $i. $LONG"; done
N=$(ntok "$BIG"); [ "$N" -gt 512 ] && ok "the big prompt is $N tokens (more than one 512-position chunk)" || bad "big prompt only $N tokens"
parity "big prompt" "$BIG" 8

echo "[4/8] q8_0"
for P in "$LONG" "$BIG"; do
    "$PY" tests/qwen35moe_ref.py logits "$HF" "$("$NL" tokenize "$Q" "$P")" q8_0 > "$WORK/ref.logits" 2>/dev/null
    NURLLAMA_G8=0 "$NL" logits "$Q" "$P" > "$WORK/q8.logits"
    logits_close "$WORK/q8.logits" "$WORK/ref.logits" 2e-4 && ok "q8_0 ($(ntok "$P") tokens): logits match transformers on the q8_0 weights" || bad "q8_0 parity ($(ntok "$P") tokens)"
    # (CUDA's int8 prefill GEMM rounds x to int8 as llama.cpp's MMQ does:
    # a few thousandths of the span)
    "$NL" logits "$Q" "$P" > "$WORK/q8g.logits"
    logits_close "$WORK/q8g.logits" "$WORK/ref.logits" 1e-2 && ok "q8_0 ($(ntok "$P") tokens): the default path's logits too" || bad "q8_0 default path ($(ntok "$P") tokens)"
done

echo "[5/8] the routed experts streamed through the expert cache"
for MX in "$M" "$Q"; do
    TAG=$(basename "$MX" .gguf)
    "$NL" logits "$MX" "$BIG" > "$WORK/whole.logits"
    WT=$("$NL" run "$MX" "$LONG" -n 16 --temp 0 --draft 0 2>/dev/null)
    for S in 3 6; do
        NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=$S "$NL" logits "$MX" "$BIG" > "$WORK/slots.logits" 2>"$WORK/slots.err"
        if ! grep -q "routed experts: $S of " "$WORK/slots.err"; then bad "$TAG, $S slots: the expert cache did not run"; continue; fi
        cmp -s "$WORK/whole.logits" "$WORK/slots.logits" && ok "$TAG, $S slots: the big prompt's logits are the all-resident run's, byte for byte" || bad "$TAG, $S slots: logits differ from the all-resident run"
        ST=$(NURLLAMA_EXPERT_SLOTS=$S "$NL" run "$MX" "$LONG" -n 16 --temp 0 --draft 0 2>/dev/null)
        [ -n "$WT" ] && [ "$ST" = "$WT" ] && ok "$TAG, $S slots: the greedy text is the all-resident run's" || { bad "$TAG, $S slots: greedy text differs"; echo "    whole: $WT"; echo "    slots: $ST"; }
    done
done

# The file read past the page cache, a layer's misses through the queue: the
# same logits and text, whatever the RAM level holds, and the counters say it
# was done.
NEXP=16  # (the tiny checkpoint's, a layer)
for BE in default cpu; do
    if [ $BE = default ]; then unset NURL_GPU; else export NURL_GPU=$BE; fi
    "$NL" logits "$Q" "$BIG" > "$WORK/whole.logits"
    WT=$("$NL" run "$Q" "$BIG" -n 16 --temp 0 --draft 0 2>/dev/null)
    for S in $((2 * NEXP)) $((2 * NEXP + 1)) $((3 * NEXP)); do
        for R in 0 1 64; do
            NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_DIRECT=1 NURLLAMA_EXPERT_RAM=$R NURLLAMA_EXPERT_SLOTS=$S "$NL" logits "$Q" "$BIG" > "$WORK/slots.logits" 2>"$WORK/slots.err"
            ST=$(NURLLAMA_EXPERT_DIRECT=1 NURLLAMA_EXPERT_RAM=$R NURLLAMA_EXPERT_SLOTS=$S "$NL" run "$Q" "$BIG" -n 16 --temp 0 --draft 0 2>/dev/null)
            QD=$(sed -n 's/.*\[experts\].* queued=\([0-9]*\).*/\1/p' "$WORK/slots.err" | tail -1)
            if ! grep -q "routed experts: $S of " "$WORK/slots.err"; then bad "direct reads, $BE, $S slots, $R MiB: the expert cache did not run"
            elif [ "${QD:-0}" -lt 1 ]; then bad "direct reads, $BE, $S slots, $R MiB: nothing was queued"; tail -2 "$WORK/slots.err"
            elif ! cmp -s "$WORK/whole.logits" "$WORK/slots.logits"; then bad "direct reads, $BE, $S slots, $R MiB: logits differ from the all-resident run"
            elif [ -z "$WT" ] || [ "$ST" != "$WT" ]; then bad "direct reads, $BE, $S slots, $R MiB: greedy text differs"
            else ok "direct reads, $BE, $S slots, $R MiB of RAM: the all-resident run's logits and text ($QD queued)"; fi
        done
    done
done
unset NURL_GPU

echo "[6/8] more experts than 256 (Qwen3.5-397B-A17B has 512)"
# (the router once held 256 scores a position: past them its picks were
# wrong — a checked kernel stores nothing out of range, and reads clamp)
HF3="$WORK/hf300"
if ! "$PY" tests/qwen35moe_ref.py make "$HF3" "$TOK" 300 8 >"$WORK/make3.log" 2>&1 || ! "$PY" tests/qwen35moe_ref.py mtp "$HF3" >>"$WORK/make3.log" 2>&1 \
    || ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$HF3" --outtype f32 --outfile "$WORK/tiny300-f32.gguf") >"$WORK/conv3.log" 2>&1; then
    bad "could not make the 300-expert checkpoint"; tail -3 "$WORK/make3.log" "$WORK/conv3.log"
else
    M3="$WORK/tiny300-f32.gguf"
    # (parity reads the checkpoint and its GGUF from M and HF)
    M0="$M"; HF0="$HF"; M="$M3"; HF="$HF3"
    parity "300 experts, 8 a token, short prompt" "$SHORT" 12
    parity "300 experts, 8 a token, big prompt" "$BIG" 8
    M="$M0"; HF="$HF0"
fi

echo "[7/8] the MTP block"
# (the block drafts on CUDA only: on a host backend it is not loaded —
# README, *Drafts* — so there the test holds that, and the CUDA checks are
# not run. A host backend is the one that gives NURL_GPU=cpu's device.)
DEVL=$(NURLLAMA_VERBOSE=1 "$NL" run "$M" "x" -n 1 --temp 0 --draft 0 2>&1 >/dev/null | grep '^\[nurllama\] device:')
HOSTL=$(NURL_GPU=cpu NURLLAMA_VERBOSE=1 "$NL" run "$M" "x" -n 1 --temp 0 --draft 0 2>&1 >/dev/null | grep '^\[nurllama\] device:')
if [ -z "$DEVL" ]; then
    bad "the device in use could not be told (no device line)"
elif [ "$DEVL" = "$HOSTL" ]; then
    echo "  (${DEVL#\[nurllama\] }: a host backend; the CUDA-only MTP checks are not run)"
    if "$NL" spec "$M" "$SHORT" -n 8 --ctx 2048 >/dev/null 2>"$WORK/mtp-host.err"; then bad "the host backend drafted (the README says it does not)"; else
        grep -q "no MTP block" "$WORK/mtp-host.err" && ok "the host backend leaves the MTP block unloaded, and spec says so" || bad "host backend spec: $(tail -1 "$WORK/mtp-host.err")"
    fi
    NURL_GPU=cpu "$NL" run "$M" "$SHORT" -n 8 --temp 0 --ctx 2048 >/dev/null 2>&1 && ok "run decodes without it on the host backend" || bad "run failed on the host backend"
else
    # (spec decodes with the MTP block or refuses: it runs, and without the
    # block — NURLLAMA_MTP=0 leaves it on disk — it says there is none)
    if "$NL" spec "$M" "$SHORT" -n 8 --ctx 2048 >/dev/null 2>"$WORK/mtp.err" && grep -q "drafts accepted a step" "$WORK/mtp.err"; then
        ok "the file's MTP block loads and drafts"; else bad "the MTP block did not draft"; tail -3 "$WORK/mtp.err"; fi
    if NURLLAMA_MTP=0 "$NL" spec "$M" "$SHORT" -n 8 --ctx 2048 >/dev/null 2>"$WORK/mtp-off.err"; then bad "NURLLAMA_MTP=0 still drafts"; else
        grep -q "no MTP block" "$WORK/mtp-off.err" && ok "NURLLAMA_MTP=0 leaves it off" || bad "NURLLAMA_MTP=0: $(tail -1 "$WORK/mtp-off.err")"
    fi
    # The block's own numbers: its logits after a prompt (the cache filled
    # as a drafting decoder fills it, then one draft from the last row)
    # against the torch forward of mtp.fc, the pre-fc norms, the MTP layer
    # with its MoE, and mtp.norm (qwen35moe_ref.py mtplogits) — the random
    # drafts below are all rejected, so the text checks cannot see a wrong
    # number in the block
    for P in "$SHORT" "$LONG" "$BIG"; do
        ids=$("$NL" tokenize "$M" "$P")
        n=$(echo $ids | wc -w)
        "$PY" tests/qwen35moe_ref.py mtplogits "$HF" "$ids" > "$WORK/ref.logits" 2>/dev/null
        # shellcheck disable=SC2086
        "$NL" mtplogits "$M" $ids > "$WORK/mtp.logits" 2>"$WORK/mtp.err" || { bad "mtplogits ($n tokens) failed"; tail -2 "$WORK/mtp.err"; continue; }
        logits_close "$WORK/mtp.logits" "$WORK/ref.logits" 2e-5 && ok "MTP block ($n tokens): its logits match the torch reference" || bad "MTP block ($n tokens): logits parity"
    done
    if [ -n "${M3:-}" ]; then
        ids=$("$NL" tokenize "$M3" "$LONG")
        "$PY" tests/qwen35moe_ref.py mtplogits "$HF3" "$ids" > "$WORK/ref.logits" 2>/dev/null
        # shellcheck disable=SC2086
        if "$NL" mtplogits "$M3" $ids > "$WORK/mtp.logits" 2>"$WORK/mtp.err"; then
            logits_close "$WORK/mtp.logits" "$WORK/ref.logits" 2e-5 && ok "MTP block, 300 experts: its logits match the torch reference" || bad "MTP block, 300 experts: logits parity"
        else bad "mtplogits (300 experts) failed"; tail -2 "$WORK/mtp.err"; fi
    fi
    # (the tap's positions are the ids but the last: as many as the context
    # holds pass, one more is refused — not a panic in the rotary upload)
    CTXN=4096
    many=$(yes 1234 | head -n $((CTXN + 1)) | tr '\n' ' ')
    # shellcheck disable=SC2086
    "$NL" mtplogits "$M" $many > /dev/null 2>"$WORK/mtp-ctx.err" && ok "mtplogits: $CTXN positions, the whole context, pass" || { bad "mtplogits: $CTXN positions failed"; tail -2 "$WORK/mtp-ctx.err"; }
    # shellcheck disable=SC2086
    if "$NL" mtplogits "$M" $many 1234 > /dev/null 2>"$WORK/mtp-ctx.err"; then bad "mtplogits: $((CTXN + 1)) positions passed"; else
        grep -q "positions, but the context holds $CTXN" "$WORK/mtp-ctx.err" && ok "mtplogits: $((CTXN + 1)) positions are refused with the context's size" || { bad "mtplogits: $((CTXN + 1)) positions: $(tail -1 "$WORK/mtp-ctx.err")"; }
    fi
    # spec_same <label> <model> <prompt> <n>: greedy, drafting 1 and 3 a step
    # == the plain decode (drafting off); prints the last run's acceptance
    spec_same() {
        local label="$1" model="$2" prompt="$3" n="$4" k plain
        plain=$("$NL" run "$model" "$prompt" -n "$n" --temp 0 --ctx 4096 --draft 0 2>/dev/null)
        [ -n "$plain" ] || { bad "$label: the plain decode gave nothing"; return; }
        for k in 1 3; do
            if [ "$("$NL" spec "$model" "$prompt" -n "$n" --draft "$k" --ctx 4096 2>"$WORK/spec.err")" = "$plain" ]; then
                ok "$label: drafting $k a step, the greedy text is the plain decode's ($(grep -o '([0-9.]* drafts accepted a step)' "$WORK/spec.err"))"
            else bad "$label: drafting $k a step changed the greedy text"; fi
        done
    }
    spec_same "short prompt" "$M" "$SHORT" 24
    spec_same "long prompt" "$M" "$LONG" 24
    spec_same "big prompt (past a prefill chunk)" "$M" "$BIG" 16
    spec_same "q8_0, long prompt" "$Q" "$LONG" 24
    if [ -n "${QWEN35MOE_MODEL:-}" ]; then
        spec_same "QWEN35MOE_MODEL" "$QWEN35MOE_MODEL" "Write a Python function that checks whether a number is prime." 128
        A=$(grep -o '[0-9.]* drafts accepted a step' "$WORK/spec.err" | cut -d' ' -f1)
        awk -v a="${A:-0}" 'BEGIN { exit !(a > 0.5) }' && ok "QWEN35MOE_MODEL: drafting 3, $A of them kept a step" || bad "QWEN35MOE_MODEL: only ${A:-0} drafts kept a step"
    else
        echo "  SKIP the accepting side (QWEN35MOE_MODEL=<a qwen35moe GGUF with its MTP block>)"
    fi
fi

echo "[8/8] --ctx max on a device the experts do not fit: the context first"
# (the context was sized with every routed expert counted on the device:
# a model whose experts do not fit loaded with the 256-position floor, too
# short for a chat's system prompt. Now the context is reserved first, up
# to 32768 positions, and the expert cache takes what is left. A smaller
# device is made of a larger one with NURLLAMA_DEVICE_MIB; the checkpoint
# has 1.2 GB of f32 experts, a context of 65536, and ~9.5 KB a position.
# CUDA only: a host backend sizes no context to the device.)
if [ -z "$DEVL" ] || [ "$DEVL" = "$HOSTL" ]; then
    echo "  SKIP (CUDA only: a host backend sizes no context to the device)"
else
    HFB="$WORK/hfbig"
    if ! "$PY" tests/qwen35moe_ref.py make "$HFB" "$TOK" 64 8 2048 65536 >"$WORK/makeb.log" 2>&1 || ! "$PY" tests/qwen35moe_ref.py mtp "$HFB" >>"$WORK/makeb.log" 2>&1 \
        || ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$HFB" --outtype f32 --outfile "$WORK/big-f32.gguf") >"$WORK/convb.log" 2>&1; then
        bad "could not make the big-expert checkpoint"; tail -3 "$WORK/makeb.log" "$WORK/convb.log"
    else
        MB="$WORK/big-f32.gguf"
        # ctxrun <MiB, 0 = the device's own>: the greedy text to $WORK/cx.out,
        # the load's report to $WORK/cx.err; prints the context it loaded with
        ctxrun() {
            NURLLAMA_DEVICE_MIB=$1 NURLLAMA_VERBOSE=1 "$NL" run "$MB" "$LONG" -n 12 --temp 0 --draft 0 --ctx max >"$WORK/cx.out" 2>"$WORK/cx.err"
            echo $? >"$WORK/cx.rc"
            grep -o 'context: [0-9]* positions' "$WORK/cx.err" | grep -o '[0-9]*'
        }
        # (a skip only for want of room, as nurllama's own placement shows
        # it on the unconstrained run — no free-memory reading of ours: the
        # CUDA ordinal nurllama opens is not nvidia-smi's index. A load
        # split across devices, or its experts streamed on one, had no
        # device with the whole bank; a load that fails, a context other
        # than the model's with the bank whole, or one under 4096 with it
        # streamed, is a failure, not a skip)
        C0=$(ctxrun 0); R0=$(cat "$WORK/cx.rc"); cp "$WORK/cx.out" "$WORK/cx0.out"
        if [ "$R0" != 0 ]; then
            bad "unconstrained: the big-expert checkpoint did not run (exit $R0)"; tail -3 "$WORK/cx.err"
        elif grep -q "split: layers" "$WORK/cx.err"; then
            echo "  SKIP (unconstrained: nurllama split the load across devices for want of room on one)"
        elif grep -q "routed experts:" "$WORK/cx.err"; then
            if [ "${C0:-0}" -ge 4096 ]; then
                echo "  SKIP (unconstrained: no room for the whole expert bank on the device; it streamed them, context $C0)"
            else bad "unconstrained, the experts streamed: context ${C0:-none} (want at least 4096)"; tail -2 "$WORK/cx.err"; fi
        elif [ "${C0:-0}" != 65536 ]; then
            bad "unconstrained, the experts whole on one device: context ${C0:-none} (want 65536)"; tail -2 "$WORK/cx.err"
        else
            ok "unconstrained: the experts whole and the model's whole context (65536)"
            # (2000 MiB: the experts whole leave no context; 32768 positions
            # and a cache of the rest fit)
            C=$(ctxrun 2000)
            XS=$(grep -o 'routed experts: [0-9]* of 512' "$WORK/cx.err" | grep -o '[0-9]* of' | grep -o '[0-9]*')
            if [ "${C:-0}" = 32768 ] && [ "${XS:-0}" -ge 64 ] && [ "$XS" -lt 512 ]; then
                ok "2000 MiB: context 32768, the expert cache $XS of 512 experts"
            else bad "2000 MiB: context ${C:-none}, expert cache ${XS:-none} (want 32768, and 64-511 experts)"; tail -2 "$WORK/cx.err"; fi
            [ -s "$WORK/cx.out" ] && cmp -s "$WORK/cx0.out" "$WORK/cx.out" && ok "2000 MiB: the greedy text is the unconstrained run's" || bad "2000 MiB: greedy text differs"
            # (1600 MiB: less than 32768 positions beside a token's experts in
            # every layer, more than 4096)
            C=$(ctxrun 1600)
            if [ "${C:-0}" -ge 4096 ] && [ "$C" -lt 32768 ] && grep -q "routed experts:" "$WORK/cx.err"; then
                ok "1600 MiB: context $C (at least 4096), the experts streamed"
            else bad "1600 MiB: context ${C:-none} (want 4096-32767, the experts streamed)"; tail -2 "$WORK/cx.err"; fi
            [ -s "$WORK/cx.out" ] && cmp -s "$WORK/cx0.out" "$WORK/cx.out" && ok "1600 MiB: the greedy text is the unconstrained run's" || bad "1600 MiB: greedy text differs"
            # (1000 MiB: not even 4096 positions beside the fewest experts a
            # token needs — refused, not loaded with a 256-position context)
            C=$(ctxrun 1000)
            if [ -n "$C" ]; then bad "1000 MiB: loaded with context $C (want it refused)"; else
                grep -q "does not hold this model's weights, a context of 4096 positions" "$WORK/cx.err" && ok "1000 MiB: refused, naming the context it needs" || bad "1000 MiB: $(tail -1 "$WORK/cx.err")"
            fi
        fi
    fi
fi

echo "== nurllama qwen35moe tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
