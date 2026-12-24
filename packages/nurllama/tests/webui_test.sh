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
#    1. an upload is stored as its client's: id, cleaned name (cut at a
#       character), kind, size; another client gets 404 for it; the bytes
#       come back unchanged
#    2. a kind a browser could run (HTML, SVG — with parameters too)
#       downloads as an attachment, a picture is served inline; both
#       sandboxed, nosniff
#    3. an empty upload is refused; the API session list starts empty
#    4. mermaid.js (src/assets.nu): the page names the served path; it is
#       fetched once (from NURLLAMA_MERMAID_URL, a local stand-in here),
#       a file that is not the pinned release is refused, and a failed
#       fetch is not retried for a minute; a copy put in place by hand
#       is served, plain and gzip'd, and plain to a client that refuses
#       gzip (NURL_NET_TESTS=1: from the real CDN)
#    5. remote sessions (src/remote.nu): an agent opens one; only the
#       browser that opens its link sees it; the agent's events and
#       question reach that browser, its messages and answers reach the
#       agent's poll — a message with this browser's files (another's
#       are dropped), the text ones' contents for the model; the agent's
#       token counts reach the browser; a wrong secret is refused; an
#       answer must be to the question asked, once, and true or false; the
#       inbox stays until the agent acknowledges it, and is bounded; polls
#       waiting at once are bounded; a closed one takes nothing, neither
#       pushes nor polls; across a restart (and a kill -9) a session keeps
#       its id, secret, owner, events and un-acknowledged inbox, a ?v=
#       from before gets the events again, a closed one stays closed, an
#       evicted one is not back, and no id is given out twice; the agent
#       reopens a closed session (its secret only) with its owner and events;
#       the browser that owns a session disconnects the agent (POST
#       /web/remote/:id/close: its pushes and polls end, the transcript
#       stays) and deletes it (DELETE /web/remote/:id: gone from the list,
#       not reopened, not back after a restart); another browser can do
#       neither
#    6. /?nl_client=ID moves a browser's session (a malformed id does not)
#    7. MCP servers (src/mcp.nu, tests/mcp_echo.py): a command and an HTTP
#       server (a token in its headers, a session id, event-stream replies)
#       are added and started, their tools listed; one that will not start
#       is kept as failed, with why; a bad name or entry is refused; they
#       are saved in the config file, removed from it, and back after a
#       restart (started when a chat wants them); a removed command's
#       program ends; credentials over plain http:// go only to this
#       machine; the config file is the owner's only. A request that
#       changes something from another site's page (a foreign Origin,
#       Sec-Fetch-Site: cross-site, a body not sent as application/json)
#       is refused on every /web route; the page's own goes through. An
#       open server the network reaches adds no command server, and
#       answers any Host; an open one on this machine refuses every
#       request made to it under another name (DNS rebinding) and answers
#       localhost, 127.x.x.x and [::1]; one with a token answers any Host
#       with the token. A slow server's start holds up no other
#       generation (with a model: that generation completes, 200), and a
#       reply no model can give starts none. tests/mcp_test.nu:
#       a config that is not JSON is not written over; every tool gets a
#       name of its own; a reply's names call the servers they meant (one
#       removed or replaced since is not called); a call cut off by an
#       exit or a broken connection is of unknown outcome, not sent again,
#       and the program is started again; an ended HTTP session: the call
#       fails at once, not made, the server opened again on a thread of
#       its own, and then the call is made; a slow start holds nothing up and
#       does not change a server added meanwhile, nor brings back one
#       removed meanwhile. A remote session's MCP
#       dialog reaches the agent's poll, and the servers the agent pushes
#       reach the browser
#  With a model (NURLLAMA_TEST_GGUF=/path/to/chat-model.gguf):
#    4. a text attachment reaches the model: it answers from the file; a
#       file already sent is not sent again, and a turn too long for the
#       context is refused with nothing kept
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
#       tokens and knows the model's context; it keeps only the fields
#       the page shows of a message; OpenAI's usage counts the
#       whole prompt (the cached part apart); /v1/models tells the loaded
#       model's context_length
#    8. a web chat turn calls an MCP tool (its env applied): the call and
#       its result stream as frames and the reply goes on; the conversation
#       keeps the call (its arguments the JSON the tool was sent) and the
#       result; the context count has the tools; a client that leaves
#       after a call does not take the call and its result away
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

for d in gguf safetensor gpu tokenizer http http-client grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/6] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
export NURLLAMA_HOME="$WORK/home"
mkdir -p "$NURLLAMA_HOME"
MODEL="${NURLLAMA_TEST_GGUF:-}"
MODELARGS=(); [ -n "$MODEL" ] && MODELARGS=("$MODEL")
# a stand-in CDN that logs every request: it serves a file that is not mermaid
mkdir -p "$WORK/cdn" && echo 'console.log("not mermaid")' > "$WORK/cdn/mermaid.min.js"
CDNPORT=$((PORT + 300))
(cd "$WORK/cdn" && exec python3 -m http.server "$CDNPORT" --bind 127.0.0.1 > "$WORK/cdn.log" 2>&1) &
CDNPID=$!
trap 'kill $CDNPID 2>/dev/null; cleanup' EXIT
NURLLAMA_MERMAID_URL="http://127.0.0.1:$CDNPORT/mermaid.min.js" \
"$WORK/nurllama" serve "${MODELARGS[@]}" --host 127.0.0.1 --port "$PORT" > "$WORK/srv.log" 2>&1 &
SRVPID=$!
base="http://127.0.0.1:$PORT"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "$base/api/tags" && break; sleep 0.2; done

# (the page's script as it is served: the NURL string the page is holds
# it with its escapes applied — a `\n` there is a line break inside a JS
# string, and the browser runs none of the script)
if command -v node >/dev/null 2>&1; then
    curl -s -H "Accept: text/html" "$base/" > "$WORK/page.html"
    python3 - "$WORK/page.html" "$WORK/page.js" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
a = s.index("<script>")  # the page's own script (not the theme boot one)
open(sys.argv[2], "w", encoding="utf-8").write(s[a + 8:s.index("</script>", a)])
PY
    if node --check "$WORK/page.js" 2>"$WORK/page.err"; then ok "the served page's script parses"; else bad "the served page's script does not parse: $(head -c 300 "$WORK/page.err")"; fi
else
    echo "  SKIP the served script's syntax (needs node)"
fi

echo "[2/6] uploads (no model needed)"
curl -s -c "$WORK/j1" "$base/web/session" >/dev/null
curl -s -c "$WORK/j2" "$base/web/session" >/dev/null
# (no model offers no effort menu; a template with only thinking on/off
# none either, Qwen4's and GLM-5.3's theirs, which tests/qwen4_chat_test.sh
# renders — with a model, a list)
if [ -z "$MODEL" ]; then
    [ "$(curl -s "$base/web/models" | jget '"sees" in d')" = "False" ] && ok "without a model nothing is said of what it sees" || bad "sees: $(curl -s "$base/web/models" | head -c 200)"
    [ "$(curl -s "$base/web/models" | jget 'd["efforts"]')" = "[]" ] && ok "no reasoning efforts offered without a model" || bad "efforts: $(curl -s "$base/web/models" | head -c 200)"
else
    [ "$(curl -s "$base/web/models" | jget 'isinstance(d["efforts"], list)')" = "True" ] && ok "the model's reasoning efforts are listed" || bad "efforts: $(curl -s "$base/web/models" | head -c 200)"
