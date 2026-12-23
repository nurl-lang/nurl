#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/nemochonk_test.sh — the nemochonk architecture (Mistral's
#  NemoChonk) against an independent numpy forward pass
#  (tests/nemochonk_ref.py), on a tiny random model that script writes.
#
#    1. logits     f32 weights, and q8_0 projections with mxfp4 experts:
#                  a short prompt (inside the indexer's top_k) and one past it
#                  that crosses a prefill chunk, on CUDA and the CPU
#                  backend, with the kernels that keep x in f32 (a random
#                  model's router is a coin toss: an int8 x flips experts,
#                  here and in llama.cpp alike)
#    2. text       24 greedy tokens, the reference's
#    3. streaming  the expert cache with few slots: the same logits
#    4. MTP        the block's logits, inside top_k and past it; drafting
#                  leaves the greedy text as it is; a block of another shape
#                  is left off, said so
#    5. chat       the conversations of tests/mistral_chats.json, byte for
#                  byte as the model's own Jinja template renders them (their
#                  `want`; held to the template itself given
#                  NEMOCHONK_TEMPLATE=<chat_template.jinja>, or
#                  NURL_NET_TESTS=1 to fetch it, and python3 with jinja2)
#
#  Needs python3 with numpy (PYTHON=…). SKIPs without it.
#  Run from the package dir:  ./tests/nemochonk_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"

WORK="$(mktemp -d -t nurllama-nemochonk.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done
if ! "$PY" -c 'import numpy' >/dev/null 2>&1; then echo "  SKIP (python3 with numpy required — PYTHON=…)"; exit 0; fi
# (the user's own settings are not the test's)
unset NURLLAMA_KV NURLLAMA_X8 NURLLAMA_G8 NURLLAMA_TC NURLLAMA_EXPERT_SLOTS NURLLAMA_EXPERT_CACHE NURLLAMA_EXPERT_RAM NURLLAMA_MTP NURLLAMA_WEB_MTP

echo "[1/6] build nurllama, make the model"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"
REF="tests/nemochonk_ref.py"
if ! { "$PY" $REF make "$WORK/f32.gguf" f32 && "$PY" $REF make "$WORK/q.gguf" q "$WORK/mtp.gguf"; } 2>"$WORK/make.err"; then
    echo "FAIL: could not make the model:"; tail -5 "$WORK/make.err"; exit 1
fi
SHORT="The capital of France is"
LONG=""; for i in 1 2 3 4 5 6; do LONG="$LONG Section $i. In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion."; done
IS=$("$NL" tokenize "$WORK/f32.gguf" "$SHORT"); IL=$("$NL" tokenize "$WORK/f32.gguf" "$LONG")
NS=$(wc -w <<<"$IS"); NL_=$(wc -w <<<"$IL")
[ "$NS" -le 24 ] && [ "$NL_" -gt 520 ] && ok "a prompt of $NS tokens (top_k is 24) and one of $NL_ (a chunk is 512)" || bad "prompts of $NS and $NL_ tokens"

echo "[2/6] logits against numpy"
for m in f32 q; do
    "$PY" $REF logits "$WORK/$m.gguf" "$IS" > "$WORK/$m.short" &
    "$PY" $REF logits "$WORK/$m.gguf" "$IL" > "$WORK/$m.long" &
    "$PY" $REF greedy "$WORK/$m.gguf" "$IS" 24 > "$WORK/$m.greedy" &
