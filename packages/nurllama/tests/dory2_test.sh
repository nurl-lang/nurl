#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/dory2_test.sh — the dory2 architecture (NVIDIA's Nemotron Labs
#  Dory 2.0) against an independent numpy forward pass (tests/dory2_ref.py),
#  on tiny random models that script writes.
#
#    1. logits     f32 and bf16 matrices, 1 to 4 loops, a short prompt and
#                  one that crosses a prefill chunk, on CUDA and the CPU
#                  backend; KV rows a loop and the last loop's alone; other
#                  shapes; the default kernels
#    2. checkpoint the same model as a safetensors directory
#    3. text       greedy tokens, the reference's, launch by launch and as a
#                  replayed graph
#    4. server     the loops chosen a request, in turns, a conversation that
#                  goes on; a number the model cannot run is refused
#    5. chat       the conversations of tests/dory2_chats.json, byte for byte
#                  as the model's own Jinja template renders them (their
#                  `want`; held to the template itself given
#                  DORY2_TEMPLATE=<chat_template.jinja> and python3 jinja2)
#
#  Needs python3 with numpy (PYTHON=…). SKIPs without it.
#  Run from the package dir:  ./tests/dory2_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"

WORK="$(mktemp -d -t nurllama-dory2.XXXXXX)"
SRV=""
trap '[ -n "$SRV" ] && kill "$SRV" 2>/dev/null; rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done
if ! "$PY" -c 'import numpy' >/dev/null 2>&1; then echo "  SKIP (python3 with numpy required — PYTHON=…)"; exit 0; fi
# (the user's own settings are not the test's: each case names its own)
unset ${!NURLLAMA_@}

echo "[1/6] build nurllama, make the models"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"
REF="tests/dory2_ref.py"
if ! { "$PY" $REF make "$WORK/f32.gguf" f32 && "$PY" $REF make "$WORK/bf16.gguf" bf16 && "$PY" $REF make "$WORK/last.gguf" bf16 last=1 &&
       "$PY" $REF make "$WORK/odd.gguf" bf16 rank=0 mix=0 loops=2 hk=3 hv=3 dk=128 dv=64 r=2 n_kv=6 pattern=MM*-M*M- n_in=2 n_rec=3 &&
       "$PY" $REF hf "$WORK/bf16.gguf" "$WORK/hf"; } 2>"$WORK/make.err"; then
    echo "FAIL: could not make the models:"; tail -5 "$WORK/make.err"; exit 1
fi
SHORT="The capital of France is"
LONG=""; for i in 1 2 3 4 5 6; do LONG="$LONG Section $i. In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion."; done
IS=$("$NL" tokenize "$WORK/f32.gguf" "$SHORT"); IL=$("$NL" tokenize "$WORK/f32.gguf" "$LONG")
[ "$(wc -w <<<"$IL")" -gt 520 ] && ok "a prompt of $(wc -w <<<"$IS") tokens and one of $(wc -w <<<"$IL") (a chunk is 512)" || bad "the long prompt has $(wc -w <<<"$IL") tokens"

# close <ours> <reference> <tolerance, of the span>
close() {
    "$PY" - "$1" "$2" "$3" <<'PYEOF'
import sys, numpy as np
def fail(m):
    print("    " + m); sys.exit(1)
a = np.loadtxt(sys.argv[1], ndmin=1); b = np.loadtxt(sys.argv[2], ndmin=1); tol = float(sys.argv[3])
if a.ndim != 1 or a.size == 0 or a.shape != b.shape: fail("shapes: ours %s, reference %s" % (a.shape, b.shape))
span = b.max() - b.min(); d = np.abs(a - b).max()
if not d <= tol * span: fail("max delta %.3g is over %g of the span %.3g" % (d, tol, span))
if list(np.argsort(-a)[:5]) != list(np.argsort(-b)[:5]): fail("top-5 differ")
PYEOF
}
F32X=(NURLLAMA_G8=0 NURLLAMA_X8=0 NURLLAMA_TC=0 NURLLAMA_KV=f32)
BACKENDS=cpu
NURLLAMA_VERBOSE=1 "$NL" logits "$WORK/f32.gguf" x --ctx 256 2>&1 >/dev/null | grep -q 'device: .*\(NVIDIA\|GeForce\|Tesla\|RTX\|GTX\)' && BACKENDS="default cpu"
[ "$BACKENDS" = cpu ] && echo "  SKIP CUDA (no device)"
on() { [ "$1" = cpu ] && echo NURL_GPU=cpu || echo NURLLAMA_TEST=1; }