fi
printf 'the password is swordfish\n' > "$WORK/note.txt"
up=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: text/plain' --data-binary @"$WORK/note.txt" "$base/web/uploads?name=..%2F..%2Fnote.txt")
aid=$(echo "$up" | jget 'd["id"]')
[ "$(echo "$up" | jget 'd["name"], d["mime"], d["size"]')" = "note.txt text/plain 26" ] && ok "upload: id, name (path stripped), kind, size" || bad "upload reply: $up"
curl -s -b "$WORK/j1" -o "$WORK/back.txt" "$base/web/uploads/$aid"
cmp -s "$WORK/note.txt" "$WORK/back.txt" && ok "the bytes come back unchanged" || bad "download bytes"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" "$base/web/uploads/$aid")" = 404 ] && ok "another client gets 404" || bad "foreign download"
long=$(python3 -c 'print("a" * 199 + "\u00e9" + ".txt")')
ln=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: text/plain' --data-binary 'x' "$base/web/uploads?name=$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$long")" | jget 'd["name"] == "a" * 199')
[ "$ln" = True ] && ok "a long name is cut before a character, not inside it" || bad "long name: $ln"
printf '<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>' > "$WORK/x.svg"
sid0=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: Image/SVG+XML; charset=UTF-8' --data-binary @"$WORK/x.svg" "$base/web/uploads?name=x.svg" | jget 'd["id"]')
grep -qi '^Content-Disposition: attachment' <<<"$(curl -s -D - -o /dev/null -b "$WORK/j1" "$base/web/uploads/$sid0")" && ok "SVG with parameters downloads too" || bad "svg with parameters served inline"
sid1=$(curl -s -b "$WORK/j1" -X POST -H "$(printf 'Content-Type: image/svg+xml\t; charset=UTF-8')" --data-binary @"$WORK/x.svg" "$base/web/uploads?name=y.svg" | jget 'd["id"]')
grep -qi '^Content-Disposition: attachment' <<<"$(curl -s -D - -o /dev/null -b "$WORK/j1" "$base/web/uploads/$sid1")" && ok "… and with a tab before them" || bad "svg with a tab served inline"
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
m1=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: image/x-odd' --data-binary @"$WORK/p.png" "$base/web/uploads?name=odd" | jget 'd["mime"]')
m2=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: image/png' --data-binary @"$WORK/note.txt" "$base/web/uploads?name=no.png" | jget 'd["mime"]')
printf '\x00\x01\x02\x03' > "$WORK/bin"
m3=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: image/png' --data-binary @"$WORK/bin" "$base/web/uploads?name=bin.png" | jget 'd["mime"]')
m4=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: video/mp2t' --data-binary @"$WORK/bin" "$base/web/uploads?name=v.ts" | jget 'd["mime"]')
m5=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: video/mp2t' --data-binary @"$WORK/p.png" "$base/web/uploads?name=v2.ts" | jget 'd["mime"]')
m6=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: video/mp2t' --data-binary @"$WORK/note.txt" "$base/web/uploads?name=n.ts" | jget 'd["mime"]')
[ "$m1 $m2 $m3 $m4" = "image/png text/plain application/octet-stream video/mp2t" ] && ok "a file is a picture, a text or neither by its bytes, not its label" || bad "types by bytes: $m1 $m2 $m3 $m4"
[ "$m5 $m6" = "video/mp2t text/plain" ] && ok "… and with a video's label a text or a video" || bad "types under a video's label: $m5 $m6"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST --data-binary '' "$base/web/uploads?name=e")" = 400 ] && ok "an empty upload is refused" || bad "empty upload"
[ "$(curl -s -b "$WORK/j1" "$base/web/api-sessions")" = "[]" ] && ok "no API sessions yet" || bad "api sessions not empty"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/api-sessions/7")" = 404 ] && ok "an unknown API session is 404" || bad "unknown api session"

echo "[3/6] mermaid.js"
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
    curl -s -D "$WORK/mh0" -o "$WORK/m0.js" -H 'Accept-Encoding: gzip;q=0, identity' "$base$src"
    cmp -s "$WORK/m.js" "$WORK/m0.js" && ! grep -qi '^Content-Encoding: gzip' "$WORK/mh0" && ok "… plain to a client that refuses gzip (q=0)" || bad "gzip;q=0 got gzip"
    echo 'tampered' >> "$NURLLAMA_HOME/assets/${src##*/}"
    curl -s -o "$WORK/m2.js" "$base$src"
    cmp -s "$WORK/m.js" "$WORK/m2.js" && ok "… and a file changed on disk afterwards is not what is sent" || bad "tampered file served"
    [ "$(grep -c 'GET /mermaid.min.js' "$WORK/cdn.log")" = 1 ] && ok "… without asking the CDN again" || bad "fetched again"
else
    echo "  SKIP the release itself (NURL_NET_TESTS=1 fetches it from the CDN)"
fi

echo "[4/6] remote sessions"
o=$(curl -s -X POST -d '{"client":"agent-test","cwd":"/w","model":"m"}' "$base/remote/open")
rid=$(echo "$o" | jget 'd["id"]'); rsec=$(echo "$o" | jget 'd["secret"]'); rcode=$(echo "$o" | jget 'd["code"]')
push() { curl -s -X POST -H "X-Remote-Secret: $1" -d "$2" "$base/remote/$rid/push"; }
[ "$(push "$rsec" '{"events":[{"t":"user","text":"hi"}],"busy":true,"live":"so far","ask":{"id":7,"text":"run make?"},"tokens":{"context":900,"prompt":5000,"completion":300,"n_ctx":4096,"compressed":1}}')" = '{"adopted":false}' ] && ok "an agent opens a session and pushes to it" || bad "remote push"
[ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'X-Remote-Secret: nope' -d '{}' "$base/remote/$rid/push")" = 403 ] && ok "a wrong secret is refused" || bad "wrong secret"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote")" = "[]" ] && ok "nobody sees a session nobody took" || bad "unadopted visible"
[ "$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"code\":\"$rcode\"}" "$base/web/remote/pair" | jget 'd["id"]')" = "$rid" ] && ok "the link adopts it" || bad "pair"
[ "$(curl -s -b "$WORK/j2" "$base/web/remote")" = "[]" ] && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" "$base/web/remote/$rid")" = 404 ] \
    && ok "another browser neither lists nor opens it" || bad "foreign browser"
g=$(curl -s -b "$WORK/j1" "$base/web/remote/$rid")
[ "$(echo "$g" | jget 'd["events"][0]["text"] == "hi" and d["live"] == "so far" and d["ask"]["id"] == 7 and d["busy"]')" = True ] && ok "the owner sees its events, live text and question" || bad "owner view: $g"
[ "$(echo "$g" | jget 'd["tokens"] == {"context":900,"prompt":5000,"completion":300,"n_ctx":4096,"compressed":1}')" = True ] && ok "… and its token counts" || bad "tokens: $g"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$rid?v=$(echo "$g" | jget 'd["events_version"]')" | jget '"events" in d')" = False ] && ok "events are not resent unchanged" || bad "events resent"
# (from a file: one argument may not be that long)
{ printf '{"events":[{"t":"tool","call":"x","text":"'; head -c 300000 /dev/zero | tr '\0' a; printf '"}],"busy":true,"ask":{"id":7,"text":"run make?"}}'; } >"$WORK/big.json"
curl -s -o /dev/null -X POST -H "X-Remote-Secret: $rsec" --data-binary @"$WORK/big.json" "$base/remote/$rid/push"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$rid?v=-1" | jget 'd["events"][-1]["t"] == "note" and "too long to keep" in d["events"][-1]["text"]')" = True ] \
    && ok "an event too long to keep is kept as a note saying so" || bad "big event kept: $(curl -s -b "$WORK/j1" "$base/web/remote/$rid?v=-1" | tail -c 300)"