done
"$PY" $REF mtplogits "$WORK/q.gguf" "$WORK/mtp.gguf" "$IS" > "$WORK/mtp.short" &
"$PY" $REF mtplogits "$WORK/q.gguf" "$WORK/mtp.gguf" "$IL" > "$WORK/mtp.long" &
wait
# close <ours> <reference> <tolerance, of the span>
close() {
    "$PY" - "$1" "$2" "$3" <<'PYEOF'
import sys, numpy as np
def fail(m):
    print("    " + m); sys.exit(1)
a = np.loadtxt(sys.argv[1], ndmin=1); b = np.loadtxt(sys.argv[2], ndmin=1); tol = float(sys.argv[3])
if a.ndim != 1 or a.size == 0 or a.shape != b.shape: fail("shapes: ours %s, reference %s" % (a.shape, b.shape))
span = b.max() - b.min(); d = np.abs(a - b).max()
print("    max delta %.3g (span %.3g)" % (d, span))
if not d <= tol * span: fail("over %g of the span" % tol)
if list(np.argsort(-a)[:5]) != list(np.argsort(-b)[:5]): fail("top-5 differ")
PYEOF
}
F32X=(NURLLAMA_G8=0 NURLLAMA_X8=0 NURLLAMA_TC=0 NURLLAMA_KV=f32)
BACKENDS="cpu"; "$NL" run "$WORK/f32.gguf" x -n 1 --temp 0 2>/dev/null >/dev/null
NURLLAMA_VERBOSE=1 "$NL" logits "$WORK/f32.gguf" x --ctx 256 2>&1 >/dev/null | grep -q 'device: .*\(NVIDIA\|GeForce\|Tesla\|RTX\|GTX\)' && BACKENDS="default cpu"
[ "$BACKENDS" = cpu ] && echo "  SKIP CUDA (no device)"
on() { [ "$1" = cpu ] && echo NURL_GPU=cpu || echo NURLLAMA_TEST=1; }
for be in $BACKENDS; do for m in f32 q; do for w in short long; do
    [ $w = short ] && P="$SHORT" || P="$LONG"
    env "$(on $be)" "${F32X[@]}" "$NL" logits "$WORK/$m.gguf" "$P" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
    close "$WORK/o" "$WORK/$m.$w" 2e-5 && ok "$m, $w prompt, $be" || bad "$m, $w prompt, $be"
done; done; done
# (dense layers narrower than the experts, and a latent width whose mxfp4
# rows are not whole words: those go up as f32)
"$PY" $REF make "$WORK/odd.gguf" q "" n_ff=128 ff_exp=256 latent=64 && "$PY" $REF logits "$WORK/odd.gguf" "$IL" > "$WORK/odd.long"
for be in $BACKENDS; do for sl in 0 40; do
    env "$(on $be)" "${F32X[@]}" NURLLAMA_EXPERT_SLOTS=$sl "$NL" logits "$WORK/odd.gguf" "$LONG" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
    close "$WORK/o" "$WORK/odd.long" 2e-5 && ok "other widths, $sl expert slots (0: all resident), $be" || bad "other widths, $sl expert slots, $be"
done; done
# (f32 weights leave only the flash attention and its f16 cache in the way)
if [ "$BACKENDS" != cpu ]; then
    "$NL" logits "$WORK/f32.gguf" "$LONG" --ctx 2048 > "$WORK/o" 2>"$WORK/err"
    close "$WORK/o" "$WORK/f32.long" 3e-3 && ok "f32, long prompt, the default kernels" || bad "f32, long prompt, the default kernels"
fi

echo "[3/6] greedy text"
text() { env "${@:3}" "$NL" run "$WORK/$1.gguf" "$2" -n 24 --temp 0 --ctx 1024 --mtp off 2>/dev/null; }
for be in $BACKENDS; do for m in f32 q; do
    want=$("$NL" detok "$WORK/$m.gguf" $(cat "$WORK/$m.greedy"))
    [ "$(text $m "$SHORT" "$(on $be)" "${F32X[@]}")" = "$want" ] && ok "$m, 24 tokens, $be" || bad "$m, 24 tokens, $be"
done; done

echo "[4/6] the experts streamed (5 used of 300 a layer, 4 such layers)"
for be in $BACKENDS; do for sl in 40 200; do
    env "$(on $be)" "${F32X[@]}" NURLLAMA_EXPERT_SLOTS=$sl NURLLAMA_VERBOSE=1 "$NL" logits "$WORK/q.gguf" "$LONG" --ctx 2048 > "$WORK/o" 2>"$WORK/err"
    if grep -q "routed experts: $sl of 1200" "$WORK/err"; then
        close "$WORK/o" "$WORK/q.long" 2e-5 && ok "$sl slots, $be" || bad "$sl slots, $be"
    else bad "$sl slots, $be: not streamed"; grep 'routed' "$WORK/err"; fi
done; done