echo "[2/6] logits against numpy"
for k in 1 2 3 4; do "$PY" $REF logits "$WORK/f32.gguf" "$IS" $k > "$WORK/f32.short.$k" & done
for m in f32 bf16 last; do for k in 1 4; do "$PY" $REF logits "$WORK/$m.gguf" "$IL" $k > "$WORK/$m.long.$k" & done; done
"$PY" $REF logits "$WORK/odd.gguf" "$IL" > "$WORK/odd.long.2" &
wait
# try <model> <short|long> <loops> <backend> <tolerance> [ENV…]
try() {
    local m=$1 w=$2 k=$3 be=$4 tol=$5 P; shift 5
    [ $w = short ] && P="$SHORT" || P="$LONG"
    env "$(on $be)" NURLLAMA_LOOPS=$k "$@" "$NL" logits "$WORK/$m.gguf" "$P" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
    close "$WORK/o" "$WORK/$m.$w.$k" $tol && ok "$m, $w prompt, $k loop(s), $be" || bad "$m, $w prompt, $k loop(s), $be"
}
for be in $BACKENDS; do
    for k in 1 2 3 4; do try f32 short $k $be 2e-5 "${F32X[@]}"; done
    for m in f32 bf16 last; do for k in 1 4; do try $m long $k $be 2e-5 "${F32X[@]}"; done; done
    try odd long 2 $be 2e-5 "${F32X[@]}"
done
# (f16 rows, the flash attention)
if [ "$BACKENDS" != cpu ]; then echo "  the default kernels:"; for m in bf16 last; do try $m long 4 default 3e-3; done; fi

echo "[3/6] as a checkpoint directory"
IH=$("$NL" tokenize "$WORK/hf" "$LONG")
[ "1 $IH" = "$IL" ] && ok "its tokenizer.json: the GGUF's tokens, with no <s> before them, where nothing puts one" || bad "the checkpoint's tokens"
"$PY" $REF logits "$WORK/bf16.gguf" "$IH" 4 > "$WORK/hf.ref"
for be in $BACKENDS; do
    env "$(on $be)" "${F32X[@]}" "$NL" logits "$WORK/hf" "$LONG" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
    close "$WORK/o" "$WORK/hf.ref" 2e-5 && ok "its logits, $be" || bad "its logits, $be"
done

echo "[4/6] greedy text"
for k in 1 2 4; do "$PY" $REF greedy "$WORK/f32.gguf" "$IS" 24 $k > "$WORK/greedy.$k" & done
wait
text() { env NURLLAMA_LOOPS=$1 "${@:2}" "$NL" run "$WORK/f32.gguf" "$SHORT" -n 24 --temp 0 --ctx 1024 2>/dev/null; }
for k in 1 4; do
    want=$("$NL" detok "$WORK/f32.gguf" $(cat "$WORK/greedy.$k"))
    [ "$(text $k NURL_GPU=cpu)" = "$want" ] && ok "24 tokens, $k loop(s), cpu" || bad "24 tokens, $k loop(s), cpu"
    [ "$BACKENDS" = cpu ] && continue
    [ "$(text $k NURLLAMA_GRAPH=1)" = "$want" ] && ok "24 tokens, $k loop(s), one graph a step" || bad "24 tokens, $k loop(s), one graph a step"
    [ "$(text $k NURLLAMA_GRAPH=0)" = "$want" ] && ok "24 tokens, $k loop(s), launch by launch" || bad "24 tokens, $k loop(s), launch by launch"
done
NURLLAMA_LOOPS=5 "$NL" logits "$WORK/f32.gguf" x --ctx 256 2>&1 >/dev/null | grep -q 'runs 1 to 4 loops, not 5' && ok "more loops than it was trained for: refused" || bad "five loops"

if [ "$BACKENDS" != cpu ]; then
    # its own drafts: the chain reads the prompt after some 24 tokens of the
    # reply; the text is that of the steps alone, whatever the drafts (a random
    # model may end a reply early: of these prompts, the ones it does not)
    for m in f32 bf16; do for k in 2 4; do
        same=0; ran=0; [ $m = f32 ] && kv=f16 || kv=f32
        for P in "$LONG" "$SHORT" "Section 1." "Two and two" "12345" "Einstein" "The sea" "A list:"; do
            a=$(NURLLAMA_KV=$kv NURLLAMA_MTP=0 NURLLAMA_LOOPS=$k "$NL" run "$WORK/$m.gguf" "$P" -n 200 --temp 0 --ctx 2048 2>/dev/null | od -An -tx1)
            b=$(NURLLAMA_KV=$kv NURLLAMA_DRAFT=3 NURLLAMA_LOOPS=$k "$NL" run "$WORK/$m.gguf" "$P" -n 200 --temp 0 --ctx 2048 2>"$WORK/err" | od -An -tx1)
            grep -q 'drafts kept a step' "$WORK/err" || continue
            ran=$((ran+1)); [ -n "$a" ] && [ "$a" = "$b" ] && same=$((same+1))
        done
        [ $ran -ge 2 ] && [ $same = $ran ] && ok "$m, $k loops, $ran replies with its own drafts: the same text" || bad "$m, $k loops, its own drafts: $same of $ran"
    done; done
    # (--draft holds as NURLLAMA_DRAFT does, where the drafts would not pay)
    NURLLAMA_LOOPS=2 "$NL" run "$WORK/f32.gguf" "Einstein" -n 200 --temp 0 --ctx 2048 --draft 3 2>&1 >/dev/null | grep -q 'drafts kept a step' && ok "--draft 3 at two loops: it drafts" || bad "--draft 3 at two loops"
    NURLLAMA_DEQUANT=host env "${F32X[@]}" "$NL" logits "$WORK/hf" "$LONG" --ctx 2048 > "$WORK/o" 2>/dev/null; close "$WORK/o" "$WORK/hf.ref" 2e-5 && ok "a checkpoint made f32 on the host" || bad "a checkpoint with NURLLAMA_DEQUANT=host"
    "$NL" logits "$WORK/f32.gguf" x --ctx 256 --gpus 0,0 2>&1 >/dev/null | grep -q 'runs on one device' && ok "two devices: refused" || bad "two devices"
