#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/muse_test.sh — the muse-glimmer architecture (Muse Glimmer) against
#  an independent numpy forward pass (tests/muse_ref.py), on a tiny random
#  model that script writes, and weights that stream from RAM.
#
#    1. logits     f32 weights, and the types a published Q8 file mixes: a
#                  prompt inside the sliding window, one past it, one past a
#                  prefill chunk; on CUDA and the CPU backend, with the
#                  kernels that keep x in f32, and with the default ones
#    2. text       24 greedy tokens, the reference's
#    3. streaming  FFN matrices kept in RAM (NURLLAMA_STREAM), for a prompt
#                  longer than one pass over the layers takes: the resident
#                  model's logits and text to the bit; and with a part of
#                  the rows multiplied by the CPU, numpy's logits
#                  … and the KV cache of a layer that attends a window,
#                  which keeps its last rows only: a prompt far past them
#                  against numpy
#    4. drafts     a random DFlash model beside it: the block it drafts is
#                  numpy's token for token, and the text with drafts is the
#                  text without
#    5. chat       the conversations of tests/muse_chats.json, byte for byte as
#                  the model's own Jinja template renders them (their `want`;
#                  held to the template itself given
#                  MUSE_TEMPLATE=<chat_template.jinja> and python3 with
#                  jinja2), and replies parsed back into calls
#
#  Needs python3 with numpy (PYTHON=…). SKIPs without it.
#  Run from the package dir:  ./tests/muse_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"

WORK="$(mktemp -d -t nurllama-muse.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done
if ! "$PY" -c 'import numpy' >/dev/null 2>&1; then echo "  SKIP (python3 with numpy required — PYTHON=…)"; exit 0; fi
# (the user's own settings are not the test's: each case names its own)
unset ${!NURLLAMA_@}

echo "[1/5] build nurllama, make the model; logits against numpy"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"
REF="tests/muse_ref.py"
if ! { "$PY" $REF make "$WORK/f32.gguf" f32 && "$PY" $REF make "$WORK/q.gguf" q; } 2>"$WORK/make.err"; then
    echo "FAIL: could not make the model:"; tail -5 "$WORK/make.err"; exit 1
fi
P1="The capital of France is"
P2="$P1 Paris, and it's a city; don't stop: 12345 HTTPServer's camelCase"
P3=""; for i in 1 2 3 4 5 6; do P3="$P3 Section $i. In 1905 Albert Einstein published four papers that changed physics: on the photoelectric effect, on Brownian motion."; done
N1=$("$NL" tokenize "$WORK/q.gguf" "$P1" | wc -w); N2=$("$NL" tokenize "$WORK/q.gguf" "$P2" | wc -w); N3=$("$NL" tokenize "$WORK/q.gguf" "$P3" | wc -w)
[ "$N1" -lt 24 ] && [ "$N2" -gt 48 ] && [ "$N3" -gt 520 ] && ok "prompts of $N1, $N2 and $N3 tokens (the window is 24, a chunk 512)" || bad "prompts of $N1, $N2 and $N3 tokens"
for m in f32 q; do
    for w in 1 2 3; do P=P$w; "$PY" $REF logits "$WORK/$m.gguf" "$("$NL" tokenize "$WORK/$m.gguf" "${!P}")" > "$WORK/$m.$w" & done
    "$PY" $REF greedy "$WORK/$m.gguf" "$("$NL" tokenize "$WORK/$m.gguf" "$P1")" 24 > "$WORK/$m.greedy" &
