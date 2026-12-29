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
#       … and its experts streamed: a prompt of five chunks whose experts run
#       for several chunks together, the resident run's logits to the bit;
#       and prompt after prompt through one server, whose experts are sent for
#       before they are asked for
#    4. the tokenizer gives HF's ids (Qwen4's split is Qwen3.5's)
#    5. the MTP block (a sidecar mtp-*.gguf, as the published repositories
#       carry one): found beside the model (the best file that fits it,
#       not the best named), named by --mtp, refused by --mtp off; or
#       inside the model's own file; off under --ctx max but for streamed
#       experts, and where the model does not fit beside it; pulled
#       from a repository (a local stand-in for Hugging Face, $HF_ENDPOINT)
#       with the model — the model's own block, recorded in its manifest,
#       no model of its own: `rm` leaves a model named <name>.mtp, the
#       block going with the last model holding it — and recorded, not
#       fetched again, when hub's cache holds it; drafting 1 and 3 a step,
#       past the QSA budget and past a
#       prefill chunk, the greedy text is the plain decode's. The tiny
#       block's drafts are random — every one rejected, every drafted
#       position (the PLE conv's history among them) rolled back.
#       QWEN4_MTP_MODEL=<a real qwen4exp GGUF, its MTP block inside it,
#       in a file beside it or pulled with it> adds the accepting side: the same identity with
#       most drafts kept.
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
HFPID=""
trap '[ -n "$HFPID" ] && kill $HFPID 2>/dev/null; rm -rf "$WORK"' EXIT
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

echo "[1/6] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"

echo "[2/6] the tiny checkpoint, through llama.cpp's converter"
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
# (the MTP block, as the published repositories ship it: a file of its own)
if ! "$PY" tests/qwen4_ref.py mtp "$HF" >"$WORK/mtp.log" 2>&1; then
    echo "FAIL: could not add the MTP block:"; tail -5 "$WORK/mtp.log"; exit 1
fi
ln -s "$HF/model-mtp.safetensors" "$CONV/"
"$PY" -c 'import json,sys; c=json.load(open(sys.argv[1])); c["model_type"]="qwen4_exp_text_raw"; json.dump(c, open(sys.argv[2], "w"), indent=2)' "$HF/config.json" "$CONV/config.json"
mkdir -p "$WORK/mtp"
if ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$CONV" --mtp --outtype q8_0 --outfile "$WORK/mtp/mtp-tiny-Q8_0.gguf") >"$WORK/conv-mtp.log" 2>&1; then
    echo "FAIL: llama.cpp could not convert the MTP block:"; tail -5 "$WORK/conv-mtp.log"; exit 1
fi
for t in f32 q8_0; do
    if ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$CONV" --no-mtp --outtype "$t" --outfile "$WORK/tiny-$t.gguf") >"$WORK/conv-$t.log" 2>&1; then
        echo "FAIL: llama.cpp could not convert ($t):"; tail -5 "$WORK/conv-$t.log"; exit 1
    fi
done
# (and with the block inside the model's own file, as others ship it)
if ! (cd "$LLAMA_CPP" && PYTHONPATH=gguf-py "$PY" convert_hf_to_gguf.py "$CONV" --outtype f32 --outfile "$WORK/tiny-inside.gguf") >"$WORK/conv-inside.log" 2>&1; then
    echo "FAIL: llama.cpp could not convert (the MTP block inside):"; tail -5 "$WORK/conv-inside.log"; exit 1
fi
M="$WORK/tiny-f32.gguf"
ok "made and converted (f32, q8_0, the MTP block, the block inside)"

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

echo "[3/6] inside the QSA budget, past it, far past it, past a prefill chunk"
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

# a prompt stopped in its layer-major pass: the next one reads its own rows
if $NURL tests/ple_stop_test.nu "$WORK/ple_stop" >/dev/null 2>"$WORK/ple_stop.build"; then
    NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=24 "$WORK/ple_stop" "$M" >"$WORK/ple_stop.out" 2>"$WORK/ple_stop.err"
    grep -q "layer-major prefill: stopped" "$WORK/ple_stop.err" && ok "a prompt is stopped in its layer-major pass" || { bad "the stopped prompt did not go layer-major"; tail -2 "$WORK/ple_stop.err"; }
    grep -qx PASS "$WORK/ple_stop.out" && ok "a stopped prompt leaves nothing for the next" || { bad "a stopped prompt changes the next"; cat "$WORK/ple_stop.out"; }