u2=$(curl -s -b "$WORK/j2" -X POST -H 'Content-Type: text/plain' --data-binary 'not yours' "$base/web/uploads?name=other.txt" | jget 'd["id"]')
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"text\":\"do it\",\"attachments\":[$aid,$aid,$u2,$aid]}" "$base/web/remote/$rid/say" >/dev/null
answer() { curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "$1" "$base/web/remote/$rid/answer"; }
[ "$(answer '{"id":7}')" = 400 ] && [ "$(answer '{"id":7,"yes":"true"}')" = 400 ] && ok "an answer must be true or false" || bad "yes not checked"
[ "$(answer '{"id":6,"yes":true}')" = 409 ] && ok "an answer to a question not asked is refused" || bad "stale question answered"
[ "$(answer '{"id":7,"yes":true}')" = 200 ] && [ "$(answer '{"id":7,"yes":false}')" = 409 ] && ok "the question asked is answered once" || bad "answer once"
push "$rsec" '{"busy":true,"ask":{"id":7,"text":"run make?"}}' >/dev/null
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$rid" | jget '"ask" in d')" = False ] && ok "… and not shown again before the agent takes the answer" || bad "answered question shown again"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" -X POST -H 'Content-Type: application/json' -d '{"text":"x"}' "$base/web/remote/$rid/say")" = 404 ] && ok "another browser cannot write to it" || bad "foreign say"
p=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=2")
[ "$(echo "$p" | jget 'd["adopted"] and [m["t"] for m in d["inbox"]] == ["say", "answer"] and d["inbox"][0]["text"] == "do it" and {k: v for k, v in d["inbox"][1].items() if k != "seq"} == {"t":"answer","id":7,"yes":True} and [m["seq"] for m in d["inbox"]] == [1, 2]')" = True ] && ok "the agent's poll gets the message and the answer" || bad "poll: $p"
[ "$(echo "$p" | jget '[(f["id"], f["name"], f["mime"], f["size"]) for f in d["inbox"][0]["files"]] == [('"$aid"', "note.txt", "text/plain", 26)]')" = True ] && ok "… with this browser's file (once), not another's" || bad "files: $p"
[ "$(echo "$p" | jget 'd["inbox"][0]["context"] == "<attachment name=\"note.txt\">\nthe password is swordfish\n</attachment>"')" = True ] && ok "… whose text is there for the model" || bad "context: $p"
t0=$(date +%s%N); p=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1"); t1=$(date +%s%N)
[ "$(echo "$p" | jget 'd["inbox"]')" = "[]" ] && [ $(( (t1 - t0) / 1000000 )) -ge 900 ] && ok "an empty poll waits, then answers empty" || bad "empty poll: $p"
# acknowledged: a poll's reply that was lost comes again
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"text":"again"}' "$base/web/remote/$rid/say" >/dev/null
q1=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1&ack=0")
q2=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1&ack=0")
sq=$(echo "$q1" | jget 'd["inbox"][0]["seq"]')
q3=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1&ack=$sq")
[ "$(echo "$q1" | jget '[m["text"] for m in d["inbox"]]')" = "['again']" ] && [ "$q2" = "$q1" ] && [ "$(echo "$q3" | jget 'd["inbox"]')" = "[]" ] \
    && ok "the inbox stays until the agent acknowledges it" || bad "ack: $q1 / $q2 / $q3"
# the MCP dialog of a remote session: the agent's servers
rmcp() { curl -s -o /dev/null -w '%{http_code}' -b "$1" -X POST -H 'Content-Type: application/json' -d "$2" "$base/web/remote/$rid/mcp"; }
[ "$(rmcp "$WORK/j1" '{"op":"nuke"}')" = 400 ] && [ "$(rmcp "$WORK/j1" '{"op":"add","name":"x"}')" = 400 ] && [ "$(rmcp "$WORK/j2" '{"op":"list"}')" = 404 ] \
    && ok "the MCP dialog: its op is checked, an add needs a server, another browser cannot ask" || bad "remote mcp refusals"
[ "$(rmcp "$WORK/j1" '{"op":"add","name":"fs","server":{"command":"npx","args":["-y","fs"]}}')" = 200 ] && [ "$(rmcp "$WORK/j1" '{"op":"remove","name":"old"}')" = 200 ] \
    && pm=$(curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1") \
    && [ "$(echo "$pm" | jget '[{k: v for k, v in m.items() if k != "seq"} for m in d["inbox"]] == [{"t":"mcp","op":"add","name":"fs","server":{"command":"npx","args":["-y","fs"]}},{"t":"mcp","op":"remove","name":"old"}]')" = True ] \
    && ok "… its add and remove reach the agent's poll" || bad "remote mcp poll: ${pm:-}"
push "$rsec" '{"busy":false,"mcp":{"servers":[{"name":"fs","status":"running","tools":["read"]}],"auto_yes":false,"file":"/h/.config/ncode/config.json"}}' >/dev/null
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$rid" | jget 'd["mcp"]["servers"][0]["tools"] == ["read"] and d["mcp"]["file"].endswith("config.json")')" = True ] \
    && ok "… and the servers the agent pushes reach the browser" || bad "remote mcp state: $(curl -s -b "$WORK/j1" "$base/web/remote/$rid" | head -c 300)"
# bounded: an agent that stopped polling
n=0; code=200
while [ "$code" = 200 ] && [ $n -lt 100 ]; do code=$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"text":"x"}' "$base/web/remote/$rid/say"); n=$((n + 1)); done
[ "$code" = 503 ] && [ $n -eq 65 ] && ok "the inbox of an agent that stopped polling is bounded (64)" || bad "inbox bound: $code after $n"
curl -s -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=0" >/dev/null
# bounded: polls waiting at once (the other workers are the browsers')
PP=""; for k in 1 2 3 4 5 6 7 8; do curl -s -o /dev/null -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=3" & PP="$PP $!"; done
sleep 0.7
[ "$(curl -s -o /dev/null -w '%{http_code}' -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1")" = 503 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/remote/$rid")" = 200 ] && ok "at most 8 polls wait; the browser is still answered" || bad "poll bound"
wait $PP
curl -s -X POST -H "X-Remote-Secret: $rsec" -d '{}' "$base/remote/$rid/close" >/dev/null
[ "$(curl -s -b "$WORK/j1" "$base/web/remote" | jget 'd[0]["closed"]')" = True ] && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"text":"x"}' "$base/web/remote/$rid/say")" = 404 ] \
    && ok "a closed session is shown closed and takes nothing" || bad "closed"
[ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $rsec" -d '{"busy":true,"ask":{"id":9,"text":"x"}}' "$base/remote/$rid/push")" = 404 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -H "X-Remote-Secret: $rsec" "$base/remote/$rid/poll?wait=1")" = 404 ] \
    && [ "$(curl -s -b "$WORK/j1" "$base/web/remote/$rid" | jget '"ask" in d or d["busy"]')" = False ] && ok "… nor pushes nor polls" || bad "closed: push/poll"