done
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
if tol < 1e-3 and list(np.argsort(-a)[:5]) != list(np.argsort(-b)[:5]): fail("top-5 differ")
PYEOF
}
F32X=(NURLLAMA_G8=0 NURLLAMA_X8=0 NURLLAMA_TC=0 NURLLAMA_KV=f32)
BACKENDS=cpu
NURLLAMA_VERBOSE=1 "$NL" logits "$WORK/q.gguf" x --ctx 256 2>&1 >/dev/null | grep -q 'device: .*\(NVIDIA\|GeForce\|Tesla\|RTX\|GTX\)' && BACKENDS="default cpu"
# (a build that dies on the device is no machine without one)
if [ "$BACKENDS" = cpu ]; then [ "${NURL_GPU:-}" != cpu ] && [ -z "${CUDA_VISIBLE_DEVICES+x}" ] && command -v nvidia-smi >/dev/null && nvidia-smi -L 2>/dev/null | grep -q GPU && bad "there is a CUDA device, and nurllama did not run on it" || echo "  SKIP CUDA (no device)"; fi
on() { [ "$1" = cpu ] && echo NURL_GPU=cpu || echo NURLLAMA_TEST=1; }
for be in $BACKENDS; do for m in f32 q; do for w in 1 2 3; do
    P=P$w
    env "$(on $be)" "${F32X[@]}" "$NL" logits "$WORK/$m.gguf" "${!P}" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
    close "$WORK/o" "$WORK/$m.$w" 2e-5 && ok "$m, prompt $w, $be" || bad "$m, prompt $w, $be"
done; done; done
# (f32 weights leave only the f16 cache in the way; q's x in int8 is worth
# two in a hundred on a random model)
if [ "$BACKENDS" != cpu ]; then for m in "f32 2e-3" "q 3e-2"; do for w in 1 2 3; do
    P=P$w; set -- $m
    "$NL" logits "$WORK/$1.gguf" "${!P}" --ctx 2048 > "$WORK/o" 2>"$WORK/err"
    close "$WORK/o" "$WORK/$1.$w" $2 && ok "$1, prompt $w, the default kernels" || bad "$1, prompt $w, the default kernels"
done; done; fi

# (a second turn: its first chunk begins behind 49 positions, twice the window
# and one, where the sliding layers' rows can only move by whole groups of 32)
if [ "$BACKENDS" != cpu ]; then
    T1="1a$(printf ' z%.0s' $(seq 23))"; T2="$T1$(printf ' z%.0s' $(seq 290))"
    PORT=$((20000 + RANDOM % 20000)); NURLLAMA_HOME="$WORK/home" "$NL" serve "$WORK/q.gguf" --port $PORT --ctx 4096 >/dev/null 2>&1 & SRV=$!
    for i in $(seq 100); do curl -s -m 1 "localhost:$PORT/api/tags" >/dev/null && break; sleep 0.1; done
    turn() { curl -s -m 60 "localhost:$PORT/v1/completions" -d "{\"prompt\":\"$1\",\"max_tokens\":$2,\"temperature\":0}" | "$PY" -c 'import json,sys; o=json.load(sys.stdin); u=o["usage"]; print(u["prompt_tokens"], u["prompt_tokens_details"]["cached_tokens"], ascii(o["choices"][0]["text"]))' 2>/dev/null; }
    n1=$(turn "$T1" 1 | cut -d' ' -f1); again=$(turn "$T2" 12)
    kill -9 $SRV; wait $SRV 2>/dev/null
    whole=$("$NL" run "$WORK/q.gguf" "$T2" -n 12 --temp 0 --ctx 4096 2>/dev/null | "$PY" -c 'import sys; print(ascii(sys.stdin.buffer.read().decode("utf-8", "replace")[:-1]))')
    [ "$n1" = 49 ] && [ -n "$whole" ] && [ "$(cut -d' ' -f2 <<<"$again")" = 49 ] && [ "${again#* * }" = "$whole" ] && ok "a chunk behind 49 positions: the text of the whole prompt" || bad "a chunk behind $n1 positions: $again, not $whole"
fi

echo "[2/5] greedy text"
for be in $BACKENDS; do for m in f32 q; do
    want=$("$NL" detok "$WORK/$m.gguf" $(cat "$WORK/$m.greedy"))
    got=$(env "$(on $be)" "${F32X[@]}" "$NL" run "$WORK/$m.gguf" "$P1" -n 24 --temp 0 --ctx 1024 2>/dev/null)
    [ -n "$want" ] && [ "$got" = "$want" ] && ok "$m, 24 tokens, $be" || bad "$m, 24 tokens, $be"
done; done

