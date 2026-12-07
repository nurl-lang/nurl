#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/gemma4_test.sh — proof of the gemma4 architecture (Gemma 4: HF
#  `gemma4_text`, the 26B-A4B mixture-of-experts shape).
#
#  gemma4 mixes sliding and full attention layers that differ in head
#  width, KV head count, RoPE base and rotary span (a full layer rotates a
#  quarter of its head, the "proportional" RoPE llama.cpp writes as
#  rope_freqs); a full layer's V is its raw K; every layer runs a dense
#  GeGLU MLP AND a softmax-routed MoE beside it, each with its own norms,
#  and scales its output by a learnt scalar; the logits are soft-capped.
#  Every one of these can be wrong while the model still produces fluent
#  text, so the reference is HF transformers' own Gemma4ForCausalLM in
#  float32, on a tiny random checkpoint (tests/gemma4_ref.py) that
#  llama.cpp's converter turns into the GGUF nurllama reads — the path a
#  published Gemma 4 GGUF took:
#    1. a short prompt: final-position logits (same argmax, same top-5,
#       delta small against the span) and a 12-token greedy continuation
#    2. a prompt past the sliding window (6), and one past a prefill chunk
#       (64 positions)
#    3. the same checkpoint at q8_0, against transformers running the
#       weights as q8_0 stores them (a random MoE re-routes on any change,
#       so the f32 model is no reference for it); and where the backend
#       has the int8 prefill GEMM (CUDA), that GEMM against transformers
#       rounding x to int8 as it does
#    4. the gemma4 tokenizer gives HF's ids, after the BOS llama.cpp's
#       gemma4 tokenizer always adds (HF's tokenizer.json adds none)
#    5. the chat template: conversations render byte-identical to HF's
#       apply_chat_template with Gemma 4's own template (bos aside: the
#       tokenizer adds it), thinking on and off, and the GGUF's template
#       selects the gemma4 style
#    6. the dense shape (31B's): no MoE block, every layer its own v_proj
#
#  Needs python3 with torch + transformers >= 5.20 (Gemma4), the llama.cpp
#  source tree for its converter (LLAMA_CPP=/path/to/llama.cpp), and the
#  Gemma 4 tokenizer files (GEMMA4_TOKENIZER_DIR with tokenizer.json,
#  tokenizer_config.json and chat_template.jinja — or NURL_NET_TESTS=1 to
#  fetch them). SKIPs without them.
#
#  Run from the package dir:  ./tests/gemma4_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"

WORK="$(mktemp -d -t nurllama-gemma4.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! "$PY" -c 'import numpy, torch; from transformers import Gemma4ForCausalLM' >/dev/null 2>&1; then
    echo "  SKIP (python3 with numpy, torch and transformers with Gemma4 required)"; exit 0
fi
if [ -z "${LLAMA_CPP:-}" ] || [ ! -f "$LLAMA_CPP/convert_hf_to_gguf.py" ]; then
    echo "  SKIP (set LLAMA_CPP to a llama.cpp source tree, for its converter)"; exit 0
fi
TOK="${GEMMA4_TOKENIZER_DIR:-}"
if [ -z "$TOK" ]; then
    if [ "${NURL_NET_TESTS:-0}" != 1 ] || ! command -v curl >/dev/null 2>&1; then
        echo "  SKIP (set GEMMA4_TOKENIZER_DIR, or NURL_NET_TESTS=1 with curl)"; exit 0
    fi
    TOK="$WORK/tok"; mkdir -p "$TOK"
    for f in tokenizer.json tokenizer_config.json chat_template.jinja; do
        curl -sfL --max-time 600 -o "$TOK/$f" "https://huggingface.co/google/gemma-4-26B-A4B-it/resolve/main/$f" \
            || { echo "  SKIP tokenizer download failed"; exit 0; }
    done
fi

echo "[1/7] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"

echo "[2/7] the tiny checkpoint, through llama.cpp's converter"
HF="$WORK/hf"
if ! "$PY" tests/gemma4_ref.py make "$HF" "$TOK" >"$WORK/make.log" 2>&1; then
    echo "FAIL: could not make the checkpoint:"; tail -5 "$WORK/make.log"; exit 1
fi
for t in f32 q8_0; do
    if ! "$PY" "$LLAMA_CPP/convert_hf_to_gguf.py" "$HF" --outtype "$t" --outfile "$WORK/tiny-$t.gguf" >"$WORK/conv-$t.log" 2>&1; then
        echo "FAIL: llama.cpp could not convert ($t):"; tail -5 "$WORK/conv-$t.log"; exit 1
    fi
done
M="$WORK/tiny-f32.gguf"
ok "made and converted (f32, q8_0)"

