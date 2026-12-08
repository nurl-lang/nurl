#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/start_test.sh — proof of `nurllama start`: the setup wizard,
#  the config file, the web chat server with per-client cookie sessions,
#  the conversation store (nurldb, $NURLLAMA_HOME/history), and token auth.
#
#    1. wizard: answers piped on stdin → config.json with the right
#       values; a network+token run generates a token
#    2. `start -y` reuses an existing config without prompting
#    3. server: GET / serves the web UI + a Set-Cookie GUID to a
#       browser, and the ollama status line to a plain client
#    4. sessions: two cookie jars are two clients; each sees only its
#       own conversations (scoping)
#    4b. the store, without a model: a chat turn whose generation fails
#       still persists the conversation and the user's message — a 20 KB
#       message with quotes and UTF-8 reads back byte for byte, its title
#       is its opening, another client neither lists nor reads it, it
#       survives a restart, only its owner deletes it, and a second server
#       on the same NURLLAMA_HOME is refused (the database's lock)
#    5. token auth: the page is always served, but /web/* is 401 without
#       the bearer token and 200 with it
#    6. (model-gated) a real chat turn round-trips through /web/chat and
#       persists to the DB
#
#  Run from the package dir:  ./tests/start_test.sh
#  NURLLAMA_LLADA_GGUF=/path/to/llada2.gguf enables the generation check.
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

command -v curl >/dev/null 2>&1 || { echo "  SKIP (needs curl)"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "  SKIP (needs python3)"; exit 0; }

