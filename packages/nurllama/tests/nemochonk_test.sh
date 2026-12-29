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
#    5. images     a tiny Pixtral projector: the tower's rows, then a
#                  reply about an image over the server, its experts all
#                  resident, lending the tower their slots, and too few to lend
#    6. chat       the conversations of tests/mistral_chats.json, byte for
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
# (the user's own settings are not the test's: each case names its own)
unset ${!NURLLAMA_@}

echo "[1/7] build nurllama, make the model"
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

echo "[2/7] logits against numpy"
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
# (a build that dies on the device is no machine without one)
if [ "$BACKENDS" = cpu ]; then [ "${NURL_GPU:-}" != cpu ] && [ -z "${CUDA_VISIBLE_DEVICES+x}" ] && command -v nvidia-smi >/dev/null && nvidia-smi -L 2>/dev/null | grep -q GPU && bad "there is a CUDA device, and nurllama did not run on it" || echo "  SKIP CUDA (no device)"; fi
on() { [ "$1" = cpu ] && echo NURL_GPU=cpu || echo NURLLAMA_TEST=1; }
for be in $BACKENDS; do for m in f32 q; do for w in short long; do
    [ $w = short ] && P="$SHORT" || P="$LONG"
    env "$(on $be)" "${F32X[@]}" "$NL" logits "$WORK/$m.gguf" "$P" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
    close "$WORK/o" "$WORK/$m.$w" 2e-5 && ok "$m, $w prompt, $be" || bad "$m, $w prompt, $be"
done; done; done
# (layers whose experts are of two types, out of a cache: a slot holds each as
# its own — every float product exact, for with x in int8 another expert may win)
for x in 1 2; do
    "$PY" $REF make "$WORK/mix$x.gguf" q "" n_exp=64 latent=256 ff_exp=512 mix=$x && "$PY" $REF logits "$WORK/mix$x.gguf" "$IL" > "$WORK/mix$x.long"
    for be in $BACKENDS; do for r in 0 64; do
        env "$(on $be)" "${F32X[@]}" NURLLAMA_EXPERT_SLOTS=130 NURLLAMA_EXPERT_RAM=$r "$NL" logits "$WORK/mix$x.gguf" "$LONG" --ctx 2048 > "$WORK/o" 2>"$WORK/err" || tail -2 "$WORK/err"
        close "$WORK/o" "$WORK/mix$x.long" 2e-5 && ok "experts of two types ($x), 130 slots, $r MiB in RAM, $be" || bad "experts of two types ($x), 130 slots, $r MiB in RAM, $be"
    done; done
done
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

echo "[3/7] greedy text"
text() { env "${@:3}" "$NL" run "$WORK/$1.gguf" "$2" -n 24 --temp 0 --ctx 1024 --mtp off 2>/dev/null; }
for be in $BACKENDS; do for m in f32 q; do
    want=$("$NL" detok "$WORK/$m.gguf" $(cat "$WORK/$m.greedy"))
    [ "$(text $m "$SHORT" "$(on $be)" "${F32X[@]}")" = "$want" ] && ok "$m, 24 tokens, $be" || bad "$m, 24 tokens, $be"
done; done

echo "[4/7] the experts streamed (5 used of 300 a layer, 4 such layers)"
for be in $BACKENDS; do for sl in 40 200; do
    env "$(on $be)" "${F32X[@]}" NURLLAMA_EXPERT_SLOTS=$sl NURLLAMA_VERBOSE=1 "$NL" logits "$WORK/q.gguf" "$LONG" --ctx 2048 > "$WORK/o" 2>"$WORK/err"
    if grep -q "routed experts: $sl of 1200" "$WORK/err"; then
        close "$WORK/o" "$WORK/q.long" 2e-5 && ok "$sl slots, $be" || bad "$sl slots, $be"
    else bad "$sl slots, $be: not streamed"; grep 'routed' "$WORK/err"; fi
