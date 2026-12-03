#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/webui_test.sh — the web UI's server side: attachments, branches,
#  context counts and the API sessions (src/api.nu, src/history.nu,
#  src/apisess.nu). The conversation store itself is unit-checked by
#  tests/history_test.nu, the page's markdown by tests/webui_md_test.sh.
#
#  Without a model:
#    1. an upload is stored as its client's: id, cleaned name, kind, size;
#       another client gets 404 for it; the bytes come back unchanged
#    2. a kind a browser could run (HTML, SVG) downloads as an attachment,
#       a picture is served inline; both sandboxed, nosniff
#    3. an empty upload is refused; the API session list starts empty
#  With a model (NURLLAMA_TEST_GGUF=/path/to/chat-model.gguf):
#    4. a text attachment reaches the model: it answers from the file
#    5. the stream's frames name the stored user turn and reply; the
#       messages carry their attachments; the token count is exact
#    6. a branch after the first reply holds exactly the turns up to it,
#       names its parent, and outlives the parent's deletion, keeping the
#       shared file until it goes too
#    7. API chats group into sessions: a follow-up continues its session,
#       a different chat starts one, a named session (X-Nurllama-Session)
#       is one whatever it sends; a streamed reply is readable while live
#
#  Run from the package dir:  ./tests/webui_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

command -v curl >/dev/null 2>&1 || { echo "  SKIP (needs curl)"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "  SKIP (needs python3)"; exit 0; }

WORK="$(mktemp -d -t nurllama-webui.XXXXXX)"
PORT=$(( 19600 + (RANDOM % 300) ))
SRVPID=""
cleanup() { [ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }
jget() { python3 -c 'import json,sys; d=json.load(sys.stdin); exec("print(" + sys.argv[1] + ")")' "$@"; }

for d in gguf safetensor gpu tokenizer http grad nn gpukit tensor hub nurldb; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/3] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
export NURLLAMA_HOME="$WORK/home"
mkdir -p "$NURLLAMA_HOME"
MODEL="${NURLLAMA_TEST_GGUF:-}"
"$WORK/nurllama" serve $MODEL --host 127.0.0.1 --port "$PORT" > "$WORK/srv.log" 2>&1 &
SRVPID=$!
base="http://127.0.0.1:$PORT"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "$base/api/tags" && break; sleep 0.2; done

echo "[2/3] uploads (no model needed)"
curl -s -c "$WORK/j1" "$base/web/session" >/dev/null
curl -s -c "$WORK/j2" "$base/web/session" >/dev/null
printf 'the password is swordfish\n' > "$WORK/note.txt"
up=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: text/plain' --data-binary @"$WORK/note.txt" "$base/web/uploads?name=..%2F..%2Fnote.txt")
aid=$(echo "$up" | jget 'd["id"]')
[ "$(echo "$up" | jget 'd["name"], d["mime"], d["size"]')" = "note.txt text/plain 26" ] && ok "upload: id, name (path stripped), kind, size" || bad "upload reply: $up"
curl -s -b "$WORK/j1" -o "$WORK/back.txt" "$base/web/uploads/$aid"
cmp -s "$WORK/note.txt" "$WORK/back.txt" && ok "the bytes come back unchanged" || bad "download bytes"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" "$base/web/uploads/$aid")" = 404 ] && ok "another client gets 404" || bad "foreign download"
printf '<script>alert(1)</script>' > "$WORK/x.html"
hid=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: text/html' --data-binary @"$WORK/x.html" "$base/web/uploads?name=x.html" | jget 'd["id"]')
h=$(curl -s -D - -o /dev/null -b "$WORK/j1" "$base/web/uploads/$hid")
grep -qi '^Content-Type: application/octet-stream' <<<"$h" && grep -qi '^Content-Disposition: attachment' <<<"$h" \
    && grep -qi '^Content-Security-Policy: sandbox' <<<"$h" && grep -qi '^X-Content-Type-Options: nosniff' <<<"$h" \
    && ok "HTML downloads as an attachment, sandboxed" || bad "html served: $h"