c1=$(grep nl_client "$WORK/j1" | awk '{print $7}')
mv=$(curl -s -D - -o /dev/null -H 'Accept: text/html' "$base/?nl_client=$c1" | grep -i '^Set-Cookie: nl_client=' | tr -d '\r')
[ "$mv" = "Set-Cookie: nl_client=$c1; Path=/; Max-Age=34560000; SameSite=Lax; HttpOnly" ] && ok "/?nl_client= moves a session to this browser" || bad "move: $mv"
mh=$(curl -s -D - -o /dev/null -w 'HTTP %{http_code}' -H 'Accept: text/html' "$base/?nl_client=a%3Bb%3Dc" | tr -d '\r')
mc=$(grep -i '^Set-Cookie: nl_client=' <<<"$mh" | sed 's/^[^=]*=//; s/;.*//')
grep -q '^HTTP 200$' <<<"$mh" && [ ${#mc} -ge 16 ] && [ "$mc" != "a" ] && [ "$mc" != "$c1" ] && ok "a malformed id is not taken (a new one is given)" || bad "malformed id: $mh"

# remote sessions outlive a restart (AGORA-1136): the agent's id and
# secret, the browser's cookie, the events, the un-acknowledged inbox
start_srv() {
    NURLLAMA_MERMAID_URL="http://127.0.0.1:$CDNPORT/mermaid.min.js" \
    "$WORK/nurllama" serve "${MODELARGS[@]}" --host 127.0.0.1 --port "$PORT" >> "$WORK/srv.log" 2>&1 &
    SRVPID=$!
    for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "$base/api/tags" && break; sleep 0.2; done
}
o2=$(curl -s -X POST -d '{"client":"agent-test","cwd":"/w","model":"m"}' "$base/remote/open")
r2=$(echo "$o2" | jget 'd["id"]'); s2=$(echo "$o2" | jget 'd["secret"]'); c2=$(echo "$o2" | jget 'd["code"]')
push2() { curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $s2" -d "$1" "$base/remote/$r2/push"; }
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"code\":\"$c2\"}" "$base/web/remote/pair" >/dev/null
push2 '{"events":[{"t":"user","text":"before"},{"t":"assistant","text":"one"}],"busy":true,"live":"streaming","ask":{"id":3,"text":"go on?"}}' >/dev/null
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"text":"persist me"}' "$base/web/remote/$r2/say" >/dev/null
pa=$(curl -s -H "X-Remote-Secret: $s2" "$base/remote/$r2/poll?wait=1&ack=0")
sqa=$(echo "$pa" | jget 'd["inbox"][0]["seq"]')
ev0=$(curl -s -b "$WORK/j1" "$base/web/remote/$r2" | jget 'd["events_version"]')
kill "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
gb=$(curl -s -b "$WORK/j1" "$base/web/remote/$r2")
[ "$(echo "$gb" | jget '[e["text"] for e in d["events"]] == ["before", "one"] and d["ask"]["id"] == 3 and d["live"] == "" and not d["busy"]')" = True ] \
    && ok "after a restart the browser (same cookie) sees the events and question, not the stream that was cut" || bad "browser after restart: $gb"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$r2?v=$ev0" | jget '"events" in d')" = True ] && ok "… and a ?v= from before gets the events again" || bad "stale ?v= answered unchanged"
[ "$(push2 '{"busy":false}')" = 200 ] && ok "the agent pushes with the same id and secret" || bad "push after restart"
pb=$(curl -s -H "X-Remote-Secret: $s2" "$base/remote/$r2/poll?wait=1&ack=0")
[ "$(echo "$pb" | jget '[(m["seq"], m["text"]) for m in d["inbox"]]')" = "[($sqa, 'persist me')]" ] && ok "… and gets the message it had not acknowledged, same seq" || bad "inbox after restart: $pb"
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"text":"after"}' "$base/web/remote/$r2/say" >/dev/null
pc=$(curl -s -H "X-Remote-Secret: $s2" "$base/remote/$r2/poll?wait=1&ack=$sqa")
[ "$(echo "$pc" | jget '[m["text"] for m in d["inbox"]] == ["after"] and d["inbox"][0]["seq"] > '"$sqa"' + 1000')" = True ] \
    && ok "a message sent after the restart gets a seq past any given out before it" || bad "seq after restart: $pc"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote" | jget '[x["closed"] for x in d if x["id"] == '"$rid"']')" = "[True]" ] && ok "a closed session stays closed" || bad "closed after restart"
r3=$(curl -s -X POST -d '{"client":"agent-test"}' "$base/remote/open" | jget 'd["id"]')
[ "$r3" -gt "$r2" ] && ok "a new session gets an id never given out" || bad "id reused: $r3 <= $r2"
# a browser's image: marked in its head, its bytes for the agent (with the
# session's secret) even after the message was acknowledged and the server
# restarted; a message whose files hold no image carries one context only
python3 -c 'import struct,zlib,sys; raw=b"".join(b"\x00"+b"\x10\x80\xf0"*4 for _ in range(4)); c=lambda t,d: struct.pack(">I",len(d))+t+d+struct.pack(">I",zlib.crc32(t+d)&0xffffffff); sys.stdout.buffer.write(b"\x89PNG\r\n\x1a\n"+c(b"IHDR",struct.pack(">IIBBBBB",4,4,8,2,0,0,0))+c(b"IDAT",zlib.compress(raw))+c(b"IEND",b""))' > "$WORK/dot.png"
fimg=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: image/png' --data-binary @"$WORK/dot.png" "$base/web/uploads?name=dot.png" | jget 'd["id"]')
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"text\":\"see\",\"attachments\":[$fimg]}" "$base/web/remote/$r2/say" >/dev/null
ftxt=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: text/plain' --data-binary 'plain words' "$base/web/uploads?name=words.txt" | jget 'd["id"]')
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"text\":\"read\",\"attachments\":[$ftxt]}" "$base/web/remote/$r2/say" >/dev/null
pi=$(curl -s -H "X-Remote-Secret: $s2" "$base/remote/$r2/poll?wait=1&ack=0")
[ "$(echo "$pi" | jget '[(m["files"][0].get("image"), "context_images" in m) for m in d["inbox"] if m["text"] in ("see", "read")]')" = "[(True, True), (None, False)]" ] \
    && ok "an image's head says so; context_images only when it differs from context" || bad "image heads: $pi"
sqi=$(echo "$pi" | jget 'max(m["seq"] for m in d["inbox"])')
curl -s -o /dev/null -H "X-Remote-Secret: $s2" "$base/remote/$r2/poll?wait=0&ack=$sqi"
kill "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
curl -s -H "X-Remote-Secret: $s2" -o "$WORK/dot.back" "$base/remote/$r2/files/$fimg"
cmp -s "$WORK/dot.png" "$WORK/dot.back" && ok "… its bytes for the agent after it was acknowledged and the server restarted" || bad "image fetch after ack + restart"
[ "$(curl -s -o /dev/null -w '%{http_code}' "$base/remote/$r2/files/$fimg")" = 404 ] && [ "$(curl -s -o /dev/null -w '%{http_code}' -H "X-Remote-Secret: $s2" "$base/remote/$r2/files/$u2")" = 404 ] \
    && ok "… not without the secret, nor a file the session was not sent" || bad "file fetch refusals"
# a crash right after a push: what it answered 200 for is kept
[ "$(push2 '{"events":[{"t":"user","text":"just before the crash"}]}')" = 200 ] || bad "push before crash"
kill -9 "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$r2" | jget 'd["events"][-1]["text"]')" = "just before the crash" ] && ok "a kill -9 loses nothing a push was answered for" || bad "lost in a crash"
# a resumed agent takes up its closed session again (POST /remote/:id/reopen)
o4=$(curl -s -X POST -d '{"client":"agent-test"}' "$base/remote/open")
r4=$(echo "$o4" | jget 'd["id"]'); s4=$(echo "$o4" | jget 'd["secret"]'); c4=$(echo "$o4" | jget 'd["code"]')
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"code\":\"$c4\"}" "$base/web/remote/pair" >/dev/null
curl -s -o /dev/null -X POST -H "X-Remote-Secret: $s4" -d '{"events":[{"t":"user","text":"kept"}]}' "$base/remote/$r4/push"
curl -s -o /dev/null -X POST -H "X-Remote-Secret: $s4" -d '{}' "$base/remote/$r4/close"
[ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: nope" "$base/remote/$r4/reopen")" = 403 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $s4" "$base/remote/999999/reopen")" = 404 ] \
    && ok "reopen: another secret is refused, an unknown session is 404" || bad "reopen refusals"
kill "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
ro=$(curl -s -X POST -H "X-Remote-Secret: $s4" "$base/remote/$r4/reopen")
[ "$(echo "$ro" | jget 'd["id"] == '"$r4"' and d["code"] == "'"$c4"'" and d["adopted"]')" = True ] && ok "a closed session (across a restart) reopens: same id, code, owner" || bad "reopen: $ro"
[ "$(curl -s -b "$WORK/j1" "$base/web/remote/$r4" | jget '[e["text"] for e in d["events"]] == ["kept"] and not d["closed"]')" = True ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $s4" -d '{"busy":false}' "$base/remote/$r4/push")" = 200 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -H "X-Remote-Secret: $s4" "$base/remote/$r4/poll?wait=0")" = 200 ] \
    && ok "… with its events, and push and poll work again" || bad "reopened session"