else
    bad "ple_stop_test does not build"; tail -3 "$WORK/ple_stop.build"
fi
# a PLE table no decoder reads is refused as the model loads: a type with no
# size (99), one with a size and no decoder (26, i32)
for ty in 99 26; do
    "$PY" -c '
import sys
b = bytearray(open(sys.argv[1], "rb").read())
n = b"per_layer_token_embd.weight"
i = b.index(n) + len(n)
i += 4 + 8 * int.from_bytes(b[i:i + 4], "little")
b[i:i + 4] = int(sys.argv[3]).to_bytes(4, "little")
open(sys.argv[2], "wb").write(b)' "$M" "$WORK/ple-type.gguf" $ty
    "$NL" logits "$WORK/ple-type.gguf" "$SHORT" >/dev/null 2>"$WORK/ple-type.err" && bad "a PLE table of type $ty is taken"
    grep -q "PLE table is of a type nurllama cannot decode" "$WORK/ple-type.err" && ok "a PLE table of type $ty is refused" || { bad "a PLE table of type $ty"; tail -2 "$WORK/ple-type.err"; }
done
rm -f "$WORK/ple-type.gguf"

echo "[4/6] q8_0"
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
# (the CPU backend's experts streamed: a prompt's go an assignment at a
# time there, not through CUDA's grouped GEMM)
want=$(NURL_GPU=cpu "$NL" run "$Q" "$MID" -n 8 --temp 0 --ctx 512 2>/dev/null)
for sl in 6 20; do
    got=$(NURL_GPU=cpu NURLLAMA_EXPERT_SLOTS=$sl "$NL" run "$Q" "$MID" -n 8 --temp 0 --ctx 512 2>"$WORK/q8s.err")
    [ -n "$want" ] && [ "$got" = "$want" ] && ok "q8_0 on the CPU, $sl expert slots: the resident run's text" || { bad "q8_0 on the CPU, $sl expert slots"; grep panic "$WORK/q8s.err"; }
done