echo "[3/5] weights streamed from RAM"
if [ "$BACKENDS" = cpu ]; then echo "  SKIP (no CUDA device)"; else
    LONG="$P3$P3$P3$P3$P3$P3$P3"
    export NURLLAMA_STREAM_CPU=0
    for m in f32 q; do
        "$NL" logits "$WORK/$m.gguf" "$P1" --ctx 6000 > "$WORK/s1" 2>/dev/null || bad "$m, resident: failed"
        "$NL" logits "$WORK/$m.gguf" "$LONG" --ctx 6000 > "$WORK/s2" 2>/dev/null || bad "$m, resident: failed"
        "$NL" run "$WORK/$m.gguf" "$P1" -n 40 --temp 0 --ctx 1024 > "$WORK/s3" 2>/dev/null || bad "$m, resident: failed"
        "$PY" $REF logits "$WORK/$m.gguf" "$("$NL" tokenize "$WORK/$m.gguf" "$P3$P3$P3")" > "$WORK/$m.4"
        env NURLLAMA_G8=0 NURLLAMA_X8=0 "$NL" logits "$WORK/$m.gguf" "$P3$P3$P3" --ctx 6000 > "$WORK/o" 2>/dev/null
        close "$WORK/o" "$WORK/$m.4" 2e-3 && ok "$m, a prompt its sliding layers keep a third of" || bad "$m, a prompt its sliding layers keep a third of"
        for mb in 1 3 8 $([ $m = f32 ] && echo 11); do
            ran=1
            NURLLAMA_VERBOSE=1 NURLLAMA_STREAM=$mb "$NL" logits "$WORK/$m.gguf" "$P1" --ctx 6000 > "$WORK/t1" 2>"$WORK/err" || ran=0
            n=$(sed -n 's/.*device: \([0-9]*\) of its FFN matrices.*/\1/p' "$WORK/err")
            NURLLAMA_VERBOSE=1 NURLLAMA_STREAM=$mb "$NL" logits "$WORK/$m.gguf" "$LONG" --ctx 6000 > "$WORK/t2" 2>"$WORK/err2" || ran=0
            NURLLAMA_STREAM=$mb "$NL" run "$WORK/$m.gguf" "$P1" -n 40 --temp 0 --ctx 1024 > "$WORK/t3" 2>/dev/null || ran=0
            if [ "${n:-0}" -lt 2 ] || ! grep -q 'layer-major prefill: [0-9]* positions, 4096 at a time' "$WORK/err2"; then bad "$m, $mb MiB: not streamed"
            elif [ $ran = 1 ] && [ -s "$WORK/s1" ] && [ -s "$WORK/s2" ] && [ -s "$WORK/s3" ] && cmp -s "$WORK/s1" "$WORK/t1" && cmp -s "$WORK/s2" "$WORK/t2" && cmp -s "$WORK/s3" "$WORK/t3"; then ok "$m, $n matrices from RAM: the same logits and text"
            else bad "$m, $n matrices from RAM: other logits or text"; fi
        done
    done
    # (what a prompt's last chunk is short of, down to one position, crosses no
    # more of the bus: every matrix once — and the first few again, sent ahead
    # for the next evaluation: less than half of them all —, whether the CPU
    # multiplies too or not)
    kib() { NURLLAMA_VERBOSE=1 NURLLAMA_STREAM=8 NURLLAMA_STREAM_CPU=$1 "$NL" logits "$WORK/q.gguf" "$2" --ctx 2048 2>&1 >/dev/null | sed -n 's/.*layer-major prefill: \([0-9]*\) positions.* \([0-9]*\) KiB of streamed.*/\1 \2/p'; }
    base=$(printf ' z%.0s' $(seq 256)); W="a"; got=""  # (514 positions and on)
    for k in $(seq 4); do got="$got$(kib 0 "$W$base") $(kib 5 "$W$base")|"; W="$W z"; done
    # (the sizes are in whole MiB: one more at most)
    once=$(NURLLAMA_VERBOSE=1 NURLLAMA_STREAM=8 NURLLAMA_STREAM_CPU=0 "$NL" logits "$WORK/q.gguf" "$P1" --ctx 2048 2>&1 >/dev/null | sed -n 's/.*FFN matrices (\([0-9]*\) MiB).*/\1/p'); once=$((${once:-0} * 1024))
    [ -n "$(kib 0 "$W$base")" ] && [ "$(echo "$got" | tr '|' '\n' | awk -v once="$once" 'NF==4 && $2==$4 && once>0 && $2>=once && $2<once*3/2' | wc -l)" = 4 ] && ok "a prompt crosses the bus once, whatever its last chunk" || bad "a prompt's streamed KiB: $got"
    # (the CPU's rows: every count of positions it takes, 16 among them, which
    # goes to other kernels than fewer do; and one more, which it does not take)
    far=0; tried=" "; P=a
    for k in $(seq 40); do
        I=$("$NL" tokenize "$WORK/q.gguf" "$P"); np=$(echo $I | wc -w); P="$P z"
        case "$tried" in *" $np "*) continue ;; esac
        [ "$np" -gt 18 ] && break
        tried="$tried$np "
        "$PY" $REF logits "$WORK/q.gguf" "$I" > "$WORK/c.ref"; Q=${P% z}
        "$NL" logits "$WORK/q.gguf" "$Q" --ctx 1024 > "$WORK/c.own" 2>/dev/null
        for c in 3 5 12; do for mb in 3 8; do
            env "${F32X[@]}" NURLLAMA_VERBOSE=1 NURLLAMA_STREAM=$mb NURLLAMA_STREAM_CPU=$c "$NL" logits "$WORK/q.gguf" "$Q" --ctx 1024 > "$WORK/c.x" 2>"$WORK/err"
            NURLLAMA_STREAM=$mb NURLLAMA_STREAM_CPU=$c "$NL" logits "$WORK/q.gguf" "$Q" --ctx 1024 > "$WORK/c.d" 2>/dev/null
            grep -q "the $c sixteenths" "$WORK/err" && close "$WORK/c.x" "$WORK/c.ref" 5e-6 && close "$WORK/c.d" "$WORK/c.own" 3e-2 || { far=$((far+1)); echo "    $np positions, $c sixteenths, $mb MiB"; }
        done; done
    done
    case "$tried" in *" 16 "*) ;; *) far=$((far+1)); echo "    no prompt of 16 positions" ;; esac
    [ $far = 0 ] && ok "the CPU multiplies a part of the rows:$tried positions" || bad "the CPU's part of the rows: $far wrong"
    unset NURLLAMA_STREAM_CPU
    # (planned packed by the look at some of their values, and then not: the
    # load is made again, and they stream as they are)
    "$PY" $REF make "$WORK/odd.gguf" odd || bad "could not make the odd model"
    ran=1
    NURLLAMA_VERBOSE=1 NURLLAMA_STREAM=8 "$NL" logits "$WORK/odd.gguf" "$P1" --ctx 1024 > "$WORK/t1" 2>"$WORK/err" || ran=0
    NURLLAMA_PACK=0 NURLLAMA_STREAM=8 "$NL" logits "$WORK/odd.gguf" "$P1" --ctx 1024 > "$WORK/t2" 2>/dev/null || ran=0
    n=$(sed -n 's/.*device: \([0-9]*\) of its FFN matrices.*/\1/p' "$WORK/err" | tail -1)
    [ $ran = 1 ] && [ -s "$WORK/t1" ] && cmp -s "$WORK/t1" "$WORK/t2" && [ "${n:-0}" -ge 2 ] && grep -q 'loaded again with none packed' "$WORK/err" && ok "matrices that do not pack as planned: ${n:-0} stream as they are" || { bad "matrices that do not pack as planned (${n:-0} streamed)"; tail -3 "$WORK/err"; }