# the browser disconnects the agent, then deletes the session
o5=$(curl -s -X POST -d '{"client":"agent-test"}' "$base/remote/open")
r5=$(echo "$o5" | jget 'd["id"]'); s5=$(echo "$o5" | jget 'd["secret"]'); c5=$(echo "$o5" | jget 'd["code"]')
curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"code\":\"$c5\"}" "$base/web/remote/pair" >/dev/null
curl -s -o /dev/null -X POST -H "X-Remote-Secret: $s5" -d '{"events":[{"t":"user","text":"five"}],"busy":true,"ask":{"id":4,"text":"ok?"}}' "$base/remote/$r5/push"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" -X POST -H 'Content-Type: application/json' "$base/web/remote/$r5/close")" = 404 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" -X DELETE "$base/web/remote/$r5")" = 404 ] \
    && [ "$(curl -s -b "$WORK/j1" "$base/web/remote/$r5" | jget 'd["closed"]')" = False ] \
    && ok "another browser can neither disconnect nor delete a session" || bad "foreign close/delete"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' "$base/web/remote/$r5/close")" = 200 ] \
    && [ "$(curl -s -b "$WORK/j1" "$base/web/remote/$r5" | jget 'd["closed"] and not d["busy"] and "ask" not in d and [e["text"] for e in d["events"]] == ["five"]')" = True ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $s5" -d '{"busy":true}' "$base/remote/$r5/push")" = 404 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -H "X-Remote-Secret: $s5" "$base/remote/$r5/poll?wait=0")" = 404 ] \
    && ok "the owner disconnects the agent: its pushes and polls end, the transcript stays" || bad "browser close"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X DELETE "$base/web/remote/$r5")" = 200 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/remote/$r5")" = 404 ] \
    && [ "$(curl -s -b "$WORK/j1" "$base/web/remote" | jget '[x for x in d if x["id"] == '"$r5"']')" = "[]" ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $s5" "$base/remote/$r5/reopen")" = 404 ] \
    && ok "the owner deletes it: gone from the list, and the agent cannot reopen it" || bad "browser delete"
# the 40 kept: one evicted before a restart is not back after it
# (41 then: the closed one goes first)
push2 '{"busy":false}' >/dev/null
for k in $(seq 1 38); do curl -s -o /dev/null -X POST -d '{"client":"filler"}' "$base/remote/open"; done
kill "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/remote/$rid")" = 404 ] && [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/remote/$r2")" = 200 ] \
    && ok "an evicted session is not restored (the 40 kept are)" || bad "eviction across a restart"
[ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$base/web/remote/$r5")" = 404 ] \
    && [ "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Remote-Secret: $s5" "$base/remote/$r5/reopen")" = 404 ] \
    && ok "a deleted session is not back after a restart" || bad "deleted session restored"

