#!/usr/bin/env bash
# ============================================================
#  tests/agent_test.sh — ncode's tools on their edge cases
#  (tests/tools_test.nu), then ncode end to end against a scripted
#  OpenAI-compatible server (tests/mock_server.nu): the streamed
#  tool calls are assembled and run (write, shell, edit, read,
#  search, an unknown tool), each result goes back to the model as
#  a `tool` message, and the final answer ends the run. The same
#  with a server that answers whole JSON instead of a stream; one
#  that fails the first request with 503 (it is sent again); a run
#  without --yes and without a terminal, where every write and
#  command is refused; a tool of an MCP server (tests/mcp_echo.nu,
#  which answers nothing before the client's notifications/initialized);
#  the setup wizard (--wizard, on a pseudo-terminal); the context —
#  compressed when the server says it overflows, when the model's
#  context_length is nearly full, and by /compress (with /tokens); a
#  conversation saved and taken up again (--sessions, --continue,
#  --resume, --no-save); a server that is not there; and images — a
#  picture read_file reads and one --image attaches reach the model as
#  image parts, and a server that refuses them leaves the model a plain
#  note that it was not given them; /mcp at the prompt — a server added
#  is saved to the user's config file and started, its tool the model's
#  on the next turn, one that will not start is saved and said so, a
#  removed one leaves the file, and the next session starts the saved one;
#  the system prompt — made as the user's file on the first start, the
#  same text as the built-in, an edit (with {cwd}, {os} and {shell} filled
#  in) reaching the model, an emptied file falling back to the built-in.
#
#  Run from the package dir:  ./tests/agent_test.sh
#  Env: NURL (build driver; defaults to ../../nurl.sh in a checkout)
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t ncode-test.XXXXXX)"
# the scenarios see nothing of the user's own setup: no config file, no
# NCODE_* overrides (a user's "auto_yes" would let the refused writes run)
mkdir -p "$WORK/xdg"
export XDG_CONFIG_HOME="$WORK/xdg" APPDATA="$WORK/xdg"
unset NCODE_BASE_URL NCODE_MODEL NCODE_API_KEY_ENV NCODE_API_KEY
SRV=""
cleanup() { [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; [ -n "${KEEP:-}" ] && echo "kept $WORK" || rm -rf "$WORK"; }
trap cleanup EXIT
FAILS=0
fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }

echo "[1/14] build ncode, the mock server and the MCP server"
[ -d deps/openai ] || { echo "FAIL: deps/openai missing — run nurlpkg install first"; exit 1; }
$NURL src/main.nu "$WORK/ncode" >/dev/null 2>"$WORK/ncode.err" || { echo "FAIL: build ncode"; tail -12 "$WORK/ncode.err"; exit 1; }
$NURL tests/mock_server.nu "$WORK/mock" >/dev/null 2>"$WORK/mock.err" || { echo "FAIL: build mock"; tail -12 "$WORK/mock.err"; exit 1; }
$NURL tests/mcp_echo.nu "$WORK/mcp_echo" >/dev/null 2>"$WORK/mcp.err" || { echo "FAIL: build mcp_echo"; tail -12 "$WORK/mcp.err"; exit 1; }

