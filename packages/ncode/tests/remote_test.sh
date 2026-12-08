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
#    5. an image the browser sends reaches the model as an image part
#       (ncode fetches it from the relay with the session's secret; the
#       relay gives it to no one else)
#    6. the browser's MCP dialog: ncode tells it its servers; a server it
#       adds is asked about first (no --yes) — refused, it is neither saved
#       nor started; allowed, it is saved to ncode's own config file and
#       started, and the browser sees it running; one it removes leaves
#       the file. With --yes, one is added unasked
#    7. /remote off closes it
#    8. a saved conversation taken up again (--continue) takes its
#       /remote session up with it: after ncode was killed, the same
#       session, still the browser's; after it ended (the session closed),
#       the same one reopened where the relay can, else a new one with
#       the conversation replayed into it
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
"$WORK/mock" --port "$MPORT" --log "$WORK/requests.log" 2>/dev/null & PIDS="$PIDS $!"
mkdir -p "$WORK/home"
NURLLAMA_HOME="$WORK/home" "$NL" serve --host 127.0.0.1 --port "$RPORT" >"$WORK/relay.log" 2>&1 & PIDS="$PIDS $!"
for _ in $(seq 1 100); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$RPORT/api/tags" && curl -s -m 1 -o /dev/null "http://127.0.0.1:$MPORT/v1/models" && break; sleep 0.1; done

echo "[2/3] a session on a pseudo-terminal, a browser on the relay"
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
    out = curl(jar, *(["-X", "POST", "-H", "Content-Type: application/json", "-d", json.dumps(body)] if body is not None else []), R + path)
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
# an image the browser sends: ncode fetches it from the relay (with the
# session's secret only) and the model gets it as an image part
import struct, zlib
def png(w, h, rgb):
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
open(W + "/dot.png", "wb").write(png(8, 8, (255, 0, 0)))
up = json.loads(curl(A, "-X", "POST", "-H", "Content-Type: image/png", "--data-binary", "@" + W + "/dot.png", R + "/web/uploads?name=dot.png") or "{}")
fid = up.get("id")
nreq = len(open(W + "/requests.log").read().splitlines())
web(f"/web/remote/{sid}/say", {"text": "what color is this?", "attachments": [fid]})
ok(until(lambda: "what color is this?" in buf and "dot.png" in buf), "a browser's image is the next turn, named", buf[-300:])
def img_req():
    ls = open(W + "/requests.log").read().splitlines()[nreq:]
    return [l for l in ls if "what color is this?" in l]
got = until(img_req, 20)
ok(got and '"image_url"' in got[0] and "data:image/png;base64," in got[0] and "[image: dot.png]" in got[0], "the model gets the image as an image part", (got or [""])[0][:400])
ok(got and "not text, so its contents are not shown" not in got[0], "… and no note that it was not shown", (got or [""])[0][:400])
p = subprocess.run(["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}", "--max-time", "5", f"{R}/remote/{sid}/files/{fid}"], capture_output=True, text=True)
ok(p.stdout == "404", "the file is not given out without the session's secret", p.stdout)
until(lambda: (lambda d: d if d and not d["busy"] else None)(web(f"/web/remote/{sid}")), 20)
# the browser's MCP dialog: ncode's servers, kept in its own config file
CF = W + "/cfg/ncode/config.json"
def mcp_state():
    return (web(f"/web/remote/{sid}") or {}).get("mcp")
st = until(mcp_state)
ok(st and st["servers"] == [] and st["auto_yes"] is False and st["file"] == CF, "ncode tells the browser its MCP servers", st)
def saved():
    try: return json.load(open(CF)).get("mcpServers") or {}
    except (OSError, ValueError): return {}
srv = {"command": W + "/mcp_echo", "args": ["--mark", W + "/mcp_started"], "env": {"NCODE_T": "v 1"}}
web(f"/web/remote/{sid}/mcp", {"op": "add", "name": "echo", "server": srv})
a4 = until(lambda: (lambda x: x if x and "MCP server 'echo'" in x["text"] else None)(ask()))
ok(a4 and CF in a4["text"], "a server the browser adds is asked about first", a4)
# (the exact command, each argument and the environment, quoted)
ok(a4 and ('command:  "' + W + '/mcp_echo"') in a4["text"] and ('args:     "--mark" "' + W + '/mcp_started"') in a4["text"] and 'env:      NCODE_T="v 1"' in a4["text"],
   "… showing its exact command, arguments and environment", a4)