echo "[5/6] MCP servers"
ECHO="$PWD/tests/mcp_echo.py"
MPORT=$((PORT + 301))
(exec python3 "$ECHO" --http "$MPORT") &
MCPPID=$!
trap 'kill $CDNPID $MCPPID 2>/dev/null; cleanup' EXIT
for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$MPORT/" && break; sleep 0.1; done
madd() { curl -s -o "$WORK/madd.json" -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "$1" "$base/web/mcp"; }
mdel() { curl -s -o "$WORK/mdel.json" -w '%{http_code}' -b "$WORK/j1" -X DELETE "$base/web/mcp/$1"; }
mcfg() { python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); exec("print(" + sys.argv[2] + ")")' "$NURLLAMA_HOME/config.json" "$1"; }
running() { pgrep -f "python3 $ECHO\$" >/dev/null; }
[ "$(curl -s -b "$WORK/j1" "$base/web/mcp" | jget 'd["servers"] == [] and d["model_tools"] in (-1, 0, 1)')" = True ] && ok "no MCP servers at first" || bad "mcp list: $(curl -s "$base/web/mcp")"
[ "$(madd "{\"name\":\"echo\",\"server\":{\"command\":\"python3\",\"args\":[\"$ECHO\"],\"env\":{\"MARK\":\"m1\"}}}")" = 200 ] \
    && [ "$(jget '[(s["name"], s["type"], s["status"], s["tools"]) for s in d["servers"]] == [("echo", "command", "running", ["echo", "fail"])]' < "$WORK/madd.json")" = True ] \
    && running && ok "a command server is added and started: it runs, its tools are listed" || bad "add a command: $(cat "$WORK/madd.json")"
[ "$(madd "{\"name\":\"web\",\"server\":{\"url\":\"http://127.0.0.1:$MPORT/mcp\",\"headers\":{\"Authorization\":\"Bearer t0k\"}}}")" = 200 ] \
    && [ "$(jget '[(s["type"], s["status"], s["tools"]) for s in d["servers"] if s["name"] == "web"] == [("url", "running", ["echo", "fail"])]' < "$WORK/madd.json")" = True ] \
    && ok "an HTTP server (its token, its session id, replies as an event stream) is added and started" || bad "add a URL: $(cat "$WORK/madd.json")"
[ "$(madd "{\"name\":\"nokey\",\"server\":{\"url\":\"http://127.0.0.1:$MPORT/mcp\"}}")" = 200 ] \
    && [ "$(jget '[(s["status"], "401" in s["error"]) for s in d["servers"] if s["name"] == "nokey"] == [("failed", True)]' < "$WORK/madd.json")" = True ] \
    && ok "one that will not start is kept, as failed, with why" || bad "failed server: $(cat "$WORK/madd.json")"
[ "$(madd '{"name":"a b","server":{"command":"x"}}')" = 400 ] && [ "$(madd '{"name":"both","server":{"command":"x","url":"http://h/"}}')" = 400 ] \
    && [ "$(madd '{"name":"sse","server":{"type":"sse","url":"http://h/"}}')" = 400 ] && [ "$(madd '{"name":"none","server":{}}')" = 400 ] \
    && [ "$(madd '{"name":"ftp","server":{"url":"ftp://h/"}}')" = 400 ] && [ "$(madd '{"name":"argv","server":{"command":"x","args":[1]}}')" = 400 ] \
    && [ "$(curl -s -b "$WORK/j1" "$base/web/mcp" | jget 'len(d["servers"])')" = 3 ] && ok "a bad name or entry is refused, and nothing kept of it" || bad "refusals"
[ "$(mcfg 'sorted(c["mcp_servers"]) == ["echo", "nokey", "web"] and c["mcp_servers"]["echo"]["env"] == {"MARK": "m1"} and c["mcp_servers"]["web"]["headers"] == {"Authorization": "Bearer t0k"}')" = True ] \
    && ok "they are saved in the config file, as .mcp.json writes them" || bad "config: $(cat "$NURLLAMA_HOME/config.json")"
[ "$(mdel nokey)" = 200 ] && [ "$(mdel nope)" = 404 ] && [ "$(mcfg 'sorted(c["mcp_servers"])')" = "['echo', 'web']" ] \
    && ok "one is removed, from the config file too; an unknown one is 404" || bad "remove: $(cat "$WORK/mdel.json")"
kill "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
[ "$(curl -s -b "$WORK/j1" "$base/web/mcp" | jget '[(s["name"], s["status"]) for s in d["servers"]] == [("echo", "not started"), ("web", "not started")]')" = True ] \
    && ok "after a restart they are back, to start when a chat wants them" || bad "restart: $(curl -s "$base/web/mcp")"
[ "$(madd "{\"name\":\"echo\",\"server\":{\"command\":\"python3\",\"args\":[\"$ECHO\"]}}")" = 200 ] && running && [ "$(mdel echo)" = 200 ] && [ "$(mdel web)" = 200 ] \
    && for _ in $(seq 1 20); do running || break; sleep 0.1; done && ! running && [ "$(mcfg 'c["mcp_servers"]')" = "{}" ] \
    && ok "a removed command's program ends" || bad "removed server: $(pgrep -af "$ECHO")"
[ "$(madd '{"name":"far","server":{"url":"http://example.com/mcp","headers":{"Authorization":"Bearer x"}}}')" = 400 ] \
    && jget '"unencrypted" in d["error"]' < "$WORK/madd.json" | grep -q True \
    && [ "$(madd '{"name":"near","server":{"url":"http://127.0.0.1:9/mcp","headers":{"Cookie":"c=1"}}}')" = 200 ] && [ "$(mdel near)" = 200 ] \
    && ok "credentials over plain http:// go only to this machine" || bad "plain http: $(cat "$WORK/madd.json")"
[ "$(stat -c %a "$NURLLAMA_HOME/config.json")" = 600 ] && ok "the config file (the token, the servers' headers) is the owner's only" \
    || bad "config mode $(stat -c %a "$NURLLAMA_HOME/config.json")"
# a page on another site cannot make the browser change anything here
nsrv() { curl -s -b "$WORK/j1" "$base/web/mcp" | jget 'len(d["servers"])'; }
xpost() { curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" "$@"; }
n0=$(nsrv)
[ "$(xpost -X POST -H 'Origin: http://evil.example' -H 'Content-Type: text/plain' -d '{"name":"x","server":{"url":"http://127.0.0.1:9/mcp"}}' "$base/web/mcp")" = 403 ] \
    && [ "$(xpost -X POST -H 'Origin: http://evil.example' -H 'Content-Type: application/json' -d '{"name":"x","server":{"url":"http://127.0.0.1:9/mcp"}}' "$base/web/mcp")" = 403 ] \
    && [ "$(xpost -X POST -H 'Sec-Fetch-Site: cross-site' -H 'Content-Type: application/json' -d '{"name":"x","server":{"url":"http://127.0.0.1:9/mcp"}}' "$base/web/mcp")" = 403 ] \
    && [ "$(nsrv)" = "$n0" ] && ok "a cross-site POST (text/plain, a foreign Origin, Sec-Fetch-Site: cross-site) adds no MCP server" || bad "cross-site add"
[ "$(xpost -X POST -H 'Content-Type: text/plain' -d '{"name":"x","server":{"url":"http://127.0.0.1:9/mcp"}}' "$base/web/mcp")" = 403 ] \
    && [ "$(xpost -X POST -d '{"name":"x","server":{"url":"http://127.0.0.1:9/mcp"}}' "$base/web/mcp")" = 403 ] && [ "$(nsrv)" = "$n0" ] \
    && ok "a body that is not sent as application/json is refused" || bad "content type"
[ "$(xpost -X POST -H "Origin: http://127.0.0.1:$PORT" -H 'Sec-Fetch-Site: same-origin' -H 'Content-Type: application/json' -d '{"name":"near","server":{"url":"http://127.0.0.1:9/mcp"}}' "$base/web/mcp")" = 200 ] \
    && [ "$(xpost -X DELETE -H 'Origin: http://evil.example' "$base/web/mcp/near")" = 403 ] \
    && [ "$(xpost -X DELETE -H "Origin: http://127.0.0.1:$PORT" "$base/web/mcp/near")" = 200 ] \
    && ok "the page's own requests go through; a cross-site DELETE does not" || bad "same-origin"
[ "$(xpost -X POST -H 'Origin: http://evil.example' -H 'Content-Type: application/json' -d '{"system_prompt":"pwned"}' "$base/web/settings")" = 403 ] \
    && [ "$(xpost -X POST -H 'Origin: null' -H 'Content-Type: text/plain' --data-binary 'x' "$base/web/uploads?name=x.txt")" = 403 ] \
    && [ "$(xpost -X POST -H 'Origin: http://evil.example' -H 'Content-Type: application/json' -d '{"conversation_id":null,"content":"x"}' "$base/web/chat/stream")" = 403 ] \
    && ok "… on every route that changes something (settings, uploads, a chat)" || bad "other routes"
# a server with no token that the network reaches adds no command server
P5=$((PORT + 305)); mkdir -p "$WORK/home5"
NURLLAMA_HOME="$WORK/home5" "$WORK/nurllama" serve --host 0.0.0.0 --port "$P5" >> "$WORK/srv5.log" 2>&1 &
S5=$!
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$P5/api/tags" && break; sleep 0.2; done
c5=$(curl -s -o "$WORK/s5.json" -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d "{\"name\":\"cmd\",\"server\":{\"command\":\"python3\",\"args\":[\"$ECHO\"]}}" "http://127.0.0.1:$P5/web/mcp")
u5=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{"name":"web","server":{"url":"http://127.0.0.1:9/mcp"}}' "http://127.0.0.1:$P5/web/mcp")
h5=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: nurllama.example' "http://127.0.0.1:$P5/api/tags")
kill "$S5"; wait "$S5" 2>/dev/null
[ "$c5" = 403 ] && grep -q 'no token' "$WORK/s5.json" && [ "$u5" = 200 ] \
    && ok "an open server the network reaches adds a URL server, not a command" || bad "open network: $c5 $u5 $(cat "$WORK/s5.json")"
[ "$h5" = 200 ] && ok "… and answers whatever name it is reached by" || bad "open network Host: $h5"
# DNS rebinding: a page whose name points at 127.0.0.1 sends its own name
# as Host (and as Origin, which then agrees). An open server on this
# machine answers a request made to it by name only — every request, not
# only those that change something.
hc() { curl -s -o "$WORK/hc.out" -w '%{http_code}' -b "$WORK/j1" -H "Host: $1" "${@:2}"; }
n0=$(nsrv)
[ "$(hc evil.example "$base/")" = 403 ] && grep -q 'by name' "$WORK/hc.out" \
    && [ "$(hc "evil.example:$PORT" "$base/web/mcp")" = 403 ] \
    && [ "$(hc "evil.example:$PORT" -X POST -H "Origin: http://evil.example:$PORT" -H 'Content-Type: application/json' -d "{\"name\":\"cmd\",\"server\":{\"command\":\"python3\",\"args\":[\"$ECHO\"]}}" "$base/web/mcp")" = 403 ] \
    && [ "$(hc 127.evil.example "$base/api/tags")" = 403 ] && [ "$(hc 127.0.0.1.evil.example "$base/api/tags")" = 403 ] \
    && [ "$(hc "localhost.evil.example:$PORT" "$base/api/tags")" = 403 ] && [ "$(hc "127.0.0.1:x" "$base/api/tags")" = 403 ] \
    && [ "$(nsrv)" = "$n0" ] \
    && ok "an open server on this machine refuses a request made to it under another name (DNS rebinding): no command server is added" || bad "rebinding: $(cat "$WORK/hc.out")"
[ "$(hc "127.0.0.1:$PORT" "$base/api/tags")" = 200 ] && [ "$(hc "localhost:$PORT" "$base/api/tags")" = 200 ] \
    && [ "$(hc "LocalHost:$PORT" "$base/api/tags")" = 200 ] && [ "$(hc "[::1]:$PORT" "$base/api/tags")" = 200 ] \
    && [ "$(hc localhost "$base/api/tags")" = 200 ] && [ "$(hc 127.1.2.3 "$base/api/tags")" = 200 ] \
    && ok "… and answers one made to localhost, 127.x.x.x or [::1], with a port or none" || bad "a loopback Host refused: $(cat "$WORK/hc.out")"
# … but one with a token answers any Host (a TLS proxy in front of it
# forwards the public name): the token is what is asked
P6=$((PORT + 306)); mkdir -p "$WORK/home6"
printf '{"host":"127.0.0.1","port":%s,"auth":"token","token":"tk6"}\n' "$P6" > "$WORK/home6/config.json"
NURLLAMA_HOME="$WORK/home6" "$WORK/nurllama" start -y >> "$WORK/srv6.log" 2>&1 &
S6=$!
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$P6/" && break; sleep 0.2; done
t6=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: chat.example.org' -H 'Authorization: Bearer tk6' "http://127.0.0.1:$P6/api/tags")
n6=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: chat.example.org' "http://127.0.0.1:$P6/api/tags")
kill "$S6"; wait "$S6" 2>/dev/null
[ "$t6" = 200 ] && [ "$n6" = 401 ] && ok "a server with a token answers the name a proxy forwards, with the token, and asks for it without" || bad "token server Host: $t6 $n6 $(tail -3 "$WORK/srv6.log")"
# a server that is slow to start holds up the reply that wants it, not
# every other generation (it starts before the generation lock); a reply
# no model can give waits for no server
HP4=$((PORT + 304))
(exec python3 "$ECHO" --hang "$HP4" 10) & HP4PID=$!
trap 'kill $CDNPID $MCPPID $HP4PID 2>/dev/null; cleanup' EXIT
for _ in $(seq 1 50); do (exec 3<>"/dev/tcp/127.0.0.1/$HP4") 2>/dev/null && break; sleep 0.1; done
madd "{\"name\":\"slow\",\"server\":{\"url\":\"http://127.0.0.1:$HP4/mcp\"}}" >/dev/null
kill "$SRVPID"; wait "$SRVPID" 2>/dev/null
start_srv
slow_st() { curl -s -b "$WORK/j1" "$base/web/mcp" | jget '[s["status"] for s in d["servers"] if s["name"] == "slow"][0]'; }
# (whether the model takes tools: known once it is loaded — an API
# generation loads it and starts no MCP server)
mt=-1
if [ -n "$MODEL" ]; then
    curl -s -o /dev/null -X POST -H 'Content-Type: application/json' -d '{"messages":[{"role":"user","content":"x"}],"max_tokens":1}' "$base/v1/chat/completions"
    mt=$(curl -s -b "$WORK/j1" "$base/web/mcp" | jget 'd["model_tools"]')
fi
if [ -n "$MODEL" ] && [ "$mt" = 1 ]; then
    curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"conversation_id":null,"content":"hi","max_tokens":1}' "$base/web/chat/stream" > "$WORK/s7.ndjson" &
    CP7=$!
    st=""; for _ in $(seq 1 40); do st=$(slow_st); [ "$st" = starting ] && break; sleep 0.05; done
    # (the start takes 10 s: a generation that waited for it would end after it)
    gc=$(curl -s -o "$WORK/gc.json" -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{"messages":[{"role":"user","content":"x"}],"max_tokens":1}' "$base/v1/chat/completions")
    st2=$(slow_st)
    wait "$CP7"
    gdone=$(jget 'd["choices"][0]["finish_reason"] in ("stop", "length") and "content" in d["choices"][0]["message"]' < "$WORK/gc.json")
    [ "$st" = starting ] && [ "$gc" = 200 ] && [ "$gdone" = True ] && [ "$st2" = starting ] \
        && ok "a slow MCP start holds up no other generation (it ended, complete, while the server was still starting)" || bad "contention: status $st, generation $gc ($(head -c 300 "$WORK/gc.json")), then $st2"
elif [ -n "$MODEL" ]; then
    # (a model whose template takes no tools: its reply is made, and no
    # server is started for it)
    c7=$(curl -s -N -o "$WORK/s7.ndjson" -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"conversation_id":null,"content":"hi","max_tokens":1}' "$base/web/chat/stream")
    d7=$(python3 -c 'import json,sys; fr=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]; print(any(f.get("t") == "done" for f in fr))' "$WORK/s7.ndjson")
    [ "$c7" = 200 ] && [ "$d7" = True ] && [ "$(slow_st)" = "not started" ] \
        && ok "a model that takes no tools: the reply is made, and no MCP server is started for it" || bad "no-tools model: $c7 done=$d7 slow $(slow_st)"
else
    # (no model is selected: the reply is refused at once, and no server is
    # started for it)
    t7=$(date +%s%N)
    c7=$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d '{"conversation_id":null,"content":"hi","max_tokens":1}' "$base/web/chat/stream")
    t8=$(date +%s%N)
    [ "$c7" = 400 ] && [ $(( (t8 - t7) / 1000000 )) -lt 2000 ] && [ "$(slow_st)" = "not started" ] \
        && ok "a reply no model can give starts no MCP server and waits for none" || bad "no model: $c7 after $(( (t8 - t7) / 1000000 )) ms, slow $(slow_st)"
fi
[ "$(mdel slow)" = 200 ] || bad "remove slow"
kill "$HP4PID" 2>/dev/null
# src/mcp.nu by itself: names, a reply's servers, calls of unknown outcome,
# sessions, slow starts (tests/mcp_test.nu)
if $NURL tests/mcp_test.nu "$WORK/mcp_test" >/dev/null 2>"$WORK/mcp_build.err"; then
    MP2=$((PORT + 302)); MP3=$((PORT + 303)); mkdir -p "$WORK/mt"
    (DIED="$WORK/mt/died" exec python3 "$ECHO" --http "$MP2" --more --slow-reinit 2) & MP2PID=$!
    (exec python3 "$ECHO" --hang "$MP3") & MP3PID=$!
    trap 'kill $CDNPID $MCPPID $MP2PID $MP3PID 2>/dev/null; cleanup' EXIT
    for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$MP2/" && break; sleep 0.1; done
    "$WORK/mcp_test" "$WORK/mt" "$ECHO" "$MP2" "$MP3" "$WORK/mt/died" > "$WORK/mcp_test.out" 2>&1
    while read -r line; do
        case "$line" in "PASS "*) ok "mcp: ${line#PASS }";; "FAIL "*) bad "mcp: ${line#FAIL }";; esac
    done < <(sed -n 's/^  \(PASS\|FAIL\) /\1 /p' "$WORK/mcp_test.out")
    grep -q '^mcp_test: [0-9]* passed, 0 failed' "$WORK/mcp_test.out" || bad "mcp_test did not finish: $(tail -5 "$WORK/mcp_test.out")"
    kill $MP2PID $MP3PID 2>/dev/null
else
    bad "could not build tests/mcp_test.nu: $(tail -5 "$WORK/mcp_build.err")"
fi

echo "[6/6] chats with a model"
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
    [ "$(curl -s -b "$WORK/j1" "$base/web/conversations/$conv/messages" | jget 'len(d)')" = 4 ] && ok "a second turn is stored (the branch has turns to leave out)" || bad "second turn not stored"
    # a file already sent is not sent again; a turn too long is refused, nothing kept
    r=$(curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"conversation_id\":$conv,\"content\":\"\",\"attachments\":[$aid]}" "$base/web/chat/stream")
    [ "$(echo "$r" | head -1 | jget 'd.get("error", "")')" = "empty content" ] && ok "a file already sent does not make a turn" || bad "sent file reused: $r"
    nconv=$(curl -s -b "$WORK/j1" "$base/web/conversations" | jget 'len(d)')
    python3 -c 'import json; print(json.dumps({"conversation_id": None, "content": "word " * 6000}))' > "$WORK/long.json"
    r=$(curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' --data-binary @"$WORK/long.json" "$base/web/chat/stream")
    [ "$(echo "$r" | head -1 | jget '"context" in d.get("error", "")')" = True ] && [ "$(curl -s -b "$WORK/j1" "$base/web/conversations" | jget 'len(d)')" = "$nconv" ] \
        && ok "a turn too long for the context is refused, nothing kept" || bad "long turn: $(echo "$r" | head -c 300)"
    br=$(curl -s -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "{\"message_id\":$amid}" "$base/web/conversations/$conv/branch" | jget 'd["conversation_id"]')
    bm=$(curl -s -b "$WORK/j1" "$base/web/conversations/$br/messages")
    [ "$(echo "$bm" | jget 'len(d) == 2 and d[1]["role"] == "assistant" and len(d[0]["attachments"]) == 1')" = True ] && ok "the branch holds the turns up to the reply, files too" || bad "branch: $bm"
    [ "$(curl -s -b "$WORK/j1" "$base/web/conversations" | jget '[c["parent_id"] for c in d if c["id"] == int(sys.argv[2])][0]' "$br")" = "$conv" ] && ok "the branch names its parent" || bad "parent id"
    [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" -X POST -H 'Content-Type: application/json' -d "{\"message_id\":$amid}" "$base/web/conversations/$conv/branch")" = 404 ] && ok "another client cannot branch it" || bad "foreign branch"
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
    oai -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"Something else.\",\"junk\":\"$(head -c 4000 /dev/zero | tr '\0' x)\"}]}" >/dev/null
    oai -H 'X-Nurllama-Session: s-1' -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"one\"}]}" >/dev/null
    oai -H 'X-Nurllama-Session: s-1' -d "{\"model\":\"$MODEL\",\"max_tokens\":20,\"messages\":[{\"role\":\"user\",\"content\":\"two, unrelated\"}]}" >/dev/null
    [ "$(curl -s -b "$WORK/j2" "$base/web/api-sessions")" = "[]" ] && ok "another browser sees none of them" || bad "foreign api sessions"
    L=$(curl -s -b "$WORK/j1" "$base/web/api-sessions")
    [ "$(echo "$L" | jget 'sorted((s["title"], s["requests"], s["named"]) for s in d) == sorted([("Name a fruit.", 2, False), ("Something else.", 1, False), ("two, unrelated", 2, True)])')" = True ] \
        && ok "API chats group into sessions (follow-up, new chat, named)" || bad "sessions: $L"
    se=$(echo "$L" | jget '[s["id"] for s in d if s["title"] == "Something else."][0]')
    [ "$(curl -s -b "$WORK/j1" "$base/web/api-sessions/$se" | jget 'd["messages"] == [{"role": "user", "content": "Something else."}]')" = True ] \
        && ok "a session keeps only what the page shows of a message" || bad "kept fields: $(curl -s -b "$WORK/j1" "$base/web/api-sessions/$se" | head -c 300)"
    oai -N -d "{\"model\":\"$MODEL\",\"stream\":true,\"max_tokens\":800,\"messages\":[{\"role\":\"user\",\"content\":\"Write a long story about a llama.\"}]}" > /dev/null &
    CP=$!
    live=""; sid=""
    for _ in $(seq 1 50); do
        s1=$(curl -s -b "$WORK/j1" "$base/web/api-sessions" | jget '[s["id"] for s in d if s["state"] == "live"][0] if any(s["state"] == "live" for s in d) else ""')
        [ -n "$s1" ] && sid=$s1
        [ -n "$sid" ] && live=$(curl -s -b "$WORK/j1" "$base/web/api-sessions/$sid" | jget 'len(d.get("live", ""))') && [ "${live:-0}" -gt 0 ] && break
        sleep 0.1
    done
    wait $CP
    # (a model that finished first leaves no live text to see: its reply is checked below)
    if [ "${live:-0}" -gt 0 ]; then ok "a streamed reply is readable while it is generated"
    elif [ -n "$sid" ]; then echo "  NOTE the reply ended before its live text could be read"
    else bad "the streamed request never showed as live"; fi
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

    # an MCP tool, called from a web chat
    madd "{\"name\":\"echo\",\"server\":{\"command\":\"python3\",\"args\":[\"$ECHO\"],\"env\":{\"MARK\":\"m1\"}}}" >/dev/null
    body='{"conversation_id":null,"content":"Call the echo tool with the text hello-world, then tell me exactly what it returned.","max_tokens":600}'
    curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "$body" "$base/web/chat/stream" > "$WORK/s5.ndjson"
    if [ "$(curl -s -b "$WORK/j1" "$base/web/mcp" | jget 'd["model_tools"]')" != 1 ]; then
        grep -q 'takes no tools' "$WORK/s5.ndjson" && ok "a model whose template takes no tools is told so, not offered them" || bad "no-tools note: $(head -c 300 "$WORK/s5.ndjson")"
    else
        fr=$(python3 -c 'import json,sys; print(json.dumps([json.loads(l) for l in open(sys.argv[1]) if l.strip()]))' "$WORK/s5.ndjson")
        [ "$(echo "$fr" | jget '[(f["name"], f.get("text"), f.get("error")) for f in d if f.get("t") in ("tool", "tool_result")][:2] == [("echo", None, None), ("echo", "[m1] hello-world", False)] and "hello-world" in json.loads([f for f in d if f.get("t") == "tool"][0]["args"])["text"] and d[-1]["t"] == "done"')" = True ] \
            && ok "a web chat calls an MCP tool: the call and its result stream, and the reply goes on" || bad "tool frames: $(head -c 600 "$WORK/s5.ndjson")"
        c5=$(echo "$fr" | jget '[f for f in d if f.get("t") == "start"][0]["conversation_id"]')
        M5=$(curl -s -b "$WORK/j1" "$base/web/conversations/$c5/messages")
        [ "$(echo "$M5" | jget '[m["role"] for m in d][:3] == ["user", "assistant", "tool"] and d[1]["calls"][0]["name"] == "echo" and d[2]["content"] == "[m1] hello-world" and d[-1]["role"] == "assistant"')" = True ] \
            && ok "… the conversation keeps the call and its result" || bad "kept turns: $M5"
        [ "$(echo "$M5" | jget 'json.loads(d[1]["calls"][0]["args"]) == json.loads([f for f in json.loads(sys.argv[2]) if f.get("t") == "tool"][0]["args"]) and "<tool_call>" not in d[1]["content"]' "$fr")" = True ] \
            && ok "… the call kept as it was sent (its JSON arguments), not as markup" || bad "kept call: $M5"
        [ "$(curl -s -b "$WORK/j1" "$base/web/conversations/$c5/tokens" | jget 'd["tokens"]')" -ge "$(echo "$fr" | jget '[f for f in d if f.get("t") == "done"][0]["context_tokens"] - 40')" ] \
            && ok "… and its context count has the tools in it" || bad "tokens: $(curl -s -b "$WORK/j1" "$base/web/conversations/$c5/tokens")"
        # a client that leaves right after the result: the call is kept
        body='{"conversation_id":null,"content":"Call the echo tool with the text bye-now, then write a long poem about it.","max_tokens":800}'
        curl -s -N -b "$WORK/j1" -X POST -H 'Content-Type: application/json' -d "$body" "$base/web/chat/stream" > "$WORK/s6.ndjson" &
        CP6=$!
        for _ in $(seq 1 600); do grep -q '"tool_result"' "$WORK/s6.ndjson" && break; kill -0 $CP6 2>/dev/null || break; sleep 0.1; done
        kill $CP6 2>/dev/null; wait $CP6 2>/dev/null
        sleep 1
        c6=$(head -1 "$WORK/s6.ndjson" | jget 'd["conversation_id"]')
        M6=$(curl -s -b "$WORK/j1" "$base/web/conversations/$c6/messages")
        [ "$(echo "$M6" | jget '[m["role"] for m in d][:3] == ["user", "assistant", "tool"] and d[1]["calls"][0]["name"] == "echo" and d[2]["content"] == "[m1] bye-now"')" = True ] \
            && ok "a client that leaves after a call: the call and its result are kept" || bad "left: $M6"
    fi
    mdel echo >/dev/null
fi

echo "webui_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