fi

echo "[4/5] a draft model"
if [ "$BACKENDS" = cpu ]; then echo "  SKIP (no CUDA device)"; else
    "$PY" $REF draft "$WORK/dflash.gguf"
    for w in 1 2 3; do
        P=P$w; I=$("$NL" tokenize "$WORK/q.gguf" "${!P}")
        want=$("$PY" $REF drafts "$WORK/q.gguf" "$WORK/dflash.gguf" "$I")
        got=$(env "${F32X[@]}" "$NL" --mtp "$WORK/dflash.gguf" drafts "$WORK/q.gguf" "${!P}" 2>"$WORK/err")
        [ -n "$want" ] && [ "$got" = "$want" ] && ok "prompt $w: numpy's 15 drafts" || { bad "prompt $w: drafts $got"; echo "    numpy: $want"; tail -1 "$WORK/err"; }
    done
    for w in 1 3; do
        P=P$w
        "$NL" --mtp off run "$WORK/f32.gguf" "${!P}" -n 400 --temp 0 --ctx 2048 > "$WORK/a" 2>/dev/null; ra=$?
        "$NL" --mtp "$WORK/dflash.gguf" run "$WORK/f32.gguf" "${!P}" -n 400 --temp 0 --ctx 2048 > "$WORK/b" 2>"$WORK/err"; rb=$?
        [ "$ra$rb" = 00 ] && [ -s "$WORK/a" ] && cmp -s "$WORK/a" "$WORK/b" && grep -q 'draft model .* on ' "$WORK/err" && ok "prompt $w: 400 tokens with drafts, the same text" || bad "prompt $w: another text with drafts"
    done
    # (a conversation goes on: as much of it is still there after a reply whose
    # last drafts were refused as after one without drafts, the reply included)
    for d in off "$WORK/dflash.gguf"; do
        PORT=$((20000 + RANDOM % 20000)); NURLLAMA_HOME="$WORK/home" "$NL" --mtp "$d" serve "$WORK/f32.gguf" --port $PORT --ctx 4096 >"$WORK/srv.${d##*.}" 2>&1 & SRV=$!
        for i in $(seq 100); do curl -s -m 1 "localhost:$PORT/api/tags" >/dev/null && break; sleep 0.1; done
        "$PY" - $PORT "$P3" <<'PYEOF'