# logits + greedy parity for one prompt
parity() {
    local label="$1" prompt="$2" n="$3"
    local ids ref_ids ref_txt our_txt
    ids=$("$NL" tokenize "$M" "$prompt")
    "$NL" logits "$M" "$prompt" > "$WORK/ours.logits"
    "$PY" tests/gemma4_ref.py logits "$HF" "$ids" > "$WORK/ref.logits" 2>/dev/null
    "$PY" - "$WORK" <<'PYEOF' && ok "$label: logits match transformers (same argmax + top-5)" || bad "$label: logits parity"
import sys, numpy as np
w = sys.argv[1]
a = np.loadtxt(w+'/ours.logits'); b = np.loadtxt(w+'/ref.logits')
span = b.max() - b.min()
d = np.abs(a-b).max()
print("    max delta %.3g (span %.3g)" % (d, span))
assert a.argmax() == b.argmax(), "argmax differs"
assert list(np.argsort(-a)[:5]) == list(np.argsort(-b)[:5]), "top-5 differ"
assert d < span*1e-4, "max delta %g vs span %g" % (d, span)
PYEOF
    ref_ids=$("$PY" tests/gemma4_ref.py greedy "$HF" "$ids" "$n" 2>/dev/null)
    ref_txt=$("$NL" detok "$M" $ref_ids)
    our_txt=$("$NL" run "$M" "$prompt" -n "$n" --temp 0 --ctx 512)
    if [ "$our_txt" = "$ref_txt" ]; then ok "$label: $n-token greedy text == transformers'"; else
        bad "$label: greedy parity"; echo "    ours: $our_txt"; echo "    ref : $ref_txt"; fi
}
ntok() { "$NL" tokenize "$M" "$1" | wc -w; }

echo "[3/7] a short prompt, one past the sliding window, one past a prefill chunk"
SHORT="The capital of France is"
N=$(ntok "$SHORT")
[ "$N" -le 6 ] && ok "the short prompt is $N tokens (within the window of 6)" || bad "short prompt is $N tokens"
parity "short prompt" "$SHORT" 12
MID="In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect."
N=$(ntok "$MID")
[ "$N" -gt 6 ] && ok "the mid prompt is $N tokens (past the window of 6)" || bad "mid prompt only $N tokens"
parity "mid prompt" "$MID" 12
LONG="In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion, on special relativity, and on the equivalence of mass and energy. Each of them answered a question that had puzzled physicists for years. A century later, the photoelectric effect underlies every digital camera, Brownian motion is the basis of how we model diffusion in cells and markets, and special relativity is corrected for in every GPS receiver. The fourth paper gave us the most famous equation in science, and together they"
N=$(ntok "$LONG")
[ "$N" -gt 64 ] && ok "the long prompt is $N tokens (more than one 64-position chunk)" || bad "long prompt only $N tokens"
parity "long prompt" "$LONG" 8

echo "[4/7] q8_0"
Q="$WORK/tiny-q8_0.gguf"
# logits_close <ours> <ref> <tolerance, of the span>
logits_close() {
    "$PY" - "$1" "$2" "$3" <<'PYEOF'
import sys, numpy as np
a = np.loadtxt(sys.argv[1]); b = np.loadtxt(sys.argv[2]); tol = float(sys.argv[3])
span = b.max() - b.min()
d = np.abs(a-b).max()
print("    max delta %.3g (span %.3g)" % (d, span))
assert a.argmax() == b.argmax(), "argmax differs"
assert list(np.argsort(-a)[:5]) == list(np.argsort(-b)[:5]), "top-5 differ"
assert d < span*tol, "max delta %g vs span %g" % (d, span)
PYEOF
}
# The weights, on the float path (NURLLAMA_G8=0): every product reads the
# q8_0 blocks exactly as stored, so the result is as close as f32's.
for P in "$SHORT" "$LONG"; do
    NURLLAMA_G8=0 "$NL" logits "$Q" "$P" > "$WORK/q8.logits"
    "$PY" tests/gemma4_ref.py logits "$HF" "$("$NL" tokenize "$Q" "$P")" q8_0 > "$WORK/ref.logits" 2>/dev/null
    logits_close "$WORK/q8.logits" "$WORK/ref.logits" 1e-4 && ok "q8_0 ($(ntok "$P") tokens): logits match transformers on the q8_0 weights" || bad "q8_0 parity ($(ntok "$P") tokens)"