done; done
# (a prompt of four chunks and five positions, the default kernels: a layer's
# experts come for all of it at once, beside the kernels — the host waits for
# one routing a layer, not one a chunk — whatever the RAM level holds, and
# past the page cache; the logits are the resident run's to the bit)
if [ "$BACKENDS" != cpu ]; then
    LETTERS=$(awk 'BEGIN { x = 7; for (i = 0; i < 2052; i++) { x = (x * 1103 + 12345) % 65536; printf "%s%c", i ? " " : "", 97 + int(x / 64) % 26 } }')
    "$NL" logits "$WORK/q.gguf" "$LETTERS" --ctx 4096 > "$WORK/whole" 2>"$WORK/err"
    for e in NURLLAMA_LAYER_MAJOR=0 NURLLAMA_EXPERT_RAM=0 NURLLAMA_EXPERT_RAM=1 NURLLAMA_EXPERT_RAM=64 "NURLLAMA_EXPERT_RAM=0 NURLLAMA_EXPERT_DIRECT=1" "NURLLAMA_EXPERT_RAM=1 NURLLAMA_EXPERT_DIRECT=1" "NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_DIRECT=1" "NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_WINDOW=1" "NURLLAMA_EXPERT_RAM=0 NURLLAMA_EXPERT_WINDOW=2" "NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_WINDOW=3"; do for sl in 610 700 1100; do
        env NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=$sl $e "$NL" logits "$WORK/q.gguf" "$LETTERS" --ctx 4096 > "$WORK/o" 2>"$WORK/err"
        W=$(sed -n 's/.*\[experts\].* waits=\([0-9]*\).*/\1/p' "$WORK/err")
        # (4 layers of 2048 · 5 picks in tiles of 64, and one more an expert,
        # once for all four chunks — or, the window shorter, once a window)
        G=1; lo=640; case $e in *WINDOW=1) G=4; lo=1841 ;; *WINDOW=[23]) G=2; lo=1300 ;; esac
        T=$(sed -n 's/.*\[experts\].* tiles=\([0-9]*\).*/\1/p' "$WORK/err")
        if ! grep -q "routed experts: $sl of 1200" "$WORK/err"; then bad "2053 positions, $sl slots, $e: not streamed"
        elif ! cmp -s "$WORK/whole" "$WORK/o"; then bad "2053 positions, $sl slots, $e: logits differ from the resident run's"
        elif [ "$e" != NURLLAMA_LAYER_MAJOR=0 ] && [ "$W" != 4 ]; then bad "2053 positions, $sl slots, $e: $W routings waited for, not one a layer"
        elif [ "$e" != NURLLAMA_LAYER_MAJOR=0 ] && { [ "${T:-0}" -lt $lo ] || [ "$T" -gt $((640 + 1200 * G)) ]; }; then bad "2053 positions, $sl slots, $e: experts decoded $T times"
        elif grep -q 'loaded one after another' "$WORK/err"; then bad "2053 positions, $sl slots, $e: a load failed and was repaired"
        else ok "2053 positions, $sl slots, $e: the resident run's logits, $W routings waited for"; fi
    done; done
    # (… its keys scored for a few positions at a time, as on a device with
    # little memory left)
    "$NL" logits "$WORK/q.gguf" "$LETTERS" --ctx 4096 > "$WORK/s0" 2>/dev/null
    for r in 16 100; do
        NURLLAMA_SCORE_ROWS=$r "$NL" logits "$WORK/q.gguf" "$LETTERS" --ctx 4096 > "$WORK/s1" 2>/dev/null
        [ -s "$WORK/s0" ] && cmp -s "$WORK/s0" "$WORK/s1" && ok "keys scored $r positions at a time: the same logits" || bad "keys scored $r positions at a time: other logits"
    done
    # (… and prompt after prompt through one server, more experts than slots,
    # the later prompts' out of the RAM level the earlier ones filled)
    "$PY" $REF make "$WORK/few.gguf" q "" n_exp=64
    ask() { # PORT: the three prompts' texts
        local i
        local r
        for i in 0 700 1400; do
            r=$(curl -s -m 60 "http://127.0.0.1:$1/v1/completions" -H 'Content-Type: application/json' -d "{\"prompt\":\"${LETTERS:$i:2400}\",\"max_tokens\":${TOKENS:-16},\"temperature\":0}")
            # (no text, or none to speak of: like nothing else)
            case $r in *'"text":""'*) echo "empty $(date +%s%N)" ;; *'"text":'*) sed 's/.*"text"://; s/"finish_reason.*//' <<<"$r" ;; *) echo "no text $(date +%s%N)" ;; esac
        done
    }
    prompts() { # ENV…: three prompts' texts, the server's log in $WORK/srv
        local port=$((20000 + RANDOM % 20000)) i
        env NURLLAMA_HOME="$WORK/home" NURLLAMA_VERBOSE=1 "$@" "$NL" serve "$WORK/${MODEL:-few}.gguf" --port $port --ctx ${CTX:-4096} --mtp off > "$WORK/srv" 2>&1 &
        local pid=$!
        for i in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$port/api/tags" && break; sleep 0.1; done
        ask $port
        kill $pid; wait $pid 2>/dev/null
    }
    want=$(prompts NURLLAMA_EXPERT_CACHE=0)
    for e in NURLLAMA_EXPERT_RAM=3 NURLLAMA_EXPERT_RAM=64 "NURLLAMA_EXPERT_RAM=3 NURLLAMA_EXPERT_DIRECT=1" "NURLLAMA_EXPERT_RAM=64 NURLLAMA_EXPERT_DIRECT=1"; do
        got=$(prompts NURLLAMA_EXPERT_SLOTS=130 $e)
        n=$(grep -c 'layer-major prefill' "$WORK/srv"); r=$(sed -n 's/.*prompt .* loads (\([0-9]*\) from RAM.*reply.*/\1/p' "$WORK/srv" | awk '{ n += $1 } END { print n + 0 }')
        [ -n "$want" ] && [ "$want" = "$got" ] && [ "$n" -ge 3 ] && [ "$r" -gt 0 ] && ! grep -q 'loaded one after another' "$WORK/srv" && ok "three prompts through one server, $e: the resident server's texts ($r experts from RAM)" || bad "three prompts through one server, $e: $n layer-major, $r experts from RAM"
    done
    # (a window whose rows of scores are long enough to be sifted: a step's
    # plan is kept and run again a position on, as a graph or launch by launch)
    "$PY" $REF make "$WORK/long.gguf" q "" n_exp=64 ctx=65536
    long=$(MODEL=long CTX=65536 prompts); got=$(MODEL=long CTX=65536 prompts NURLLAMA_GRAPH=0)
    [ -n "$long" ] && [ "$long" = "$got" ] && ok "a window of 65536: the same texts with graphs and without" || bad "a window of 65536: other texts without graphs"
    # (experts as wide as a down projection laid out by columns takes: a
    # reply waits for up projections alone and reads the rest where the copies
    # in RAM are — with places for all of them, and with fewer than it needs)
    "$PY" $REF make "$WORK/cols.gguf" q "" n_exp=64 latent=256 ff_exp=512
    wide=$(MODEL=cols TOKENS=60 prompts NURLLAMA_EXPERT_CACHE=0)
    # (the layout is one for tensor cores: elsewhere nothing is read in RAM)
    dev=$(sed -n 's/^\[nurllama\] device: //p' "$WORK/srv" | head -1)
    cap=$(nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader 2>/dev/null | grep -F "$dev," | head -1 | sed 's/.*, *//')
    far=$(awk -v c="${cap:-?}" 'BEGIN { if (c == "?") print "?"; else print (c >= 8) }')
    [ "$far" = 1 ] || echo "  SKIP down projections read in RAM: tensor cores of ${dev:-the device}: ${cap:-unknown}"
    for e in "NURLLAMA_EXPERT_SLOTS=130 NURLLAMA_EXPERT_RAM=64" "NURLLAMA_EXPERT_SLOTS=130 NURLLAMA_EXPERT_RAM=28" "NURLLAMA_EXPERT_SLOTS=100 NURLLAMA_EXPERT_RAM=64" "NURLLAMA_EXPERT_SLOTS=130 NURLLAMA_EXPERT_RAM=0"; do
        got=$(MODEL=cols TOKENS=60 prompts $e)
        f=$(sed -n 's/.*reply .* copied back), \([0-9]*\) used from RAM.*/\1/p' "$WORK/srv" | awk '{ n += $1 } END { print n + 0 }')
        case $far$e in 0*|*RAM=0) g=$([ "$f" = 0 ] && echo 1) ;; \?*) g=1 ;; *) g=$([ "$f" -gt 20 ] && echo 1) ;; esac
        # (an expert is 2 x 256 x 512 weights of 17/32 bytes: each load counts it once, whether it came whole or in halves)
        b=$(sed -n 's/.*reply [0-9]* hits, \([0-9]*\) loads .* \([0-9]*\) MiB in .*/\1 \2/p' "$WORK/srv" | awk '{ n += $1; b += $2 } END { print (b <= n * 139264 / 1048576 + 1) ? 1 : 0, b "MiB_for_" n }')
        [ "${b% *}" = 1 ] || bad "down projections by columns, $e: bytes counted twice (${b#* })"
        [ -n "$wide" ] && [ "$wide" = "$got" ] && [ -n "$g" ] && ok "down projections by columns, $e: the resident server's texts ($f of them read in RAM)" || bad "down projections by columns, $e: $f of them read in RAM"
    done
    # (`start` loads the model as it starts and fills the cache while nobody
    # asks: the first prompt reads nothing from the file; what the prompts
    # used goes into a file and is what the next start fills it with first)
    warm() { # NAME: a `start -y` whose cache is full, the three prompts' texts, its log in $WORK/$1.log
        local port=$((20000 + RANDOM % 20000)) i
        mkdir -p "$WORK/whome"
        printf '{"model":"%s","host":"127.0.0.1","port":%s,"auth":"open","ctx":4096,"mtp":"off"%s}' "$WORK/few.gguf" $port "${2:-}" > "$WORK/whome/config.json"
        env NURLLAMA_HOME="$WORK/whome" NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=${SLOTS:-130} NURLLAMA_EXPERT_RAM=64 "$NL" start -y > "$WORK/$1.log" 2>&1 &
        local pid=$!
        for i in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$port/api/tags" && break; sleep 0.1; done
        if [ -z "${2:-}" ]; then for i in $(seq 1 100); do grep -q 'cache is filled' "$WORK/$1.log" && break; sleep 0.1; done; else for i in $(seq 1 100); do grep -q 'loaded at the first request' "$WORK/$1.log" && break; sleep 0.1; done; grep -q 'loaded at the first request' "$WORK/$1.log" || echo 'no word on it'; fi
        grep -c ' loaded .*few.gguf' "$WORK/$1.log" > "$WORK/$1.early"
        grep -c 'cache is filled' "$WORK/$1.log" > "$WORK/$1.full"
        ask $port
        kill $pid; wait $pid 2>/dev/null
    }
    first() { sed -n 's/.*prompt [0-9]* hits, \([0-9]*\) loads (\([0-9]*\) from RAM.*/\1 \2/p' "$WORK/$1.log" | head -1; }
    got=$(warm w1); read -r l r <<<"$(first w1)"
    [ "$want" = "$got" ] && [ "$(cat "$WORK/w1.early")" = 1 ] && [ "$(cat "$WORK/w1.full")" = 1 ] && [ "${l:-x}" = "${r:-y}" ] && ok "start: the cache full before the first prompt ($l loads, all from RAM), the resident server's texts" || bad "start: ${l:-?} loads, ${r:-?} from RAM, loaded early: $(cat "$WORK/w1.early")"
    heat=$(ls "$WORK/whome/heat/"*.heat 2>/dev/null)
    [ -n "$heat" ] && [ "$(od -An -c -N4 "$heat" | tr -d ' ')" = NLH1 ] && ok "start: what the prompts used is kept" || bad "start: no counts kept"
    got=$(warm w2); read -r l r <<<"$(first w2)"
    [ "$want" = "$got" ] && [ "$(cat "$WORK/w2.full")" = 1 ] && [ "${l:-x}" = "${r:-y}" ] && [ "$l" -lt "$(first w1 | cut -d' ' -f1)" ] && ok "start again: $l loads for the first prompt, from the counts of the last run" || bad "start again: ${l:-?} loads for the first prompt, $(first w1) before"
    head -c 100 "$heat" > "$heat.cut"; mv "$heat.cut" "$heat"; got=$(warm w3)
    [ "$want" = "$got" ] && ok "start: a damaged file of counts is none" || bad "start: a damaged file of counts"
    # (fewer slots than a step of the filling takes; a layer's experts then go
    # in rounds, whose texts are their own)
    few=$(prompts NURLLAMA_EXPERT_SLOTS=40 NURLLAMA_EXPERT_RAM=64); got=$(SLOTS=40 warm w5); f=$(cat "$WORK/w5.full"); read -r l r <<<"$(first w5)"
    [ -n "$few" ] && [ "$few" = "$got" ] && [ "$f" = 1 ] && [ "${l:-x}" = "${r:-y}" ] && ok "start: 40 slots filled, and RAM ($l loads for the first prompt, none from the file)" || bad "start: 40 slots: filled before the first prompt: ${f:-0}, ${l:-?} loads, ${r:-?} from RAM"
    got=$(warm w4 ',"preload":false')
    [ "$want" = "$got" ] && [ "$(cat "$WORK/w4.early")" = 0 ] && ok "\"preload\": false: nothing before the first request" || bad "\"preload\": false: loaded early: $(cat "$WORK/w4.early")"
