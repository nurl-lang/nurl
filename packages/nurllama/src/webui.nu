// packages/nurllama/src/webui.nu — the embedded web chat UI.
//
// A single self-contained page (no external requests — CSP-friendly)
// served at `/` to browsers. It talks to the /web/* endpoints: the chat
// streams (/web/chat/stream: reasoning in a fold-away block, then the
// answer, with a Stop button), the model menu loads another model
// (/web/models, /web/model), a dialog lists a Hugging Face repo's GGUF
// files and downloads one through hub (/web/hf/files, /web/pull), and a
// resizable, hideable drawer on the right shows the server's live log
// (/web/log). It
// carries the per-client GUID in the `nl_client` cookie the server
// sets, and (when the server was started with token auth) prompts for
// the token once and sends it as a Bearer header on every request.
//
// The markup avoids backtick, backslash and dollar characters so it
// embeds cleanly in a NURL backtick string (a backtick the markdown
// renderer needs is String.fromCharCode(96)).

@ webui_html → s {
    ^ `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>nurllama</title>
<link rel="icon" type="image/svg+xml" href="/favicon.svg">
<style>
  :root { color-scheme: dark; --bg:#0e1116; --panel:#12161d; --line:#232833; --muted:#7a8798;
          --text:#e6e6e6; --accent:#139c8c; --ok:#3fb950; --warn:#d29922; --err:#f85149; --logw:380px; }
  * { box-sizing: border-box; }
  body { margin:0; font:15px/1.55 system-ui,-apple-system,Segoe UI,Roboto,sans-serif; display:flex;
         height:100vh; background:var(--bg); color:var(--text); overflow:hidden; }
  button { font:inherit; color:inherit; }
  #side { width:250px; flex:none; border-right:1px solid var(--line); display:flex; flex-direction:column; background:var(--panel); }
  #side h1 { font-size:15px; margin:0; padding:12px 16px; border-bottom:1px solid var(--line); letter-spacing:.3px; display:flex; align-items:center; gap:9px; }
  #newbtn { margin:12px; padding:9px; border:1px solid #2b3543; border-radius:8px; background:#182030; cursor:pointer; }
  #newbtn:hover { background:#1e2838; }
  #convs { overflow-y:auto; flex:1; }
  .conv { padding:9px 16px; cursor:pointer; border-bottom:1px solid #1a1f27; white-space:nowrap; overflow:hidden;
          text-overflow:ellipsis; color:#c3ccd8; display:flex; gap:6px; align-items:center; }
  .conv span { flex:1; overflow:hidden; text-overflow:ellipsis; }
  .conv .del { visibility:hidden; border:none; background:none; color:var(--muted); cursor:pointer; padding:0 4px; }
  .conv:hover .del { visibility:visible; }
  .conv:hover { background:#171d26; } .conv.active { background:#1e2836; color:#fff; }
  #main { flex:1; display:flex; flex-direction:column; min-width:0; }
  #bar { display:flex; gap:10px; align-items:center; padding:8px 14px; border-bottom:1px solid var(--line); background:var(--panel); }
  #modelsel { flex:0 1 460px; min-width:0; padding:6px 8px; border-radius:8px; border:1px solid #2b3543; background:#0f141b; color:var(--text); font:inherit; }
  #status { color:var(--muted); font-size:13px; flex:1; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  #status .dot { display:inline-block; width:8px; height:8px; border-radius:50%; margin-right:6px; background:var(--muted); }
  #status.ok .dot { background:var(--ok); } #status.busy .dot { background:var(--warn); animation:pulse 1s infinite; } #status.err .dot { background:var(--err); }
  @keyframes pulse { 50% { opacity:.3; } }
  .btn { padding:6px 12px; border:1px solid #2b3543; border-radius:8px; background:#182030; cursor:pointer; font-size:13px; white-space:nowrap; }
  .btn:hover { background:#1e2838; } .btn:disabled { opacity:.5; cursor:default; }
  .btn.primary { background:var(--accent); border-color:var(--accent); color:#fff; }
  #logbtn .badge { background:var(--accent); color:#fff; border-radius:9px; padding:0 6px; font-size:11px; margin-left:4px; }
  #chat { flex:1; overflow-y:auto; padding:24px; }
  .msg { max-width:800px; margin:0 auto 18px; display:flex; gap:12px; }
  .msg .who { flex:none; width:30px; height:30px; border-radius:6px; font-size:12px; display:flex; align-items:center; justify-content:center; font-weight:600; }
  .msg.user .who { background:#2b4a6f; } .msg.assistant .who { background:#2f5d43; }
  .msg .col { flex:1; min-width:0; padding-top:3px; }
  .msg.user .body { white-space:pre-wrap; }
  .body p { margin:0 0 10px; } .body ul,.body ol { margin:0 0 10px; padding-left:22px; }
  .body h1,.body h2,.body h3,.body h4 { margin:14px 0 8px; font-size:16px; }
  .body pre { background:#0a0d12; border:1px solid var(--line); border-radius:8px; padding:10px 12px; overflow-x:auto; font-size:13px; }
  .body code { font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-size:13px; }
  .body :not(pre) > code { background:#1b2230; padding:1px 5px; border-radius:4px; }
  details.think { margin:0 0 10px; border-left:3px solid #3b4658; padding:2px 0 2px 12px; color:#9aa6b6; font-size:14px; }
  details.think summary { cursor:pointer; color:var(--muted); font-size:13px; list-style:none; user-select:none; }
  details.think summary::before { content:"▸  "; }
  details.think[open] summary::before { content:"▾  "; }
  details.think .tbody { white-space:pre-wrap; margin-top:6px; }
  .tool { border:1px solid #3a3150; background:#17131f; border-radius:8px; padding:8px 10px; margin:0 0 10px; font-size:13px; }
  .tool b { color:#b392f0; }
  .stats { color:var(--muted); font-size:12px; margin-top:4px; }
  .cursor::after { content:"▍"; animation:pulse 1s infinite; color:var(--muted); }
  .errtxt { color:var(--err); }
  #composer { border-top:1px solid var(--line); padding:12px 14px; }
  #composer .row { max-width:828px; margin:0 auto; display:flex; gap:10px; align-items:flex-end; }
  #inp { flex:1; resize:none; padding:10px 12px; border-radius:8px; font:inherit; border:1px solid #2b3543; background:var(--panel); color:var(--text); max-height:40vh; }
  #composer .opts { max-width:828px; margin:6px auto 0; display:flex; gap:16px; color:var(--muted); font-size:13px; align-items:center; }
  #composer label { cursor:pointer; user-select:none; }
  #send { padding:10px 18px; border:none; border-radius:8px; background:var(--accent); color:#fff; cursor:pointer; }
  #send.stop { background:#6e2a2a; }
  #empty { color:var(--muted); text-align:center; margin-top:20vh; }
  #log { width:var(--logw); flex:none; border-left:1px solid var(--line); background:#0b0e13; display:flex; flex-direction:column; position:relative; }
  #log.hidden { display:none; }
  #loghandle { position:absolute; left:-4px; top:0; bottom:0; width:8px; cursor:ew-resize; z-index:2; }
  #loghandle:hover { background:rgba(22,184,165,.35); }
  #loghead { display:flex; align-items:center; gap:8px; padding:8px 10px; border-bottom:1px solid var(--line); font-size:13px; color:var(--muted); }
  #loghead b { color:var(--text); flex:1; font-weight:600; }
  #loglines { flex:1; overflow-y:auto; padding:6px 10px; font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; }
  .ll { white-space:pre-wrap; word-break:break-word; padding:1px 0; border-bottom:1px solid #12161d; }
  .ll .t { color:#56606e; margin-right:6px; } .ll.err { color:var(--err); } .ll.ok { color:#7ee2a8; } .ll.gen { color:#9ecbff; }
  #toasts { position:fixed; right:16px; bottom:16px; display:flex; flex-direction:column; gap:8px; z-index:20; pointer-events:none; }
  .toast { background:#1b2330; border:1px solid #2b3543; border-radius:8px; padding:8px 12px; font-size:13px; max-width:420px;
           box-shadow:0 6px 20px rgba(0,0,0,.4); opacity:.97; transition:opacity .4s; pointer-events:auto; cursor:pointer; }
  .toast.err { border-color:#6e2a2a; }
  #modal { position:fixed; inset:0; background:rgba(0,0,0,.55); display:none; align-items:center; justify-content:center; z-index:30; }
  #modal.show { display:flex; }
  #dlg { width:min(720px,94vw); max-height:86vh; display:flex; flex-direction:column; background:var(--panel); border:1px solid #2b3543; border-radius:12px; }
  #dlg h2 { margin:0; padding:14px 16px; font-size:16px; border-bottom:1px solid var(--line); display:flex; }
  #dlg h2 span { flex:1; }
  #dlg .body2 { padding:14px 16px; overflow-y:auto; }
  #dlg input { width:100%; padding:8px 10px; border-radius:8px; border:1px solid #2b3543; background:#0f141b; color:var(--text); font:inherit; }
  #dlg .hint { color:var(--muted); font-size:12px; margin:6px 0 12px; }
  .frow { display:flex; align-items:center; gap:10px; padding:7px 4px; border-bottom:1px solid #1a1f27; font-size:14px; }
  .frow span { flex:1; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; } .frow small { color:var(--muted); }
  #pbar { height:8px; background:#0a0d12; border-radius:4px; overflow:hidden; margin:10px 0 4px; }
  #pbar div { height:100%; width:0; background:var(--accent); transition:width .4s; }
  #ptext { color:var(--muted); font-size:13px; }
  #sysmodal { position:fixed; inset:0; background:rgba(0,0,0,.55); display:none; align-items:center; justify-content:center; z-index:30; }
  #sysmodal.show { display:flex; }
  #sysdlg { width:min(720px,94vw); max-height:86vh; display:flex; flex-direction:column; background:var(--panel); border:1px solid #2b3543; border-radius:12px; }
  #sysdlg h2 { margin:0; padding:14px 16px; font-size:16px; border-bottom:1px solid var(--line); display:flex; }
  #sysdlg h2 span { flex:1; }
  #sysdlg .body2 { padding:14px 16px; display:flex; flex-direction:column; gap:10px; overflow-y:auto; min-height:0; }
  #systxt { width:100%; min-height:min(220px,35vh); resize:vertical; padding:10px 12px; border-radius:8px; border:1px solid #2b3543; background:#0f141b; color:var(--text); font:inherit; }
  #sysdlg .hint { color:var(--muted); font-size:12px; }
  #sysbtn.on { border-color:var(--accent); }
</style>
</head>
<body>
  <div id="side">
    <h1><img src="/favicon.svg" alt="" width="22" height="22"> nurllama</h1>
    <button id="newbtn" onclick="newChat()">+ New chat</button>
    <div id="convs"></div>
  </div>
  <div id="main">
    <div id="bar">
      <select id="modelsel" onchange="pickModel(this.value)" title="Model"></select>
      <button class="btn" onclick="openDl()" title="Download a GGUF model from Hugging Face">Download…</button>
      <button class="btn" id="sysbtn" onclick="openSys()" title="Your own system prompt, for every chat in this browser">System prompt…</button>
      <div id="status"><span class="dot"></span><span id="stxt">connecting…</span></div>
      <button class="btn" id="logbtn" onclick="toggleLog()" title="Live log (L)">Log<span class="badge" id="logbadge" style="display:none"></span></button>
    </div>
    <div id="chat"><div id="empty">Start a conversation.</div></div>
    <div id="composer">
      <div class="row">
        <textarea id="inp" rows="1" placeholder="Message the model…  (Enter sends, Shift+Enter new line)" onkeydown="onKey(event)" oninput="grow()"></textarea>
        <button id="send" onclick="sendOrStop()">Send</button>
      </div>
      <div class="opts">
        <label><input type="checkbox" id="think" onchange="saveOpts()"> Think (stream the model's reasoning)</label>
        <label>Max tokens <select id="maxtok" onchange="saveOpts()"><option>1024</option><option>4096</option><option selected>8192</option><option>32768</option></select></label>
      </div>
    </div>
  </div>
  <div id="log" class="hidden">
    <div id="loghandle"></div>
    <div id="loghead"><b>Live log</b><button class="btn" onclick="clearLog()">Clear</button><button class="btn" onclick="toggleLog()" title="Hide (L)">Hide</button></div>
    <div id="loglines"></div>
  </div>
  <div id="toasts"></div>
  <div id="modal" onclick="if (event.target === this) closeDl()">
    <div id="dlg">
      <h2><span>Download a model</span><button class="btn" onclick="closeDl()">Close</button></h2>
      <div class="body2">
        <input id="repo" placeholder="org/repo  (e.g. unsloth/Qwen3.5-2B-GGUF)  or  org/repo/file.gguf  or a URL" onkeydown="if (event.key === 'Enter') listFiles()">
        <div class="hint">A repository lists its GGUF files; a file reference or URL downloads directly. Files land in the shared hub cache (~/.nurl/models) and appear in the model menu.</div>
        <div style="display:flex; gap:8px"><button class="btn primary" onclick="listFiles()">List files</button><button class="btn" onclick="pullRef(val('repo'))">Download this reference</button></div>
        <div id="pull" style="display:none">
          <div id="pbar"><div></div></div><div id="ptext"></div>
        </div>
        <div id="files" style="margin-top:12px"></div>
      </div>
    </div>
  </div>
  <div id="sysmodal" onclick="if (event.target === this) closeSys()">
    <div id="sysdlg">
      <h2><span>System prompt</span><button class="btn" onclick="closeSys()">Close</button></h2>
      <div class="body2">
        <textarea id="systxt" placeholder="e.g. You are a concise assistant. Answer in Finnish."></textarea>
        <div class="hint" id="syserr" style="color:var(--err); display:none"></div>
        <div class="hint">Yours alone: stored on the server for this browser, and sent as the system turn of every chat you start or continue — the next message of an open conversation already uses it. Empty = none.</div>
        <div style="display:flex; gap:8px"><button class="btn primary" id="syssave" onclick="saveSys()">Save</button><button class="btn" id="sysclear" onclick="g('systxt').value = ''; saveSys()">Clear</button></div>
      </div>
    </div>
  </div>
<script>
  var NL = String.fromCharCode(10), BT = String.fromCharCode(96), FENCE = BT + BT + BT;
  var cur = null, busy = false, loading = false, ctl = null, models = [], current = "", logSeq = 0, unread = 0, pullTimer = null;

  function g(id) { return document.getElementById(id); }
  function val(id) { return g(id).value.trim(); }
  function tok() { return localStorage.getItem("nl_token") || ""; }
  function hdr() { var h = { "Content-Type": "application/json" }; if (tok()) h["Authorization"] = "Bearer " + tok(); return h; }
  async function raw(method, url, body, signal) {
    var opt = { method: method, headers: hdr(), signal: signal };
    if (body) opt.body = JSON.stringify(body);
    var r = await fetch(url, opt);
    if (r.status === 401) {
      var t = prompt("This server requires a token:");
      if (t) { localStorage.setItem("nl_token", t.trim()); return raw(method, url, body, signal); }
      throw new Error("unauthorized");
    }
    if (!r.ok) {
      var msg = "http " + r.status;
      try { var e = await r.json(); if (e && e.error) msg = (typeof e.error === "string") ? e.error : (e.error.message || msg); } catch (ignored) {}
      throw new Error(msg);
    }
    return r;
  }
  async function api(method, url, body) { var r = await raw(method, url, body); return r.json(); }
  function el(tag, cls, txt) { var e = document.createElement(tag); if (cls) e.className = cls; if (txt !== undefined) e.textContent = txt; return e; }
  function esc(s) { return s.split("&").join("&amp;").split("<").join("&lt;").split(">").join("&gt;"); }
  function human(n) { if (!n) return ""; var u = ["B","KB","MB","GB","TB"], i = 0; while (n >= 1024 && i < 4) { n /= 1024; i++; } return n.toFixed(i ? 1 : 0) + " " + u[i]; }
  function base(p) { var a = p.split("/"); return a[a.length - 1]; }

  // ── a small markdown renderer (no regular expressions) ──
  function inline(s) {
    var parts = s.split(BT), out = "";
    for (var i = 0; i < parts.length; i++) {
      if (i % 2 === 1 && i < parts.length - 1) { out += "<code>" + esc(parts[i]) + "</code>"; continue; }
      var t = esc(i % 2 === 1 ? BT + parts[i] : parts[i]), b = t.split("**");
      t = "";
      for (var j = 0; j < b.length; j++) t += (j % 2 === 1 && j < b.length - 1) ? "<b>" + b[j] + "</b>" : (j % 2 === 1 ? "**" + b[j] : b[j]);
      out += t;
    }
    return out;
  }
  function md(src) {
    var lines = src.split(NL), html = "", i = 0, para = [], list = null;
    function flush() { if (para.length) { html += "<p>" + para.map(inline).join("<br>") + "</p>"; para = []; } if (list) { html += "</" + list + ">"; list = null; } }
    while (i < lines.length) {
      var l = lines[i], tl = l.trim();
      if (tl.startsWith(FENCE)) {
        flush(); var code = []; i++;
        while (i < lines.length && !lines[i].trim().startsWith(FENCE)) { code.push(lines[i]); i++; }
        html += "<pre><code>" + esc(code.join(NL)) + "</code></pre>"; i++; continue;
      }
      if (tl.startsWith("<tool_call>")) {
        flush(); var call = []; var first = tl.slice(11), rest = "";
        var ce = first.indexOf("</tool_call>");
        if (ce >= 0) { call.push(first.slice(0, ce)); rest = first.slice(ce + 12); }
        else {
          if (first) call.push(first);
          i++;
          while (i < lines.length && lines[i].indexOf("</tool_call>") < 0) { call.push(lines[i]); i++; }
          if (i < lines.length) { var parts = lines[i].split("</tool_call>"); if (parts[0].trim()) call.push(parts[0]); rest = parts.slice(1).join("</tool_call>"); }
        }
        html += "<div class='tool'><b>tool call</b><pre><code>" + esc(call.join(NL).trim()) + "</code></pre></div>";
        if (rest.trim() && i < lines.length) { lines[i] = rest; } else { i++; }
        continue;
      }
      var h = 0; while (h < tl.length && tl[h] === "#") h++;
      if (h > 0 && h < 5 && tl[h] === " ") { flush(); html += "<h" + h + ">" + inline(tl.slice(h + 1)) + "</h" + h + ">"; i++; continue; }
      var bullet = tl.startsWith("- ") || tl.startsWith("* "), num = 0;
      while (num < tl.length && tl[num] >= "0" && tl[num] <= "9") num++;
      var ord = num > 0 && tl[num] === "." && tl[num + 1] === " ";
      if (bullet || ord) {
        if (para.length) { html += "<p>" + para.map(inline).join("<br>") + "</p>"; para = []; }
        var want = bullet ? "ul" : "ol";
        if (list !== want) { if (list) html += "</" + list + ">"; html += "<" + want + ">"; list = want; }
        html += "<li>" + inline(bullet ? tl.slice(2) : tl.slice(num + 2)) + "</li>"; i++; continue;
      }
      if (!tl) { flush(); i++; continue; }
      if (list) { html += "</" + list + ">"; list = null; }
      para.push(l); i++;
    }
    flush();
    return html;
  }

  // ── chat ──
  function addMsg(role) {
    var e = g("empty"); if (e) e.remove();
    var m = el("div", "msg " + role);
    m.appendChild(el("div", "who", role === "user" ? "You" : "AI"));
    var col = el("div", "col"); m.appendChild(col);
    g("chat").appendChild(m);
    return col;
  }
  function userMsg(text) { var c = addMsg("user"); c.appendChild(el("div", "body", text)); scroll(true); }
  function aiMsg(text) { var c = addMsg("assistant"); var b = el("div", "body"); b.innerHTML = md(text); c.appendChild(b); return c; }
  function scroll(force) { var c = g("chat"); if (force || c.scrollHeight - c.scrollTop - c.clientHeight < 120) c.scrollTop = c.scrollHeight; }

  async function loadConvs() {
    var list = await api("GET", "/web/conversations"), box = g("convs");
    box.innerHTML = "";
    list.forEach(function (c) {
      var d = el("div", "conv" + (c.id === cur ? " active" : ""));
      d.appendChild(el("span", "", c.title || "New chat"));
      var x = el("button", "del", "×"); x.title = "Delete";
      x.onclick = async function (ev) { ev.stopPropagation(); if (busy) return; if (!confirm("Delete this conversation?")) return; await api("DELETE", "/web/conversations/" + c.id); if (cur === c.id) newChat(); else loadConvs(); };
      d.appendChild(x);
      d.onclick = function () { if (!busy) openConv(c.id); };
      box.appendChild(d);
    });
  }
  async function openConv(id) {
    cur = id;
    var msgs = await api("GET", "/web/conversations/" + id + "/messages");
    g("chat").innerHTML = "";
    msgs.forEach(function (m) { if (m.role === "user") userMsg(m.content); else aiMsg(m.content); });
    scroll(true); loadConvs();
  }
  function newChat() { if (busy) return; cur = null; g("chat").innerHTML = "<div id='empty'>Start a conversation.</div>"; loadConvs(); g("inp").focus(); }
  function onKey(e) { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); sendOrStop(); } }
  function grow() { var t = g("inp"); t.style.height = "auto"; t.style.height = Math.min(t.scrollHeight, window.innerHeight * 0.4) + "px"; }
  function setBusy(b) { busy = b; var s = g("send"); s.textContent = b ? "Stop" : "Send"; s.className = b ? "stop" : ""; g("modelsel").disabled = b; document.querySelectorAll(".usebtn").forEach(function (u) { u.disabled = b; }); }
  function sendOrStop() { if (busy) { if (ctl) ctl.abort(); return; } if (loading) return; send(); }

  async function send() {
    var text = val("inp"); if (!text) return;
    if (!current) { toast("Pick a model first.", true); return; }
    g("inp").value = ""; grow();
    userMsg(text);
    var col = addMsg("assistant");
    var think = null, tbody = null, body = el("div", "body cursor"); col.appendChild(body);
    var answer = "", reasoning = "", t0 = performance.now(), firstTok = 0, ntok = 0;
    setBusy(true); status("busy", "generating…");
    ctl = new AbortController();
    try {
      var r = await raw("POST", "/web/chat/stream", { conversation_id: cur, content: text, think: g("think").checked, max_tokens: +g("maxtok").value }, ctl.signal);
      var rd = r.body.getReader(), dec = new TextDecoder(), buf = "", done = null;
      for (;;) {
        var x = await rd.read(); if (x.done) break;
        buf += dec.decode(x.value, { stream: true });
        var k;
        while ((k = buf.indexOf(NL)) >= 0) {
          var line = buf.slice(0, k); buf = buf.slice(k + 1);
          if (!line.trim()) continue;
          var f = JSON.parse(line);
          if (f.error) throw new Error(f.error);
          if (f.t === "start") { if (f.conversation_id >= 0 && cur !== f.conversation_id) { cur = f.conversation_id; loadConvs(); } status("busy", "prompt read (" + f.prompt_tokens + " tokens), generating…"); }
          else if (f.t === "think") {
            if (!think) { think = el("details", "think"); think.open = true; think.appendChild(el("summary", "", "Thinking…")); tbody = el("div", "tbody"); think.appendChild(tbody); col.insertBefore(think, body); }
            reasoning += f.d; tbody.textContent = reasoning; ntok++; if (!firstTok) firstTok = performance.now(); scroll();
          } else if (f.t === "text") {
            if (think && think.open && !answer) { think.open = false; think.querySelector("summary").textContent = "Thought for " + ((performance.now() - (firstTok || t0)) / 1000).toFixed(1) + " s"; }
            answer += f.d; body.innerHTML = md(answer); ntok++; if (!firstTok) firstTok = performance.now(); scroll();
          } else if (f.t === "done") { done = f; }
        }
      }
      body.classList.remove("cursor");
      if (think && think.open) { think.open = false; think.querySelector("summary").textContent = "Thoughts"; }
      if (done) {
        var tps = done.gen_ms > 0 ? (done.tokens * 1000 / done.gen_ms).toFixed(1) : "–";
        col.appendChild(el("div", "stats", done.tokens + " tokens · " + tps + " tok/s · prompt " + done.prompt_tokens + " tokens in " + (done.prompt_ms / 1000).toFixed(1) + " s" + (done.finish === "length" ? " · stopped at the token limit" : "")));
      }
      if (!answer && !reasoning) body.innerHTML = "<span class='errtxt'>(no reply)</span>";
    } catch (err) {
      body.classList.remove("cursor");
      if (err.name === "AbortError") col.appendChild(el("div", "stats", "stopped"));
      else { var e = el("div", "errtxt", "error: " + err.message); col.appendChild(e); toast(err.message, true); }
    }
    ctl = null; setBusy(false); refreshStatus(); loadConvs(); g("inp").focus();
  }

  // ── models ──
  async function loadModels() {
    var m = await api("GET", "/web/models");
    models = m.models; current = m.current;
    var sel = g("modelsel"); sel.innerHTML = "";
    if (!current) { var o0 = el("option", "", "— pick a model —"); o0.value = ""; sel.appendChild(o0); }
    var groups = { file: "Models directory", hub: "Hugging Face cache", pulled: "nurllama pull store" }, seen = false;
    ["file", "hub", "pulled"].forEach(function (kind) {
      var list = models.filter(function (x) { return x.kind === kind; });
      if (!list.length) return;
      var g = el("optgroup"); g.label = groups[kind];
      list.forEach(function (x) { var o = el("option", "", x.label + (x.size ? "   (" + human(x.size) + ")" : "")); o.value = x.value; if (x.value === current) { o.selected = true; seen = true; } g.appendChild(o); });
      sel.appendChild(g);
    });
    if (current && !seen) { var o = el("option", "", base(current)); o.value = current; o.selected = true; sel.insertBefore(o, sel.firstChild); }
    sel.title = current;
    refreshStatus(m.resident);
  }
  function refreshStatus(resident) {
    if (resident === undefined) { api("GET", "/web/models").then(function (m) { refreshStatus(m.resident); }).catch(function () {}); return; }
    if (!current) status("err", "no model selected");
    else if (resident === current) status("ok", "ready · " + base(current));
    else status("", base(current) + " · loads on the first message");
  }
  function status(cls, text) { g("status").className = cls; g("stxt").textContent = text; }
  async function pickModel(v) {
    if (!v || v === current) return;
    if (busy) { toast("Wait for the reply to finish (or stop it) before switching models.", true); return; }
    if (loading) { toast("A model is still loading.", true); return; }
    var prev = current;
    loading = true;
    status("busy", "loading " + base(v) + "…"); g("modelsel").disabled = true; g("send").disabled = true;
    if (g("log").classList.contains("hidden")) toast("Loading " + base(v) + " — follow it in the log");
    try { await api("POST", "/web/model", { model: v }); current = v; toast("Model ready: " + base(v)); await loadModels(); }
    catch (e) { toast("Could not load the model: " + e.message, true); current = prev; try { await loadModels(); } catch (e2) {} }
    finally { loading = false; g("modelsel").disabled = false; g("send").disabled = false; }
  }

  // ── downloads ──
  function openDl() { g("modal").classList.add("show"); g("repo").focus(); pollPull(); }
  function closeDl() { g("modal").classList.remove("show"); }
  async function listFiles() {
    var repo = val("repo"); if (!repo) return;
    var box = g("files"); box.innerHTML = "<div class='hint'>listing…</div>";
    try {
      var r = await api("GET", "/web/hf/files?repo=" + encodeURIComponent(repo));
      if (r.error) throw new Error(r.error);
      box.innerHTML = "";
      if (!r.files.length) { box.innerHTML = "<div class='hint'>No GGUF files in " + esc(r.repo) + ".</div>"; return; }
      r.files.forEach(function (f) {
        var row = el("div", "frow"); row.appendChild(el("span", "", f.path)); row.appendChild(el("small", "", human(f.size)));
        var b = el("button", "btn", "Download"); b.onclick = function () { pullRef(r.repo + "/" + f.path); }; row.appendChild(b);
        box.appendChild(row);
      });
    } catch (e) { box.innerHTML = "<div class='errtxt'>" + esc(e.message) + "</div>"; }
  }
  async function pullRef(ref) {
    if (!ref) return;
    try { await api("POST", "/web/pull", { ref: ref }); toast("Downloading " + base(ref)); pollPull(); }
    catch (e) { toast(e.message, true); }
  }
  async function pollPull() {
    clearTimeout(pullTimer);
    var p; try { p = await api("GET", "/web/pull"); } catch (e) { return; }
    var box = g("pull");
    if (!p.ref) { box.style.display = "none"; return; }
    box.style.display = "block";
    var pct = p.total > 0 ? Math.min(100, p.done * 100 / p.total) : 0;
    g("pbar").firstChild.style.width = (p.active ? pct : (p.ok ? 100 : pct)) + "%";
    if (p.active) { g("ptext").textContent = base(p.ref) + " — " + human(p.done) + " of " + human(p.total) + " (" + pct.toFixed(1) + " %)"; pullTimer = setTimeout(pollPull, 1000); }
    else if (p.ok) {
      g("ptext").innerHTML = "";
      g("ptext").appendChild(document.createTextNode("Downloaded " + base(p.ref) + ". "));
      var use = el("button", "btn primary usebtn", "Use this model"); use.disabled = busy; use.onclick = function () { if (busy) return; closeDl(); pickModel(p.path); };
      g("ptext").appendChild(use);
      loadModels();
    } else if (p.error) { g("ptext").innerHTML = "<span class='errtxt'>" + esc(p.error) + "</span>"; }
  }

  // ── the live log ──
  function toggleLog() {
    var l = g("log"); l.classList.toggle("hidden");
    localStorage.setItem("nl_log", l.classList.contains("hidden") ? "0" : "1");
    if (!l.classList.contains("hidden")) { unread = 0; badge(); var ll = g("loglines"); ll.scrollTop = ll.scrollHeight; }
  }
  function badge() { var b = g("logbadge"); b.style.display = unread ? "inline" : "none"; b.textContent = unread > 99 ? "99+" : unread; }
  function clearLog() { g("loglines").innerHTML = ""; }
  function logClass(m) {
    var s = m.toLowerCase();
    if (s.indexOf("fail") >= 0 || s.indexOf("error") >= 0 || s.indexOf("refused") >= 0 || s.indexOf("could not") >= 0) return "err";
    if (s.startsWith("loaded") || s.startsWith("downloaded") || s.startsWith("saved")) return "ok";
    if (s.indexOf("tok/s") >= 0) return "gen";
    return "";
  }
  async function pollLog() {
    try {
      var r = await api("GET", "/web/log?since=" + logSeq), box = g("loglines");
      var stick = box.scrollHeight - box.scrollTop - box.clientHeight < 40, hidden = g("log").classList.contains("hidden");
      r.lines.forEach(function (x) {
        var d = el("div", "ll " + logClass(x.msg)), t = new Date(x.t);
        d.appendChild(el("span", "t", t.toLocaleTimeString()));
        d.appendChild(document.createTextNode(x.msg));
        box.appendChild(d);
        if (hidden && logSeq > 0) { unread++; if (logClass(x.msg) === "err") toast(x.msg, true); }
      });
      while (box.childNodes.length > 1000) box.removeChild(box.firstChild);
      if (stick) box.scrollTop = box.scrollHeight;
      logSeq = r.seq; badge();
    } catch (e) {}
    setTimeout(pollLog, busy ? 700 : 1500);
  }
  (function () {
    var h = g("loghandle"), drag = false;
    h.onmousedown = function (e) { drag = true; e.preventDefault(); document.body.style.cursor = "ew-resize"; };
    document.addEventListener("mousemove", function (e) {
      if (!drag) return;
      var w = Math.max(220, Math.min(window.innerWidth * 0.7, window.innerWidth - e.clientX));
      document.documentElement.style.setProperty("--logw", w + "px");
    });
    document.addEventListener("mouseup", function () {
      if (!drag) return; drag = false; document.body.style.cursor = "";
      localStorage.setItem("nl_logw", getComputedStyle(document.documentElement).getPropertyValue("--logw").trim());
    });
  })();

  function toast(msg, err) {
    var t = el("div", "toast" + (err ? " err" : ""), msg);
    t.onclick = function () { t.remove(); };
    g("toasts").appendChild(t);
    setTimeout(function () { t.style.opacity = "0"; setTimeout(function () { t.remove(); }, 500); }, err ? 8000 : 3500);
  }
  function markSys(t) { g("sysbtn").classList.toggle("on", !!t); g("sysbtn").textContent = t ? "System prompt ●" : "System prompt…"; }
  // The dialog edits only what it loaded: Save stays off until the stored
  // prompt has come back (a failed load must not save "" over it), and a
  // load or save that finishes after the dialog was closed or reopened
  // (sysSeq moved on) touches nothing.
  var sysSeq = 0;
  function sysLock(on) { g("systxt").disabled = on; g("syssave").disabled = on; g("sysclear").disabled = on; }
  async function markSysOnly() { try { var s = await api("GET", "/web/settings"); markSys(s.system_prompt); } catch (ignored) {} }
  async function openSys() {
    var my = ++sysSeq;
    g("sysmodal").classList.add("show"); g("syserr").style.display = "none";
    g("systxt").value = ""; sysLock(true);
    try {
      var s = await api("GET", "/web/settings");
      if (my !== sysSeq) return;
      g("systxt").value = s.system_prompt || ""; markSys(s.system_prompt); sysLock(false); g("systxt").focus();
    } catch (e) {
      if (my !== sysSeq) return;
      g("syserr").textContent = "Could not load your system prompt (" + e.message + "). Close and try again."; g("syserr").style.display = "block";
    }
  }
  function closeSys() { if (g("sysmodal").classList.contains("show")) sysSeq++; g("sysmodal").classList.remove("show"); }
  async function saveSys() {
    var my = sysSeq; sysLock(true);
    try {
      var s = await api("POST", "/web/settings", { system_prompt: g("systxt").value });
      markSys(s.system_prompt); toast(s.system_prompt ? "system prompt saved" : "system prompt cleared");
      if (my === sysSeq) closeSys();
    } catch (e) { toast("could not save: " + e.message, true); if (my === sysSeq) sysLock(false); }
  }
  function saveOpts() { localStorage.setItem("nl_think", g("think").checked ? "1" : "0"); localStorage.setItem("nl_maxtok", g("maxtok").value); }
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") { closeDl(); closeSys(); }
    if ((e.key === "l" || e.key === "L") && document.activeElement.tagName !== "TEXTAREA" && document.activeElement.tagName !== "INPUT" && !e.ctrlKey && !e.metaKey) toggleLog();
  });

  async function init() {
    if (localStorage.getItem("nl_log") === "1") g("log").classList.remove("hidden");
    var w = localStorage.getItem("nl_logw"); if (w) document.documentElement.style.setProperty("--logw", w);
    g("think").checked = localStorage.getItem("nl_think") === "1";
    if (localStorage.getItem("nl_maxtok")) g("maxtok").value = localStorage.getItem("nl_maxtok");
    try {
      await api("GET", "/web/session");
      markSysOnly();
      await loadModels();
      await loadConvs();
      pollLog(); pollPull();
    } catch (e) { status("err", "cannot reach the server: " + e.message); }
    g("inp").focus();
  }
  init();
</script>
</body>
</html>`
}

// The logo (assets/nurllama.svg), served as the page's favicon at
// /favicon.svg — and at /favicon.ico, which a browser asks for unprompted.
@ webui_favicon → s {
    ^ `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256" role="img" aria-label="nurllama logo">
  
  <rect x="0" y="0" width="256" height="256" rx="56" fill="#1E202E" />

  
  <rect x="30" y="30" width="196" height="196" rx="34" fill="#16B8A5" />

  
  <g stroke="#1E202E" stroke-width="20" stroke-linecap="butt" fill="none">
    <line x1="28" y1="156" x2="122" y2="156" />
    <line x1="68" y1="110" x2="120" y2="158" />
    <line x1="68" y1="202" x2="120" y2="154" />
  </g>

  
  <path d="
    M 118 228
    L 118 52
    L 140 78
    L 140 94
    L 146 94
    L 146 52
    L 168 78
    L 168 94
    L 206 104
    L 202 136
    L 164 136
    L 176 228
    Z
  " fill="#1E202E" />

  
  <circle cx="166" cy="112" r="7" fill="#16B8A5" />
</svg>`
}