# a prompt of several chunks, its experts streamed: the router reads what its
# layer's mixer leaves, so the mixers of up to 32 chunks run first, and then the
# experts of up to eight of them together. The logits are the resident run's to
# the bit (with 6 slots, fewer than a layer has experts, the chunks go one after
# another, in rounds of products a pick: the chunk-by-chunk run's logits), whatever the RAM level holds and however
# short the window; the host waits for one routing a layer and window, and an
# expert is decoded once for all the chunks of a group.
if [ "$("$PY" -c 'import ctypes;ctypes.CDLL("libcuda.so.1").cuInit(0) and exit(1);print(1)' 2>/dev/null)" = 1 ]; then
    HUGE="$BIG$BIG And then:"; HN=$(ntok "$HUGE"); CH=$(((HN + 511) / 512))
    for MX in "$M" "$Q"; do
        TAG=$(basename "$MX" .gguf)
        "$NL" logits "$MX" "$HUGE" --ctx 4096 > "$WORK/whole.logits" 2>/dev/null
        NURLLAMA_LAYER_MAJOR=0 NURLLAMA_EXPERT_SLOTS=6 "$NL" logits "$MX" "$HUGE" --ctx 4096 > "$WORK/few.logits" 2>/dev/null
        for e in NURLLAMA_LAYER_MAJOR=0 NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_RAM=0 "NURLLAMA_EXPERT_RAM=1 NURLLAMA_EXPERT_DIRECT=1" "NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_WINDOW=1" "NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_WINDOW=3"; do for S in 6 24 40; do
            env NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=$S $e "$NL" logits "$MX" "$HUGE" --ctx 4096 > "$WORK/slots.logits" 2>"$WORK/slots.err"
            W=$(sed -n 's/.*\[experts\].* waits=\([0-9]*\).*/\1/p' "$WORK/slots.err"); T=$(sed -n 's/.*\[experts\].* tiles=\([0-9]*\).*/\1/p' "$WORK/slots.err")
            # (a group has no more chunks than a position has picks, 2, and a
            # window is whole groups: one of 3 chunks has 2)
            G=1; case $e in *WINDOW=1) G=$CH ;; *WINDOW=3) G=$(((CH + 1) / 2)) ;; esac
            REF="$WORK/whole.logits"; [ $S = 6 ] && REF="$WORK/few.logits"
            if ! grep -q "routed experts: $S of " "$WORK/slots.err"; then bad "$TAG, $HN tokens, $S slots, $e: not streamed"
            elif [ ! -s "$REF" ] || ! cmp -s "$REF" "$WORK/slots.logits"; then bad "$TAG, $HN tokens, $S slots, $e: other logits"
            elif [ "$e" = NURLLAMA_LAYER_MAJOR=0 ] || [ $S = 6 ] || [ "$MX" = "$M" ]; then ok "$TAG, $HN tokens, $S slots, $e: the same logits"  # (f32 has no grouped product)
            elif [ "$W" != $((8 * G)) ]; then bad "$TAG, $HN tokens, $S slots, $e: $W routings waited for, not one a layer and window ($((8 * G)))"
            elif [ "${T:-0}" -lt 1 ] || [ "$T" -gt $((HN * 2 * 8 / 64 + 8 * G * 8)) ]; then bad "$TAG, $HN tokens, $S slots, $e: experts decoded $T times"
            elif grep -q 'loaded one after another' "$WORK/slots.err"; then bad "$TAG, $HN tokens, $S slots, $e: a load failed and was repaired"
            else ok "$TAG, $HN tokens, $S slots, $e: the resident run's logits, $W routings waited for, $T tiles"; fi
        done; done
    done
    # prompt after prompt through one server: what the earlier ones picked says
    # which experts a later one sends for before its layers' mixers have run
    # (early=), rightly or not. The texts are the resident server's; with a RAM
    # level that holds few experts, and with none, too.
    LETTERS=$(awk 'BEGIN { x = 7; for (i = 0; i < 4000; i++) { x = (x * 1103 + 12345) % 65536; printf "%s%c", i ? " " : "", 97 + int(x / 64) % 26 } }')
    prompts() { # ENV…: four prompts' texts, the server's log in $WORK/srv
        local port=$((20000 + RANDOM % 20000)) i r
        env HOME="$WORK" NURLLAMA_HOME="$WORK/srvhome" NURLLAMA_VERBOSE=1 "$@" "$NL" --mtp off serve "$Q" --port $port --ctx 4096 > "$WORK/srv" 2>&1 &
        local pid=$!
        for i in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$port/api/tags" && break; sleep 0.1; done
        for i in 0 1400 3000 700; do
            r=$(curl -s -m 60 "http://127.0.0.1:$port/v1/completions" -H 'Content-Type: application/json' -d "{\"prompt\":\"${LETTERS:$i:3000}\",\"max_tokens\":24,\"temperature\":0}")
            # (no text, or none to speak of: like nothing else)
            case $r in *'"text":""'*) echo "empty $(date +%s%N)" ;; *'"text":'*) sed 's/.*"text"://; s/"finish_reason.*//' <<<"$r" ;; *) echo "no text $(date +%s%N)" ;; esac
        done
        kill $pid; wait $pid 2>/dev/null
    }
    want=$(prompts NURLLAMA_EXPERT_CACHE=0)
    for e in "NURLLAMA_EXPERT_SLOTS=24 NURLLAMA_EXPERT_RAM=64" "NURLLAMA_EXPERT_SLOTS=40 NURLLAMA_EXPERT_RAM=64" "NURLLAMA_EXPERT_SLOTS=24 NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_WINDOW=1" "NURLLAMA_EXPERT_SLOTS=24 NURLLAMA_EXPERT_RAM=1" "NURLLAMA_EXPERT_SLOTS=24 NURLLAMA_EXPERT_RAM=0"; do
        got=$(prompts $e); early=$(sed -n 's/.*\[experts\].* early=\([0-9]*\).*/\1/p' "$WORK/srv" | tail -1); early=${early:--1}
        case $e in *RAM=64*) g=$([ "$early" -gt 0 ] && echo 1) ;; *RAM=0) g=$([ "$early" = 0 ] && echo 1) ;; *) g=$([ "$early" -ge 0 ] && echo 1) ;; esac
        [ -n "$want" ] && [ "$want" = "$got" ] && [ -n "$g" ] && ! grep -q 'loaded one after another' "$WORK/srv" && ok "four prompts through one server, $e: the resident server's texts ($early experts sent for early)" || { bad "four prompts through one server, $e ($early experts sent for early)"; tail -2 "$WORK/srv"; }
    done
    # a chat that goes on where its history was left: the indexer keeps the raw
    # keys of an unfinished block of four and a few more, no longer all of them,
    # so the reply has to be a fresh server's for a history that ends anywhere in
    # a block — with the MTP block's drafts, whose indexer keeps its own, too.
    chat() { # PORT K TURNS: the reply to a conversation of TURNS user turns whose first has K letters more
        "$PY" - "$@" "$LETTERS" <<'PYEOF'
import json, sys, urllib.request
port, k, turns, letters = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
m = [dict(role="user", content=letters[:300 + 2 * k])]
if turns > 1:
    m += [dict(role="assistant", content="so it is"), dict(role="user", content=letters[2000:2120])]
r = urllib.request.Request("http://127.0.0.1:%s/v1/chat/completions" % port, json.dumps(dict(messages=m, max_tokens=40, temperature=0)).encode(), {"Content-Type": "application/json"})
d = json.load(urllib.request.urlopen(r, timeout=60))
c = d["choices"][0]["message"]
said = [c.get("reasoning_content") or "", c.get("content") or ""]
print(d["usage"].get("prompt_tokens_details", {}).get("cached_tokens", 0), json.dumps(said) if any(said) else "")
PYEOF
    }
    for mtp in off "$WORK/mtp/mtp-tiny-Q8_0.gguf"; do
        same=0; whole=0; reused=0
        for k in 0 1 2 3; do
            for keep in 1 0; do
                port=$((20000 + RANDOM % 20000))
                env HOME="$WORK" NURLLAMA_HOME="$WORK/srvhome" "$NL" --mtp "$mtp" serve "$Q" --port $port --ctx 4096 > "$WORK/srv" 2>&1 & pid=$!
                for i in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$port/api/tags" && break; sleep 0.1; done
                [ $keep = 1 ] && chat $port $k 1 > /dev/null
                chat $port $k 2 > "$WORK/turn2.$keep"
                kill $pid; wait $pid 2>/dev/null
            done
            read -r c a < "$WORK/turn2.1"; read -r c0 b < "$WORK/turn2.0"
            [ "${c:-0}" -gt 100 ] && [ "${c0:-1}" = 0 ] && reused=$((reused + 1))
            [ -n "$a" ] && [ "$a" = "$b" ] && same=$((same + 1))
        done
        [ $same = 4 ] && [ $reused = 4 ] && ok "a chat goes on from its history, four lengths, drafts $([ "$mtp" = off ] && echo off || echo on): a fresh server's replies" || bad "a chat goes on from its history, drafts $([ "$mtp" = off ] && echo off || echo on): $same of 4 replies the same, $reused of 4 reused"
    done