printf '\x89PNG\r\n\x1a\n' > "$WORK/p.png"
pid=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: image/png' --data-binary @"$WORK/p.png" "$base/web/uploads?name=p.png" | jget 'd["id"]')
h=$(curl -s -D - -o /dev/null -b "$WORK/j1" "$base/web/uploads/$pid")
grep -qi '^Content-Type: image/png' <<<"$h" && grep -qi '^Content-Disposition: inline' <<<"$h" && ok "a picture is served inline" || bad "png served: $h"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST --data-binary '' "$base/web/uploads?name=e")" = 400 ] && ok "an empty upload is refused" || bad "empty upload"
[ "$(curl -s "$base/web/api-sessions")" = "[]" ] && ok "no API sessions yet" || bad "api sessions not empty"
[ "$(curl -s -o /dev/null -w '%{http_code}' "$base/web/api-sessions/7")" = 404 ] && ok "an unknown API session is 404" || bad "unknown api session"

echo "[3/3] chats with a model"
if [ -z "$MODEL" ]; then
    echo "  SKIP (set NURLLAMA_TEST_GGUF to a chat model's GGUF)"
else
    body=$(python3 -c 'import json,sys; print(json.dumps({"conversation_id":None,"content":"What is the password in the attached note? Reply with the password only.","attachments":[int(sys.argv[1])],"max_tokens":300}))' "$aid")
    curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "$body" "$base/web/chat/stream" > "$WORK/s1.ndjson"
    python3 - "$WORK/s1.ndjson" > "$WORK/s1.txt" <<'PY'