WORK="$(mktemp -d -t nurllama-start.XXXXXX)"
PORT=$(( 18700 + (RANDOM % 800) ))
SRVPID=""
cleanup() { [ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor gpu tokenizer http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

echo "[1/4] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"

echo "[2/4] the wizard writes a config"
export NURLLAMA_HOME="$WORK/home"
mkdir -p "$WORK/models"
: > "$WORK/models/tiny-a.gguf"
: > "$WORK/models/tiny-b.gguf"
# answers: models_dir, model #2, network(2), token-auth(1), custom token, port
printf '%s\n2\n2\n1\nmytoken\n%s\n' "$WORK/models" "$PORT" \
    | timeout 10 "$NL" start >/dev/null 2>&1 &
WPID=$!
sleep 4
# …and wait for it to be gone (here and after the second wizard below): the
# server a wizard launches holds the history database's lock on
# NURLLAMA_HOME until it has shut down, and a server started while it still
# does is refused — start -y in [3/4] raced it and failed about one run in two
kill "$WPID" 2>/dev/null; wait "$WPID" 2>/dev/null
python3 - "$NURLLAMA_HOME/config.json" "$WORK/models" "$PORT" <<'EOF'
import json, sys
cfg = json.load(open(sys.argv[1]))
ok = True
def check(name, got, want):
    global ok
    if got != want:
        print(f"  FAIL config {name}: {got!r} != {want!r}"); ok = False
    else:
        print(f"  PASS config {name} = {got!r}")
check("host", cfg["host"], "0.0.0.0")          # chose network
check("auth", cfg["auth"], "token")            # chose token
check("token", cfg["token"], "mytoken")        # custom token
check("port", cfg["port"], int(sys.argv[3]))
check("models_dir", cfg["models_dir"], sys.argv[2])
# a .gguf under the models dir was picked (dir listing order is not sorted)
check("model is a models-dir gguf",
      cfg["model"].startswith(sys.argv[2]) and cfg["model"].endswith(".gguf"), True)
sys.exit(0 if ok else 1)
EOF
[ $? = 0 ] && ok "wizard config values" || bad "wizard config values"

# a bare .safetensors is NOT servable (no metadata/tokenizer), but an HF
# checkpoint DIRECTORY (config.json + a .safetensors) is offered for
# conversion. Separate dir + a fresh config so this run stands alone.
mkdir -p "$WORK/ckpt/some-checkpoint"
echo '{"model_type":"llada2_moe"}' > "$WORK/ckpt/some-checkpoint/config.json"
: > "$WORK/ckpt/some-checkpoint/model.safetensors"
: > "$WORK/ckpt/loose.safetensors"
: > "$WORK/ckpt/plain.gguf"
rm -f "$NURLLAMA_HOME/config.json"
printf '%s\n1\nn\n' "$WORK/ckpt" | timeout 8 "$NL" start > "$WORK/wizard2.out" 2>&1 &
WPID2=$!
sleep 4
kill "$WPID2" 2>/dev/null; wait "$WPID2" 2>/dev/null
grep -q 'HF checkpoint → convert to GGUF' "$WORK/wizard2.out" \
    && ok "the wizard lists an HF checkpoint directory for conversion" \
    || bad "checkpoint listing"
grep -q 'loose.safetensors' "$WORK/wizard2.out" \
    && bad "a loose .safetensors must not be listed" \
    || ok "a loose .safetensors is not offered on its own"
# restore the config for the next stage
cat > "$NURLLAMA_HOME/config.json" <<CFG
{ "model": "$WORK/models/tiny-a.gguf", "host": "127.0.0.1", "port": $PORT, "auth": "open", "token": "", "models_dir": "$WORK/models" }
CFG

echo "[3/4] start -y reuses the config; server + cookies + auth"
# rewrite the config to localhost + open + a real-or-dummy model on our test port
MODEL="${NURLLAMA_LLADA_GGUF:-$WORK/models/tiny-a.gguf}"
cat > "$NURLLAMA_HOME/config.json" <<EOF
{ "model": "$MODEL", "host": "127.0.0.1", "port": $PORT, "auth": "open", "token": "", "models_dir": "$WORK/models" }
EOF
"$NL" start -y > "$WORK/srv.log" 2>&1 &
SRVPID=$!
sleep 3
base="http://127.0.0.1:$PORT"

# -y must not prompt: the server came up
if grep -q "serving on" "$WORK/srv.log"; then ok "start -y serves without prompting"; else bad "start -y"; fi

# browser gets HTML + a cookie; plain client gets the status line
hdrs=$(curl -s -D - -H 'Accept: text/html' -o "$WORK/page.html" "$base/")
printf '%s' "$hdrs" | grep -qi 'Set-Cookie: nl_client=' && ok "GET / sets an nl_client cookie" || bad "cookie on /"
grep -qi 'text/html' <<<"$hdrs" && grep -q 'nurllama' "$WORK/page.html" && ok "GET / serves the web UI to a browser" || bad "web UI"
[ "$(curl -s "$base/")" = "nurllama is running" ] && ok "GET / keeps the ollama status line" || bad "ollama compat"

# session mints a guid per cookie jar
g1=$(curl -s -c "$WORK/j1" "$base/web/session" | python3 -c 'import json,sys;print(json.load(sys.stdin)["client"])')
g2=$(curl -s -c "$WORK/j2" "$base/web/session" | python3 -c 'import json,sys;print(json.load(sys.stdin)["client"])')
[ -n "$g1" ] && [ -n "$g2" ] && [ "$g1" != "$g2" ] && ok "two clients get distinct GUIDs" || bad "distinct GUIDs"

# The store, without a model (the dummy one cannot load, so generation
# fails — after the conversation and the user's turn are persisted).
if [ -z "${NURLLAMA_LLADA_GGUF:-}" ]; then
    python3 - "$WORK/msg.txt" "$WORK/msg.json" <<'PY'
import json, sys
body = (("It's a \"quoted\" line — ääkköset, 日本語, emoji 🦙" + chr(10)) * 400)[:20000]
open(sys.argv[1], "w", encoding="utf-8").write(body)
json.dump({"conversation_id": None, "content": body}, open(sys.argv[2], "w", encoding="utf-8"))
PY
    code=$(curl -s -o "$WORK/chat1.out" -w '%{http_code}' -b "$WORK/j1" -c "$WORK/j1" -X POST "$base/web/chat"         -H 'Content-Type: application/json' --data-binary @"$WORK/msg.json")
    [ "$code" = 500 ] && ok "a chat turn with an unloadable model fails (500)" || bad "unloadable model ($code)"
    conv=$(curl -s -b "$WORK/j1" "$base/web/conversations" | python3 -c 'import json,sys;c=json.load(sys.stdin);print(c[0]["id"] if len(c)==1 else "")')
    [ -n "$conv" ] && ok "the conversation is persisted and listed for its client" || bad "conversation listing"
    curl -s -b "$WORK/j1" "$base/web/conversations/$conv/messages" > "$WORK/msgs.json"
    python3 - "$WORK/msgs.json" "$WORK/msg.txt" <<'PY' && ok "a 20 KB message reads back byte for byte" || bad "message round trip"
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
want = open(sys.argv[2], encoding="utf-8").read()
sys.exit(0 if len(m) == 1 and m[0]["role"] == "user" and m[0]["content"] == want else 1)
PY
    curl -s -b "$WORK/j1" "$base/web/conversations" | python3 -c 'import json,sys;t=json.load(sys.stdin)[0]["title"];sys.exit(0 if t.startswith("It'"'"'s a \"quoted\" line") else 1)'         && ok "its title is its opening" || bad "title"
    [ "$(curl -s -b "$WORK/j2" "$base/web/conversations")" = "[]" ] && ok "another client lists none of it" || bad "scoping (list)"
    [ "$(curl -s -o /dev/null -w '%{http_code}' -b "$WORK/j2" "$base/web/conversations/$conv/messages")" = 404 ]         && ok "another client cannot read it (404)" || bad "scoping (read)"
    PORT2=$(( PORT + 1 ))
    sed "s/\"port\": $PORT/\"port\": $PORT2/" "$NURLLAMA_HOME/config.json" > "$WORK/cfg2.json"
    cp "$NURLLAMA_HOME/config.json" "$WORK/cfg1.json"; cp "$WORK/cfg2.json" "$NURLLAMA_HOME/config.json"
    timeout 10 "$NL" start -y > "$WORK/srv_second.log" 2>&1; rc2=$?
    cp "$WORK/cfg1.json" "$NURLLAMA_HOME/config.json"
    [ "$rc2" != 0 ] && [ "$rc2" != 124 ] && grep -q "already open" "$WORK/srv_second.log"         && ok "a second server on the same NURLLAMA_HOME is refused" || bad "second server (rc=$rc2: $(head -c 300 "$WORK/srv_second.log"))"
    kill "$SRVPID" 2>/dev/null; wait "$SRVPID" 2>/dev/null
    "$NL" start -y > "$WORK/srv_again.log" 2>&1 &
    SRVPID=$!
    sleep 3
    curl -s -b "$WORK/j1" "$base/web/conversations/$conv/messages" > "$WORK/msgs2.json"
    cmp -s "$WORK/msgs.json" "$WORK/msgs2.json" && ok "the conversation survives a restart" || bad "restart"
    curl -s -b "$WORK/j2" -X DELETE "$base/web/conversations/$conv" | grep -q '"ok":false'         && ok "another client cannot delete it" || bad "foreign delete"
    curl -s -b "$WORK/j1" -X DELETE "$base/web/conversations/$conv" | grep -q '"ok":true'         && [ "$(curl -s -b "$WORK/j1" "$base/web/conversations")" = "[]" ]         && ok "its owner deletes it" || bad "owner delete"
    # A first contact whose chat turn fails still gets its cookie, and with
    # it the conversation the turn made.
    code=$(curl -s -o /dev/null -w '%{http_code}' -c "$WORK/j3" -X POST "$base/web/chat" \
        -H 'Content-Type: application/json' -d '{"conversation_id":null,"content":"hello"}')
    n3=$(curl -s -b "$WORK/j3" "$base/web/conversations" | python3 -c 'import json,sys;print(len(json.load(sys.stdin)))')
    [ "$code" = 500 ] && grep -q nl_client "$WORK/j3" && [ "$n3" = 1 ] \
        && ok "a first contact's failed turn sets its cookie and keeps its conversation" || bad "first-contact cookie ($code, $n3)"
fi

echo "[4/4] token auth"
kill "$SRVPID" 2>/dev/null; wait "$SRVPID" 2>/dev/null
cat > "$NURLLAMA_HOME/config.json" <<EOF
{ "model": "$MODEL", "host": "127.0.0.1", "port": $PORT, "auth": "token", "token": "sekret", "models_dir": "$WORK/models" }
EOF
"$NL" start -y > "$WORK/srv2.log" 2>&1 &
SRVPID=$!
sleep 3
[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Accept: text/html' "$base/")" = 200 ] && ok "login page served without a token" || bad "login page"
[ "$(curl -s -o /dev/null -w '%{http_code}' "$base/web/session")" = 401 ] && ok "no token → 401" || bad "no token"
[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Authorization: Bearer sekret' "$base/web/session")" = 200 ] && ok "correct token → 200" || bad "token 200"
# Every data route asks for the token — ollama's /api/* and OpenAI's /v1/*
# as well as /web/* (the generating ones refuse before any model loads).
for r in "GET /api/tags" "POST /api/show" "POST /api/generate" "POST /api/chat" \
         "GET /v1/models" "GET /v1/models/x" "POST /v1/chat/completions" "POST /v1/completions"; do
    set -- $r
    code=$(curl -s -o /dev/null -w '%{http_code}' -X "$1" "$base$2" -d '{"model":"x","prompt":"x","messages":[]}')
    [ "$code" = 401 ] && ok "no token → 401 on $1 $2" || bad "no token on $1 $2 ($code)"
    code=$(curl -s -o /dev/null -w '%{http_code}' -X "$1" "$base$2" -H 'Authorization: Bearer wrong' -d '{"model":"x","prompt":"x","messages":[]}')
    [ "$code" = 401 ] && ok "wrong token → 401 on $1 $2" || bad "wrong token on $1 $2 ($code)"
done
[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Authorization: Bearer sekret' "$base/api/tags")" = 200 ] && ok "correct token → 200 on /api/tags" || bad "token /api/tags"
curl -s -H 'Authorization: Bearer sekret' "$base/v1/models" | grep -q '"object":"list"' && ok "correct token → the /v1/models list" || bad "token /v1/models"
curl -s "$base/v1/models" | grep -q '"code":"invalid_api_key"' && ok "a /v1 refusal is in OpenAI's error shape" || bad "/v1 401 shape"

# model-gated: a real chat turn persists and scopes
if [ -n "${NURLLAMA_LLADA_GGUF:-}" ] && [ -f "$NURLLAMA_LLADA_GGUF" ]; then
    kill "$SRVPID" 2>/dev/null; wait "$SRVPID" 2>/dev/null
    cat > "$NURLLAMA_HOME/config.json" <<EOF
{ "model": "$NURLLAMA_LLADA_GGUF", "host": "127.0.0.1", "port": $PORT, "auth": "open", "token": "", "models_dir": "$WORK/models" }
EOF
    "$NL" start -y > "$WORK/srv3.log" 2>&1 &
    SRVPID=$!
    sleep 3
    reply=$(curl -s -c "$WORK/jc" -b "$WORK/jc" -X POST "$base/web/chat" \
        -H 'Content-Type: application/json' \
        -d '{"conversation_id":null,"content":"What is the capital of France? One word."}' \
        --max-time 240 | python3 -c 'import json,sys;print(json.load(sys.stdin)["reply"])')
    printf '%s' "$reply" | grep -qi 'paris' && ok "web chat generates a real reply ($reply)" || bad "web chat reply ($reply)"
    n=$(curl -s -b "$WORK/jc" "$base/web/conversations" | python3 -c 'import json,sys;print(len(json.load(sys.stdin)))')
    [ "$n" = 1 ] && ok "the conversation is listed for its client" || bad "conversation listing"
    other=$(curl -s "$base/web/conversations")
    [ "$other" = "[]" ] && ok "a different client sees no conversations (scoping)" || bad "scoping ($other)"
else
    echo "  SKIP web-chat generation (set NURLLAMA_LLADA_GGUF=/path/to/llada2.gguf)"
fi

echo "== nurllama start tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
