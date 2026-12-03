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
#    4. mermaid.js (src/assets.nu): the page names the served path; it is
#       fetched once (from NURLLAMA_MERMAID_URL, a local stand-in here),
#       a file that is not the pinned release is refused, and a failed
#       fetch is not retried for a minute; a copy put in place by hand
#       is served, plain and gzip'd (NURL_NET_TESTS=1: from the real CDN)
#    5. remote sessions (src/remote.nu): an agent opens one; only the
#       browser that opens its link sees it; the agent's events and
#       question reach that browser, its messages and answers reach the
#       agent's poll — a message with this browser's files (another's
#       are dropped), the text ones' contents for the model; the agent's
#       token counts reach the browser; a wrong secret is refused; a
#       closed one takes nothing
#    6. /?nl_client=ID moves a browser's session (a malformed id does not)
#  With a model (NURLLAMA_TEST_GGUF=/path/to/chat-model.gguf):
#    4. a text attachment reaches the model: it answers from the file
#    5. the stream's frames name the stored user turn and reply; the
#       messages carry their attachments; the token count is exact
#    6. a branch after the first reply holds exactly the turns up to it,
#       names its parent, and outlives the parent's deletion, keeping the
#       shared file until it goes too
#    7. API chats group into sessions: a follow-up continues its session,
#       a different chat starts one, a named session (X-Nurllama-Session)
#       is one whatever it sends; a streamed reply is readable while live;
#       a session is shown only to the browser its X-Nurllama-Client names,
#       and a chat that names none is not kept; a session counts all its
#       tokens and knows the model's context; OpenAI's usage counts the
#       whole prompt (the cached part apart); /v1/models tells the loaded
#       model's context_length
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

for d in gguf safetensor gpu tokenizer http http-client grad nn gpukit tensor hub nurldb; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/5] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
export NURLLAMA_HOME="$WORK/home"
mkdir -p "$NURLLAMA_HOME"
MODEL="${NURLLAMA_TEST_GGUF:-}"
# a stand-in CDN that logs every request: it serves a file that is not mermaid
mkdir -p "$WORK/cdn" && echo 'console.log("not mermaid")' > "$WORK/cdn/mermaid.min.js"
CDNPORT=$((PORT + 300))
(cd "$WORK/cdn" && exec python3 -m http.server "$CDNPORT" --bind 127.0.0.1 > "$WORK/cdn.log" 2>&1) &
CDNPID=$!
trap 'kill $CDNPID 2>/dev/null; cleanup' EXIT
NURLLAMA_MERMAID_URL="http://127.0.0.1:$CDNPORT/mermaid.min.js" \
"$WORK/nurllama" serve $MODEL --host 127.0.0.1 --port "$PORT" > "$WORK/srv.log" 2>&1 &
SRVPID=$!
base="http://127.0.0.1:$PORT"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "$base/api/tags" && break; sleep 0.2; done

echo "[2/5] uploads (no model needed)"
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
[ "$(curl -s -b "$WORK/j1" "$base/web/api-sessions")" = "[]" ] && ok "no API sessions yet" || bad "api sessions not empty"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/api-sessions/7")" = 404 ] && ok "an unknown API session is 404" || bad "unknown api session"