if a4: web(f"/web/remote/{sid}/answer", {"id": a4["id"], "yes": False})
ok(until(lambda: "mcp: 'echo' not added (not allowed)" in buf), "refused: it is not added", buf[-300:])
ok(not os.path.exists(W + "/mcp_started") and "echo" not in saved(), "… neither started nor saved", saved())
web(f"/web/remote/{sid}/mcp", {"op": "add", "name": "echo", "server": srv})
a5 = until(lambda: (lambda x: x if x and "MCP server 'echo'" in x["text"] and x["id"] != a4["id"] else None)(ask()))
if a5: web(f"/web/remote/{sid}/answer", {"id": a5["id"], "yes": True})
ok(until(lambda: "mcp: 'echo' saved to " + CF + " and started: 1 tool" in buf), "allowed: saved and started", buf[-300:])
ok(saved().get("echo") == srv and os.path.exists(W + "/mcp_started"), "… to ncode's own config file, as the browser gave it", saved())
st = until(lambda: (lambda m: m if m and m["servers"] else None)(mcp_state()))
ok(st and [(s["name"], s["status"], s["tools"], s["source"]) for s in st["servers"]] == [("echo", "running", ["echo"], "user")], "the browser sees it running, with its tools", st)
ok(until(lambda: any(e["t"] == "note" and "'echo' saved to" in e.get("text", "") for e in (web(f"/web/remote/{sid}?v=-1") or {}).get("events", []))), "… and what ncode said of it")
web(f"/web/remote/{sid}/mcp", {"op": "remove", "name": "echo"})
ok(until(lambda: "mcp: 'echo' stopped and taken out of " + CF in buf), "a server the browser removes is stopped", buf[-300:])
ok(until(lambda: (lambda m: m is not None and m["servers"] == [])(mcp_state())) and saved() == {}, "… and taken out of the file", saved())
# a name a terminal would act on is shown escaped, in a refusal and a removal
web(f"/web/remote/{sid}/mcp", {"op": "add", "name": "\x1b]0;PWNED\x07", "server": {"command": "x"}})
ok(until(lambda: "mcp: '\\u001b]0;PWNED\\u0007' is not a server name" in buf), "a bad name in a refusal is shown escaped", buf[-300:])
web(f"/web/remote/{sid}/mcp", {"op": "remove", "name": "‮evil\x1b[2J"})
ok(until(lambda: "mcp: '\\u202eevil\\u001b[2J' taken out of " in buf), "… and in a removal", buf[-300:])
ok("\x1b]0;PWNED" not in buf and "‮evil" not in buf, "… neither reaches the terminal as it was sent", buf[-300:])
os.write(fd, b"/remote off\r")
ok(until(lambda: re.search(r"remote: closed\r?\n", buf)), "/remote off (the server told)", buf[-300:])
ok(until(lambda: (web("/web/remote") or [{}])[0].get("closed")), "the browser sees it closed")
os.write(fd, b"\x04"); pump(0.5)
sys.exit(1 if fails else 0)
PY
rc=$?
[ "$rc" = 0 ] || { echo "remote_test failed"; exit 1; }

echo "[3/3] a saved conversation taken up again, its /remote session with it"
mkdir -p "$WORK/proj2"
python3 - "$WORK" "$MPORT" "$RPORT" <<'PY'
import os, pty, sys, time, json, re, subprocess, select, signal, glob
W, MP, RP = sys.argv[1], sys.argv[2], sys.argv[3]
R = "http://127.0.0.1:" + RP
fails = 0
def ok(c, name, info=""):
    global fails
    print(("  PASS " if c else "  FAIL ") + name + ("" if c else "  " + str(info)[:600]))
    if not c: fails += 1
class Tty:
    def __init__(self, *extra):
        self.buf = ""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(W + "/proj2")
            env = dict(os.environ, NO_COLOR="1", NCODE_API_KEY_ENV="", XDG_CONFIG_HOME=W + "/cfg2", NCODE_REMOTE_URL=R)
            os.execvpe(W + "/ncode", [W + "/ncode", "--base-url", "http://127.0.0.1:" + MP + "/v1", "-m", "mock", "--no-mcp", "--yes"] + list(extra), env)
    def pump(self, t):
        end = time.time() + t
        while time.time() < end:
            r, _, _ = select.select([self.fd], [], [], 0.05)
            if r:
                try: self.buf += os.read(self.fd, 65536).decode("utf-8", "replace")
                except OSError: return
    def until(self, f, t=20):
        end = time.time() + t
        while time.time() < end:
            self.pump(0.1)
            v = f(self.buf)
            if v: return v
        return None
    def kill(self):
        os.kill(self.pid, signal.SIGKILL); os.waitpid(self.pid, 0)
    def quit(self):
        os.write(self.fd, b"\x04")
        end = time.time() + 10
        while time.time() < end:
            self.pump(0.1)
            if os.waitpid(self.pid, os.WNOHANG)[0]: return True
        self.kill(); return False
def curl(jar, *a):
    p = subprocess.run(["curl", "-sS", "--max-time", "5", "-b", jar, "-c", jar] + list(a), capture_output=True, text=True)
    return p.stdout
A = W + "/c.jar"
def web(path, body=None):
    out = curl(A, *(["-X", "POST", "-H", "Content-Type: application/json", "-d", json.dumps(body)] if body is not None else []), R + path)
    try: return json.loads(out)
    except ValueError: return None
def wait(f, t=30):
    end = time.time() + t
    while time.time() < end:
        v = f()
        if v: return v
        time.sleep(0.2)
    return None
def done_turn(sid, users):
    d = web(f"/web/remote/{sid}?v=-1")
    return d and not d["busy"] and d["events"] and d["events"][-1]["t"] == "assistant" and \
        sum(1 for e in d["events"] if e["t"] == "user") >= users
