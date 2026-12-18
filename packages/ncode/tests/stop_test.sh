#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/stop_test.sh — a /remote session stopped from the browser: ncode on
#  a pseudo-terminal, a model that holds every request (mock_server
#  --hold 4000), a nurllama relay, curl as the browser. While ncode waits
#  for the model the browser sees what it is doing (`doing`); its Stop ends
#  the turn when the model's reply begins (a nurllama model server stops
#  the request itself, at once: the header ncode sends names the session;
#  this model is not one) — the session idle again, nothing the reply asked
#  for done, ncode saying it was stopped, on its terminal and to the
#  browser.
#
#  Run from the package dir:  ./tests/stop_test.sh
#  Env: NURL (build driver), NCODE_TEST_NURLLAMA (a nurllama to relay with)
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
cleanup() { for p in $PIDS; do kill "$p" 2>/dev/null; done; for p in $PIDS; do wait "$p" 2>/dev/null; done; rm -rf "$WORK"; }
trap cleanup EXIT

echo "[1/3] build ncode, the mock model and the relay"
$NURL src/main.nu "$WORK/ncode" >/dev/null 2>"$WORK/b.err" || { echo "FAIL: build ncode"; tail -12 "$WORK/b.err"; exit 1; }
$NURL tests/mock_server.nu "$WORK/mock" >/dev/null 2>"$WORK/b.err" || { echo "FAIL: build mock"; tail -12 "$WORK/b.err"; exit 1; }
$NURL tests/mcp_echo.nu "$WORK/mcp_echo" >/dev/null 2>"$WORK/b.err" || { echo "FAIL: build mcp_echo"; tail -12 "$WORK/b.err"; exit 1; }
NL="${NCODE_TEST_NURLLAMA:-}"
if [ -z "$NL" ]; then
    [ -d ../nurllama/src ] || { echo "  SKIP (no ../nurllama to build the relay from; set NCODE_TEST_NURLLAMA)"; exit 0; }
    (cd ../nurllama && for d in gguf safetensor gpu tokenizer http http-client grad nn gpukit tensor hub nurldb image; do
        [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }; done
     $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/b.err") || { echo "FAIL: build nurllama"; tail -12 "$WORK/b.err"; exit 1; }
    NL="$WORK/nurllama"
fi
MPORT=$(( 20000 + (RANDOM % 2000) )); RPORT=$((MPORT + 2000))
"$WORK/mock" --port "$MPORT" --log "$WORK/requests.log" --hold 4000 2>/dev/null & PIDS="$PIDS $!"
mkdir -p "$WORK/home"
NURLLAMA_HOME="$WORK/home" "$NL" serve --host 127.0.0.1 --port "$RPORT" >"$WORK/relay.log" 2>&1 & PIDS="$PIDS $!"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$RPORT/api/tags" && curl -s -m 1 -o /dev/null "http://127.0.0.1:$MPORT/v1/models" && break; sleep 0.1; done

echo "[2/3] Stop from the browser, while ncode waits for the model"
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
J = W + "/a.jar"
def web(path, body=None):
    a = ["curl", "-sS", "--max-time", "5", "-b", J, "-c", J]
    if body is not None: a += ["-X", "POST", "-H", "Content-Type: application/json", "-d", json.dumps(body)]
    p = subprocess.run(a + [R + path], capture_output=True, text=True)
    try: return json.loads(p.stdout)
    except ValueError: return None
until(lambda: "/help for commands" in buf)
os.write(fd, b"/remote\r")
m = until(lambda: re.search(r"\?pair=([0-9a-f]+)", buf))
ok(m, "/remote prints a link", buf[-300:])
if not m: sys.exit(1)
web("/web/session")
sid = (web("/web/remote/pair", {"code": m.group(1)}) or {}).get("id")
ok(sid, "the link adopts the session")
until(lambda: "a browser took this session" in buf, 25)
web(f"/web/remote/{sid}/say", {"text": "make out/a.txt"})
d = until(lambda: (lambda d: d if d and d.get("busy") and "waiting for the model" in (d.get("doing") or "") else None)(web(f"/web/remote/{sid}")), 20)
ok(d, "the browser sees what ncode is doing: waiting for the model", web(f"/web/remote/{sid}"))
t0 = time.time()
r = web(f"/web/remote/{sid}/stop", {})
ok(r and r.get("ok"), "Stop is taken", r)
idle = until(lambda: (lambda d: d if d and not d.get("busy") else None)(web(f"/web/remote/{sid}")), 15)
took = time.time() - t0
ok(idle and took < 7, "the turn ends as the reply begins (the model held it 4 s)", "%.1f s" % took)
ok(not os.path.exists(W + "/proj/out/a.txt"), "the stopped reply's tool calls are not run (no out/a.txt)")
ok(idle and not idle.get("doing"), "… and nothing is said to be going on", idle and idle.get("doing"))
ok(until(lambda: "(stopped from the browser)" in buf, 5), "ncode says so on its terminal", buf[-300:])
ev = (web(f"/web/remote/{sid}?v=-1") or {}).get("events", [])
ok(any(e.get("t") == "note" and "stopped from the browser" in e.get("text", "") for e in ev), "… and to the browser", ev[-3:])
os.write(fd, b"/exit\r"); pump(1)
sys.exit(1 if fails else 0)
PY
rc=$?
[ "$rc" = 0 ] || { echo "FAIL"; exit $rc; }

echo "[3/3] Stop while ncode waits for an answer to its question"
QPORT=$((MPORT + 1))
"$WORK/mock" --port "$QPORT" --log "$WORK/requests2.log" 2>/dev/null & PIDS="$PIDS $!"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$QPORT/v1/models" && break; sleep 0.1; done
rm -rf "$WORK/proj2"; mkdir -p "$WORK/proj2"
python3 - "$WORK" "$QPORT" "$RPORT" <<'PY'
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
    os.chdir(W + "/proj2")
    env = dict(os.environ, NO_COLOR="1", NCODE_API_KEY_ENV="", XDG_CONFIG_HOME=W + "/cfg2", NCODE_REMOTE_URL=R)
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
J = W + "/b.jar"
def web(path, body=None):
    a = ["curl", "-sS", "--max-time", "5", "-b", J, "-c", J]
    if body is not None: a += ["-X", "POST", "-H", "Content-Type: application/json", "-d", json.dumps(body)]
    p = subprocess.run(a + [R + path], capture_output=True, text=True)
    try: return json.loads(p.stdout)
    except ValueError: return None
until(lambda: "/help for commands" in buf)
os.write(fd, b"/remote\r")
m = until(lambda: re.search(r"\?pair=([0-9a-f]+)", buf))
if not m: ok(False, "/remote prints a link", buf[-300:]); sys.exit(1)
web("/web/session")
sid = (web("/web/remote/pair", {"code": m.group(1)}) or {}).get("id")
until(lambda: "a browser took this session" in buf, 25)
web(f"/web/remote/{sid}/say", {"text": "make out/a.txt"})
d = until(lambda: (lambda d: d if d and d.get("ask") else None)(web(f"/web/remote/{sid}")), 20)
ok(d, "ncode asks whether it may write (the browser sees the question)", web(f"/web/remote/{sid}"))
t0 = time.time()
web(f"/web/remote/{sid}/stop", {})
idle = until(lambda: (lambda d: d if d and not d.get("busy") else None)(web(f"/web/remote/{sid}")), 10)
ok(idle and time.time() - t0 < 5, "Stop answers the question no and ends the turn", "%.1f s" % (time.time() - t0))
ok(not os.path.exists(W + "/proj2/out/a.txt"), "… nothing written")
ok(until(lambda: "(stopped from the browser)" in buf, 5), "ncode says it was stopped", buf[-300:])
os.write(fd, b"/exit\r"); pump(1)
sys.exit(1 if fails else 0)
PY
rc=$?
[ "$rc" = 0 ] && echo "PASS" || echo "FAIL"
exit $rc