echo "[5/6] the MTP block, a file of its own"
if [ "$BACKENDS" = cpu ]; then echo "  SKIP (CUDA only)"; else
    for w in short long; do
        [ $w = short ] && I="$IS" || I="$IL"
        env "${F32X[@]}" "$NL" mtplogits "$WORK/q.gguf" $I --ctx 2048 --mtp "$WORK/mtp.gguf" > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
        close "$WORK/o" "$WORK/mtp.$w" 2e-5 && ok "its logits, $w prompt" || bad "its logits, $w prompt"
    done
    for w in short long; do
        [ $w = short ] && P="$SHORT" || P="$LONG"
        # (a batch's kernels and a step's round apart, and a random model's
        # router tips over: with x in f32 they agree)
        a=$(env "${F32X[@]}" "$NL" run "$WORK/q.gguf" "$P" -n 48 --temp 0 --ctx 2048 --mtp off 2>/dev/null)
        b=$(env "${F32X[@]}" "$NL" run "$WORK/q.gguf" "$P" -n 48 --temp 0 --ctx 2048 --mtp "$WORK/mtp.gguf" 2>"$WORK/err")
        [ -n "$a" ] && [ "$a" = "$b" ] && grep -q 'MTP drafts kept' "$WORK/err" && ok "drafting, $w prompt: the plain decode's text" || bad "drafting, $w prompt"
    done
    # (the default kernels, a step replayed as graphs and the missing experts
    # loaded beside the mixer: the text of the experts all resident, with one
    # position a step and with four, from RAM and read past the page cache;
    # slots for all the prompt's picks, which else go through other kernels)
    for d in 0 3; do
        args=(--mtp off); [ $d = 0 ] || args=(--draft $d --mtp "$WORK/mtp.gguf")
        a=$("$NL" run "$WORK/q.gguf" "$SHORT" -n 64 --temp 0 --ctx 1024 "${args[@]}" 2>/dev/null)
        n=0
        for e in NURLLAMA_EXPERT_SLOTS=100 NURLLAMA_EXPERT_SLOTS=200 "NURLLAMA_EXPERT_SLOTS=100 NURLLAMA_EXPERT_RAM=0 NURLLAMA_EXPERT_DIRECT=1" "NURLLAMA_EXPERT_SLOTS=120 NURLLAMA_EXPERT_RAM=1 NURLLAMA_EXPERT_DIRECT=1"; do
            b=$(env $e "$NL" run "$WORK/q.gguf" "$SHORT" -n 64 --temp 0 --ctx 1024 "${args[@]}" 2>"$WORK/err")
            [ -n "$a" ] && [ "$a" = "$b" ] && n=$((n+1)) || { echo "    $e, $d drafts: another text"; grep panic "$WORK/err"; }
        done
        [ $n = 4 ] && ok "a decode step's graphs, experts streamed four ways, $d drafts: the resident run's text" || bad "a decode step's graphs, experts streamed, $d drafts"
    done
    # (found beside the model: used when half of the experts fit, left off
    # when fewer do — unless it is named, or drafts are asked for)
    mkdir "$WORK/beside"; ln -s "$WORK/q.gguf" "$WORK/beside/tiny-Q8_0.gguf"; ln -s "$WORK/mtp.gguf" "$WORK/beside/mtp-tiny-Q8_0.gguf"
    drafts() { env NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=$1 "$NL" run "$WORK/beside/tiny-Q8_0.gguf" "$SHORT" -n 2 --temp 0 --ctx max "${@:2}" >/dev/null 2>"$WORK/err" || { printf 'rc%s' $?; return; }; grep -c 'the MTP block drafts for this model' "$WORK/err"; }
    r="$(drafts 700)$(drafts 500)$(drafts 500 --mtp "$WORK/mtp.gguf")$(drafts 500 --draft 1)"
    [ "$r" = 1011 ] && ok "a block found is used when half of the experts fit; one named, or drafts asked for, always" || bad "drafts by the experts that fit: $r"
    # (a block with another latent width)
    "$PY" - "$WORK/mtp.gguf" "$WORK/mtp-other.gguf" <<'PYEOF'