fi

echo "[5/7] the MTP block, a file of its own"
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
    r="$(drafts 700)$(drafts 500)$(drafts 500 --mtp "$WORK/mtp.gguf")$(drafts 500 --draft 1)$(NURLLAMA_DRAFT=1 drafts 500)$(NURLLAMA_DRAFT=1 drafts 500 --draft 0)"
    [ "$r" = 101110 ] && ok "a block found is used when half of the experts fit; one named, or drafts asked for, always" || bad "drafts by the experts that fit: $r"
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

echo "[6/7] images"
if [ "$BACKENDS" = cpu ]; then echo "  SKIP (CUDA only)"; else
    "$PY" $REF mmproj "$WORK/mm.gguf"; "$PY" $REF make "$WORK/chat.gguf" q "" chat=1
    # (made larger, over white and smaller, to a token budget, one token)
    n=0
    for c in "100 60 rgb 1024" "300 200 rgba 1024" "300 200 rgb 8" "5 9 rgba 1024"; do
        read -r w h mode most <<<"$c"
        "$PY" $REF picture $w $h $mode "$WORK/p.png"; "$PY" $REF vision "$WORK/mm.gguf" $w $h $mode $most > "$WORK/vis.ref"
        NURLLAMA_IMAGE_TOKENS=$most "$NL" vision-embed "$WORK/mm.gguf" "$WORK/p.png" "$WORK/vis.f32" 2>"$WORK/err" | cut -d' ' -f1,2 > "$WORK/vis.grid" || tail -2 "$WORK/err"
        "$PY" - "$WORK" <<'PYEOF' && n=$((n+1)) || echo "    $c"