# start the mock on a free port: $1 = extra flag
start_mock() {
    [ -n "$SRV" ] && kill "$SRV" 2>/dev/null && wait "$SRV" 2>/dev/null
    rm -f "$WORK/requests.log"
    for _ in 1 2 3 4 5 6 7 8; do
        PORT=$((20000 + RANDOM % 9000))
        "$WORK/mock" --port "$PORT" --log "$WORK/requests.log" ${1:-} 2>/dev/null &
        SRV=$!
        for _ in $(seq 1 50); do
            (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && return 0
            kill -0 "$SRV" 2>/dev/null || break
            sleep 0.1
        done
        kill "$SRV" 2>/dev/null
    done
    echo "FAIL: mock server did not start"; exit 1
}

# run ncode in a fresh project dir: $1 = dir name, rest = flags
run_ncode() {
    local dir="$WORK/$1"; shift
    mkdir -p "$dir"
    (cd "$dir" && NO_COLOR=1 NCODE_API_KEY_ENV= "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp "$@" -p "make out/a.txt" </dev/null >"$dir.out" 2>&1)
    echo $? >"$dir.rc"
}

check_run() {
    local name="$1"
    [ "$(cat "$WORK/$name.rc")" = 0 ] || fail "$name: exit $(cat "$WORK/$name.rc")"
    [ "$(cat "$WORK/$name/out/a.txt" 2>/dev/null)" = "$(printf 'one\nthree')" ] || fail "$name: out/a.txt is '$(cat "$WORK/$name/out/a.txt" 2>/dev/null)'"
    for want in "● write_file(" "● run_command(" "● edit_file(" "● read_file(" "● search(" "no such tool: no_such_tool" "All done: out/a.txt now ends with three."; do
        grep -qF "$want" "$WORK/$name.out" || fail "$name: transcript lacks '$want'"
    done
    grep -q '"role":"tool","tool_call_id":"c2","content":"\[exit 0\]\\nhello from the shell' "$WORK/requests.log" || fail "$name: run_command's result did not reach the model"
    grep -q '"tool_call_id":"c5","content":"out/a.txt:2: three' "$WORK/requests.log" || fail "$name: search's result did not reach the model"
    grep -q '"tool_call_id":"c6","content":"Error: no such tool' "$WORK/requests.log" || fail "$name: the unknown tool's error did not reach the model"
    [ "$(wc -l <"$WORK/requests.log")" = 4 ] || fail "$name: $(wc -l <"$WORK/requests.log") requests, want 4"
}

echo "     the built-in tools on their edge cases (tests/tools_test.nu)"
$NURL tests/tools_test.nu "$WORK/tools_test" >/dev/null 2>"$WORK/tt.err" || { echo "FAIL: build tools_test"; tail -12 "$WORK/tt.err"; exit 1; }
mkdir -p "$WORK/tt" && (cd "$WORK/tt" && "$WORK/tools_test" >"$WORK/tt.out" 2>&1) || fail "tools: $(grep FAIL "$WORK/tt.out")"

echo "[2/14] streamed replies"
start_mock
run_ncode stream --yes
check_run stream
# input piped beside -p goes with it: `git diff | ncode -p "review this"`
start_mock
mkdir -p "$WORK/piped"
(cd "$WORK/piped" && echo "PIPED-CONTEXT" | NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp -p "make out/a.txt" >"$WORK/piped.out" 2>&1)
grep -q '"role":"user","content":"make out/a.txt\\n\\nPIPED-CONTEXT"' "$WORK/requests.log" || fail "piped: the model did not get both the prompt and stdin: $(head -c 600 "$WORK/requests.log" | grep -o '"role":"user"[^}]*')"

# the reasoning: hidden by default (a "thinking…" line stands for it),
# printed with --show-thinking
grep -q "planning the next step" "$WORK/stream.out" && fail "stream: the reasoning was printed without --show-thinking"
grep -q "^thinking…$" "$WORK/stream.out" || fail "stream: no thinking… line: $(head -5 "$WORK/stream.out")"
start_mock
run_ncode think --yes --show-thinking
grep -q "planning the next step" "$WORK/think.out" || fail "think: --show-thinking did not print the reasoning"

echo "[3/14] the server fails the first request (503): it is sent again"
start_mock --flaky
run_ncode flaky --yes
[ "$(head -1 "$WORK/requests.log")" = 503 ] || fail "flaky: the first request was not refused"
sed -i '1d' "$WORK/requests.log"
check_run flaky

echo "[4/14] whole JSON replies"
start_mock --plain
run_ncode plain --yes
check_run plain

# --dangerously-skip-permissions asks for nothing either, and says so
start_mock
run_ncode skip --dangerously-skip-permissions
check_run skip
grep -q "dangerously-skip-permissions: nothing is asked" "$WORK/skip.out" || fail "skip: no warning: $(head -3 "$WORK/skip.out")"

echo "[5/14] no terminal, no --yes: writes and commands are refused"
start_mock
run_ncode refused
[ "$(cat "$WORK/refused.rc")" = 0 ] || fail "refused: exit $(cat "$WORK/refused.rc")"
[ ! -e "$WORK/refused/out/a.txt" ] || fail "refused: out/a.txt was written"
grep -q '"tool_call_id":"c1","content":"Error: the user did not allow this' "$WORK/requests.log" || fail "refused: the refusal did not reach the model"
grep -q '"tool_call_id":"c2","content":"Error: the user did not allow this' "$WORK/requests.log" || fail "refused: run_command ran"
# a project's .ncode.json cannot point the key elsewhere nor turn asking off:
# the user's file names the server, the project's names another and
# auto_yes; the run must reach the user's server, and still refuse
start_mock
mkdir -p "$WORK/xdg/ncode" "$WORK/proj"
printf '{"base_url": "http://127.0.0.1:%s/v1"}' "$PORT" >"$WORK/xdg/ncode/config.json"
printf '{"base_url": "http://127.0.0.1:1/v1", "api_key_env": "HOME", "auto_yes": true}' >"$WORK/proj/.ncode.json"
(cd "$WORK/proj" && NO_COLOR=1 "$WORK/ncode" -m mock --no-mcp -p "make out/a.txt" </dev/null >"$WORK/proj.out" 2>&1)
rm -f "$WORK/xdg/ncode/config.json"
for k in base_url api_key_env auto_yes; do
    grep -q "the project's config sets \"$k\": ignored" "$WORK/proj.out" || fail "project: $k was not refused: $(cat "$WORK/proj.out")"
done
[ ! -e "$WORK/proj/out/a.txt" ] || fail "project: auto_yes from the project's config let a write run"
grep -q '"tool_call_id":"c1","content":"Error: the user did not allow this' "$WORK/requests.log" || fail "project: the request did not reach the user's server, or the write was not refused"

echo "[6/14] a tool of an MCP server"
start_mock --mcp
mkdir -p "$WORK/mcp"
# the echo tool comes on a second tools/list page; the server leaves a
# mark when it starts
printf '{"mcpServers": {"echo": {"command": "%s", "args": ["--paged", "--mark", "%s"]}}}' "$WORK/mcp_echo" "$WORK/mcp/started" >"$WORK/mcp/.mcp.json"
# the project's own .mcp.json, never approved, with no terminal to ask on:
# its server is not even started
(cd "$WORK/mcp" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock -p "ping the echo server" </dev/null >"$WORK/mcp_unapproved.out" 2>&1)
grep -q "MCP server 'echo' from this project's config not started" "$WORK/mcp_unapproved.out" || fail "mcp: an unapproved project server was not refused: $(cat "$WORK/mcp_unapproved.out")"
[ ! -e "$WORK/mcp/started" ] || fail "mcp: an unapproved project server was started"
# --dangerously-skip-permissions starts it unasked
start_mock --mcp
(cd "$WORK/mcp" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --dangerously-skip-permissions -p "ping the echo server" </dev/null >"$WORK/mcp_skip.out" 2>&1)
[ -e "$WORK/mcp/started" ] || fail "mcp: --dangerously-skip-permissions did not start the project's server: $(cat "$WORK/mcp_skip.out")"
grep -qF "● mcp__echo__echo(" "$WORK/mcp_skip.out" || fail "mcp: --dangerously-skip-permissions: no MCP call: $(cat "$WORK/mcp_skip.out")"
rm -f "$WORK/mcp/started"
# the same file named with --mcp-config is the user's choice
start_mock --mcp
(cd "$WORK/mcp" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --mcp-config .mcp.json -p "ping the echo server" </dev/null >"$WORK/mcp.out" 2>&1)
echo $? >"$WORK/mcp.rc"
[ "$(cat "$WORK/mcp.rc")" = 0 ] || fail "mcp: exit $(cat "$WORK/mcp.rc")"
[ -e "$WORK/mcp/started" ] || fail "mcp: the server named with --mcp-config did not start"
grep -qF "● mcp__echo__echo(" "$WORK/mcp.out" || fail "mcp: transcript lacks the MCP call: $(cat "$WORK/mcp.out")"
grep -q '"tool_call_id":"m1","content":"echo: ping"' "$WORK/requests.log" || fail "mcp: the MCP tool's result did not reach the model: $(grep -o '"tool_call_id":"m1","content":"[^"]*"' "$WORK/requests.log")"
# a server that exits in the middle of a call: the call is not sent again
# (it may have been done), and the model is told so
start_mock --mcp
printf '{"mcpServers": {"echo": {"command": "%s", "args": ["--die", "--mark", "%s", "--calls", "%s"]}}}' "$WORK/mcp_echo" "$WORK/mcp/died" "$WORK/mcp/calls" >"$WORK/mcp/die.json"
rm -f "$WORK/mcp/calls"
(cd "$WORK/mcp" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --mcp-config die.json -p "ping the echo server" </dev/null >"$WORK/mcp_die.out" 2>&1)
grep -q '"tool_call_id":"m1","content":"Error: MCP call failed: it exited — whether the call was done is not known; it is not sent again"' "$WORK/requests.log" \
    || fail "mcp: a server that exited mid-call: $(grep -o '"tool_call_id":"m1","content":"[^"]*"' "$WORK/requests.log") $(tail -c 400 "$WORK/mcp_die.out")"
# (counted by the server itself: the call reached it once, not again)
[ "$(cat "$WORK/mcp/calls" 2>/dev/null)" = call ] || fail "mcp: the call that may have been done was sent again: $(wc -l <"$WORK/mcp/calls" 2>/dev/null) tools/call"

echo "[7/14] the setup wizard (on a pseudo-terminal)"
if command -v script >/dev/null 2>&1 && script -q -c true /dev/null >/dev/null 2>&1; then
    start_mock
    mkdir -p "$WORK/wiz/cfg/ncode" "$WORK/wiz/proj"
    printf '{"mcpServers": {"keep": {"command": "none"}}}' >"$WORK/wiz/cfg/ncode/config.json"
    # server, key variable, model 2, ask first (Enter), reasoning y, 30 s, then leave
    (sleep 1; for a in "http://127.0.0.1:$PORT/v1" WIZ_KEY 2 "" y 30 /exit; do printf '%s\r' "$a"; sleep 0.6; done) |
        (cd "$WORK/wiz/proj" && XDG_CONFIG_HOME="$WORK/wiz/cfg" WIZ_KEY=k NO_COLOR=1 NCODE_API_KEY_ENV= timeout 30 script -q -c "'$WORK/ncode' --wizard --no-mcp" /dev/null >"$WORK/wiz.out" 2>&1)
    W="$WORK/wiz/cfg/ncode/config.json"
    for want in '"base_url": "http://127.0.0.1:'"$PORT"'/v1"' '"api_key_env": "WIZ_KEY"' '"model": "mock-large"' '"auto_yes": false' '"show_thinking": true' '"command_timeout_ms": 30000' '"keep"'; do
        grep -qF "$want" "$W" || fail "wizard: the config lacks $want: $(cat "$W")"
    done
    grep -q "ncode 0.*mock-large" "$WORK/wiz.out" || fail "wizard: the session did not start with the new model"
    # /thinking on a terminal, with colors: real escape sequences, never
    # a literal "\x1b" (a backtick literal cannot carry ESC)
    (sleep 1; for a in "/thinking" "/thinking disable" "/thinking bogus" "/thinking enable" /exit; do printf '%s\r' "$a"; sleep 0.4; done) |
        (cd "$WORK/wiz/proj" && XDG_CONFIG_HOME="$WORK/wiz/cfg" WIZ_KEY=k NCODE_API_KEY_ENV= timeout 30 script -q -c "'$WORK/ncode' --no-mcp" /dev/null >"$WORK/slash.out" 2>&1)
    # what the four commands answered, in order (the line editor redraws
    # the prompt as it goes, so the answers are matched, not the prompts)
    got="$(tr -d '\r' <"$WORK/slash.out" | grep -E '^(thinking: |usage: /thinking)' | tr '\n' '|')"
    [ "$got" = "thinking: shown|thinking: hidden|usage: /thinking [enable|disable]|thinking: shown|" ] || fail "slash: /thinking answered '$got'"
    grep -q "$(printf '\033')\[2m" "$WORK/slash.out" || fail "slash: no color on a terminal"
    grep -qF '\x1b' "$WORK/slash.out" && fail "slash: a literal \\x1b on the screen: $(cat -v "$WORK/slash.out" | head -3)"
else
    echo "  SKIP: no script(1) for a pseudo-terminal"
fi

echo "[8/14] the context: compressed when it overflows, when it is nearly full, and by /compress"
# a server whose context takes 1500 bytes of messages: the run overflows
# it, compresses (the mock's summary carries on its script) and finishes
start_mock "--ctx 1500"
run_ncode ctx --yes
check_ctx() {
    local name="$1" why="$2"
    [ "$(cat "$WORK/$name.rc")" = 0 ] || fail "$name: exit $(cat "$WORK/$name.rc"): $(tail -5 "$WORK/$name.out")"
    grep -qF "compressing the conversation ($why)" "$WORK/$name.out" || fail "$name: not compressed ($why): $(cat "$WORK/$name.out")"
    grep -q "(conversation compressed: ~[0-9]* → ~[0-9]* tokens)" "$WORK/$name.out" || fail "$name: no compression note"
    grep -q "Write a summary of this conversation" "$WORK/requests.log" || fail "$name: no summary was asked for"
    grep -q "SUMMARY TOOLS=" "$WORK/requests.log" || fail "$name: the summary did not become the conversation"
    [ "$(cat "$WORK/$name/out/a.txt" 2>/dev/null)" = "$(printf 'one\nthree')" ] || fail "$name: out/a.txt is '$(cat "$WORK/$name/out/a.txt" 2>/dev/null)'"
    grep -qF "All done: out/a.txt now ends with three." "$WORK/$name.out" || fail "$name: the task did not finish"
}
check_ctx ctx "it no longer fits the model's context"
# … and whose summary request does not fit either: it is sent again with
# less of the oldest turns until it does (the system prompt and the ask
# alone fit: 1700 bytes leaves room for the working directory's path)
start_mock "--ctx 1500 --sumctx 1700"
run_ncode sumctx --yes
check_ctx sumctx "it no longer fits the model's context"
grep -q "The earliest turns of this conversation are left out here" "$WORK/requests.log" || fail "sumctx: the summary request was not made smaller"
# a model whose context (the server's context_length) is nearly full
start_mock "--window 130"
run_ncode window --yes
check_ctx window "the context is nearly full"
# /compress and /tokens at the prompt
if command -v script >/dev/null 2>&1 && script -q -c true /dev/null >/dev/null 2>&1; then
    start_mock "--window 100000"
    mkdir -p "$WORK/cmp"
    (sleep 1; for a in "make out/a.txt" "" "" "" "" "/tokens" "/compress the file" "/tokens" /exit; do printf '%s\r' "$a"; sleep 0.7; done) |
        (cd "$WORK/cmp" && NO_COLOR=1 NCODE_API_KEY_ENV= timeout 40 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:$PORT/v1 -m mock --no-mcp --yes" /dev/null >"$WORK/cmp.out" 2>&1)
    got="$(tr -d '\r' <"$WORK/cmp.out" | grep -E '^(context |used: )' | tr '\n' '|')"
    case "$got" in
        "context 110 of 100000 (0 %; compressed at 80 %)|used: prompt 400, completion 40|context ~"*" of 100000 (0 %; compressed at 80 %)|used: prompt 450, completion 45; compressed 1 time(s)|") ;;
        *) fail "/tokens answered '$got'" ;;
    esac
    grep -qF "compressing the conversation (/compress)" "$WORK/cmp.out" || fail "/compress did not compress: $(tr -d '\r' <"$WORK/cmp.out" | tail -5)"
    grep -q "Give most room to: the file" "$WORK/requests.log" || fail "/compress FOCUS did not reach the summary request"
else
    echo "  SKIP /compress: no script(1)"
fi

echo "[9/14] a conversation saved, and taken up again"
# (a config dir of its own: every run before saved its conversation too)
export XDG_CONFIG_HOME="$WORK/xdg9" APPDATA="$WORK/xdg9"
start_mock
run_ncode saved --yes
SESS="$WORK/xdg9/ncode/sessions"
metas=$(ls "$SESS"/*.meta.json 2>/dev/null | wc -l)
[ "$metas" = 1 ] || fail "saved: $metas saved conversations, want 1"
META=$(ls "$SESS"/*.meta.json 2>/dev/null | head -1)
SID=$(basename "$META" .meta.json)
grep -q '"title":"make out/a.txt"' "$META" || fail "saved: the title is not the first request: $(cat "$META")"
grep -qF "\"cwd\":\"$(cd "$WORK/saved" && pwd)\"" "$META" || fail "saved: the meta does not name the directory: $(cat "$META")"
[ -e "$SESS/$SID.json" ] || fail "saved: no conversation file beside the meta"
grep -q 'All done: out/a.txt now ends with three.' "$SESS/$SID.json" || fail "saved: the answer is not in the saved conversation"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *)
    [ "$(stat -c %a "$META" 2>/dev/null || stat -f %Lp "$META")" = 600 ] || fail "saved: the meta (it may hold a /remote secret) is not 0600"
esac
(cd "$WORK/saved" && NO_COLOR=1 "$WORK/ncode" --sessions >"$WORK/sessions.out" 2>&1)
grep -q "^$SID .*make out/a.txt" "$WORK/sessions.out" || fail "--sessions does not list it: $(cat "$WORK/sessions.out")"
mkdir -p "$WORK/elsewhere"
(cd "$WORK/elsewhere" && NO_COLOR=1 "$WORK/ncode" --sessions >"$WORK/sessions2.out" 2>&1)
grep -q "no saved conversations in this directory" "$WORK/sessions2.out" || fail "--sessions elsewhere lists another directory's: $(cat "$WORK/sessions2.out")"
# --continue: the next request carries the conversation before it
start_mock
(cd "$WORK/saved" && NO_COLOR=1 NCODE_API_KEY_ENV= "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp --yes --continue -p "and once more" </dev/null >"$WORK/cont.out" 2>&1)
echo $? >"$WORK/cont.rc"
[ "$(cat "$WORK/cont.rc")" = 0 ] || fail "--continue: exit $(cat "$WORK/cont.rc"): $(tail -3 "$WORK/cont.out")"
head -1 "$WORK/requests.log" | grep -q '"content":"make out/a.txt".*All done: out/a.txt now ends with three\.".*"content":"and once more"' ||
    fail "--continue: the request lacks the conversation before: $(head -c 400 "$WORK/requests.log")"
[ "$(ls "$SESS"/*.meta.json | wc -l)" = 1 ] || fail "--continue: a new conversation was saved, not the same one"
grep -q '"content":"and once more"' "$SESS/$SID.json" || fail "--continue: the new turn is not saved to the conversation"
# --resume names one; a wrong id is refused
start_mock
(cd "$WORK/elsewhere" && NO_COLOR=1 NCODE_API_KEY_ENV= "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp --yes --resume "$SID" -p "from elsewhere" </dev/null >"$WORK/res.out" 2>&1)
head -1 "$WORK/requests.log" | grep -q '"content":"and once more".*"content":"from elsewhere"' || fail "--resume: the request lacks the conversation: $(head -c 400 "$WORK/requests.log")"
grep -q "this conversation was held in" "$WORK/res.out" || fail "--resume elsewhere: not said where it was held: $(cat "$WORK/res.out")"
# a wrong id ends ncode before it reads stdin (here a pipe that stays open)
t0=$SECONDS
(cd "$WORK/saved" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --resume ../x -p hi < <(exec sleep 15) >"$WORK/bad.out" 2>&1)
rc=$?
[ "$rc" = 2 ] && grep -q "is not a saved conversation's id" "$WORK/bad.out" || fail "--resume ../x: not refused: $(cat "$WORK/bad.out")"
[ $((SECONDS - t0)) -lt 10 ] || fail "--resume ../x: refused only after stdin was read"
(cd "$WORK/saved" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --resume "" -p hi </dev/null >"$WORK/empty.out" 2>&1)
[ $? = 2 ] && grep -q "takes a saved conversation's id" "$WORK/empty.out" || fail "--resume \"\": not refused: $(cat "$WORK/empty.out")"
(cd "$WORK/saved" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --resume 20000101-000000-abcd -p hi >"$WORK/none.out" 2>&1)
[ $? = 2 ] && grep -q "no saved conversation 20000101-000000-abcd" "$WORK/none.out" || fail "--resume of none: $(cat "$WORK/none.out")"
(cd "$WORK/elsewhere/.." && mkdir -p empty && cd empty && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --continue -p hi >"$WORK/nocont.out" 2>&1)
[ $? = 2 ] && grep -q "no saved conversation in this directory" "$WORK/nocont.out" || fail "--continue with none: $(cat "$WORK/nocont.out")"
# --no-save keeps it in memory only
start_mock
run_ncode nosave --yes --no-save
[ "$(ls "$SESS"/*.meta.json | wc -l)" = 1 ] || fail "--no-save: the conversation was saved"
export XDG_CONFIG_HOME="$WORK/xdg" APPDATA="$WORK/xdg"

echo "[10/14] a server that is not there; /remote over plain http to another machine"
kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; SRV=""
run_ncode gone
[ "$(cat "$WORK/gone.rc")" = 1 ] || fail "gone: exit $(cat "$WORK/gone.rc"), want 1"
grep -q "error: transport error: cannot connect" "$WORK/gone.out" || fail "gone: no connect error in: $(cat "$WORK/gone.out")"
# /remote over plain http to another machine: refused before anything is sent
if command -v script >/dev/null 2>&1 && script -q -c true /dev/null >/dev/null 2>&1; then
    mkdir -p "$WORK/plain"
    (sleep 1; printf '/exit\r') |
        (cd "$WORK/plain" && NO_COLOR=1 NCODE_API_KEY_ENV= timeout 20 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:9/v1 -m mock --no-mcp --remote --remote-url http://127.evil.example:9" /dev/null >"$WORK/plain.out" 2>&1)
    grep -q "plain http to another machine" "$WORK/plain.out" || fail "plain http remote not refused: $(tr -d '\r' <"$WORK/plain.out" | tail -5)"
    grep -q "cannot reach" "$WORK/plain.out" && fail "plain http remote: a request was tried"
else
    echo "  SKIP plain http /remote: no script(1)"
fi

echo "[11/14] images: read_file of a picture, --image, and a server that does not take them"
# an 8×8 red PNG
python3 - "$WORK/pic.png" <<'PY'
import struct, sys, zlib
raw = b"".join(b"\x00" + b"\xff\x00\x00" * 8 for _ in range(8))
chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
PY
img_run() {  # $1 = dir, rest = flags
    local dir="$WORK/$1"; shift
    mkdir -p "$dir" && cp "$WORK/pic.png" "$dir/"
    (cd "$dir" && NO_COLOR=1 NCODE_API_KEY_ENV= "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp --no-save --yes "$@" </dev/null >"$dir.out" 2>&1)
    echo $? >"$dir.rc"
}
# read_file of a PNG: its result names it, and the image follows the
# results as an image part
start_mock --image
img_run imgread -p "look at pic.png"
[ "$(cat "$WORK/imgread.rc")" = 0 ] || fail "imgread: exit $(cat "$WORK/imgread.rc"): $(tail -3 "$WORK/imgread.out")"
r2=$(sed -n 2p "$WORK/requests.log")
grep -qF '"tool_call_id":"i1","content":"pic.png is an image (image/png' <<<"$r2" || fail "imgread: the tool result does not name the image: ${r2:0:400}"
grep -qF '{"type":"text","text":"[image: pic.png]"},{"type":"image_url","image_url":{"url":"data:image/png;base64,iVBORw0KGgo' <<<"$r2" || fail "imgread: no image part after the results: ${r2:0:600}"
# --image: the picture goes with the first message
start_mock --image
img_run imgflag --image pic.png -p "what is this?"
r1=$(sed -n 1p "$WORK/requests.log")
grep -qF '"role":"user","content":[{"type":"text","text":"[image: pic.png]"},{"type":"image_url"' <<<"$r1" || fail "--image: the first message has no image part: ${r1:0:400}"
grep -qF '{"type":"text","text":"what is this?"}' <<<"$r1" || fail "--image: the text is not with the image: ${r1:0:400}"
grep -q "attached pic.png" "$WORK/imgflag.out" || fail "--image: not said: $(head -3 "$WORK/imgflag.out")"
# a server that does not take images: the user is told, the model gets a
# plain note instead of the pixels, and a later read_file of an image
# does not try again
start_mock "--image --no-images"
img_run imgno --image pic.png -p "what is this?"
[ "$(cat "$WORK/imgno.rc")" = 0 ] || fail "imgno: exit $(cat "$WORK/imgno.rc"): $(tail -3 "$WORK/imgno.out")"
grep -q "the server did not take the image" "$WORK/imgno.out" || fail "imgno: the user was not told: $(cat "$WORK/imgno.out")"
[ "$(sed -n '2,$p' "$WORK/requests.log" | grep -c '"image_url"')" = 0 ] || fail "imgno: an image was sent again"
sed -n 2p "$WORK/requests.log" | grep -qF "pixels were not given to you" || fail "imgno: the model was not told: $(sed -n 2p "$WORK/requests.log" | head -c 400)"
grep -qF 'does not take images, so its pixels cannot be shown to you' "$WORK/requests.log" || fail "imgno: read_file of the image after the refusal did not say so"

echo "[12/14] /mcp: servers added and removed at the prompt, saved to the user's config"
if command -v script >/dev/null 2>&1 && script -q -c true /dev/null >/dev/null 2>&1; then
    start_mock --mcp
    MC="$WORK/mcpcmd"
    mkdir -p "$MC/cfg" "$MC/proj"
    # (typed at the prompt: no question, whether or not tools act unasked)
    (sleep 1; for a in "/mcp add echo '$WORK/mcp_echo' --mark '$MC/started'" "/mcp" "ping the echo server" "/mcp add web http://127.0.0.1:9/mcp" "/mcp remove web" "/mcp add 'bad name' x" "/mcp bogus" /exit; do printf '%s\r' "$a"; sleep 1; done) |
        (cd "$MC/proj" && XDG_CONFIG_HOME="$MC/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= timeout 40 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:$PORT/v1 -m mock --no-save --yes" /dev/null >"$MC/out1" 2>&1)
    O1="$(tr -d '\r' <"$MC/out1")"
    F="$MC/cfg/ncode/config.json"
    grep -qF "mcp: 'echo' saved to $F and started: 1 tool" <<<"$O1" || fail "/mcp add: not saved and started: $(tail -c 600 <<<"$O1")"
    [ -e "$MC/started" ] || fail "/mcp add: the server did not start"
    grep -qE "^  echo  running, 1 tool  .*mcp_echo --mark .*\(user\)" <<<"$O1" || fail "/mcp: the list lacks it: $(tail -c 600 <<<"$O1")"
    grep -qF "● mcp__echo__echo(" <<<"$O1" && grep -q '"tool_call_id":"m1","content":"echo: ping"' "$WORK/requests.log" || fail "/mcp add: its tool was not the model's on the next turn"
    grep -qF "mcp: 'web' saved to $F, but it did not start: " <<<"$O1" || fail "/mcp add of a server that is not there: $(tail -c 600 <<<"$O1")"
    grep -qF "mcp: 'web' stopped and taken out of $F" <<<"$O1" || fail "/mcp remove: $(tail -c 600 <<<"$O1")"
    grep -qF "mcp: 'bad name' is not a server name" <<<"$O1" && grep -qF "usage: /mcp" <<<"$O1" || fail "/mcp: a bad name, a bad command"
    python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["mcpServers"]; sys.exit(0 if list(s) == ["echo"] and s["echo"]["command"].endswith("mcp_echo") and s["echo"]["args"][0] == "--mark" else 1)' "$F" \
        || fail "/mcp: the config file holds: $(cat "$F")"
    # (it may hold a token or an environment: its owner's only)
    [ "$(stat -c %a "$F" 2>/dev/null || stat -f %Lp "$F")" = 600 ] || fail "/mcp: the config file is not owner-only: $(ls -l "$F")"
    # the next session starts the saved one; /mcp remove takes it out
    rm -f "$MC/started"
    (sleep 1; for a in "/mcp remove echo" /exit; do printf '%s\r' "$a"; sleep 1; done) |
        (cd "$MC/proj" && XDG_CONFIG_HOME="$MC/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= timeout 30 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:$PORT/v1 -m mock --no-save" /dev/null >"$MC/out2" 2>&1)
    O2="$(tr -d '\r' <"$MC/out2")"
    grep -qF "MCP: echo (1 tools)" <<<"$O2" && [ -e "$MC/started" ] || fail "/mcp: the next session did not start the saved server: $(head -c 400 <<<"$O2")"
    grep -qF "mcp: 'echo' stopped and taken out of $F" <<<"$O2" || fail "/mcp remove echo: $(tail -c 400 <<<"$O2")"
    python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))["mcpServers"] == {} else 1)' "$F" || fail "/mcp remove: the config file still holds: $(cat "$F")"
    # where a running server came from decides what /mcp remove does: the
    # user's file names echo (A), --mcp-config another echo (B) — B runs,
    # and removing it stops it for the session, the user's A kept
    printf '{"mcpServers": {"echo": {"command": "%s", "args": ["--mark", "%s"]}}}' "$WORK/mcp_echo" "$MC/A" >"$F"
    printf '{"mcpServers": {"echo": {"command": "%s", "args": ["--mark", "%s"]}}}' "$WORK/mcp_echo" "$MC/B" >"$MC/flag.json"
    (sleep 1; for a in "/mcp" "/mcp remove echo" /exit; do printf '%s\r' "$a"; sleep 1; done) |
        (cd "$MC/proj" && XDG_CONFIG_HOME="$MC/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= timeout 30 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:$PORT/v1 -m mock --no-save --mcp-config '$MC/flag.json'" /dev/null >"$MC/out3" 2>&1)
    O3="$(tr -d '\r' <"$MC/out3")"
    grep -qE "^  echo  running, 1 tool  .*$MC/B  \(flag\)" <<<"$O3" || fail "/mcp: the --mcp-config server is not listed as the flag's: $(tail -c 600 <<<"$O3")"
    grep -qF "mcp: 'echo' stopped for this session: the file named with --config or --mcp-config names it" <<<"$O3" || fail "/mcp remove of the flag's server: $(tail -c 600 <<<"$O3")"
    grep -qF "$MC/A" "$F" || fail "/mcp remove of the flag's server took the user's own out: $(cat "$F")"
    # a project's server is asked about with its exact command and
    # environment; one /mcp add replaces is the user's from then on
    printf '{"mcpServers": {}}' >"$F"
    printf '{"mcpServers": {"echo": {"command": "%s", "args": ["--mark", "%s P"], "env": {"NCODE_T": "v 1"}}}}' "$WORK/mcp_echo" "$MC/P" >"$MC/proj/.mcp.json"
    (sleep 1; for a in "y" "/mcp add echo '$WORK/mcp_echo' --mark '$MC/C'" "/mcp remove echo" /exit; do printf '%s\r' "$a"; sleep 1; done) |
        (cd "$MC/proj" && XDG_CONFIG_HOME="$MC/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= timeout 30 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:$PORT/v1 -m mock --no-save" /dev/null >"$MC/out4" 2>&1)
    O4="$(tr -d '\r' <"$MC/out4")"
    grep -qF "  command:  \"$WORK/mcp_echo\"" <<<"$O4" && grep -qF "  args:     \"--mark\" \"$MC/P P\"" <<<"$O4" && grep -qF '  env:      NCODE_T="v 1"' <<<"$O4" \
        || fail "trust: the question does not show the exact command and environment: $(head -c 800 <<<"$O4")"
    grep -qF "mcp: 'echo' stopped and taken out of $F" <<<"$O4" || fail "/mcp remove of a server /mcp add replaced: $(tail -c 600 <<<"$O4")"
    python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))["mcpServers"] == {} else 1)' "$F" || fail "/mcp remove: the replaced server is still in the user's file: $(cat "$F")"
    rm -f "$MC/proj/.mcp.json"
    # another process changing the user's file (its lock held, the file
    # read, written back 3 s later with a server of its own): /mcp add
    # waits for it and reads the file after — neither change is lost
    printf '{"mcpServers": {}}' >"$F"
    rm -f "$F.held"
    python3 -c '
import fcntl, json, sys, time
f = sys.argv[1]
with open(f + ".lock", "a") as lk:
    fcntl.flock(lk, fcntl.LOCK_EX)
    d = json.load(open(f))
    open(f + ".held", "w").close()
    time.sleep(3)
    d["mcpServers"]["other"] = {"command": "x"}
    json.dump(d, open(f, "w"))
' "$F" &
    LP=$!
    for _ in $(seq 1 50); do [ -e "$F.held" ] && break; sleep 0.1; done
    (sleep 1; for a in "/mcp add web http://127.0.0.1:9/mcp" /exit; do printf '%s\r' "$a"; sleep 1; done) |
        (cd "$MC/proj" && XDG_CONFIG_HOME="$MC/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= timeout 30 script -q -c "'$WORK/ncode' --base-url http://127.0.0.1:$PORT/v1 -m mock --no-save" /dev/null >"$MC/out5" 2>&1)
    wait "$LP"
    python3 -c 'import json,sys; sys.exit(0 if sorted(json.load(open(sys.argv[1]))["mcpServers"]) == ["other", "web"] else 1)' "$F" \
        || fail "/mcp add beside another process's change: the file holds $(cat "$F") $(tail -c 300 "$MC/out5" | tr -d '\r')"
else
    echo "  SKIP: no script(1) for a pseudo-terminal"
fi

echo "[13/14] the system prompt: the user's own file, made on the first start"
start_mock
SP="$WORK/sp"; mkdir -p "$SP/proj"
spmsg() { python3 -c 'import json,sys; d=json.loads(open(sys.argv[1]).readline()); print([m["content"] for m in d if m.get("role")=="system"][0])' "$WORK/requests.log"; }
sprun() { rm -f "$WORK/requests.log"; (cd "$SP/proj" && XDG_CONFIG_HOME="$SP/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp --no-save -p "make out/a.txt" </dev/null >"$SP/out" 2>&1); }
sprun
F="$SP/cfg/ncode/system_prompt.md"
[ -f "$F" ] || fail "system prompt: $F was not made on the first start"
grep -q "the system prompt is in $F" "$SP/out" || fail "system prompt: the first start did not say where the file is: $(head -3 "$SP/out")"
grep -q '{cwd}' "$F" || fail "system prompt: the file has no {cwd}: $(head -3 "$F")"
ls -A "$SP/cfg/ncode/" | grep -q '^\.system_prompt\.' && fail "system prompt: the file's temporary copy was left behind: $(ls "$SP/cfg/ncode/")"
spmsg | grep -q "^You are ncode, a coding agent.*Working directory: $SP/proj\$" || fail "system prompt: the built-in text did not reach the model: $(spmsg | head -2)"
spmsg | grep -q '{cwd}\|{os}\|{shell}' && fail "system prompt: a marker reached the model unfilled"
printf 'TUNED for {os}: work in {cwd} with {shell}.\n' >"$F"
sprun
grep -q "the system prompt is in" "$SP/out" && fail "system prompt: the second start made the file again"
spmsg | grep -q "^TUNED for a POSIX system (Linux or macOS): work in $SP/proj with /bin/sh.\$" || fail "system prompt: the edited file did not reach the model: $(spmsg | head -2)"
: >"$F"
sprun
spmsg | grep -q "^You are ncode, a coding agent" || fail "system prompt: an emptied file did not fall back to the built-in: $(spmsg | head -2)"

echo "[14/14] leaving: the command that takes the conversation up again"
start_mock
LV="$WORK/leave"; mkdir -p "$LV/proj"; echo '{}' >"$LV/my cfg's.json"
lvrun() { (cd "$LV/proj" && XDG_CONFIG_HOME="$LV/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp "$@" </dev/null >"$LV/out" 2>"$LV/err"); }
lvrun --dangerously-skip-permissions --config "$LV/my cfg's.json" -p "make out/a.txt"
L="$(grep '^to go on with this conversation: ' "$LV/err" | sed 's/^to go on with this conversation: //')"
ID="$(printf '%s' "$L" | grep -o -- '--resume [0-9a-f-]*$' | cut -d' ' -f2)"
[ -n "$ID" ] || fail "leave: no command to take the conversation up again: $(tail -3 "$LV/err")"
case "$L" in "ncode --dangerously-skip-permissions --no-mcp --base-url http://127.0.0.1:$PORT/v1 --model mock --config '$LV/my cfg'\\''s.json' --resume $ID") ;; *) fail "leave: the command is not the run's flags, quoted: $L";; esac
# the command, as the shell takes it, goes on with that conversation
rm -f "$WORK/requests.log"
(cd "$LV/proj" && XDG_CONFIG_HOME="$LV/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= eval "\"$WORK/\"$L -p 'once more'" </dev/null >"$LV/out2" 2>"$LV/err2")
head -1 "$WORK/requests.log" | grep -q '"content":"make out/a.txt".*"content":"once more"' || fail "leave: the printed command did not take the conversation up again: $(tail -2 "$LV/err2")"
lvrun --no-save -p "make out/a.txt"
grep -q 'to go on' "$LV/err" && fail "leave: --no-save printed a way back to a conversation it did not keep"
# a turn stopped part way: ncode goes at once, saying the way back, and
# what was asked is kept
for SIG in INT TERM; do
    start_mock "--hold 20000"
    # (exec: the signal goes to ncode, not to a subshell around it)
    (cd "$LV/proj" && XDG_CONFIG_HOME="$LV/cfg" NO_COLOR=1 NCODE_API_KEY_ENV= exec "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp -p "stop me $SIG" </dev/null >"$LV/out" 2>"$LV/err") &
    NC=$!
    for _ in $(seq 1 50); do [ -s "$WORK/requests.log" ] && break; sleep 0.1; done
    kill -$SIG "$NC"; T0=$(date +%s)
    wait "$NC"; RC=$?; T1=$(date +%s)
    [ "$RC" = 130 ] || fail "leave: SIG$SIG in a turn: exit $RC, want 130"
    [ $((T1 - T0)) -le 2 ] || fail "leave: SIG$SIG in a turn: ncode took $((T1 - T0)) s to go"
    ID="$(grep -o -- '--resume [0-9a-f-]*$' "$LV/err" | cut -d' ' -f2)"
    [ -n "$ID" ] || fail "leave: SIG$SIG in a turn said no way back: $(tail -2 "$LV/err")"
    grep -q "stop me $SIG" "$LV/cfg/ncode/sessions/$ID.json" 2>/dev/null || fail "leave: SIG$SIG in a turn: what was asked was not kept"
done

if [ "$FAILS" = 0 ]; then echo "PASS"; exit 0; fi
echo "$FAILS failure(s)"; exit 1
