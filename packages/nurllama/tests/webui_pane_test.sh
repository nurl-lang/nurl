#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/webui_pane_test.sh — the web UI's side panel (src/webui.nu), in
#  headless Chrome, no server: the page as it ships, with a script at its
#  end that draws a conversation through the page's own functions — a
#  chat's run_command (a fold with its arguments), an API session's tool
#  call and its result after it, an ncode session's failed tool line,
#  thoughts (one still streaming) and messages — then opens each tab and
#  browses it. Checked: a tab opens on its newest item, « ‹ › » move
#  and stop at the ends (n / N), a tool call is its command over its
#  output in two boxes that scroll, a failed one is marked, the Log tab
#  shows the log and not the item view.
#
#  Run from the package dir:  ./tests/webui_pane_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
CHROME=""
for c in google-chrome google-chrome-stable chromium chromium-browser; do command -v "$c" >/dev/null 2>&1 && { CHROME="$c"; break; }; done
[ -n "$CHROME" ] || { echo "  SKIP (needs Chrome or Chromium)"; exit 0; }
WORK="$(mktemp -d -t nurllama-pane.XXXXXX)"
trap '[ -n "${KEEP:-}" ] && echo "kept $WORK" || rm -rf "$WORK"' EXIT

python3 - src/webui.nu "$WORK/page.html" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
a = s.index("@ webui_html")
seg = s[a:]
seg = seg[seg.index("^ `") + 3:]
page = seg[:seg.index("`")]
probe = """<script>
(function () {
  var R = [];
  function rec(k, v) { R.push(k + "=" + v); }
  function flat(n) { return n.textContent.split(NL).join(" "); }
  try {
  userMsg("list the files");
  var c = addMsg("assistant");
  var th = el("details", "think"); th.appendChild(el("summary", "", "Thoughts")); th.appendChild(el("div", "tbody", "FIRST-THOUGHT")); c.appendChild(th);
  var f = toolFold(c, "run_command", JSON.stringify({ command: "ls -la /tmp/demo" })); toolDone(f, "total 8" + NL + "a.txt", false);
  var b = el("div", "body"); b.innerHTML = md("Done: **two** files."); c.appendChild(b);
  var c2 = addMsg("assistant");
  toolBox(c2, { function: { name: "read_file", arguments: JSON.stringify({ path: "a.txt" }) } });
  var t2 = addMsg("tool"); fold(t2, "Tool result · read_file · 5 characters", "HELLO", false);
  var t3 = addMsg("tool"); fold(t3, "✗ run_command(make)   ⎿ error", "make: no targets", false);
  var c4 = addMsg("assistant"); var th4 = el("details", "think"); th4.appendChild(el("summary", "", "Thinking…")); th4.appendChild(el("div", "tbody", "LIVE-THOUGHT")); c4.appendChild(th4);
  g("log").classList.remove("hidden");
  ["think", "tools", "msgs"].forEach(function (t) {
    paneTab(t);
    rec(t + ".pos", g("sppos").textContent); rec(t + ".newest", flat(g("spbody")));
    rec(t + ".lastoff", g("spnext").disabled && g("splast").disabled);
    paneGo(-2); rec(t + ".first.pos", g("sppos").textContent); rec(t + ".first", flat(g("spbody")));
    rec(t + ".firstoff", g("spprev").disabled && g("spfirst").disabled);
    paneGo(-1); rec(t + ".stays", g("sppos").textContent);
    paneGo(1); rec(t + ".next", flat(g("spbody")));
  });
  paneTab("tools"); paneGo(-2);
  var bx = g("spbody").querySelectorAll(".sbox");
  rec("tools.boxes", bx.length);
  rec("tools.scroll", getComputedStyle(bx[0]).overflowY + "," + getComputedStyle(bx[1]).overflowY);
  paneTab("log"); rec("log", g("loglines").style.display + "|" + g("spbody").style.display + "|" + g("spnav").style.display);
  // the review's cases, in a conversation of their own
  g("chat").innerHTML = ""; cur = 7;
  var a1 = addMsg("assistant");
  toolBox(a1, { id: "A", function: { name: "read_file", arguments: JSON.stringify({ path: "a" }) } });
  toolBox(a1, { id: "B", function: { name: "read_file", arguments: JSON.stringify({ path: "b" }) } });
  apiMsg({ role: "tool", tool_call_id: "B", content: "OUT-B" });
  apiMsg({ role: "tool", tool_call_id: "A", content: "Error: boom" });
  var a2 = addMsg("assistant");
  toolBox(a2, { id: "C", function: { name: "deploy", arguments: JSON.stringify({ command: "make", target: "staging" }) } });
  remEv({ t: "tool", call: "run_command(echo one)", name: "run_command", args: JSON.stringify({ command: "echo one" + NL + "echo two" }), text: "one", output: "one" + NL + "two", error: false });
  // a result whose id names no call shown: its own item, not the pending C's
  apiMsg({ role: "tool", tool_call_id: "ZZ", content: "STRAY" });
  apiMsg({ role: "tool", tool_call_id: "toString", content: "PROTO" });
  remEv({ t: "tool", call: "write_file(big)", name: "write_file", args: "{BIG", args_more: 5000, text: "ok", output: "wrote", error: false });
  var a3 = addMsg("assistant"); var rf = toolFold(a3, "run_command", JSON.stringify({ command: "true" }));
  paneTab("tools");
  rec("r.view", pane.idx.tools + 1 + "/" + pane.items.tools.length);
  paneGo(-2); rec("r.A", flat(g("spbody")));
  paneGo(1); rec("r.B", flat(g("spbody")));
  paneGo(1); rec("r.C", flat(g("spbody")));
  paneGo(1); rec("r.remote", g("spbody").querySelectorAll(".stext")[0].textContent);
  paneGo(1); rec("r.stray", flat(g("spbody")));
  paneGo(1); rec("r.proto", flat(g("spbody")));
  paneGo(1); rec("r.big", flat(g("spbody")));
  paneGo(1); rec("r.running", flat(g("spbody")));
  toolDone(rf, "(failed…)", true); paneScan(); rec("r.done", flat(g("spbody")));
  // an item browsed to stays itself when one before it goes
  paneGo(-2); paneGo(1); paneGo(1); paneGo(1); var before = flat(g("spbody"));
  g("chat").removeChild(a2.parentNode); paneScan();
  rec("r.kept", flat(g("spbody")) === before ? "same" : "moved: " + flat(g("spbody")));
  // identical items: the copy browsed to stays that copy when one before it
  // goes ([A, X, X, B], the first X, then A gone: the first X still)
  g("chat").innerHTML = ""; cur = 9;
  var cA = addMsg("assistant"); var bA = el("div", "body"); bA.textContent = "AAA"; cA.appendChild(bA);
  aiMsg("XXX", 0); aiMsg("XXX", 0); aiMsg("BBB", 0);
  paneTab("msgs"); paneGo(-2); paneGo(1); rec("x.before", g("sppos").textContent);
  g("chat").removeChild(cA.parentNode); paneScan(); rec("x.after", g("sppos").textContent);
  // a run longer than 64 alike, its oldest gone: the same copy
  g("chat").innerHTML = ""; cur = 10;
  var r0 = aiMsg("XXX", 0); for (var q = 0; q < 69; q++) aiMsg("XXX", 0); aiMsg("BBB", 0);
  paneTab("msgs"); paneGo(-2); for (var q = 0; q < 10; q++) paneGo(1); rec("y.before", g("sppos").textContent);
  g("chat").removeChild(r0.parentNode); paneScan(); rec("y.after", g("sppos").textContent);
  // the newest growing (a reply streaming) is not a removal: a copy
  // browsed to among alike turns stays put
  g("chat").innerHTML = ""; cur = 11;
  for (var q = 0; q < 3; q++) { userMsg("A"); aiMsg("X", 0); }
  var zb = g("chat").querySelectorAll(".msg.assistant .body"); zb[zb.length - 1].classList.add("cursor");
  paneTab("msgs"); paneGo(-2); paneGo(1); paneGo(1); paneGo(1); rec("z.before", g("sppos").textContent);
  var bodies = g("chat").querySelectorAll(".msg.assistant .body"); bodies[bodies.length - 1].textContent = "XY"; bodies[bodies.length - 1].dataset.raw = "XY"; paneScan();
  rec("z.after", g("sppos").textContent);
  // the last item changed into an unrelated one is no removal: the third
  // of [A, X, A, X, B] stays the third when the second X's result comes
  g("chat").innerHTML = ""; cur = 12;
  var w1 = addMsg("assistant"); toolFold(w1, "a", "{}"); var fx1 = toolFold(w1, "x", "{}"); toolFold(w1, "a", "{}"); var fx2 = toolFold(w1, "x", "{}"); toolFold(w1, "b", "{}");
  paneTab("tools"); paneGo(-2); paneGo(1); paneGo(1); rec("w.before", g("sppos").textContent);
  toolDone(fx2, "done", false); paneScan(); rec("w.after", g("sppos").textContent);
  // markdown that renders to less as it completes ("**B" → "**B**") is
  // still the reply grown: with the oldest gone too, the first X stays
  g("chat").innerHTML = ""; cur = 13;
  var o0 = aiMsg("OLD", 0); aiMsg("X", 0); aiMsg("X", 0);
  var lc = addMsg("assistant"); var lbd = el("div", "body cursor"); lbd.innerHTML = md("**B"); lbd.dataset.raw = "**B"; lc.appendChild(lbd);
  paneTab("msgs"); paneGo(-2); paneGo(1); rec("m.before", g("sppos").textContent);
  g("chat").removeChild(o0.parentNode); lbd.innerHTML = md("**B**"); lbd.dataset.raw = "**B**"; paneScan();
  rec("m.after", g("sppos").textContent);
  // two calls alike but for their ids, the first's result coming as the
  // oldest goes: the first stays the one browsed to
  g("chat").innerHTML = ""; cur = 14;
  var q0 = addMsg("assistant"); toolBox(q0, { id: "z0", function: { name: "zz", arguments: "{}" } });
  var q1 = addMsg("assistant");
  toolBox(q1, { id: "p1", function: { name: "read_file", arguments: JSON.stringify({ path: "q" }) } });
  toolBox(q1, { id: "p2", function: { name: "read_file", arguments: JSON.stringify({ path: "q" }) } });
  paneTab("tools"); paneGo(-2); paneGo(1); rec("p.before", g("sppos").textContent);
  g("chat").removeChild(q0.parentNode); apiMsg({ role: "tool", tool_call_id: "p1", content: "R1" }); paneScan();
  rec("p.after", g("sppos").textContent + " " + flat(g("spbody")));
  // finished calls alike (no ids): C1 gone, the C2 browsed to stays C2
  g("chat").innerHTML = ""; cur = 15;
  var c1 = addMsg("assistant"); toolDone(toolFold(c1, "run_command", JSON.stringify({ command: "ls" })), "r1", false);
  var c2 = addMsg("assistant"); toolDone(toolFold(c2, "run_command", JSON.stringify({ command: "ls" })), "r2", false);
  var c3 = addMsg("assistant"); toolDone(toolFold(c3, "run_command", JSON.stringify({ command: "ls" })), "r3", false);
  paneTab("tools"); paneGo(-2); paneGo(1); rec("c.before", g("sppos").textContent);
  g("chat").removeChild(c1.parentNode); paneScan(); rec("c.after", g("sppos").textContent + " " + flat(g("spbody")));
  // a history replaced, its first turn gone: finished messages do not grow
  // ([Q, A, QQ, AA, QQQ, AAA], QQ browsed to, then without Q and A: QQ)
  g("chat").innerHTML = ""; cur = 16;
  var h1 = userMsg("Q"), h2 = aiMsg("A", 0); userMsg("QQ"); aiMsg("AA", 0); userMsg("QQQ"); aiMsg("AAA", 0);
  paneTab("msgs"); paneGo(-2); paneGo(1); paneGo(1); rec("h.before", g("sppos").textContent);
  g("chat").removeChild(h1.parentNode); g("chat").removeChild(h2.parentNode); paneScan();
  rec("h.after", g("sppos").textContent + " " + flat(g("spbody")));
  // a reply that renders to nothing ("---") is still one
  g("chat").innerHTML = ""; cur = 17; aiMsg("first", 0); aiMsg("---", 0); paneTab("msgs"); rec("e.count", g("sppos").textContent);
  // pending calls alike without ids, the oldest dropped: C2 stays C2
  g("chat").innerHTML = ""; cur = 18;
  var e1 = addMsg("assistant"); toolBox(e1, { function: { name: "run_command", arguments: JSON.stringify({ command: "ls" }) } });
  var e2 = addMsg("assistant"); toolBox(e2, { function: { name: "run_command", arguments: JSON.stringify({ command: "ls" }) } });
  var e3 = addMsg("assistant"); toolBox(e3, { function: { name: "run_command", arguments: JSON.stringify({ command: "ls" }) } });
  paneTab("tools"); paneGo(-2); paneGo(1); rec("i.before", g("sppos").textContent);
  g("chat").removeChild(e1.parentNode); paneScan(); rec("i.after", g("sppos").textContent);
  // a call taken in order by a result without an id is not taken again by
  // its id: A's id-less result, then A's id'd one, then B's id-less one
  g("chat").innerHTML = ""; cur = 19;
  var f1 = addMsg("assistant");
  toolBox(f1, { id: "A", function: { name: "t", arguments: JSON.stringify({ k: 1 }) } });
  toolBox(f1, { id: "B", function: { name: "t", arguments: JSON.stringify({ k: 2 }) } });
  apiMsg({ role: "tool", content: "FIRST" }); apiMsg({ role: "tool", tool_call_id: "A", content: "AGAIN" }); apiMsg({ role: "tool", content: "FORB" });
  paneTab("tools"); paneGo(-2); rec("f.a", flat(g("spbody"))); paneGo(1); rec("f.b", flat(g("spbody"))); paneGo(1); rec("f.c", flat(g("spbody")));
  // an API session's history replaced by a shorter one alike
  // ([Q,A,Q,A,Q,A] → [Q,A,Q,A]): the messages' numbers keep the second Q
  function api(list, first) { g("chat").innerHTML = ""; list.forEach(function (m, i) { apiMsg(m); paneSeq("a" + (first + i)); }); }
  cur = null; apiCur = 5;
  api([{ role: "user", content: "Q" }, { role: "assistant", content: "A" }, { role: "user", content: "Q" }, { role: "assistant", content: "A" }, { role: "user", content: "Q" }, { role: "assistant", content: "A" }], 0);
  paneTab("msgs"); paneGo(-2); paneGo(1); paneGo(1); rec("k.before", g("sppos").textContent);
  api([{ role: "user", content: "Q" }, { role: "assistant", content: "A" }, { role: "user", content: "Q" }, { role: "assistant", content: "A" }], 0); paneScan();
  rec("k.after", g("sppos").textContent);
  // … and its oldest two dropped (first = 2): the same second Q, now first
  api([{ role: "user", content: "Q" }, { role: "assistant", content: "A" }], 2); paneScan();
  rec("k.dropped", g("sppos").textContent);
  // … a client dropping an earlier turn itself (first stays 0): the
  // numbers name others now — QQ is found by lining up
  api([{ role: "user", content: "Q" }, { role: "assistant", content: "A" }, { role: "user", content: "QQ" }, { role: "assistant", content: "AA" }, { role: "user", content: "QQQ" }, { role: "assistant", content: "AAA" }], 0); apiCur = 6; paneScan();
  paneTab("msgs"); paneGo(-2); paneGo(1); paneGo(1); rec("d.before", g("sppos").textContent);
  api([{ role: "user", content: "QQ" }, { role: "assistant", content: "AA" }, { role: "user", content: "QQQ" }, { role: "assistant", content: "AAA" }], 0); paneScan();
  rec("d.after", g("sppos").textContent + " " + flat(g("spbody")));
  // [Q,A,X,Y,X,Y], the first X browsed to; the client drops Q and A:
  // the second X carries its number now, but not its neighbours
  api([{ role: "user", content: "Q" }, { role: "assistant", content: "A" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }], 0); apiCur = 7; paneScan();
  paneTab("msgs"); paneGo(-2); paneGo(1); paneGo(1); rec("n.before", g("sppos").textContent);
  api([{ role: "user", content: "X" }, { role: "assistant", content: "Y" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }], 0); paneScan();
  rec("n.after", g("sppos").textContent);
  // [Q,A,X,Y,X,Y,X,Y], the middle X (a4) browsed to; the client sends
  // [X,Y,X,Y,X,Y]: a4 is another X among the same neighbours — the whole
  // overlap decides, and the browsed X is the second
  api([{ role: "user", content: "Q" }, { role: "assistant", content: "A" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }], 0); apiCur = 9; paneScan();
  paneTab("msgs"); paneGo(-2); for (var q = 0; q < 4; q++) paneGo(1); rec("o.before", g("sppos").textContent);
  api([{ role: "user", content: "X" }, { role: "assistant", content: "Y" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }, { role: "user", content: "X" }, { role: "assistant", content: "Y" }], 0); paneScan();
  rec("o.after", g("sppos").textContent);
  // a box scrolled down stays so when the item moves up (the oldest gone),
  // and starts at the top when another item takes the place
  var big = []; for (var q = 0; q < 300; q++) big.push("line " + q);
  api([{ role: "user", content: "old" }, { role: "assistant", content: big.join(NL) }, { role: "user", content: "next" }], 0); apiCur = 8; paneScan();
  paneTab("msgs"); paneGo(-2); paneGo(1); var sb = g("spbody").querySelector(".sbox"); sb.scrollTop = 500; var st0 = sb.scrollTop;
  api([{ role: "assistant", content: big.join(NL) }, { role: "user", content: "next" }], 1); paneScan();
  rec("s.kept", g("sppos").textContent + " " + (g("spbody").querySelector(".sbox").scrollTop === st0 && st0 > 0));
  apiCur = null;
  // this browser's chat: two long replies alike — the one moved to starts
  // at the top, not where the other was scrolled
  g("chat").innerHTML = ""; cur = 20; aiMsg(big.join(NL), 0); aiMsg(big.join(NL), 0);
  paneTab("msgs"); paneGo(-2); var sb2 = g("spbody").querySelector(".sbox"); sb2.scrollTop = 500;
  paneGo(1); rec("s.other", g("sppos").textContent + " " + g("spbody").querySelector(".sbox").scrollTop);
  // another conversation: its newest
  paneTab("tools"); paneGo(-2); g("chat").innerHTML = ""; cur = 8;
  var o1 = addMsg("assistant"); toolFold(o1, "x", "{}"); toolFold(o1, "y", "{}"); toolFold(o1, "z", "{}"); paneScan();
  rec("r.other", g("sppos").textContent);
  // attached files the model does not see are named before they are sent
  function said() { var u = g("pending").querySelector(".unseen"); return u ? u.textContent : "(nothing)"; }
  function att(n, m) { return { id: 1, name: n, mime: m, size: 5, pct: 100, err: "", url: "" }; }
  pending = [att("a.png", "image/png"), att("n.txt", "text/plain")]; sees = null; drawPending(); rec("u.unknown", said());
  setSees({ resident: "m", current: "m", sees: false }); rec("u.blind", said());
  setSees({ resident: "m", current: "m", sees: true }); rec("u.sees", said());
  pending = [att("a.png", "image/png"), att("v.mp4", "video/mp4"), att("w.webp", "image/webp")]; drawPending(); rec("u.video", said());
  remCur = 3; drawPending(); rec("u.remote", said()); leaveApi(); rec("u.back", said()); pending = []; drawPending();
  // … and at the messages: a video's always, a picture's as the model turns
  // out to see or not
  g("chat").innerHTML = ""; setSees({ resident: "", current: "m" });
  var um = userMsg("look", [att("a.png", "image/png"), att("v.mp4", "video/mp4")]), un = function () { var u = um.querySelectorAll(".unseen"); return u.length + " " + (u[0] || { textContent: "" }).textContent; };
  rec("u.msg", un()); setSees({ resident: "m", current: "m", sees: false }); rec("u.msgblind", un()); setSees({ resident: "m", current: "m", sees: true }); rec("u.msgsees", un());
  } catch (e) { rec("ERROR", e && e.stack ? e.stack.split(NL).slice(0, 3).join(" | ") : String(e)); }
  var pre = document.createElement("pre"); pre.id = "probe"; pre.style.display = "none"; pre.textContent = R.join(NL); document.body.appendChild(pre);
})();
</script>
</body>"""
open(sys.argv[2], "w", encoding="utf-8").write(page.replace("</body>", probe, 1))
PY