import sys
b = bytearray(open(sys.argv[1], 'rb').read())
k = b.index(b'nemochonk.moe_latent_size') + len(b'nemochonk.moe_latent_size') + 4
b[k:k+4] = (64).to_bytes(4, 'little')
open(sys.argv[2], 'wb').write(b)
PYEOF
    "$NL" run "$WORK/q.gguf" "$SHORT" -n 2 --temp 0 --ctx 1024 --mtp "$WORK/mtp-other.gguf" >"$WORK/o" 2>"$WORK/err" && grep -q "another moe_latent_size than the model's" "$WORK/err" \
        && ok "a block of another shape is left off, said so" || { bad "a block of another shape"; tail -2 "$WORK/err"; }
    # (one whose experts are twice as wide, its metadata the model's)
    "$PY" $REF make "$WORK/x.gguf" q "$WORK/mtp-wide.gguf" ff_exp=256
    "$NL" run "$WORK/q.gguf" "$SHORT" -n 2 --temp 0 --ctx 1024 --mtp "$WORK/mtp-wide.gguf" >"$WORK/o" 2>"$WORK/err" && grep -q "its ffn_up_exps.weight has another shape than the model's" "$WORK/err" \
        && ok "a block of wider experts is left off, said so" || { bad "a block of wider experts"; tail -2 "$WORK/err"; }
fi

echo "[6/6] the chat template"
TPL="${NEMOCHONK_TEMPLATE:-}"
if [ -z "$TPL" ] && [ "${NURL_NET_TESTS:-0}" = 1 ] && command -v curl >/dev/null 2>&1; then
    curl -sfL --max-time 60 -o "$WORK/tpl.jinja" "https://huggingface.co/unsloth/NemoChonk-Nano-95B-A7B-Preview-GGUF/resolve/main/chat_template.jinja" && TPL="$WORK/tpl.jinja"
fi
"$PY" -c 'import jinja2' >/dev/null 2>&1 || TPL=""
[ -n "$TPL" ] && [ -f "$TPL" ] || { TPL=""; echo "  (the expected texts are not checked against the template itself: NEMOCHONK_TEMPLATE, or NURL_NET_TESTS=1 with curl; python3 jinja2)"; }
NC=$("$PY" -c 'import json;print(len(json.load(open("tests/mistral_chats.json"))))')
n=0; same=0
while [ $n -lt "$NC" ]; do
    "$PY" $REF chat tests/mistral_chats.json $n "$WORK/chat.json" ${TPL:+"$TPL"} > "$WORK/chat.ref" 2>"$WORK/chat.err"
    "$NL" chat-template mistral "$WORK/chat.json" > "$WORK/chat.our" 2>>"$WORK/chat.err"
    if [ -s "$WORK/chat.ref" ] && cmp -s "$WORK/chat.ref" "$WORK/chat.our"; then same=$((same+1)); else echo "    conversation $n differs"; tail -2 "$WORK/chat.err"; fi
    n=$((n+1))
done
[ $n -gt 0 ] && [ $same = $n ] && ok "$n conversations byte for byte" || bad "the template ($same of $n)"
echo '[]' > "$WORK/tools.json"
r=$("$NL" tool-parse "$WORK/tools.json" 'Hi. [TOOL_CALLS]f[ARGS]{"a": "x [TOOL_CALLS]g[ARGS]{}"}[TOOL_CALLS]g[ARGS]{} [TOOL_CALLS]h' mistral)
[ "$r" = '{"content":"Hi.\n\n[TOOL_CALLS]h","calls":[["f","{\"a\":\"x [TOOL_CALLS]g[ARGS]{}\"}"],["g","{}"]]}' ] && ok "its calls parsed, tags inside an argument and a broken call kept" || bad "the calls: $r"

n=0
for t in '[TOOL_CALLS]f[ARGS]{"x":"[TOOL_CALLS]g[ARGS]{}' '[TOOL_CALLS]f[ARGS]{"x": [TOOL_CALLS]g[ARGS]{}}' '[TOOL_CALLS]f[ARGS]{"x":], "y":"[TOOL_CALLS]h[ARGS]{}"}'; do
    "$NL" tool-parse "$WORK/tools.json" "$t" mistral | grep -q '"calls":\[\]' && n=$((n+1)) || echo "    a call out of: $t"
done
[ $n = 3 ] && ok "no call is made up from what follows arguments that are no JSON" || bad "a call made up from broken arguments"

echo "== nurllama nemochonk tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