else
    echo "  SKIP (no CUDA device: prompts go chunk after chunk)"
fi

echo "[5/6] the tokenizer vs HF"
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

echo "[6/6] the MTP block's drafts"
# (beside the model: the main file linked into the MTP file's directory)
ln -s "$M" "$WORK/mtp/tiny.gguf"
MM="$WORK/mtp/tiny.gguf"
NURLLAMA_VERBOSE=1 "$NL" spec "$MM" "$SHORT" -n 4 --ctx 2048 2>"$WORK/mtp-found.err" >/dev/null
grep -q "MTP file mtp-tiny-Q8_0.gguf: the MTP block drafts" "$WORK/mtp-found.err" && ok "the MTP file beside the model is found" || { bad "the MTP file beside the model was not found"; tail -3 "$WORK/mtp-found.err"; }
NURLLAMA_VERBOSE=1 "$NL" spec "$M" "$SHORT" -n 4 --ctx 2048 --mtp "$WORK/mtp/mtp-tiny-Q8_0.gguf" 2>"$WORK/mtp-named.err" >/dev/null
grep -q "the MTP block drafts" "$WORK/mtp-named.err" && ok "--mtp FILE loads it" || bad "--mtp FILE did not load it"
if "$NL" spec "$MM" "$SHORT" -n 4 --ctx 2048 --mtp off >/dev/null 2>"$WORK/mtp-off.err"; then bad "--mtp off still drafts"; else
    grep -q "no MTP block" "$WORK/mtp-off.err" && ok "--mtp off leaves it" || bad "--mtp off: $(tail -1 "$WORK/mtp-off.err")"