timeout 60 "$CHROME" --headless --disable-gpu --no-sandbox --virtual-time-budget=3000 --dump-dom "file://$WORK/page.html" 2>/dev/null >"$WORK/dom.html"
python3 - "$WORK/dom.html" >"$WORK/probe.txt" <<'PY'
import sys, html, re
d = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'<pre id="probe"[^>]*>(.*?)</pre>', d, re.S)
print(html.unescape(m.group(1)) if m else "")
PY
FAILS=0
want() { if grep -qxF -- "$1" "$WORK/probe.txt"; then echo "  PASS $2"; else echo "  FAIL $2: want '$1', got '$(grep -F -- "${1%%=*}=" "$WORK/probe.txt" | head -1)'"; FAILS=$((FAILS + 1)); fi; }
[ -s "$WORK/probe.txt" ] || { echo "  FAIL: the page's probe did not run"; exit 1; }
want "think.pos=2 / 2" "Thinking opens on its newest"
want "think.newest=Thinking…LIVE-THOUGHT" "… the one still streaming"
want "think.first=ThoughtsFIRST-THOUGHT" "« goes to the first"
want "tools.pos=3 / 3" "Tool calls: the chat's, the API session's and the ncode session's"
want "tools.newest=Commandrun_command(make)✗ Output (failed)make: no targets" "a failed ncode call: its line over its output, marked"
want "tools.first=Command · run_commandls -la /tmp/demoOutputtotal 8 a.txt" "a run_command: the command itself over its output"
want "tools.next=Command · read_file{   \"path\": \"a.txt\" }OutputHELLO" "an API call: its arguments, with the result that came after"
want "msgs.pos=2 / 2" "Messages: the user's and the reply"
want "msgs.first=Youlist the files" "… the user's"
want "msgs.newest=AIDone: two files." "… the reply, rendered"
for t in think tools msgs; do
    want "$t.lastoff=true" "$t: › » off at the newest"
    want "$t.firstoff=true" "$t: « ‹ off at the first"
    want "$t.stays=1 / $( [ $t = tools ] && echo 3 || echo 2 )" "$t: ‹ at the first stays"