import json, sys
fr = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
st = [f for f in fr if f.get("t") == "start"][0]; dn = [f for f in fr if f.get("t") == "done"][0]
txt = "".join(f["d"] for f in fr if f.get("t") == "text")
print(st["conversation_id"], st["user_message_id"], dn["message_id"], dn["context_tokens"], dn["n_ctx"])
print(txt.strip())
PY
    read -r conv umid amid ctx nctx < "$WORK/s1.txt"
    grep -qi swordfish "$WORK/s1.txt" && ok "the model answers from the attached file" || bad "attachment not read: $(tail -1 "$WORK/s1.txt")"
    [ "$umid" -gt 0 ] && [ "$amid" -gt "$umid" ] && [ "$ctx" -gt 0 ] && [ "$nctx" -gt 0 ] && ok "start/done name the stored turns and the context" || bad "frames: $(head -1 "$WORK/s1.txt")"
    m=$(curl -s -b "$WORK/j1" "$base/web/conversations/$conv/messages")
    [ "$(echo "$m" | jget '[x["id"] for x in d] == [int(sys.argv[2]), int(sys.argv[3])] and d[0]["attachments"][0]["name"] == "note.txt"' "$umid" "$amid" 2>/dev/null)" = True ] \
        && ok "the messages carry their ids and the attachment" || bad "messages: $m"
    t=$(curl -s -b "$WORK/j1" "$base/web/conversations/$conv/tokens")
    [ "$(echo "$t" | jget 'd["exact"] and d["tokens"] > 20 and d["n_ctx"] == int(sys.argv[2])' "$nctx")" = True ] && ok "the token count is exact, of the model's context" || bad "tokens: $t"
    # a second turn, then a branch after the first reply
    curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"conversation_id\":$conv,\"content\":\"Say ok.\",\"max_tokens\":200}" "$base/web/chat/stream" > /dev/null
    br=$(curl -s -b "$WORK/j1" -X POST -d "{\"message_id\":$amid}" "$base/web/conversations/$conv/branch" | jget 'd["conversation_id"]')
    bm=$(curl -s -b "$WORK/j1" "$base/web/conversations/$br/messages")
    [ "$(echo "$bm" | jget 'len(d) == 2 and d[1]["role"] == "assistant" and len(d[0]["attachments"]) == 1')" = True ] && ok "the branch holds the turns up to the reply, files too" || bad "branch: $bm"
    [ "$(curl -s -b "$WORK/j1" "$base/web/conversations" | jget '[c["parent_id"] for c in d if c["id"] == int(sys.argv[2])][0]' "$br")" = "$conv" ] && ok "the branch names its parent" || bad "parent id"
    [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" -X POST -d "{\"message_id\":$amid}" "$base/web/conversations/$conv/branch")" = 404 ] && ok "another client cannot branch it" || bad "foreign branch"
    nfiles() { ls "$NURLLAMA_HOME/uploads" | wc -l; }
    before=$(nfiles)
    curl -s -b "$WORK/j1" -X DELETE "$base/web/conversations/$conv" >/dev/null
    [ "$(curl -s -b "$WORK/j1" "$base/web/conversations/$br/messages" | jget 'len(d)')" = 2 ] && [ "$(nfiles)" = "$before" ] \
        && ok "deleting the parent leaves the branch and the shared file" || bad "parent delete"
    curl -s -b "$WORK/j1" -X DELETE "$base/web/conversations/$br" >/dev/null
    [ "$(nfiles)" = $((before - 1)) ] && ok "the file goes with the last conversation that kept it" || bad "file not removed ($(nfiles) of $before)"

    # API sessions
    oai() { curl -s -X POST -H 'Content-Type: application/json' -H 'User-Agent: webui-test' "$@" "$base/v1/chat/completions"; }
    a1=$(oai -d "{\"model\":\"$MODEL\",\"max_tokens\":40,\"messages\":[{\"role\":\"system\",\"content\":\"Be brief.\"},{\"role\":\"user\",\"content\":\"Name a fruit.\"}]}" | jget 'json.dumps(d["choices"][0]["message"]["content"])')
    oai -d "{\"model\":\"$MODEL\",\"max_tokens\":40,\"messages\":[{\"role\":\"system\",\"content\":\"Be brief.\"},{\"role\":\"user\",\"content\":\"Name a fruit.\"},{\"role\":\"assistant\",\"content\":$a1},{\"role\":\"user\",\"content\":\"Another.\"}]}" >/dev/null
    oai -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"Something else.\"}]}" >/dev/null
    oai -H 'X-Nurllama-Session: s-1' -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"one\"}]}" >/dev/null
    oai -H 'X-Nurllama-Session: s-1' -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"two, unrelated\"}]}" >/dev/null
    L=$(curl -s "$base/web/api-sessions")
    [ "$(echo "$L" | jget 'sorted((s["title"], s["requests"], s["named"]) for s in d) == sorted([("Name a fruit.", 2, False), ("Something else.", 1, False), ("two, unrelated", 2, True)])')" = True ] \
        && ok "API chats group into sessions (follow-up, new chat, named)" || bad "sessions: $L"
    oai -N -d "{\"model\":\"$MODEL\",\"stream\":true,\"max_tokens\":800,\"messages\":[{\"role\":\"user\",\"content\":\"Write a long story about a llama.\"}]}" > /dev/null &
    CP=$!
    live=""
    for _ in $(seq 1 50); do
        sid=$(curl -s "$base/web/api-sessions" | jget '[s["id"] for s in d if s["state"] == "live"][0] if any(s["state"] == "live" for s in d) else ""')
        [ -n "$sid" ] && live=$(curl -s "$base/web/api-sessions/$sid" | jget 'len(d.get("live", ""))') && [ "${live:-0}" -gt 0 ] && break
        sleep 0.1
    done
    wait $CP
    [ "${live:-0}" -gt 0 ] && ok "a streamed reply is readable while it is generated" || bad "no live text"
    [ "$(curl -s "$base/web/api-sessions/$sid" | jget 'd["state"] == "done" and len(d["reply"]) > 0 and "live" not in d')" = True ] && ok "… and kept when it is over" || bad "finished session"
fi

echo "webui_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
