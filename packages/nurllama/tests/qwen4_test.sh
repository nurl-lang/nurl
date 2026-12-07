#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/qwen4_test.sh — proof of the qwen4exp architecture (Qwen4: HF
#  `qwen4_exp_text`, Qwen4-35B-A3B).
#
#  Qwen4 replaces every layer norm with hyper-connections (four residual
#  streams, each block reading a gated mix of them and writing back into
#  all of them), puts the QSA indexer on its full attention layers (past a
#  token budget a position attends only the blocks it scores best and its
#  incomplete tail), gates a shared expert beside a softmax-routed MoE on
#  every layer, gates its DeltaNet output by a sigmoid, and hashes token
#  n-grams into a table it reads on one layer (PLE) through a dilated
#  causal conv. Each of them can be wrong while the model still produces
#  text, so the reference is HF transformers' own Qwen4ExpForCausalLM in
#  float32, on a tiny random checkpoint (tests/qwen4_ref.py) that
#  llama.cpp's converter turns into the GGUF nurllama reads:
#    1. a short prompt (inside the QSA budget of 16 tokens), one past it,
#       one far past it, and one past a prefill chunk (512 positions):
#       final-position logits on the default backend and on the CPU backend
#       (same argmax, same top-5, delta small against the span)
#    2. greedy continuations on the default backend (short, mid and long
#       prompts), text-identical
#    3. the same checkpoint at q8_0 on the default backend, mid and long
#       prompts' logits, against transformers running the weights as q8_0
#       stores them, on the float path (NURLLAMA_G8=0) and the default one
#       (CUDA's int8 prefill GEMM rounds x)
#    4. the tokenizer gives HF's ids (Qwen4's split is Qwen3.5's)
#
#  The CPU backend runs the logits of 1 here, not a greedy decode: its
#  decode of the hybrid (DeltaNet) layers — AGORA-1147, fixed — is checked
#  by tests/qwen35_test.sh.
#
#  Needs python3 (PYTHON=…) with torch + transformers >= 5.17 (Qwen4Exp),
#  the llama.cpp source tree for its converter (LLAMA_CPP=/path/to/llama.cpp),
#  and Qwen4's tokenizer-compat files (QWEN4_TOKENIZER_DIR with
#  tokenizer.json and tokenizer_config.json — or NURL_NET_TESTS=1 to fetch
#  them). SKIPs without them.
#
#  Run from the package dir:  ./tests/qwen4_test.sh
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

WORK="$(mktemp -d -t nurllama-qwen4.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! "$PY" -c 'import numpy, torch; from transformers import Qwen4ExpForCausalLM' >/dev/null 2>&1; then
    echo "  SKIP (python3 with numpy, torch and transformers with Qwen4Exp required — PYTHON=…)"; exit 0
fi
if [ -z "${LLAMA_CPP:-}" ] || [ ! -f "$LLAMA_CPP/convert_hf_to_gguf.py" ]; then
    echo "  SKIP (set LLAMA_CPP to a llama.cpp source tree, for its converter)"; exit 0
fi
TOK="${QWEN4_TOKENIZER_DIR:-}"
if [ -z "$TOK" ]; then
    if [ "${NURL_NET_TESTS:-0}" != 1 ] || ! command -v curl >/dev/null 2>&1; then
        echo "  SKIP (set QWEN4_TOKENIZER_DIR, or NURL_NET_TESTS=1 with curl)"; exit 0
    fi
    TOK="$WORK/tok"; mkdir -p "$TOK"
    for f in tokenizer.json tokenizer_config.json chat_template.jinja; do
        curl -sfL --max-time 600 -o "$TOK/$f" "https://huggingface.co/Qwen/Qwen4-35B-A3B/resolve/main/tokenizer-compat/$f" \
            || { echo "  SKIP tokenizer download failed"; exit 0; }
    done
fi

echo "[1/5] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"

echo "[2/5] the tiny checkpoint, through llama.cpp's converter"
HF="$WORK/hf"
if ! "$PY" tests/qwen4_ref.py make "$HF" "$TOK" >"$WORK/make.log" 2>&1; then
    echo "FAIL: could not make the checkpoint:"; tail -5 "$WORK/make.log"; exit 1