echo "[3/5] mermaid.js"
src=$(curl -s -H 'Accept: text/html' "$base/" | python3 -c 'import sys; s=sys.stdin.read(); i=s.find("MERMAID_SRC = "); print(s[i+15:s.index(chr(34), i+15)] if i >= 0 else "")')
case "$src" in /assets/mermaid-*.min.js) ok "the page names the served mermaid.js";; *) bad "page mermaid src: '$src'";; esac
[ "$(curl -s -o /dev/null -w '%{http_code}' "$base/assets/other.js")" = 404 ] && ok "no other asset" || bad "other asset"
for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$CDNPORT/" && break; sleep 0.1; done
r1=$(curl -s -w ' %{http_code}' "$base$src"); r2=$(curl -s -w ' %{http_code}' "$base$src")
gets=$(grep -c 'GET /mermaid.min.js' "$WORK/cdn.log")
case "$r1" in *"is not the release file"*503) ok "a file that is not the pinned release is refused";; *) bad "wrong file: $r1";; esac
[ "$r2" = "$r1" ] && [ "$gets" = 1 ] && ok "a failed fetch is not retried at once" || bad "retry: $gets fetches, '$r2'"
[ ! -e "$NURLLAMA_HOME/assets/${src##*/}" ] && ok "nothing refused is kept" || bad "kept a refused file"
if [ "${NURL_NET_TESTS:-0}" = 1 ]; then
    mkdir -p "$NURLLAMA_HOME/assets"
    curl -s -o "$NURLLAMA_HOME/assets/${src##*/}" "https://cdn.jsdelivr.net/npm/mermaid@$(echo "$src" | sed 's|.*mermaid-||; s|.min.js||')/dist/mermaid.min.js"
    curl -s -o "$WORK/m.js" "$base$src"; curl -s --compressed -D "$WORK/mh" -o "$WORK/mz.js" "$base$src"
    cmp -s "$WORK/m.js" "$NURLLAMA_HOME/assets/${src##*/}" && cmp -s "$WORK/m.js" "$WORK/mz.js" && grep -qi '^Content-Encoding: gzip' "$WORK/mh" \
        && grep -qi 'immutable' "$WORK/mh" && ok "the release put in place is served, plain and gzip'd" || bad "served release"
    [ "$(grep -c 'GET /mermaid.min.js' "$WORK/cdn.log")" = 1 ] && ok "… without asking the CDN again" || bad "fetched again"
else
    echo "  SKIP the release itself (NURL_NET_TESTS=1 fetches it from the CDN)"
fi

echo "[4/5] remote sessions"
o=$(curl -s -X POST -d '{"client":"agent-test","cwd":"/w","model":"m"}' "$base/remote/open")
rid=$(echo "$o" | jget 'd["id"]'); rsec=$(echo "$o" | jget 'd["secret"]'); rcode=$(echo "$o" | jget 'd["code"]')
push() { curl -s -X POST -H "X-Remote-Secret: $1" -d "$2" "$base/remote/$rid/push"; }
[ "$(push "$rsec" '{"events":[{"t":"user","text":"hi"}],"busy":true,"live":"so far","ask":{"id":7,"text":"run make?"},"tokens":{"context":900,"prompt":5000,"completion":300,"n_ctx":4096,"compressed":1}}')" = '{"adopted":false}' ] && ok "an agent opens a session and pushes to it" || bad "remote push"
[ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'X-Remote-Secret: nope' -d '{}' "$base/remote/$rid/push")" = 403 ] && ok "a wrong secret is refused" || bad "wrong secret"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote")" = "[]" ] && ok "nobody sees a session nobody took" || bad "unadopted visible"
[ "$(curl -s -b "$WORK/j1" -X POST -d "{\"code\":\"$rcode\"}" "$base/web/remote/pair" | jget 'd["id"]')" = "$rid" ] && ok "the link adopts it" || bad "pair"
[ "$(curl -s -b "$WORK/j2" "$base/web/remote")" = "[]" ] && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" "$base/web/remote/$rid")" = 404 ] \
    && ok "another browser neither lists nor opens it" || bad "foreign browser"
