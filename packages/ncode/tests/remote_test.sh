#!/usr/bin/env bash
# ============================================================
#  tests/remote_test.sh — /remote: ncode's session followed and driven
#  from a browser through a nurllama server (src/remote.nu).
#
#  The model is tests/mock_server.nu (its fixed script of tool calls);
#  the relay is nurllama, built from the checkout (../nurllama) or given
#  as NCODE_TEST_NURLLAMA=/path/to/nurllama — no model needed for it. The
#  "browser" is curl with its own cookie; ncode runs on a pseudo-terminal.
#
#    1. /remote prints a link; opening it adopts the session, and ncode
#       says so; another browser does not see it; the browser has the
#       context's size from the start
#    2. a message from the browser is ncode's next turn, and acknowledged
#    3. a question is asked on both sides: answered in the browser
#       (allowed, then refused) and at the terminal; the browser sees the
#       question go
#    4. the browser sees the turns and the tool calls as events
#    5. /remote off closes it
#
#  Run from the package dir:  ./tests/remote_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
command -v python3 >/dev/null 2>&1 || { echo "  SKIP (needs python3 for the pseudo-terminal)"; exit 0; }
command -v curl >/dev/null 2>&1 || { echo "  SKIP (needs curl)"; exit 0; }

WORK="$(mktemp -d -t ncode-remote.XXXXXX)"
PIDS=""
cleanup() { for p in $PIDS; do kill "$p" 2>/dev/null; done; rm -rf "$WORK"; }
trap cleanup EXIT