fi
# The converter reads the config through transformers, which renames the
# full layers' type to qwen_sparse_attention — and then it writes no QSA
# compress ratio (the published GGUFs carry 4). Handed the config.json as
# it is (a model_type transformers does not know), it reads the file.
CONV="$WORK/conv"; mkdir -p "$CONV"
for f in "$HF"/*; do ln -s "$f" "$CONV/"; done
rm "$CONV/config.json"
"$PY" -c 'import json,sys; c=json.load(open(sys.argv[1])); c["model_type"]="qwen4_exp_text_raw"; json.dump(c, open(sys.argv[2], "w"), indent=2)' "$HF/config.json" "$CONV/config.json"
for t in f32 q8_0; do
    if ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$CONV" --no-mtp --outtype "$t" --outfile "$WORK/tiny-$t.gguf") >"$WORK/conv-$t.log" 2>&1; then
        echo "FAIL: llama.cpp could not convert ($t):"; tail -5 "$WORK/conv-$t.log"; exit 1
    fi
done
M="$WORK/tiny-f32.gguf"
ok "made and converted (f32, q8_0)"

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
# (float32 against float32 through 8 layers of four streams each: a
# position's error compounds through the mixers — 2e-4 of the span)
parity() {
    local label="$1" prompt="$2" n="$3" ids ref_ids ref_txt our_txt
    ids=$("$NL" tokenize "$M" "$prompt")
    "$PY" tests/qwen4_ref.py logits "$HF" "$ids" > "$WORK/ref.logits" 2>/dev/null
    "$NL" logits "$M" "$prompt" --ctx 2048 > "$WORK/ours.logits"
    logits_close "$WORK/ours.logits" "$WORK/ref.logits" 2e-4 && ok "$label: logits match transformers" || bad "$label: logits parity"
    NURL_GPU=cpu "$NL" logits "$M" "$prompt" --ctx 2048 > "$WORK/cpu.logits"
    logits_close "$WORK/cpu.logits" "$WORK/ref.logits" 2e-4 && ok "$label: logits match transformers (CPU backend)" || bad "$label: logits parity (CPU backend)"
    [ "$n" -gt 0 ] || return 0
    # (each step must succeed and give text: two empty strings, from two
    # failed runs, would compare equal)
    if ! ref_ids=$("$PY" tests/qwen4_ref.py greedy "$HF" "$ids" "$n" 2>"$WORK/greedy.err") || [ -z "$ref_ids" ]; then
        bad "$label: transformers' greedy run failed"; tail -3 "$WORK/greedy.err"; return 0
    fi
    # (word splitting wanted: the ids are separate arguments)
    # shellcheck disable=SC2086
    if ! ref_txt=$("$NL" detok "$M" $ref_ids) || [ -z "$ref_txt" ]; then
        bad "$label: detok of transformers' ids failed or gave no text"; return 0
    fi
    if ! our_txt=$(set -o pipefail; "$NL" run "$M" "$prompt" -n "$n" --temp 0 --ctx 2048 | grep -v '^\[run\]') || [ -z "$our_txt" ]; then
        bad "$label: our greedy run failed or gave no text"; return 0
    fi
    if [ "$our_txt" = "$ref_txt" ]; then ok "$label: $n-token greedy text == transformers'"; else
        bad "$label: greedy parity"; echo "    ours: $our_txt"; echo "    ref : $ref_txt"; fi
}

echo "[3/5] inside the QSA budget, past it, far past it, past a prefill chunk"
SHORT="The capital of France is"
N=$(ntok "$SHORT"); [ "$N" -lt 16 ] && ok "the short prompt is $N tokens (inside the budget of 16)" || bad "short prompt is $N tokens"
parity "short prompt" "$SHORT" 12
MID="In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion, and on relativity."
N=$(ntok "$MID"); [ "$N" -ge 20 ] && ok "the mid prompt is $N tokens (past the budget: blocks are selected)" || bad "mid prompt only $N tokens"
parity "mid prompt" "$MID" 12
LONG="In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion, on special relativity, and on the equivalence of mass and energy. Each of them answered a question that had puzzled physicists for years. A century later, the photoelectric effect underlies every digital camera, Brownian motion is the basis of how we model diffusion in cells and markets, and special relativity is corrected for in every GPS receiver. The fourth paper gave us the most famous equation in science, and together they"
parity "long prompt ($(ntok "$LONG") tokens)" "$LONG" 8
BIG=""
for i in 1 2 3 4 5 6 7 8 9; do BIG="$BIG Section $i. $LONG"; done
N=$(ntok "$BIG"); [ "$N" -gt 512 ] && ok "the big prompt is $N tokens (more than one 512-position chunk)" || bad "big prompt only $N tokens"
parity "big prompt" "$BIG" 0

echo "[4/5] q8_0"
Q="$WORK/tiny-q8_0.gguf"
for P in "$MID" "$LONG"; do
    "$PY" tests/qwen4_ref.py logits "$HF" "$("$NL" tokenize "$Q" "$P")" q8_0 > "$WORK/ref.logits" 2>/dev/null
    NURLLAMA_G8=0 "$NL" logits "$Q" "$P" > "$WORK/q8.logits"
    logits_close "$WORK/q8.logits" "$WORK/ref.logits" 2e-4 && ok "q8_0 ($(ntok "$P") tokens): logits match transformers on the q8_0 weights" || bad "q8_0 parity ($(ntok "$P") tokens)"
    # (CUDA's int8 prefill GEMM rounds x to int8 as llama.cpp's MMQ does:
    # a few thousandths of the span here)
    "$NL" logits "$Q" "$P" > "$WORK/q8g.logits"
    logits_close "$WORK/q8g.logits" "$WORK/ref.logits" 1e-3 && ok "q8_0 ($(ntok "$P") tokens): the default path's logits too" || bad "q8_0 default path ($(ntok "$P") tokens)"
done

echo "[5/5] the tokenizer vs HF"
if "$PY" -c 'import tokenizers' >/dev/null 2>&1; then
    for S in "The capital of France is" "  two  spaces
and a newline

" "Hyvää päivää, mitä kuuluu?" "中文和English混合" "emoji 😀🎉 ok" "x = f(42) + 3.14159;" "<|im_start|>user
hi<|im_end|>" "naïve café — déjà vu" "$(printf 'cafe\314\201 decomposed')" "$(printf 'tab\there')" "anjutnya"; do
        # (both must succeed: two failed runs' empty outputs compare equal)
        if ! O=$("$NL" tokenize "$M" "$S"); then bad "our tokenizer failed for: $(printf %q "$S")"; continue; fi
        if ! R=$("$PY" -c "import sys;from tokenizers import Tokenizer;t=Tokenizer.from_file(sys.argv[1]);print(' '.join(map(str,t.encode(sys.argv[2], add_special_tokens=False).ids)))" "$TOK/tokenizer.json" "$S"); then
            bad "HF's tokenizer failed for: $(printf %q "$S")"; continue
        fi
        [ "$O" = "$R" ] && ok "ids == HF for: $(printf %q "$S")" || { bad "ids differ for: $(printf %q "$S")"; echo "    ours: $O"; echo "    hf  : $R"; }
    done
else
    echo "  SKIP (python3 tokenizers)"
fi

echo "== nurllama qwen4 tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
