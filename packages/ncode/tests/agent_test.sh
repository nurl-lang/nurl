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
#  the setup wizard (--wizard, on a pseudo-terminal); and a server
#  that is not there.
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

echo "[1/8] build ncode, the mock server and the MCP server"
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

echo "[2/8] streamed replies"
start_mock
run_ncode stream --yes
check_run stream
# input piped beside -p goes with it: `git diff | ncode -p "review this"`
start_mock
mkdir -p "$WORK/piped"
(cd "$WORK/piped" && echo "PIPED-CONTEXT" | NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --no-mcp -p "make out/a.txt" >"$WORK/piped.out" 2>&1)
grep -q '"role":"user","content":"make out/a.txt\\n\\nPIPED-CONTEXT"' "$WORK/requests.log" || fail "piped: the model did not get both the prompt and stdin: $(head -c 600 "$WORK/requests.log" | grep -o '"role":"user"[^}]*')"

echo "[3/8] the server fails the first request (503): it is sent again"
start_mock --flaky
run_ncode flaky --yes
[ "$(head -1 "$WORK/requests.log")" = 503 ] || fail "flaky: the first request was not refused"
sed -i '1d' "$WORK/requests.log"
check_run flaky

echo "[4/8] whole JSON replies"
start_mock --plain
run_ncode plain --yes
check_run plain

echo "[5/8] no terminal, no --yes: writes and commands are refused"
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

echo "[6/8] a tool of an MCP server"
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
# the same file named with --mcp-config is the user's choice
start_mock --mcp
(cd "$WORK/mcp" && NO_COLOR=1 "$WORK/ncode" --base-url "http://127.0.0.1:$PORT/v1" -m mock --mcp-config .mcp.json -p "ping the echo server" </dev/null >"$WORK/mcp.out" 2>&1)
echo $? >"$WORK/mcp.rc"
[ "$(cat "$WORK/mcp.rc")" = 0 ] || fail "mcp: exit $(cat "$WORK/mcp.rc")"
[ -e "$WORK/mcp/started" ] || fail "mcp: the server named with --mcp-config did not start"
grep -qF "● mcp__echo__echo(" "$WORK/mcp.out" || fail "mcp: transcript lacks the MCP call: $(cat "$WORK/mcp.out")"
grep -q '"tool_call_id":"m1","content":"echo: ping"' "$WORK/requests.log" || fail "mcp: the MCP tool's result did not reach the model: $(grep -o '"tool_call_id":"m1","content":"[^"]*"' "$WORK/requests.log")"

echo "[7/8] the setup wizard (on a pseudo-terminal)"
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
else
    echo "  SKIP: no script(1) for a pseudo-terminal"
fi

echo "[8/8] a server that is not there"
kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; SRV=""
run_ncode gone
[ "$(cat "$WORK/gone.rc")" = 1 ] || fail "gone: exit $(cat "$WORK/gone.rc"), want 1"
grep -q "error: transport error: cannot connect" "$WORK/gone.out" || fail "gone: no connect error in: $(cat "$WORK/gone.out")"

if [ "$FAILS" = 0 ]; then echo "PASS"; exit 0; fi
echo "$FAILS failure(s)"; exit 1