echo "[1/2] build ncode, the mock model and the relay"
$NURL src/main.nu "$WORK/ncode" >/dev/null 2>"$WORK/b.err" || { echo "FAIL: build ncode"; tail -12 "$WORK/b.err"; exit 1; }
$NURL tests/mock_server.nu "$WORK/mock" >/dev/null 2>"$WORK/b.err" || { echo "FAIL: build mock"; tail -12 "$WORK/b.err"; exit 1; }
NL="${NCODE_TEST_NURLLAMA:-}"
if [ -z "$NL" ]; then
    [ -d ../nurllama/src ] || { echo "  SKIP (no ../nurllama to build the relay from; set NCODE_TEST_NURLLAMA)"; exit 0; }
    (cd ../nurllama && for d in gguf safetensor gpu tokenizer http http-client grad nn gpukit tensor hub nurldb; do
        [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }; done
     $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/b.err") || { echo "FAIL: build nurllama"; tail -12 "$WORK/b.err"; exit 1; }
    NL="$WORK/nurllama"
fi
MPORT=$(( 20000 + (RANDOM % 2000) )); RPORT=$((MPORT + 2000))
"$WORK/mock" --port "$MPORT" --log "$WORK/requests.log" 2>/dev/null & PIDS="$PIDS $!"
mkdir -p "$WORK/home"
NURLLAMA_HOME="$WORK/home" "$NL" serve --host 127.0.0.1 --port "$RPORT" >"$WORK/relay.log" 2>&1 & PIDS="$PIDS $!"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$RPORT/api/tags" && curl -s -m 1 -o /dev/null "http://127.0.0.1:$MPORT/v1/models" && break; sleep 0.1; done

echo "[2/2] a session on a pseudo-terminal, a browser on the relay"
mkdir -p "$WORK/proj"
python3 - "$WORK" "$MPORT" "$RPORT" <<'PY'
import os, pty, sys, time, json, re, subprocess, select
W, MP, RP = sys.argv[1], sys.argv[2], sys.argv[3]
R = "http://127.0.0.1:" + RP
fails = 0
def ok(c, name, info=""):
    global fails
    print(("  PASS " if c else "  FAIL ") + name + ("" if c else "  " + str(info)[:600]))
    if not c: fails += 1
pid, fd = pty.fork()
if pid == 0:
    os.chdir(W + "/proj")
    env = dict(os.environ, NO_COLOR="1", NCODE_API_KEY_ENV="", XDG_CONFIG_HOME=W + "/cfg", NCODE_REMOTE_URL=R)
    os.execvpe(W + "/ncode", [W + "/ncode", "--base-url", "http://127.0.0.1:" + MP + "/v1", "-m", "mock", "--no-mcp"], env)
buf = ""
def pump(t):
    global buf
    end = time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try: buf += os.read(fd, 65536).decode("utf-8", "replace")
            except OSError: return
def until(f, t=20):
    end = time.time() + t
    while time.time() < end:
        pump(0.1)
        v = f()
        if v: return v
    return None
def curl(jar, *a):
    # (bounded: a relay that never answers fails the check, not the test run)
    p = subprocess.run(["curl", "-sS", "--max-time", "5", "-b", jar, "-c", jar] + list(a), capture_output=True, text=True)
    if p.returncode != 0: print("  curl " + " ".join(a[-1:]) + ": " + p.stderr.strip())
    return p.stdout
A, B = W + "/a.jar", W + "/b.jar"
def web(path, body=None, jar=A):
    out = curl(jar, *(["-X", "POST", "-d", json.dumps(body)] if body is not None else []), R + path)
    try: return json.loads(out)
    except ValueError: return None
until(lambda: "/help for commands" in buf)
os.write(fd, b"/remote\r")
m = until(lambda: re.search(r"\?pair=([0-9a-f]+)", buf))
ok(m, "/remote prints a link", buf[-300:])
if not m: sys.exit(1)
web("/web/session"); web("/web/session", jar=B)
sid = (web("/web/remote/pair", {"code": m.group(1)}) or {}).get("id")
ok(sid, "the link adopts the session")
ok(until(lambda: "a browser took this session" in buf, 25), "ncode says a browser took it", buf[-300:])
ok(web("/web/remote", jar=B) == [], "another browser does not see it")
t0 = until(lambda: (web(f"/web/remote/{sid}") or {}).get("tokens"))
ok(t0 and t0["context"] > 0 and t0["estimate"] is True, "the meter has the context from the start (an estimate)", t0)
web(f"/web/remote/{sid}/say", {"text": "make out/a.txt"})
ok(until(lambda: "make out/a.txt" in buf and "from the browser" in buf), "the browser's message is the next turn", buf[-300:])
ok(until(lambda: (web(f"/web/remote/{sid}") or {}).get("pending") == 0), "ncode acknowledges what it took (the server lets it go)")
def ask():
    d = web(f"/web/remote/{sid}")
    return d and d.get("ask")
a1 = until(ask)
ok(a1 and "write_file" in a1["text"], "the question reaches the browser", a1)
web(f"/web/remote/{sid}/answer", {"id": a1["id"], "yes": True})
ok(until(lambda: "allowed in the browser" in buf), "an answer in the browser counts", buf[-300:])
a2 = until(lambda: (lambda x: x if x and x["id"] != a1["id"] else None)(ask()))
ok(a2 and "run_command" in a2["text"], "the next question too", a2)
os.write(fd, b"y\r")
ok(until(lambda: (lambda d: d and (d.get("ask") or {}).get("id") != a2["id"])(web(f"/web/remote/{sid}"))), "an answer at the terminal takes the question off the browser")
a3 = until(lambda: (lambda x: x if x and x["id"] not in (a1["id"], a2["id"]) else None)(ask()))
ok(a3 and "edit_file" in a3["text"], "a third question", a3)
web(f"/web/remote/{sid}/answer", {"id": a3["id"], "yes": False})
ok(until(lambda: "refused in the browser" in buf), "a refusal in the browser counts", buf[-300:])
d = until(lambda: (lambda d: d if d and not d["busy"] and d["events"] and d["events"][-1]["t"] == "assistant" else None)(web(f"/web/remote/{sid}?v=-1")), 30)
ev = d["events"] if d else []
calls = [e.get("call", "") for e in ev if e["t"] == "tool"]
ok(ev and ev[0] == {"t": "user", "text": "make out/a.txt", "via": "browser"}, "the turn is an event", ev[:1])
ok(any(c.startswith("write_file(") for c in calls) and any(c.startswith("run_command(") for c in calls), "the tool calls are events", calls)
ok(any(e["t"] == "tool" and e.get("call", "").startswith("run_command(") and not e.get("error") and "hello from the shell" in e.get("output", "") for e in ev),
   "the command allowed at the terminal ran", [e for e in ev if e["t"] == "tool"])
ok(open(W + "/proj/out/a.txt").read() == "one\ntwo\n", "the refused edit did not happen")
os.write(fd, b"/remote off\r")
ok(until(lambda: re.search(r"remote: closed\r?\n", buf)), "/remote off (the server told)", buf[-300:])
ok(until(lambda: (web("/web/remote") or [{}])[0].get("closed")), "the browser sees it closed")
os.write(fd, b"\x04"); pump(0.5)
sys.exit(1 if fails else 0)
PY
rc=$?
[ "$rc" = 0 ] && echo "PASS" || { echo "remote_test failed"; exit 1; }