g=$(curl -s -b "$WORK/j1" "$base/web/remote/$rid")
[ "$(echo "$g" | jget 'd["events"][0]["text"] == "hi" and d["live"] == "so far" and d["ask"]["id"] == 7 and d["busy"]')" = True ] && ok "the owner sees its events, live text and question" || bad "owner view: $g"
[ "$(echo "$g" | jget 'd["tokens"] == {"context":900,"prompt":5000,"completion":300,"n_ctx":4096,"compressed":1}')" = True ] && ok "… and its token counts" || bad "tokens: $g"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$rid?v=$(echo "$g" | jget 'd["events_version"]')" | jget '"events" in d')" = False ] && ok "events are not resent unchanged" || bad "events resent"
u2=$(curl -s -b "$WORK/j2" -X POST -H 'Content-Type: text/plain' --data-binary 'not yours' "$base/web/uploads?name=other.txt" | jget 'd["id"]')
curl -s -b "$WORK/j1" -X POST -d "{\"text\":\"do it\",\"attachments\":[$aid,$u2]}" "$base/web/remote/$rid/say" >/dev/null
curl -s -b "$WORK/j1" -X POST -d '{"id":7,"yes":true}' "$base/web/remote/$rid/answer" >/dev/null
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" -X POST -d '{"text":"x"}' "$base/web/remote/$rid/say")" = 404 ] && ok "another browser cannot write to it" || bad "foreign say"
p=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=2")
[ "$(echo "$p" | jget 'd["adopted"] and [m["t"] for m in d["inbox"]] == ["say", "answer"] and d["inbox"][0]["text"] == "do it" and d["inbox"][1] == {"t":"answer","id":7,"yes":True}')" = True ] && ok "the agent's poll gets the message and the answer" || bad "poll: $p"
[ "$(echo "$p" | jget '[(f["id"], f["name"], f["mime"], f["size"]) for f in d["inbox"][0]["files"]] == [('"$aid"', "note.txt", "text/plain", 26)]')" = True ] && ok "… with this browser's file, not another's" || bad "files: $p"
[ "$(echo "$p" | jget 'd["inbox"][0]["context"].startswith("<attachment name=\"note.txt\">") and d["inbox"][0]["context"].endswith("</attachment>")')" = True ] && ok "… whose text is there for the model" || bad "context: $p"
t0=$(date +%s%N); p=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1"); t1=$(date +%s%N)
[ "$(echo "$p" | jget 'd["inbox"]')" = "[]" ] && [ $(( (t1 - t0) / 1000000 )) -ge 900 ] && ok "an empty poll waits, then answers empty" || bad "empty poll: $p"
curl -s -X POST -H "X-Remote-Secret: $rsec" -d '{}' "$base/remote/$rid/close" >/dev/null
[ "$(curl -s -b "$WORK/j1" "$base/web/remote" | jget 'd[0]["closed"]')" = True ] && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST -d '{"text":"x"}' "$base/web/remote/$rid/say")" = 404 ] \
    && ok "a closed session is shown closed and takes nothing" || bad "closed"
c1=$(grep nl_client "$WORK/j1" | awk '{print $7}')
mv=$(curl -s -D - -o /dev/null -H 'Accept: text/html' "$base/?nl_client=$c1" | grep -i '^Set-Cookie: nl_client=' | tr -d '\r')
[ "$mv" = "Set-Cookie: nl_client=$c1; Path=/; Max-Age=34560000; SameSite=Lax; HttpOnly" ] && ok "/?nl_client= moves a session to this browser" || bad "move: $mv"
curl -s -D - -o /dev/null -H 'Accept: text/html' "$base/?nl_client=a%3Bb%3Dc" | grep -qi "nl_client=a;b" && bad "a malformed id was taken" || ok "a malformed id is not taken"