fi
# (the search takes the best file that FITS: the main file itself, named
# Q8_0 so it ranks first, is not the block; the block named F16 is)
mkdir -p "$WORK/fit"
ln -s "$M" "$WORK/fit/tiny.gguf"
ln -s "$M" "$WORK/fit/mtp-aaa-Q8_0.gguf"
ln -s "$WORK/mtp/mtp-tiny-Q8_0.gguf" "$WORK/fit/mtp-tiny-F16.gguf"
NURLLAMA_VERBOSE=1 "$NL" spec "$WORK/fit/tiny.gguf" "$SHORT" -n 4 --ctx 2048 2>"$WORK/mtp-fit.err" >/dev/null
grep -q "MTP file mtp-tiny-F16.gguf: the MTP block drafts" "$WORK/mtp-fit.err" && ok "a better-ranked file that is not the model's block is passed over" || { bad "the search did not take the fitting MTP file"; grep "MTP file" "$WORK/mtp-fit.err" | tail -2; }

# the block inside the model's own file: it drafts with nothing named, the
# repository's separate file of the same block fits it too, and --mtp off
# and NURLLAMA_MTP=0 leave it
MI="$WORK/tiny-inside.gguf"
NURLLAMA_VERBOSE=1 "$NL" spec "$MI" "$SHORT" -n 4 --ctx 2048 2>"$WORK/mtp-inside.err" >/dev/null
grep -q "MTP file the model's own: the MTP block drafts" "$WORK/mtp-inside.err" && ok "a block inside the model's file drafts" || { bad "the block inside the model's file is not used"; tail -3 "$WORK/mtp-inside.err"; }
NURLLAMA_VERBOSE=1 "$NL" spec "$MI" "$SHORT" -n 4 --ctx 2048 --mtp "$WORK/mtp/mtp-tiny-Q8_0.gguf" 2>"$WORK/mtp-both.err" >/dev/null
grep -q "MTP file .*mtp-tiny-Q8_0.gguf: the MTP block drafts" "$WORK/mtp-both.err" && ok "a separate file fits a model that has the block inside" || { bad "the separate file is refused"; grep "MTP file" "$WORK/mtp-both.err" | tail -2; }
"$NL" spec "$MI" "$SHORT" -n 4 --ctx 2048 --mtp off >/dev/null 2>"$WORK/mtp-ioff.err" && bad "--mtp off still drafts with the block inside"
NURLLAMA_MTP=0 "$NL" spec "$MI" "$SHORT" -n 4 --ctx 2048 >/dev/null 2>"$WORK/mtp-ienv.err" && bad "NURLLAMA_MTP=0 still drafts with the block inside"
grep -q "no MTP block" "$WORK/mtp-ioff.err" && grep -q "no MTP block" "$WORK/mtp-ienv.err" && ok "--mtp off and NURLLAMA_MTP=0 leave the block inside" || bad "the block inside, off: $(tail -1 "$WORK/mtp-ioff.err")"
# a file named that is not there is a warning and no drafts: the block inside
# is not what was asked for
"$NL" spec "$MI" "$SHORT" -n 4 --ctx 2048 --mtp "$WORK/no-such.gguf" >/dev/null 2>"$WORK/mtp-gone.err" && bad "--mtp with no such file drafts with the block inside"
grep -q "the MTP file names no file" "$WORK/mtp-gone.err" && grep -q "no MTP block" "$WORK/mtp-gone.err" && ok "--mtp with no such file: no drafts, and not the block inside" || bad "--mtp with no such file: $(tail -1 "$WORK/mtp-gone.err")"
# a device with room for the model or the block, not both: the model loads,
# without drafts (the least memory it runs in is where that shows)
"$NL" run "$MI" "$SHORT" -n 8 --temp 0 --ctx 2048 --mtp off 2>/dev/null >"$WORK/mtp-plain.txt"
tight() { NURLLAMA_DEVICE_MIB=$1 "$NL" run "$MI" "$SHORT" -n 8 --temp 0 --ctx 2048 >"$WORK/mtp-tight.txt" 2>"$WORK/mtp-tight.err"; }
mib=520
while [ $mib -lt 2000 ] && ! tight $mib; do mib=$((mib + 16)); done
mib=$((mib - 14))
while [ $mib -lt 2000 ] && ! tight $mib; do mib=$((mib + 2)); done
grep -q "loaded again without it" "$WORK/mtp-tight.err" && [ -s "$WORK/mtp-tight.txt" ] && cmp -s "$WORK/mtp-tight.txt" "$WORK/mtp-plain.txt" && ok "no room beside the block: the model loads without it" || { bad "no room beside the block, at $mib MiB"; tail -2 "$WORK/mtp-tight.err"; }
# --ctx max: the context takes the block's room, unless the experts are
# streamed — then the expert cache gives it
NURLLAMA_VERBOSE=1 "$NL" run "$MI" "$SHORT" -n 8 --temp 0 --ctx max 2>"$WORK/mtp-max.err" >"$WORK/mtp-max.txt"
grep -q "left off: --ctx max" "$WORK/mtp-max.err" && ok "--ctx max leaves the block off" || { bad "--ctx max: the block"; grep "MTP file" "$WORK/mtp-max.err" | tail -2; }
NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=24 "$NL" run "$MI" "$SHORT" -n 8 --temp 0 --ctx max --draft 1 2>"$WORK/mtp-maxs.err" >"$WORK/mtp-maxs.txt"
grep -q "the MTP block drafts" "$WORK/mtp-maxs.err" && ok "--ctx max with the experts streamed drafts" || { bad "--ctx max, experts streamed: no drafts"; grep "MTP file" "$WORK/mtp-maxs.err" | tail -2; }
[ -s "$WORK/mtp-max.txt" ] && cmp -s "$WORK/mtp-max.txt" "$WORK/mtp-maxs.txt" && ok "… and gives the same greedy text" || bad "--ctx max, experts streamed: another text"