fi

echo "[5/6] the loops a request asks for"
PORT=$((20000 + RANDOM % 20000))
"$NL" serve "$WORK/f32.gguf" --port $PORT --ctx 2048 > "$WORK/srv.log" 2>&1 & SRV=$!
for _ in $(seq 100); do curl -sf -m 2 "http://127.0.0.1:$PORT/v1/models" >/dev/null 2>&1 && break; sleep 0.2; done
# ask <JSON members>: a completion's text
ask() {
    "$PY" - "$PORT" "$SHORT" "$1" <<'PYEOF'
import json, re, sys, urllib.error, urllib.request
b = dict(model="", prompt=sys.argv[2], max_tokens=24, temperature=0); b.pop("model"); b.update(json.loads(sys.argv[3]))
r = urllib.request.Request("http://127.0.0.1:%s/v1/completions" % sys.argv[1], json.dumps(b).encode(), {"Content-Type": "application/json"})
try:
    sys.stdout.write(re.sub("\ufffd+", "\ufffd", json.load(urllib.request.urlopen(r, timeout=120))["choices"][0]["text"]))
except urllib.error.HTTPError as e:
    sys.stdout.write("%d %s" % (e.code, json.load(e)["error"]["message"]))
PYEOF
}
same=0
for c in '4 {}' '1 {"num_loops": 1}' '2 {"vllm_xargs": {"num_loops": 2}}' '2 {"num_loops": 2}' '4 {}' '1 {"num_loops": 1}' '4 {"num_loops": 4}'; do
    k=${c%% *}
    # (JSON has U+FFFD for what is no UTF-8: a run of them counts as one)
    want=$("$NL" detok "$WORK/f32.gguf" $(cat "$WORK/greedy.$k") | "$PY" -c 'import re, sys; sys.stdout.write(re.sub("\ufffd+", "\ufffd", sys.stdin.buffer.read().decode("utf-8", "replace")))')
    [ "$(ask "${c#* }")" = "$want" ] && same=$((same+1)) || echo "    other text for ${c#* }"
done
[ $same = 7 ] && ok "7 requests in turns of 1, 2 and 4 loops: each the reference's text" || bad "$same of 7 requests in turns"
r=$(ask '{"num_loops": 5}')
[ "$r" = "400 num_loops: this model runs 1 to 4 loops here" ] && ok "five are refused" || bad "five: $r"
kill $SRV 2>/dev/null; wait $SRV 2>/dev/null; SRV=""

echo "[6/6] the chat template"
TPL="${DORY2_TEMPLATE:-}"
"$PY" -c 'import jinja2' >/dev/null 2>&1 && [ -f "$TPL" ] || { TPL=""; echo "  (the expected texts are not checked against the template itself: DORY2_TEMPLATE, python3 jinja2)"; }
NC=$("$PY" -c 'import json;print(len(json.load(open("tests/dory2_chats.json"))))')
n=0; same=0
while [ $n -lt "$NC" ]; do
    "$PY" $REF chat tests/dory2_chats.json $n "$WORK/chat.json" ${TPL:+"$TPL"} > "$WORK/chat.ref" 2>"$WORK/chat.err"
    "$NL" chat-template nemotron "$WORK/chat.json" > "$WORK/chat.our" 2>>"$WORK/chat.err"
    if [ -s "$WORK/chat.ref" ] && cmp -s "$WORK/chat.ref" "$WORK/chat.our"; then same=$((same+1)); else echo "    conversation $n differs"; tail -2 "$WORK/chat.err"; fi
    n=$((n+1))
done
[ $n -gt 0 ] && [ $same = $n ] && ok "$n conversations byte for byte" || bad "the template ($same of $n)"

echo "== nurllama dory2 tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