echo "[5/5] chats with a model"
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
    oai() { curl -s -X POST -H 'Content-Type: application/json' -H 'User-Agent: webui-test' -H "X-Nurllama-Client: $c1" "$@" "$base/v1/chat/completions"; }
    curl -s -X POST -H 'Content-Type: application/json' -d "{\"model\":\"$MODEL\",\"max_tokens\":8,\"messages\":[{\"role\":\"user\",\"content\":\"unowned\"}]}" "$base/v1/chat/completions" >/dev/null
    a1=$(oai -d "{\"model\":\"$MODEL\",\"max_tokens\":40,\"messages\":[{\"role\":\"system\",\"content\":\"Be brief.\"},{\"role\":\"user\",\"content\":\"Name a fruit.\"}]}" | jget 'json.dumps(d["choices"][0]["message"]["content"])')
    oai -d "{\"model\":\"$MODEL\",\"max_tokens\":40,\"messages\":[{\"role\":\"system\",\"content\":\"Be brief.\"},{\"role\":\"user\",\"content\":\"Name a fruit.\"},{\"role\":\"assistant\",\"content\":$a1},{\"role\":\"user\",\"content\":\"Another.\"}]}" >/dev/null
    oai -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"Something else.\"}]}" >/dev/null
    oai -H 'X-Nurllama-Session: s-1' -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"one\"}]}" >/dev/null
    oai -H 'X-Nurllama-Session: s-1' -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"two, unrelated\"}]}" >/dev/null
    [ "$(curl -s -b "$WORK/j2" "$base/web/api-sessions")" = "[]" ] && ok "another browser sees none of them" || bad "foreign api sessions"
    L=$(curl -s -b "$WORK/j1" "$base/web/api-sessions")
    [ "$(echo "$L" | jget 'sorted((s["title"], s["requests"], s["named"]) for s in d) == sorted([("Name a fruit.", 2, False), ("Something else.", 1, False), ("two, unrelated", 2, True)])')" = True ] \
        && ok "API chats group into sessions (follow-up, new chat, named)" || bad "sessions: $L"
    oai -N -d "{\"model\":\"$MODEL\",\"stream\":true,\"max_tokens\":800,\"messages\":[{\"role\":\"user\",\"content\":\"Write a long story about a llama.\"}]}" > /dev/null &
    CP=$!
    live=""
    for _ in $(seq 1 50); do
        sid=$(curl -s -b "$WORK/j1" "$base/web/api-sessions" | jget '[s["id"] for s in d if s["state"] == "live"][0] if any(s["state"] == "live" for s in d) else ""')
        [ -n "$sid" ] && live=$(curl -s -b "$WORK/j1" "$base/web/api-sessions/$sid" | jget 'len(d.get("live", ""))') && [ "${live:-0}" -gt 0 ] && break
        sleep 0.1
    done
    wait $CP
    [ "${live:-0}" -gt 0 ] && ok "a streamed reply is readable while it is generated" || bad "no live text"
    [ "$(curl -s -b "$WORK/j1" "$base/web/api-sessions/$sid" | jget 'd["state"] == "done" and len(d["reply"]) > 0 and "live" not in d')" = True ] && ok "… and kept when it is over" || bad "finished session"
    S=$(curl -s -b "$WORK/j1" "$base/web/api-sessions/$sid")
    [ "$(echo "$S" | jget 'd["n_ctx"] > 0 and d["total_tokens"] == d["prompt_tokens"] + d["tokens"] > 0')" = True ] && ok "a session counts its tokens and knows the context" || bad "session tokens: $S"
    # OpenAI's usage: the whole prompt (asked twice: the second time it is cached)
    U1=$(oai -d "{\"model\":\"$MODEL\",\"max_tokens\":4,\"messages\":[{\"role\":\"user\",\"content\":\"Count to three.\"}]}" | jget 'd["usage"]')
    U2=$(oai -d "{\"model\":\"$MODEL\",\"max_tokens\":4,\"messages\":[{\"role\":\"user\",\"content\":\"Count to three.\"}]}" | jget 'd["usage"]')
    python3 -c "import ast,sys; a=ast.literal_eval(sys.argv[1]); b=ast.literal_eval(sys.argv[2]); sys.exit(0 if a['prompt_tokens'] == b['prompt_tokens'] > 0 and b['prompt_tokens_details']['cached_tokens'] > 0 else 1)" "$U1" "$U2" \
        && ok "usage counts the whole prompt, the cached part apart" || bad "usage: $U1 / $U2"
    [ "$(curl -s "$base/v1/models" | jget '[m.get("context_length", 0) > 0 for m in d["data"] if m["id"] == "'"$MODEL"'"] == [True]')" = True ] \
        && ok "/v1/models tells the loaded model's context_length" || bad "context_length: $(curl -s "$base/v1/models")"
fi

echo "webui_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