# pull from a repository: a local stand-in for Hugging Face ($HF_ENDPOINT)
# holding the main file, its block and another model's (the main file
# again: no block of this one)
mkdir -p "$WORK/hf/O/R"
cp "$M" "$WORK/hf/O/R/tiny-F32.gguf"
cp "$WORK/mtp/mtp-tiny-Q8_0.gguf" "$WORK/hf/O/R/mtp-tiny-Q8_0.gguf"
cp "$M" "$WORK/hf/O/R/mtp-other-Q8_0.gguf"
cat > "$WORK/hfsrv.py" <<'PYEOF2'
import http.server, os, sys, json, hashlib
ROOT, LOG = sys.argv[2], open(sys.argv[3], 'a', buffering=1)
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        LOG.write('GET %s\n' % self.path)
        p = self.path.split('?')[0].strip('/').split('/')
        if p[:2] == ['api', 'models'] and len(p) >= 6 and p[4] == 'tree':
            d = os.path.join(ROOT, p[2], p[3]); out = []
            for f in sorted(os.listdir(d)):
                b = open(os.path.join(d, f), 'rb').read()
                out.append({'type': 'file', 'path': f, 'size': len(b), 'oid': '0' * 40,
                            'lfs': {'oid': hashlib.sha256(b).hexdigest(), 'size': len(b)}})
            body = json.dumps(out).encode()
        elif len(p) >= 5 and p[2] == 'resolve':
            f = os.path.join(ROOT, p[0], p[1], '/'.join(p[4:]))
            if not os.path.isfile(f):
                self.send_response(404); self.end_headers(); return
            body = open(f, 'rb').read()
            rng = self.headers.get('Range')
            if rng:  # hub fetches a large file in ranges: bytes=a-b
                a, b = rng.split('=')[1].split('-')
                a, b = int(a), int(b) if b else len(body) - 1
                total = len(body); body = body[a:b + 1]
                self.send_response(206)
                self.send_header('Content-Range', 'bytes %d-%d/%d' % (a, b, total))
                self.send_header('Content-Length', str(len(body)))
                self.end_headers(); self.wfile.write(body); return
        else:
            self.send_response(404); self.end_headers(); return
        self.send_response(200)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