web("/web/session")
s1 = Tty()
s1.until(lambda b: "/help for commands" in b)
os.write(s1.fd, b"/remote\r")
m = s1.until(lambda b: re.search(r"\?pair=([0-9a-f]+)", b))
ok(m, "/remote prints a link", s1.buf[-300:])
if not m: sys.exit(1)
sid = (web("/web/remote/pair", {"code": m.group(1)}) or {}).get("id")
ok(sid, "the link adopts the session")
web(f"/web/remote/{sid}/say", {"text": "make out/a.txt"})
ok(wait(lambda: (s1.pump(0.1), done_turn(sid, 1))[1]), "the turn runs", s1.buf[-300:])
metas = wait(lambda: [f for f in glob.glob(W + "/cfg2/ncode/sessions/*.meta.json") if '"remote"' in open(f).read()])
ok(metas, "the saved conversation keeps its /remote session")
if metas: ok(os.stat(metas[0]).st_mode & 0o777 == 0o600, "… in a file only the user reads", oct(os.stat(metas[0]).st_mode))
def saved_remote():
    try: return json.load(open(metas[0])).get("remote") or {}
    except (OSError, ValueError, IndexError): return {}
ok(wait(lambda: saved_remote().get("taken") == 1), "… and the browser's message it took (not to be taken twice)", saved_remote())
s1.kill()
# a one-shot turn of it (-p) keeps the session with the conversation
env1 = dict(os.environ, NO_COLOR="1", NCODE_API_KEY_ENV="", XDG_CONFIG_HOME=W + "/cfg2", NCODE_REMOTE_URL=R)
p1 = subprocess.run([W + "/ncode", "--base-url", "http://127.0.0.1:" + MP + "/v1", "-m", "mock", "--no-mcp", "--yes", "--continue", "-p", "make out/a.txt"],
    cwd=W + "/proj2", env=env1, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
ok(p1.returncode == 0, "a one-shot turn of the conversation", p1.stdout[-300:] + p1.stderr[-300:])
ok(saved_remote().get("id") == sid, "… keeps its /remote session saved", saved_remote())
# killed: the session is still open on the relay, and still the browser's
s2 = Tty("--continue")
ok(s2.until(lambda b: "on again, the same session" in b, 25), "--continue takes the same session up again", s2.buf[-400:])
ok(s2.until(lambda b: "taken up again: " in b), "and says where the conversation left off", s2.buf[-400:])
d = web(f"/web/remote/{sid}")
ok(d and not d.get("closed"), "the browser still has it, open", d)
web(f"/web/remote/{sid}/say", {"text": "and once more"})
ok(wait(lambda: (s2.pump(0.1), done_turn(sid, 2))[1]), "the browser's message is the taken-up session's next turn", s2.buf[-300:])
# with --yes, a server the browser adds is not asked about
web(f"/web/remote/{sid}/mcp", {"op": "add", "name": "echo2", "server": {"command": W + "/mcp_echo"}})
ok(s2.until(lambda b: "mcp: 'echo2' saved to " in b and "and started: 1 tool" in b), "with --yes, a server the browser adds is saved and started unasked", s2.buf[-300:])
ok(not (web(f"/web/remote/{sid}") or {}).get("ask"), "… no question asked")
ok(s2.quit(), "ncode ends on Ctrl-D")
ok(wait(lambda: (web("/web/remote") or [{}])[0].get("closed")), "ending closed the session")
# ended: the relay reopens it where it can (POST /remote/:id/reopen),
# else a new session gets the conversation so far
s3 = Tty("--continue")
how = s3.until(lambda b: ("same" if "on again, the same session" in b else "new" if "a new one, with the conversation so far" in b else None), 25)
ok(how, "--continue after an end: the session reopened or a new one", s3.buf[-400:])
if how == "same":
    d = web(f"/web/remote/{sid}")
    ok(d and not d.get("closed"), "the same session, open again, still the browser's", d)
elif how == "new":
    m3 = s3.until(lambda b: re.search(r"a new one, with the conversation so far:.*?\?pair=([0-9a-f]+)", b, re.S))
    ok(m3, "a new link", s3.buf[-400:])
    if m3:
        sid3 = (web("/web/remote/pair", {"code": m3.group(1)}) or {}).get("id")
        ok(sid3 and sid3 != sid, "the new session is another", sid3)
        d = wait(lambda: (lambda d: d if d and sum(1 for e in d["events"] if e["t"] == "user") >= 3 else None)(web(f"/web/remote/{sid3}?v=-1")))
        users = [e["text"] for e in (d or {}).get("events", []) if e["t"] == "user"]
        ok(users[:3] == ["make out/a.txt", "make out/a.txt", "and once more"], "the conversation so far is replayed into it (the one-shot turn too)", users)
        ok(any(e["t"] == "tool" and e.get("call", "").startswith("write_file(") for e in (d or {}).get("events", [])), "… its tool calls too")
s3.quit()
sys.exit(1 if fails else 0)
PY
rc=$?
[ "$rc" = 0 ] && echo "PASS" || { echo "remote_test failed"; exit 1; }