import json, sys, urllib.request
ms = [dict(role="user", content=sys.argv[2])]
out = []
for t in range(4):
    r = urllib.request.Request("http://localhost:%s/v1/chat/completions" % sys.argv[1], json.dumps(dict(messages=ms, max_tokens=37 + t, temperature=0)).encode(), {"content-type": "application/json"})
    o = json.load(urllib.request.urlopen(r, timeout=60))
    ms += [o["choices"][0]["message"], dict(role="user", content="Go on, turn %d." % t)]
    out.append((o["usage"]["prompt_tokens"], o["usage"]["prompt_tokens_details"]["cached_tokens"]))
print(out)
PYEOF
        kill -9 $SRV; wait $SRV 2>/dev/null
    done > "$WORK/turns"
    cat "$WORK/turns" | sed 's/^/    (prompt, still there): /'
    [ "$(sort -u "$WORK/turns" | wc -l)" = 1 ] && [ "$(wc -l < "$WORK/turns")" = 2 ] && grep -q 'draft model .* on ' "$WORK/srv.gguf" && ok "a conversation's turns with drafts: as much still there as without" || bad "a conversation's turns with drafts"
fi

echo "[5/5] the chat dialect"
NC=$("$PY" -c 'import json;print(len(json.load(open("tests/muse_chats.json"))))')
same=0
for n in $(seq 0 $((NC-1))); do
    "$PY" $REF chat tests/muse_chats.json $n "$WORK/chat.json" ${MUSE_TEMPLATE:+"$MUSE_TEMPLATE"} > "$WORK/chat.ref" 2>"$WORK/chat.err"
    "$NL" chat-template muse "$WORK/chat.json" > "$WORK/chat.our" 2>>"$WORK/chat.err"
    if [ -s "$WORK/chat.ref" ] && cmp -s "$WORK/chat.ref" "$WORK/chat.our"; then same=$((same+1)); else echo "    conversation $n differs"; tail -2 "$WORK/chat.err"; fi
