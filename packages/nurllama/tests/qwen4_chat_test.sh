#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/qwen4_chat_test.sh — Qwen4's chat dialect (CHAT_QWEN4) against
#  HF transformers' apply_chat_template with Qwen4's own Jinja template.
#
#  Qwen4's template opens every prompt with a system turn stating the
#  reasoning effort, writes each assistant turn as
#  <think>reasoning</think>answer, keeps tools and tool results in turns
#  of its own, and ends the generation prompt with an open <think> — so the
#  reply reasons from its first token and nurllama splits the reasoning off
#  at </think>. Rendered as plain ChatML instead, the model is never told
#  its effort and the API hands back its reasoning as the answer.
#
#  Each conversation of tests/qwen4_chats.json (effort and enable_thinking
#  switches, reasoning given apart, tools with calls and their results,
#  a developer turn, non-ASCII text) must render byte-identical to HF.
#
#  Needs python3 (PYTHON=…) with transformers and Qwen4's tokenizer-compat
#  files (QWEN4_TOKENIZER_DIR with tokenizer.json and chat_template.jinja —
#  or NURL_NET_TESTS=1 to fetch them). SKIPs without them.
#
#  Run from the package dir:  ./tests/qwen4_chat_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"

WORK="$(mktemp -d -t nurllama-qwen4chat.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! "$PY" -c 'import transformers' >/dev/null 2>&1; then
    echo "  SKIP (python3 with transformers required — PYTHON=…)"; exit 0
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
[ -f "$TOK/chat_template.jinja" ] || { echo "  SKIP ($TOK has no chat_template.jinja)"; exit 0; }

echo "[1/2] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"

echo "[2/2] the chat template vs HF apply_chat_template"
CHATS="$WORK/chats"; mkdir -p "$CHATS"
"$PY" -c 'import json,sys
for i, c in enumerate(json.load(open(sys.argv[1], encoding="utf-8"))):
    json.dump(c, open("%s/%d.json" % (sys.argv[2], i), "w", encoding="utf-8"), ensure_ascii=False)' tests/qwen4_chats.json "$CHATS"
NCHATS=$(ls "$CHATS" | wc -l)
same=0
for i in $(seq 0 $((NCHATS - 1))); do
    "$PY" tests/chat_ref.py "$TOK" "$TOK/chat_template.jinja" "$CHATS/$i.json" > "$WORK/ref.txt" 2>"$WORK/ref.err"
    "$NL" chat-template qwen4 "$CHATS/$i.json" > "$WORK/ours.txt"
    # (a prompt that does not open with the effort turn was not rendered)
    if [ -s "$WORK/ref.txt" ] && grep -q 'Reasoning effort is set to' "$WORK/ours.txt" && cmp -s "$WORK/ref.txt" "$WORK/ours.txt"; then
        same=$((same+1))
    else
        echo "    conversation $i differs:"; echo "    ref: $(head -c 400 "$WORK/ref.txt")"; echo "    our: $(head -c 400 "$WORK/ours.txt")"; tail -2 "$WORK/ref.err"
    fi
done
[ "$NCHATS" -gt 0 ] && [ "$same" = "$NCHATS" ] && ok "$NCHATS conversations byte-identical to HF" || bad "qwen4 template ($same/$NCHATS)"

echo "== nurllama qwen4 chat tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