done
# The int8 GEMM (CUDA's prefill): x rounded to int8 is part of its result,
# so its reference rounds x where it does (gemma4_ref.py q8_0x8). Against
# the unrounded weights' reference it is off by a tenth of the span here,
# against this one by a few thousandths (rounding ties x's float error
# tips, magnified). A backend without it computes what the float path did.
# (The kernel itself is held to f32 precision against the same rounding,
# product by product, in quant_mv_test.)
for P in "$MID" "$LONG"; do
    "$NL" logits "$Q" "$P" > "$WORK/q8.logits"
    NURLLAMA_G8=0 "$NL" logits "$Q" "$P" > "$WORK/q8f.logits"
    if cmp -s "$WORK/q8.logits" "$WORK/q8f.logits"; then
        echo "  SKIP the int8 GEMM ($(ntok "$P") tokens): not on this backend"; continue
    fi
    "$PY" tests/gemma4_ref.py logits "$HF" "$("$NL" tokenize "$Q" "$P")" q8_0x8 > "$WORK/ref.logits" 2>"$WORK/ref.err" || { bad "int8 GEMM reference: $(tail -1 "$WORK/ref.err")"; continue; }
    logits_close "$WORK/q8.logits" "$WORK/ref.logits" 5e-3 && ok "int8 GEMM ($(ntok "$P") tokens): logits match transformers rounding x as it does" || bad "int8 GEMM parity ($(ntok "$P") tokens)"
done

echo "[5/7] the gemma4 tokenizer vs HF"
if "$PY" -c 'import tokenizers' >/dev/null 2>&1; then
    for S in "The capital of France is" "  two  spaces
and a newline

" "Hyvää päivää, mitä kuuluu?" "中文和English混合" "emoji 😀🎉 ok" "𝔘𝔫𝔦𝔠𝔬𝔡𝔢" "x = f(42) + 3.14159;" "<|turn>user
hi<turn|>" "$(printf 'tab\there')"; do
        O=$("$NL" tokenize "$M" "$S")
        R=$("$PY" -c "import sys;from tokenizers import Tokenizer;t=Tokenizer.from_file(sys.argv[1]);print(' '.join(map(str,[2]+t.encode(sys.argv[2], add_special_tokens=False).ids)))" "$TOK/tokenizer.json" "$S")
        [ "$O" = "$R" ] && ok "ids == HF for: $(printf %q "$S")" || { bad "ids differ for: $(printf %q "$S")"; echo "    ours: $O"; echo "    hf  : $R"; }
    done
else
    echo "  SKIP (python3 tokenizers)"
fi

echo "[6/7] the chat template vs HF apply_chat_template"
# (HF's prompt opens with the template's bos_token; nurllama's tokenizer
# adds BOS, so its rendered prompt starts after it)
CHATS="$WORK/chats"; mkdir -p "$CHATS"
"$PY" -c 'import json,sys
for i, c in enumerate(json.load(open(sys.argv[1], encoding="utf-8"))):
    json.dump(c, open("%s/%d.json" % (sys.argv[2], i), "w", encoding="utf-8"), ensure_ascii=False)' tests/gemma4_chats.json "$CHATS"
NCHATS=$(ls "$CHATS" | wc -l)
same=0
for i in $(seq 0 $((NCHATS - 1))); do
    "$PY" tests/chat_ref.py "$TOK" "$TOK/chat_template.jinja" "$CHATS/$i.json" > "$WORK/ref.raw" 2>"$WORK/ref.err"
    "$PY" -c 'import sys
t = open(sys.argv[1], encoding="utf-8").read()
assert t.startswith("<bos>"), "no <bos>"
sys.stdout.buffer.write(t[5:].encode("utf-8"))' "$WORK/ref.raw" > "$WORK/ref.txt" 2>>"$WORK/ref.err"
    "$NL" chat-template "$M" "$CHATS/$i.json" > "$WORK/ours.txt"
    if [ -s "$WORK/ref.txt" ] && cmp -s "$WORK/ref.txt" "$WORK/ours.txt"; then same=$((same+1)); else
        echo "    conversation $i differs:"; echo "    ref: $(head -c 400 "$WORK/ref.txt")"; echo "    our: $(head -c 400 "$WORK/ours.txt")"; tail -2 "$WORK/ref.err"; fi
done
[ "$same" = "$NCHATS" ] && ok "$NCHATS conversations byte-identical to HF (style from the GGUF's own template)" || bad "gemma4 template ($same/$NCHATS)"

echo "[7/7] the dense shape (no MoE block, a v_proj on every layer)"
HF="$WORK/hf-dense"
if "$PY" tests/gemma4_ref.py make "$HF" "$TOK" dense >"$WORK/make-dense.log" 2>&1     && "$PY" "$LLAMA_CPP/convert_hf_to_gguf.py" "$HF" --outtype f32 --outfile "$WORK/dense-f32.gguf" >"$WORK/conv-dense.log" 2>&1; then
    M="$WORK/dense-f32.gguf"
    ok "dense: made and converted"
    parity "dense, mid prompt" "$MID" 12
else
    bad "dense: could not make or convert the checkpoint"; tail -5 "$WORK/make-dense.log" "$WORK/conv-dense.log"
fi

echo "== nurllama gemma4 tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