done
# (a call's text back into the call: values by the tool's schema, the names'
# entities undone, a block without a call left in the text)
echo '[{"type":"function","function":{"name":"w","parameters":{"type":"object","properties":{"city":{"type":"string"},"n":{"type":"integer"}}}}}]' > "$WORK/tools.json"
parse() { "$NL" tool-parse "$WORK/tools.json" "$1" muse ${2:+"$2"} | "$PY" -c 'import json,sys; o=json.load(sys.stdin); print(json.dumps([o["content"], [[n, json.loads(a)] for n, a in o["calls"]]]))'; }
B='<atem:function_calls>'; E='</atem:function_calls>'
CALL=$(printf '%s\n<atem:invoke name="w">\n<atem:parameter name="city">42</atem:parameter>\n<atem:parameter name="n">3</atem:parameter>\n<atem:parameter name="a&quot;b">{"k": [1, null]}</atem:parameter>\n</atem:invoke>\n%s' "$B" "$E")
[ "$(parse "Looking. $CALL$CALL")" = '["Looking.", [["w", {"city": "42", "n": 3, "a\"b": {"k": [1, null]}}], ["w", {"city": "42", "n": 3, "a\"b": {"k": [1, null]}}]]]' ] && ok "two calls parsed" || bad "two calls: $(parse "Looking. $CALL$CALL")"
[ "$(parse "no $B call $E here")" = "[\"no $B call $E\\n\\nhere\", []]" ] && ok "a block with no call is text" || bad "a block with no call: $(parse "no $B call $E here")"
Q=$(printf '%s\n<atem:invoke name="w">\n<atem:parameter name="o">{"s": "</atem:parameter></atem:invoke>%s"}</atem:parameter>\n<atem:parameter name="city">a </atem:invoke> or <atem:invoke name="x"> b</atem:parameter>\n</atem:invoke>\n%s' "$B" "$E" "$E")
[ "$(parse "$Q ok")" = '["ok", [["w", {"o": {"s": "</atem:parameter></atem:invoke>'"$E"'"}, "city": "a </atem:invoke> or <atem:invoke name=\"x\"> b"}]]]' ] && ok "tags that a value quotes are text" || bad "tags in a value: $(parse "$Q ok")"
[ "$(parse "x $B<atem:invoke name=\"w$E y\"> z")" = "[\"x $B<atem:invoke name=\\\"w$E\\n\\ny\\\"> z\", []]" ] && ok "a call whose name never closes is text" || bad "an open name: $(parse "x $B<atem:invoke name=\"w$E y\"> z")"
# one <parameter> <value and its close>
V() { printf '%s<atem:invoke name="w"><atem:parameter name="%s">%s</atem:invoke>%s' "$B" "$1" "$2" "$E"; }
C='</atem:parameter>'; P='<atem:parameter name="x">'; PJ='<atem:parameter name=\"x\">'
[ "$(parse "$(V o " {\"s\": \"$C\"}$C")")" = "[\"\", [[\"w\", {\"o\": {\"s\": \"$C\"}}]]]" ] && [ "$(parse "$(V o '{"s": "</atem:invoke>"}')")" = '["", [["w", {"o": {"s": "</atem:invoke>"}}]]]' ] && [ "$(parse "$(V city "a => ${P}b$C")")" = "[\"\", [[\"w\", {\"city\": \"a => ${PJ}b\"}]]]" ] && ok "an object behind a space or left open, an arrow before a quoted tag" || bad "values: $(parse "$(V o " {\"s\": \"$C\"}$C")") $(parse "$(V o '{"s": "</atem:invoke>"}')") $(parse "$(V city "a => ${P}b$C")")"
[ "$(parse "$(V city "x>${P}b$C")")" = "[\"\", [[\"w\", {\"city\": \"x>${PJ}b\"}]]]" ] && ok "a quoted tag right behind a >" || bad "behind a >: $(parse "$(V city "x>${P}b$C")")"
O='<atem:invoke name="w"><atem:parameter name="n">3'; G='<atem:invoke name="g"><atem:parameter name="n">4</atem:parameter></atem:invoke>'
# the messages of a reply, as one text: <to> <words>, three pieces and an end each
flow() { local a=(); while [ $# -gt 1 ]; do a+=("<|start|>" "assistant" " to=$1" "<|message|>"); [ -n "$2" ] && a+=("$2"); a+=("<|eom|>"); shift 2; done; "$NL" chat-flow "${a[@]}"; }
[ "$(flow self r user A)" = "<think>r</think>A" ] && [ "$(flow self r self s user A)" = "<think>r"$'\n\n'"s</think>A" ] && [ "$(flow commentary "" self r user A)" = "<think>r</think>A" ] \
    && [ "$(flow self r commentary "" self s user A)" = "<think>r</think>A" ] && [ "$(flow user A self s user B)" = "A"$'\n\n'"B" ] && ok "one block of reasoning, before the text" || bad "messages: $(flow self r self s user A) $(flow commentary "" self r user A) $(flow self r commentary "" self s user A) $(flow user A self s user B)"
Z=$'\xe2\x80\x8b'
[ "$("$NL" chat-flow "<|start|>" "assistant to=self" "<|message|>" "a </" "think" "> b </think>" "<|eom|>" "<|start|>" "assistant to=user" "<|message|>" "A")" = "<think>a </think$Z> b </think$Z></think>A" ] && ok "a </think> in the reasoning does not end it" || bad "a </think> in the reasoning: $("$NL" chat-flow "<|start|>" "assistant to=self" "<|message|>" "a </" "think" "> b </think>" "<|eom|>" "<|start|>" "assistant to=user" "<|message|>" "A")"
K="$B<atem:invoke name=\"w\"><atem:parameter name=\"city\">{$C<atem:parameter name=\"b\">}$C</atem:invoke>$E"
[ "$(parse "$K")" = '["", [["w", {"city": "{", "b": "}"}]]]' ] && ok "a string that begins like an object" || bad "a string that begins like an object: $(parse "$K")"
K="$(V city "{\"s\":\"$C\"}$C")"
[ "$(parse "$K")" = "[\"\", [[\"w\", {\"city\": \"{\\\"s\\\":\\\"$C\\\"}\"}]]]" ] && ok "a string that is an object's text, a closing tag in it" || bad "a string that is an object's text: $(parse "$K")"
M=("<|start|>" "assistant to=user" "<|message|>")
[ "$("$NL" chat-flow "${M[@]}" A "${M[@]}" B)" = "A"$'\n\n'"B" ] && ok "a message begun before the last one ended" || bad "a message begun early: $("$NL" chat-flow "${M[@]}" A "${M[@]}" B)"
W4='["", [["w", {"n": 3}], ["g", {"n": 4}]]]'
[ "$(parse "$B$O</atem:invoke>$G$E" g)" = '["", [["g", {"n": 4}]]]' ] && ok "of two calls, the one to the function the caller chose" || bad "a chosen function: $(parse "$B$O</atem:invoke>$G$E" g)"
[ "$(parse "Hm. $B$O</atem:invoke>$G$E" +)" = '["Hm.\n\ng {\"n\":4}", [["w", {"n": 3}]]]' ] && ok "a call to a function that was not offered is text" || bad "a function not offered: $(parse "Hm. $B$O</atem:invoke>$G$E" +)"
[ "$(parse "$B$O</atem:invoke>$E$B$G$E")" = "$W4" ] && [ "$(parse "$B$O</atem:parameter>$G$E")" = "$W4" ] && [ "$(parse "$B$O</atem:parameter>$E$B$G$E")" = "$W4" ] && [ "$(parse "$B$O
$G$E")" = "$W4" ] && [ "$(parse "$B$O
<atem:parameter name=\"city\">x</atem:parameter></atem:invoke>$E")" = '["", [["w", {"n": 3, "city": "x"}]]]' ] && ok "a value or a call left open takes nothing from the next" || bad "left open: $(parse "$B$O</atem:invoke>$E$B$G$E") $(parse "$B$O</atem:parameter>$G$E") $(parse "$B$O</atem:parameter>$E$B$G$E")"
[ "$same" = "$NC" ] && ok "$NC conversations${MUSE_TEMPLATE:+, held to the template itself}" || bad "$((NC-same)) of $NC conversations"

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