done
want "tools.boxes=2" "a tool call is two boxes"
want "tools.scroll=auto,auto" "… each scrolls on its own"
want "log=|none|none" "Log: the log, not the item view"
want "r.A=Command · read_file{   \"path\": \"a\" }✗ Output (failed)boom" "API results matched by call id (B, A): A's failure is A's, marked"
want "r.B=Command · read_file{   \"path\": \"b\" }OutputOUT-B" "… and B's output is B's"
want "r.C=Command · deploy{   \"command\": \"make\",   \"target\": \"staging\" }Output(no result yet)" "another tool's \"command\": its arguments whole"
want "r.stray=Command · Tool result · 5 characters(none)OutputSTRAY" "a result whose id names no call shown is its own item"
want "r.proto=Command · Tool result · 5 characters(none)OutputPROTO" "an id like \"toString\" is just an id: its own item"
want "r.big=Command · write_file{BIG … (5,000 more bytes not sent)Outputwrote" "arguments ncode cut short say so"
want "r.remote=echo one
echo two" "an ncode session's command whole, all its lines"
want "r.running=Command · run_commandtrueOutput(running…)" "a running call's output …"
want "r.done=Command · run_commandtrue✗ Output (failed)(failed…)" "… drawn again when its result comes (the same length)"
want "r.kept=same" "an item browsed to stays itself when one before it goes"
want "r.other=3 / 3" "another conversation opens on its newest"
want "u.blind=The model does not see a.png: it learns only the name, type and size." "a picture for a model that sees none: said beside the file"
want "u.sees=(nothing)" "… not for one that sees"
want "u.unknown=(nothing)" "… nor before the model is loaded"
want "u.video=The model does not see v.mp4, w.webp: it learns only the name, type and size." "video and other picture types: no model sees them"
want "u.remote=(nothing)" "a remote session's files are its agent's matter"
want "u.back=The model does not see v.mp4, w.webp: it learns only the name, type and size." "… said again back in the chat"
want "u.msg=1 The model does not see v.mp4: it learns only the name, type and size." "a message with a video says so, the model not loaded yet"
want "u.msgblind=1 The model does not see a.png, v.mp4: it learns only the name, type and size." "… and of its picture, once the model is there and blind"
want "u.msgsees=1 The model does not see v.mp4: it learns only the name, type and size." "… or not, when it sees"
want "x.before=2 / 4" "identical items: the first X browsed to …"
want "x.after=1 / 3" "… stays the first X when the item before it goes"
want "y.before=11 / 71" "a run of 70 alike, the 11th browsed to …"
want "y.after=10 / 70" "… stays that copy when the oldest goes (no cap on the lining up)"
want "z.before=4 / 6" "alike turns, the second reply browsed to …"
want "z.after=4 / 6" "… stays put while the newest reply grows"
want "w.before=3 / 5" "[A, X, A, X, B], the third browsed to …"
want "w.after=3 / 5" "… stays the third when a call before it gets its result"
want "m.before=2 / 4" "[OLD, X, X, **B], the first X browsed to …"
want "m.after=1 / 3" "… stays the first X when OLD goes and **B renders as it completes"
want "p.before=2 / 3" "two calls alike but for their ids, the first browsed to …"
want "p.after=1 / 2 Command · read_file{   \"path\": \"q\" }OutputR1" "… stays the first (its result come) when the oldest goes"
want "c.after=1 / 2 Command · run_commandlsOutputr2" "finished calls alike: the one browsed to stays itself when one before it goes"
want "h.before=3 / 6" "a history: QQ browsed to …"
want "h.after=1 / 4 YouQQ" "… stays QQ when the first turn goes (finished messages do not grow)"
want "e.count=2 / 2" "a reply that renders to nothing is still listed"
want "k.before=3 / 6" "an API session: the second Q browsed to …"
want "k.after=3 / 4" "… stays the second Q when the history is replaced by a shorter one alike"
want "k.dropped=1 / 2" "… and when the oldest two are dropped (by the server's message numbers)"
want "d.before=3 / 6" "a client's history: QQ browsed to …"
want "d.after=1 / 4 YouQQ" "… stays QQ when the client drops the first turn itself (numbers reused: checked)"
want "n.before=3 / 6" "[Q,A,X,Y,X,Y], the first X browsed to …"
want "n.after=1 / 4" "… stays that X when the client drops Q and A (a reused number's neighbours checked)"
want "s.kept=1 / 2 true" "a box scrolled down stays so when its item moves up"
want "o.before=5 / 8" "[Q,A,X,Y,X,Y,X,Y], the middle X browsed to …"
want "o.after=3 / 6" "… stays that X when the client drops Q and A (the whole overlap checked)"
want "s.other=2 / 2 0" "two long replies alike in this browser's chat: the other starts at the top"
want "i.before=2 / 3" "pending calls alike without ids, C2 browsed to …"
want "i.after=1 / 2" "… stays C2 when the oldest is dropped"
want "f.a=Command · t{   \"k\": 1 }OutputFIRST" "a result in order takes A …"
want "f.b=Command · t{   \"k\": 2 }OutputFORB" "… B gets the next one in order, not A's id'd one"
want "f.c=Command · Tool result · 5 characters(none)OutputAGAIN" "… which, A taken, is an item of its own"
[ "$FAILS" = 0 ] && { echo "webui_pane_test: PASS"; exit 0; }
echo "webui_pane_test: $FAILS failure(s)"; exit 1