import sys, numpy as np
w = sys.argv[1]
grid, rows = open(w + '/vis.ref').read().split('\n', 1)
a, b = np.fromfile(w + '/vis.f32', '<f4'), np.array(rows.split(), float)
if open(w + '/vis.grid').read().strip() != grid or a.size != b.size: sys.exit("    another grid than " + grid)
rel = np.linalg.norm(a - b) / np.linalg.norm(b)
print("    %s tokens, off by %.3g" % (grid, rel))
sys.exit(not rel < 1e-5)
PYEOF
    done
    [ $n = 4 ] && ok "four images through the tower" || bad "the tower ($n of 4 images)"
    head='[MODEL_SETTINGS]{"reasoning_effort": "low"}[/MODEL_SETTINGS][INST]'
    "$PY" $REF picture 300 200 rgba "$WORK/p.png"
    "$PY" $REF see "$WORK/chat.gguf" "$WORK/mm.gguf" 300 200 rgba "$("$NL" tokenize "$WORK/chat.gguf" "$head[IMG]$SHORT[/INST]")" 12 > "$WORK/see.ids" &
    "$PY" $REF greedy "$WORK/chat.gguf" "$("$NL" tokenize "$WORK/chat.gguf" "$head$SHORT[/INST]")" 12 > "$WORK/blind.ids" &
    "$PY" $REF see "$WORK/chat.gguf" "$WORK/mm.gguf" 300 200 rgba "$("$NL" tokenize "$WORK/chat.gguf" "[IMG]$SHORT")" 12 > "$WORK/raw.ids" &
    wait
    "$PY" $REF see "$WORK/chat.gguf" "$WORK/mm.gguf" 300 200 rgba "$("$NL" tokenize "$WORK/chat.gguf" "$head[IMG]An [IMG] is[/INST]")" 12 > "$WORK/word.ids"
    # (two calls' results, each an image, sent in the other order: the template
    # puts them in the calls', and each keeps its own)
    "$PY" $REF picture 100 60 rgb "$WORK/a.png"
    "$PY" $REF see2 "$WORK/chat.gguf" "$WORK/mm.gguf" "$("$NL" tokenize "$WORK/chat.gguf" "${head}go[/INST][TOOL_CALLS]f[ARGS]{}[TOOL_CALLS]g[ARGS]{}</s>[TOOL_RESULTS][IMG][/TOOL_RESULTS][TOOL_RESULTS][IMG][/TOOL_RESULTS]")" 12 > "$WORK/tools.ids"
    for w in see blind raw word tools; do "$NL" detok "$WORK/chat.gguf" $(cat "$WORK/$w.ids") > "$WORK/$w.txt"; done
    mkdir -p "$WORK/home"
    # look <port>: the same words without the image, with it, without; the image
    # and a text that says [IMG] itself; two tools' images; and the image past
    # the chat template, over ollama's generate (`raw`: that alone)
    look() {
        "$PY" - "$1" "$SHORT" "$WORK" "${2:-all}" <<'PYEOF'
import base64, json, re, sys, urllib.request
port, text, w, what = sys.argv[1:]
# (a random model writes bytes that are no UTF-8, and NULs: how many marks
# stand for a run of them is the decoder's own)
def same(a, b):
    a, b = (re.sub('[\ufffd\0]+', '\ufffd', x).strip() for x in (a, b))
    return a == b
img = {"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(open(w + '/p.png', 'rb').read()).decode()}}
if what == 'all':
    for want, parts, say in (('blind', [], text), ('see', [img], text), ('blind', [], text), ('word', [img], 'An [IMG] is')):
        b = dict(messages=[dict(role='user', content=parts + [dict(type='text', text=say)])], max_tokens=12, temperature=0, reasoning_effort='low')
        r = urllib.request.Request('http://127.0.0.1:%s/v1/chat/completions' % port, json.dumps(b).encode(), {'Content-Type': 'application/json'})
        m = json.load(urllib.request.urlopen(r, timeout=120))['choices'][0]['message']
        ref = open('%s/%s.txt' % (w, want), 'rb').read().decode('utf-8', 'replace')
        if not same(m['content'], ref): sys.exit("    %s: %r, the reference %r" % (want, m['content'], ref))
    pic = lambda f: [{"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(open(w + f, 'rb').read()).decode()}}]
    call = lambda i, n: dict(id=i, type='function', function=dict(name=n, arguments='{}'))
    b = dict(messages=[dict(role='user', content='go'), dict(role='assistant', content=None, tool_calls=[call('1', 'f'), call('2', 'g')]),
                       dict(role='tool', tool_call_id='2', content=pic('/p.png')), dict(role='tool', tool_call_id='1', content=pic('/a.png'))],
             max_tokens=12, temperature=0, reasoning_effort='low')
    r = urllib.request.Request('http://127.0.0.1:%s/v1/chat/completions' % port, json.dumps(b).encode(), {'Content-Type': 'application/json'})
    got, ref = json.load(urllib.request.urlopen(r, timeout=120))['choices'][0]['message']['content'], open(w + '/tools.txt', 'rb').read().decode('utf-8', 'replace')
    if not same(got, ref): sys.exit("    two tools' images: %r, the reference %r" % (got, ref))
b = dict(model='', prompt=text, images=[img['image_url']['url'].split(',')[1]], stream=False, options=dict(temperature=0, num_predict=12))
r = urllib.request.Request('http://127.0.0.1:%s/api/generate' % port, json.dumps(b).encode(), {'Content-Type': 'application/json'})
got, ref = json.load(urllib.request.urlopen(r, timeout=120))['response'], open(w + '/raw.txt', 'rb').read().decode('utf-8', 'replace')
if not same(got, ref): sys.exit("    generate: %r, the reference %r" % (got, ref))
PYEOF
    }
    for sl in 0 1000 60; do
        port=$("$PY" -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
        env "${F32X[@]}" HOME="$WORK/home" NURLLAMA_VERBOSE=1 NURLLAMA_EXPERT_SLOTS=$sl NURLLAMA_MMPROJ="$WORK/mm.gguf" "$NL" serve "$WORK/chat.gguf" --port "$port" --ctx 1024 --mtp off > "$WORK/srv" 2>&1 &
        srv=$!
        for _ in $(seq 1 100); do curl -s -m 2 -o /dev/null "http://127.0.0.1:$port/api/tags" && break; sleep 0.1; done
        look "$port" && r=1 || r=0
        kill $srv; wait $srv 2>/dev/null
        [ "$(grep -c 'expert slots lent' "$WORK/srv")" = $([ $sl = 1000 ] && echo 2 || echo 0) ] || { r=0; echo "    lent, or not, otherwise than expected"; }
        [ $r = 1 ] && ok "a reply about an image, and the ones around it, $sl expert slots (0: all resident)" || { bad "a reply about an image, $sl expert slots"; tail -3 "$WORK/srv"; }
    done
    # (a file without a chat template: the model still has a word for an image)
    port=$("$PY" -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
    env "${F32X[@]}" HOME="$WORK/home" NURLLAMA_MMPROJ="$WORK/mm.gguf" "$NL" serve "$WORK/q.gguf" --port "$port" --ctx 1024 --mtp off > "$WORK/srv" 2>&1 &
    srv=$!
    for _ in $(seq 1 100); do curl -s -m 2 -o /dev/null "http://127.0.0.1:$port/api/tags" && break; sleep 0.1; done
    look "$port" raw && ok "an image for a model file without a chat template" || { bad "an image without a chat template"; tail -3 "$WORK/srv"; }
    kill $srv; wait $srv 2>/dev/null
fi

echo "[7/7] the chat template"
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
echo '[{"role":"user","content":[{"type":"text","text":""},{"type":"text","text":"a"},{"type":"image"}]}]' > "$WORK/chat.json"
[ "$("$NL" chat-template "$WORK/q.gguf" "$WORK/chat.json")" = 'a[IMG]' ] && ok "a model file without a template: its vocabulary's word for an image" || bad "no template: $("$NL" chat-template "$WORK/q.gguf" "$WORK/chat.json")"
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