class S(http.server.ThreadingHTTPServer):
    def handle_error(self, *a): pass  # (a client closing early: no traceback)
S(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
PYEOF2
HFPORT=$(( (RANDOM % 20000) + 20000 ))
"$PY" "$WORK/hfsrv.py" "$HFPORT" "$WORK/hf" "$WORK/hf.log" &
HFPID=$!
for _ in $(seq 1 50); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$HFPORT/api/models/O/R/tree/main" && break; sleep 0.1; done
MTPSHA=$(sha256sum "$WORK/hf/O/R/mtp-tiny-Q8_0.gguf" | cut -d' ' -f1)
hfnl() { HF_ENDPOINT="http://127.0.0.1:$HFPORT" NURLLAMA_HOME="$WORK/store" NURL_MODELS="$WORK/hubc" "$NL" "$@"; }
hfnl pull hf.co/O/R/tiny-F32.gguf --name q4 >"$WORK/pull.out" 2>&1
"$PY" -c "import json,sys; sys.exit(json.load(open(sys.argv[1])).get('mtp') != 'sha256:' + sys.argv[2])" "$WORK/store/manifests/q4" "$MTPSHA" \
    && ok "pull fetches the model's own block (not another's) into its manifest" || { bad "pull did not record the block"; tail -3 "$WORK/pull.out"; }
grep -q "resolve/main/mtp-other" "$WORK/hf.log" && bad "pull fetched another model's block" || true
hfnl list | grep -q "q4.mtp" && bad "the block is listed as a model" || ok "the block is no model of the store (list)"
NURLLAMA_VERBOSE=1 hfnl spec q4 "$SHORT" -n 4 --ctx 2048 2>"$WORK/mtp-pulled.err" >/dev/null
grep -q "the MTP block drafts" "$WORK/mtp-pulled.err" && ok "a pulled model drafts with the block pulled with it" || { bad "the pulled block is not used"; grep "MTP" "$WORK/mtp-pulled.err" | tail -2; }
# a model named q4.mtp is a model of its own: removing q4 leaves it, and
# the block both were pulled with stays until neither holds it
hfnl pull hf.co/O/R/tiny-F32.gguf --name q4.mtp >/dev/null 2>&1
hfnl rm q4 >/dev/null 2>&1
[ -f "$WORK/store/manifests/q4.mtp" ] && [ -f "$WORK/store/blobs/sha256-$MTPSHA" ] && ok "rm q4 leaves the model q4.mtp and the block it holds too" || bad "rm q4 removed what q4.mtp holds"
hfnl rm q4.mtp >/dev/null 2>&1
[ ! -f "$WORK/store/blobs/sha256-$MTPSHA" ] && ok "the block goes with the last model holding it" || bad "the block lingered after its last model"
# the same file pulled again keeps the block recorded with it
: > "$WORK/hf.log"
hfnl pull hf.co/O/R/tiny-F32.gguf --name q4b >/dev/null 2>&1
hfnl pull hf.co/O/R/tiny-F32.gguf --name q4b >/dev/null 2>&1
"$PY" -c "import json,sys; sys.exit(json.load(open(sys.argv[1])).get('mtp') != 'sha256:' + sys.argv[2])" "$WORK/store/manifests/q4b" "$MTPSHA" \
    && ok "a pull of the same file again keeps the block recorded with it" || bad "the re-pull lost the block"
# a block's download is checked against its published digest: its
# staging file (its URL's) holding other bytes is refused and dropped, and
# the next pull fetches it whole
hfnl rm q4b >/dev/null 2>&1
SZ=$(stat -c %s "$WORK/hf/O/R/mtp-tiny-Q8_0.gguf")
MPART="$WORK/store/blobs/src-$(printf '%s' "http://127.0.0.1:$HFPORT/O/R/resolve/main/mtp-tiny-Q8_0.gguf" | sha256sum | cut -d' ' -f1).part"
head -c $((SZ / 2)) /dev/urandom > "$MPART"
hfnl pull hf.co/O/R/tiny-F32.gguf --name q6 >"$WORK/pull6.out" 2>&1
grep -q "not the published file" "$WORK/pull6.out" && [ ! -f "$MPART" ] && ok "a block resumed from other bytes is refused by its digest and its part dropped" || { bad "a mixed block download was not refused"; tail -2 "$WORK/pull6.out"; }
hfnl rm q6 >/dev/null 2>&1
hfnl pull hf.co/O/R/tiny-F32.gguf --name q6 >/dev/null 2>&1
"$PY" -c "import json,sys; sys.exit(json.load(open(sys.argv[1])).get('mtp') != 'sha256:' + sys.argv[2])" "$WORK/store/manifests/q6" "$MTPSHA" \
    && ok "the next pull fetches the block whole" || bad "the block was not fetched after the refused part"
# a block hub's cache holds already (fetched with the model by hub ref):
# recorded, not fetched again
hfnl run O/R@main/tiny-F32.gguf "$SHORT" -n 1 --temp 0 >/dev/null 2>"$WORK/hubref.err"
ls "$WORK/hubc/blobs/sha256-$MTPSHA" >/dev/null 2>&1 && ok "a hub ref fetches the block into hub's cache" || { bad "the hub ref did not fetch the block"; grep -i "mtp\|hub:" "$WORK/hubref.err" | tail -2; }
: > "$WORK/hf.log"
hfnl pull hf.co/O/R/tiny-F32.gguf --name q5 >"$WORK/pull5.out" 2>&1
"$PY" -c "import json,sys; sys.exit(json.load(open(sys.argv[1])).get('mtp') != 'sha256:' + sys.argv[2])" "$WORK/store/manifests/q5" "$MTPSHA" \
    && ! grep -q "resolve/main/mtp-" "$WORK/hf.log" && ok "a block in hub's cache is recorded, not fetched again" || { bad "the cached block: $(tail -2 "$WORK/pull5.out")"; }
NURLLAMA_VERBOSE=1 hfnl spec q5 "$SHORT" -n 4 --ctx 2048 2>"$WORK/mtp-q5.err" >/dev/null
grep -q "the MTP block drafts" "$WORK/mtp-q5.err" && ok "the model drafts with the block hub's cache holds" || bad "the cached block is not used"
kill $HFPID 2>/dev/null; HFPID=""

# spec_same <label> <model> <prompt> <n>: greedy, drafting 1 and 3 a step
# == the plain decode (MTP off); prints the last run's acceptance
spec_same() {
    local label="$1" model="$2" prompt="$3" n="$4" k plain
    plain=$("$NL" run "$model" "$prompt" -n "$n" --temp 0 --ctx 4096 --mtp off 2>/dev/null)
    [ -n "$plain" ] || { bad "$label: the plain decode gave nothing"; return; }
    for k in 1 3; do
        if [ "$("$NL" spec "$model" "$prompt" -n "$n" --draft "$k" --ctx 4096 2>"$WORK/spec.err")" = "$plain" ]; then
            ok "$label: drafting $k a step, the greedy text is the plain decode's ($(grep -o '([0-9.]* drafts accepted a step)' "$WORK/spec.err"))"
        else bad "$label: drafting $k a step changed the greedy text"; fi
    done
}
spec_same "short prompt" "$MM" "$SHORT" 24
spec_same "mid prompt (past the QSA budget)" "$MM" "$MID" 24
spec_same "big prompt (past a prefill chunk)" "$MM" "$BIG" 16
spec_same "the block inside, mid prompt" "$MI" "$MID" 24
if [ -n "${QWEN4_MTP_MODEL:-}" ]; then
    spec_same "QWEN4_MTP_MODEL" "$QWEN4_MTP_MODEL" "Write a Python function that checks whether a number is prime." 128
    A=$(grep -o '[0-9.]* drafts accepted a step' "$WORK/spec.err" | cut -d' ' -f1)
    awk -v a="${A:-0}" 'BEGIN { exit !(a > 1.0) }' && ok "QWEN4_MTP_MODEL: drafting 3, $A of them kept a step" || bad "QWEN4_MTP_MODEL: only ${A:-0} drafts kept a step"
else
    echo "  SKIP the accepting side (QWEN4_MTP_MODEL=<a qwen4exp GGUF with its MTP file>)"
fi

echo "== nurllama qwen4 tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
