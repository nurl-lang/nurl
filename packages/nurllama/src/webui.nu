// packages/nurllama/src/webui.nu — the embedded web chat UI.
//
// A single self-contained page (no external requests — CSP-friendly)
// served at `/` to browsers. It talks to the /web/* endpoints: the chat
// streams (/web/chat/stream: reasoning in a fold-away block, then the
// answer, with a Stop button); replies render as markdown (headings,
// lists, tables, emphasis, links, code blocks each with a copy button);
// every reply can be branched into a conversation of its own
// (/web/conversations/:id/branch); files are attached by the paperclip,
// by dropping them or by pasting (/web/uploads) and shown in place —
// pictures, video, sound, a download for the rest; the bar shows how much
// of the model's context the conversation fills
// (/web/conversations/:id/tokens); the sidebar lists the API's chat
// sessions, which open read-only and follow a live generation
// (/web/api-sessions). The model menu loads another model (/web/models,
// /web/model), a dialog lists a Hugging Face repo's GGUF files and
// downloads one through hub (/web/hf/files, /web/pull), and a resizable,
// hideable panel on the right has four tabs: the conversation's thoughts,
// its tool calls (each command over its output), its messages — each
// browsed one at a time, « ‹ n / N › », the newest when the tab opens —
// and the server's live log (/web/log). It
// carries the per-client GUID in the `nl_client` cookie the server
// sets, and (when the server was started with token auth) prompts for
// the token once and sends it as a Bearer header on every request.
//
// The markup avoids backtick, backslash and dollar characters so it
// embeds cleanly in a NURL backtick string (the markdown renderer gets
// them as String.fromCharCode(96) and (92), and parses without regular
// expressions). tests/webui_md_test.sh runs the renderer under node.

@ webui_html → s {
    ^ `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#12161d">
<script id="themeboot">
  // the theme before the first paint: the user's pick, else the system's
  (function () {
    var t = localStorage.getItem("nl_theme") || "auto";
    if (t === "auto") t = matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark";
    document.documentElement.dataset.theme = t;
  })();
</script>
<title>nurllama</title>
<link rel="icon" type="image/svg+xml" href="/favicon.svg">
<style>
  :root { color-scheme: dark; --bg:#0e1116; --panel:#12161d; --line:#232833; --muted:#7a8798;
          --text:#e6e6e6; --accent:#139c8c; --ok:#3fb950; --warn:#d29922; --err:#f85149; --logw:380px; --link:#58a6ff;
          --b2:#2b3543; --code:#0a0d12; --btn:#182030; --btnh:#1e2838; --soft:#c3ccd8; --errline:#6e2a2a; --line2:#3b4658;
          --chip:#151b24; --input:#0f141b; --quote:#b4bfcd; --toolc:#3a3150; --inline:#1b2230; --row:#1a1f27; --row2:#12161d;
          --asktxt:#f0c75a; --mmerr:#f0a35a; --errsoft:#f08080; --tooltxt:#b392f0; --loggen:#9ecbff; --thinktxt:#9aa6b6;
          --logok:#7ee2a8; --askline:#6b5a2b; --logt:#56606e; --whosys:#4a3f2b; --whoai:#2f5d43; --whouser:#2b4a6f;
          --askbg:#211c10; --toastbg:#1b2330; --hover:#171d26; --toolbg:#17131f; --th:#161c25; --bannerbg:#121821;
          --rowalt:#11161d; --svgbg:#0b0e14; --logbg:#0b0e13; --away:#8a6d2f; --active:#1e2836; --strong:#fff; --stop:#6e2a2a;
          --overlay:rgba(14,17,22,.85); --handle:rgba(22,184,165,.35); --shadow:rgba(0,0,0,.4); }
  :root[data-theme=light] { color-scheme: light; --bg:#ffffff; --panel:#f6f7f9; --line:#e1e5ea; --muted:#6a7380;
          --text:#1f2328; --accent:#11867a; --ok:#1a7f37; --warn:#9a6700; --err:#cf222e; --link:#0969da;
          --b2:#d0d7de; --code:#f6f8fa; --btn:#ffffff; --btnh:#eef1f4; --soft:#3b4350; --errline:#e5a5a5; --line2:#c9d1da;
          --chip:#f3f5f8; --input:#ffffff; --quote:#4a5563; --toolc:#d9cdef; --inline:#eef1f5; --row:#eceff3; --row2:#f0f2f5;
          --asktxt:#7a5a00; --mmerr:#b35c00; --errsoft:#c62828; --tooltxt:#6f42c1; --loggen:#0b5cad; --thinktxt:#5c6675;
          --logok:#1a7f37; --askline:#e0c98a; --logt:#8b949e; --whosys:#f0e4c6; --whoai:#cdeadb; --whouser:#d3e3f6;
          --askbg:#fff8e1; --toastbg:#ffffff; --hover:#eef1f5; --toolbg:#f7f3fd; --th:#f0f2f5; --bannerbg:#f5f7fa;
          --rowalt:#f8f9fb; --svgbg:#ffffff; --logbg:#fafbfc; --away:#c9a14a; --active:#dde7f3; --strong:#000; --stop:#c94a4a;
          --overlay:rgba(255,255,255,.88); --handle:rgba(17,134,122,.3); --shadow:rgba(31,35,40,.15); }
  * { box-sizing: border-box; }
  body { margin:0; font:15px/1.55 system-ui,-apple-system,Segoe UI,Roboto,sans-serif; display:flex;
         height:100vh; background:var(--bg); color:var(--text); overflow:hidden; }
  button { font:inherit; color:inherit; }
  #side { width:260px; flex:none; border-right:1px solid var(--line); display:flex; flex-direction:column; background:var(--panel); min-height:0; }
  #side h1 { font-size:15px; margin:0; padding:12px 16px; border-bottom:1px solid var(--line); letter-spacing:.3px; display:flex; align-items:center; gap:9px; }
  #newbtn { margin:12px; padding:9px; border:1px solid var(--b2); border-radius:8px; background:var(--btn); cursor:pointer; }
  #newbtn:hover { background:var(--btnh); }
  #convs { overflow-y:auto; flex:1; min-height:0; }
  .sechead { padding:8px 16px 6px; font-size:11px; text-transform:uppercase; letter-spacing:.6px; color:var(--muted); border-top:1px solid var(--line); background:var(--panel); }
  #apis { overflow-y:auto; max-height:38%; flex:none; }
  #apis:empty, #apishead.none { display:none; }
  #rems { overflow-y:auto; max-height:30%; flex:none; } #rems:empty, #remhead.none { display:none; }
  #movebtn { margin:6px 12px 10px; padding:6px; border:none; background:none; color:var(--muted); font-size:12px; cursor:pointer; text-align:left; border-top:1px solid var(--line); }
  #movebtn:hover { color:var(--text); }
  .conv span.live.away { background:var(--away); } .conv span.live.gone { background:var(--line2); }
  .rnote { text-align:center; color:var(--muted); font-size:12px; margin:2px 0 14px; } .rnote.err { color:var(--errsoft); }
  .rnote.work { font-size:13px; } .rnote.work .eng { color:var(--accent); }
  .askcard { max-width:800px; margin:0 auto 16px; border:1px solid var(--askline); background:var(--askbg); border-radius:10px; padding:10px 14px; }
  .askcard b { display:block; color:var(--asktxt); font-size:13px; margin-bottom:4px; } .askcard pre { white-space:pre-wrap; word-break:break-word; margin:0 0 8px; font-size:13px; }
  .askcard button { margin-right:8px; padding:5px 14px; border-radius:6px; border:1px solid var(--b2); background:var(--btn); cursor:pointer; } .askcard button.yes { background:#1f6f5c; border-color:#1f6f5c; color:#fff; }
  #composer.rem .opts { display:none; }
  .conv { padding:9px 16px; cursor:pointer; border-bottom:1px solid var(--row); white-space:nowrap; overflow:hidden;
          text-overflow:ellipsis; color:var(--soft); display:flex; gap:6px; align-items:center; }
  .conv span { flex:1; overflow:hidden; text-overflow:ellipsis; }
  .conv i { font-style:normal; color:var(--muted); flex:none; font-size:13px; }
  .conv small { color:var(--muted); flex:none; font-size:11px; max-width:70px; overflow:hidden; text-overflow:ellipsis; }
  .conv .del { opacity:0; border:none; background:none; color:var(--muted); cursor:pointer; padding:0 4px; }
  .conv:hover .del, .conv .del:focus-visible { opacity:1; }
  .linkbtn { border:none; background:none; padding:0; font:inherit; color:var(--accent); text-decoration:underline; cursor:pointer; }
  .conv:hover { background:var(--hover); } .conv.active { background:var(--active); color:var(--strong); }
  .conv span.live { flex:none; }
  .live { display:inline-block; width:8px; height:8px; border-radius:50%; background:var(--muted); flex:none; }
  .live.on { background:var(--ok); animation:pulse 1s infinite; } .live.bad { background:var(--err); }
  #main { flex:1; display:flex; flex-direction:column; min-width:0; position:relative; }
  #main.drop::after { content:"Drop files to attach them"; position:absolute; inset:8px; border:2px dashed var(--accent); border-radius:12px;
          display:flex; align-items:center; justify-content:center; background:var(--overlay); font-size:18px; z-index:10; pointer-events:none; }
  #bar { display:flex; gap:10px; align-items:center; padding:8px 14px; border-bottom:1px solid var(--line); background:var(--panel); }
  #modelsel { flex:0 1 420px; min-width:0; padding:6px 8px; border-radius:8px; border:1px solid var(--b2); background:var(--input); color:var(--text); font:inherit; }
  #status { color:var(--muted); font-size:13px; flex:1; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  #status .dot { display:inline-block; width:8px; height:8px; border-radius:50%; margin-right:6px; background:var(--muted); }
  #status.ok .dot { background:var(--ok); } #status.busy .dot { background:var(--warn); animation:pulse 1s infinite; } #status.err .dot { background:var(--err); }
  #ctx { display:none; flex-direction:column; gap:3px; font-size:12px; color:var(--muted); min-width:120px; white-space:nowrap; cursor:default; }
  #ctxbar { height:4px; border-radius:2px; background:var(--code); overflow:hidden; }
  #ctxbar div { height:100%; width:0; background:var(--accent); transition:width .4s; }
  #ctx.warn #ctxbar div { background:var(--warn); } #ctx.full #ctxbar div { background:var(--err); }
  @keyframes pulse { 50% { opacity:.3; } }
  .btn { padding:6px 12px; border:1px solid var(--b2); border-radius:8px; background:var(--btn); cursor:pointer; font-size:13px; white-space:nowrap; }
  .btn:hover { background:var(--btnh); } .btn:disabled { opacity:.5; cursor:default; }
  .btn.primary { background:var(--accent); border-color:var(--accent); color:#fff; }
  #logbtn .badge { background:var(--accent); color:#fff; border-radius:9px; padding:0 6px; font-size:11px; margin-left:4px; }
  #chat { flex:1; overflow-y:auto; padding:24px; }
  .msg { max-width:820px; margin:0 auto 18px; display:flex; gap:12px; }
  .msg .who { flex:none; width:30px; height:30px; border-radius:6px; font-size:12px; display:flex; align-items:center; justify-content:center; font-weight:600; }
  .msg.user .who { background:var(--whouser); } .msg.assistant .who { background:var(--whoai); }
  .msg.system .who { background:var(--whosys); } .msg.tool .who { background:var(--toolc); }
  .msg .col { flex:1; min-width:0; padding-top:3px; }
  .msg.user .body { white-space:pre-wrap; word-break:break-word; }
  .body { overflow-wrap:break-word; }
  .body p { margin:0 0 10px; } .body ul,.body ol { margin:0 0 10px; padding-left:24px; } .body li { margin:2px 0; }
  .body li > ul, .body li > ol { margin:2px 0 4px; }
  .body h1,.body h2,.body h3,.body h4,.body h5,.body h6 { margin:16px 0 8px; line-height:1.3; }
  .body h1 { font-size:21px; } .body h2 { font-size:18px; } .body h3 { font-size:16px; } .body h4 { font-size:15px; }
  .body h5 { font-size:14px; } .body h6 { font-size:13px; color:var(--muted); }
  .body a { color:var(--link); text-decoration:none; } .body a:hover { text-decoration:underline; }
  .body del { color:var(--muted); }
  .body hr { border:none; border-top:1px solid var(--line); margin:14px 0; }
  .body blockquote { margin:0 0 10px; padding:2px 0 2px 12px; border-left:3px solid var(--line2); color:var(--quote); }
  .body pre { background:var(--code); border:1px solid var(--line); border-radius:0 0 8px 8px; padding:10px 12px; overflow-x:auto; font-size:13px; margin:0; }
  .body code { font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-size:13px; }
  .body :not(pre) > code { background:var(--inline); padding:1px 5px; border-radius:4px; }
  .codewrap { margin:0 0 10px; }
  .codehead { display:flex; align-items:center; gap:8px; background:var(--chip); border:1px solid var(--line); border-bottom:none; border-radius:8px 8px 0 0; padding:3px 6px 3px 12px; font-size:12px; color:var(--muted); }
  .codehead span { flex:1; font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; }
  .copybtn, .act { border:1px solid transparent; background:none; color:var(--muted); cursor:pointer; font-size:12px; padding:2px 8px; border-radius:6px; }
  .copybtn:hover, .act:hover { color:var(--text); border-color:var(--b2); background:var(--inline); }
  .tablewrap { overflow-x:auto; margin:0 0 10px; }
  .mmwrap pre { display:none; } .mmwrap.showsrc pre, .mmwrap.failed pre { display:block; } .mmwrap.showsrc .mmd { display:none; }
  .mmd { background:var(--code); border:1px solid var(--line); border-radius:0 0 8px 8px; padding:12px; overflow-x:auto; text-align:center; }
  .mmwrap.failed .mmd { border-radius:0; border-bottom:none; text-align:left; } .mmwrap.failed .mmtoggle, .mmwrap.failed .mmsvg { display:none; }
  .mmd svg { max-width:100%; height:auto; cursor:zoom-in; } .mmd img.svgimg { max-width:100%; max-height:70vh; cursor:zoom-in; } .mmwait { color:var(--muted); font-size:13px; } .mmerr { color:var(--mmerr); font-size:13px; white-space:pre-wrap; }
  #lightbox img.svg { width:92vw; height:92vh; object-fit:contain; background:var(--svgbg); }
  .body table { border-collapse:collapse; font-size:14px; }
  .body th, .body td { border:1px solid var(--b2); padding:5px 10px; vertical-align:top; }
  .body th { background:var(--th); font-weight:600; } .body tr:nth-child(even) td { background:var(--rowalt); }
  .body input[type=checkbox] { margin:0 6px 0 0; vertical-align:-2px; }
  .actions { display:flex; gap:4px; margin:2px 0 0 -8px; opacity:.55; } .msg:hover .actions { opacity:1; }
  details.think { margin:0 0 10px; border-left:3px solid var(--line2); padding:2px 0 2px 12px; color:var(--thinktxt); font-size:14px; }
  details.think summary, details.fold summary { cursor:pointer; color:var(--muted); font-size:13px; list-style:none; user-select:none; }
  details.think summary::before, details.fold summary::before { content:"▸  "; }
  details.think[open] summary::before, details.fold[open] summary::before { content:"▾  "; }
  details.think .tbody { white-space:pre-wrap; margin-top:6px; }
  details.fold { margin:0 0 6px; } details.fold .fbody { white-space:pre-wrap; word-break:break-word; margin-top:6px; font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;
          background:var(--code); border:1px solid var(--line); border-radius:8px; padding:8px 10px; max-height:420px; overflow:auto; color:var(--soft); }
  .toolcall { border:1px solid var(--toolc); background:var(--toolbg); border-radius:8px; padding:8px 10px; margin:0 0 10px; font-size:13px; }
  .toolcall b { color:var(--tooltxt); } .toolcall pre { border-radius:8px; margin-top:6px; }
  .stats { color:var(--muted); font-size:12px; margin-top:4px; }
  .cursor::after, .cursor > :last-child::after { content:"▍"; animation:pulse 1s infinite; color:var(--muted); }
  .cursor:has(> :last-child)::after { content:none; } .cursor > pre:last-child::after, .cursor > div:last-child::after, .cursor > table:last-child::after { content:none; }
  .errtxt { color:var(--err); }
  .atts { display:flex; flex-wrap:wrap; gap:8px; margin:0 0 8px; }
  .atts img { max-width:240px; max-height:200px; border-radius:8px; border:1px solid var(--line); cursor:zoom-in; display:block; background:var(--code); }
  .atts video { max-width:100%; max-height:360px; border-radius:8px; border:1px solid var(--line); background:#000; }
  .atts audio { max-width:100%; }
  .chip { display:inline-flex; gap:6px; align-items:center; border:1px solid var(--b2); background:var(--chip); border-radius:8px; padding:5px 10px; font-size:13px; color:var(--soft); text-decoration:none; max-width:320px; }
  .chip span { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; } .chip small { color:var(--muted); flex:none; }
  a.chip:hover { border-color:var(--accent); }
  .banner { max-width:820px; margin:0 auto 16px; padding:8px 12px; border:1px solid var(--line); border-radius:8px; background:var(--bannerbg); color:var(--quote); font-size:13px; }
  .banner a { color:var(--link); cursor:pointer; }
  #composer { border-top:1px solid var(--line); padding:12px 14px; }
  #composer .row { max-width:848px; margin:0 auto; display:flex; gap:10px; align-items:flex-end; }
  #inp { flex:1; resize:none; padding:10px 12px; border-radius:8px; font:inherit; border:1px solid var(--b2); background:var(--panel); color:var(--text); max-height:40vh; }
  #attbtn { padding:9px 11px; border:1px solid var(--b2); border-radius:8px; background:var(--btn); cursor:pointer; font-size:16px; line-height:1; }
  #attbtn:hover { background:var(--btnh); }
  #pending { max-width:848px; margin:0 auto 8px; display:flex; flex-wrap:wrap; gap:8px; }
  #pending:empty { display:none; }
  .unseen { flex-basis:100%; color:var(--muted); font-size:12px; }
  .pchip { position:relative; display:flex; gap:8px; align-items:center; border:1px solid var(--b2); background:var(--chip); border-radius:8px; padding:4px 6px 4px 6px; font-size:13px; max-width:260px; overflow:hidden; }
  .pchip img { width:34px; height:34px; object-fit:cover; border-radius:5px; }
  .pchip .pn { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; flex:1; }
  .pchip small { color:var(--muted); } .pchip.err { border-color:var(--errline); } .pchip.err small { color:var(--err); }
  .pchip button { border:none; background:none; color:var(--muted); cursor:pointer; padding:0 4px; }
  .pchip .prog { position:absolute; left:0; bottom:0; height:2px; background:var(--accent); }
  #composer .opts { max-width:848px; margin:6px auto 0; display:flex; gap:16px; color:var(--muted); font-size:13px; align-items:center; }
  #composer .ntok { width:92px; padding:3px 6px; border:1px solid var(--b2); border-radius:6px; background:var(--input); color:var(--text); font:inherit; }
  #composer label { cursor:pointer; user-select:none; }
  #send { padding:10px 18px; border:none; border-radius:8px; background:var(--accent); color:#fff; cursor:pointer; }
  #send.stop { background:var(--stop); }
  #rono { display:none; max-width:848px; margin:0 auto; color:var(--muted); font-size:13px; padding:6px 0; text-align:center; }
  #composer.ro .row, #composer.ro .opts, #composer.ro #pending { display:none; } #composer.ro #rono { display:block; }
  #empty { color:var(--muted); text-align:center; margin-top:20vh; }
  #log { width:var(--logw); flex:none; border-left:1px solid var(--line); background:var(--logbg); display:flex; flex-direction:column; position:relative; }
  #log.hidden { display:none; }
  #loghandle { position:absolute; left:-4px; top:0; bottom:0; width:8px; cursor:ew-resize; z-index:2; }
  #loghandle:hover { background:var(--handle); }
  #loghead { display:flex; align-items:center; gap:8px; padding:8px 10px; border-bottom:1px solid var(--line); font-size:13px; color:var(--muted); }
  #loghead b { color:var(--text); flex:1; font-weight:600; }
  #sptabs { display:flex; gap:2px; flex:1; flex-wrap:wrap; }
  #sptabs button { background:none; border:1px solid transparent; color:var(--muted); padding:3px 8px; border-radius:6px; cursor:pointer; font-size:13px; }
  #sptabs button.on { color:var(--text); border-color:var(--line); background:var(--active); }
  #spnav { display:flex; align-items:center; gap:4px; padding:6px 10px; border-bottom:1px solid var(--line); font-size:13px; color:var(--muted); }
  #spnav .pos { flex:1; text-align:center; font-variant-numeric:tabular-nums; }
  #spnav .btn:disabled { opacity:.35; cursor:default; }
  #spbody { flex:1; min-height:0; display:flex; flex-direction:column; gap:8px; padding:8px 10px; overflow:hidden; }
  .sbox { border:1px solid var(--line); border-radius:8px; overflow:auto; min-height:0; }
  .sbox.grow { flex:1 1 auto; } .sbox.cmd { flex:0 1 auto; max-height:40%; }
  .sbox .shead { position:sticky; top:0; background:var(--logbg); font-size:12px; color:var(--muted); padding:4px 8px; border-bottom:1px solid var(--line); }
  .sbox .stext { padding:8px; white-space:pre-wrap; word-break:break-word; font-size:13px; }
  .sbox .stext.md { white-space:normal; }
  .sbox.mono .stext { font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; }
  .sbox.err .shead { color:var(--err); }
  .sempty { color:var(--muted); font-size:13px; padding:8px 0; }
  #loglines { flex:1; overflow-y:auto; padding:6px 10px; font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; }
  .ll { white-space:pre-wrap; word-break:break-word; padding:1px 0; border-bottom:1px solid var(--row2); }
  .ll .t { color:var(--logt); margin-right:6px; } .ll.err { color:var(--err); } .ll.ok { color:var(--logok); } .ll.gen { color:var(--loggen); }
  #toasts { position:fixed; right:16px; bottom:16px; display:flex; flex-direction:column; gap:8px; z-index:40; pointer-events:none; }
  .toast { background:var(--toastbg); border:1px solid var(--b2); border-radius:8px; padding:8px 12px; font-size:13px; max-width:420px;
           box-shadow:0 6px 20px var(--shadow); opacity:.97; transition:opacity .4s; pointer-events:auto; cursor:pointer; }
  .toast.err { border-color:var(--errline); }
  #modal, #sysmodal, #mcpmodal { position:fixed; inset:0; background:rgba(0,0,0,.55); display:none; align-items:center; justify-content:center; z-index:30; }
  #modal.show, #sysmodal.show, #mcpmodal.show { display:flex; }
  #dlg, #sysdlg, #mcpdlg { width:min(720px,94vw); max-height:86vh; display:flex; flex-direction:column; background:var(--panel); border:1px solid var(--b2); border-radius:12px; }
  #dlg h2, #sysdlg h2, #mcpdlg h2 { margin:0; padding:14px 16px; font-size:16px; border-bottom:1px solid var(--line); display:flex; }
  #dlg h2 span, #sysdlg h2 span, #mcpdlg h2 span { flex:1; }
  #dlg .body2 { padding:14px 16px; overflow-y:auto; }
  #dlg input { width:100%; padding:8px 10px; border-radius:8px; border:1px solid var(--b2); background:var(--input); color:var(--text); font:inherit; }
  #dlg .hint, #sysdlg .hint { color:var(--muted); font-size:12px; margin:6px 0 12px; }
  .frow { display:flex; align-items:center; gap:10px; padding:7px 4px; border-bottom:1px solid var(--row); font-size:14px; }
  .frow span { flex:1; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; } .frow small { color:var(--muted); }
  #pbar { height:8px; background:var(--code); border-radius:4px; overflow:hidden; margin:10px 0 4px; }
  #pbar div { height:100%; width:0; background:var(--accent); transition:width .4s; }
  #ptext { color:var(--muted); font-size:13px; }
  #sysdlg .body2 { padding:14px 16px; display:flex; flex-direction:column; gap:10px; overflow-y:auto; min-height:0; }
  #sysdlg .hint { margin:0; }
  #systxt { width:100%; min-height:min(220px,35vh); resize:vertical; padding:10px 12px; border-radius:8px; border:1px solid var(--b2); background:var(--input); color:var(--text); font:inherit; }
  #sysbtn.on { border-color:var(--accent); }
  #mcpdlg .body2 { padding:14px 16px; display:flex; flex-direction:column; gap:10px; overflow-y:auto; min-height:0; }
  #mcpdlg .hint { color:var(--muted); font-size:12px; margin:0; } #mcpdlg .hint.errtxt { color:var(--err); margin:-6px 0 0 18px; }
  #mcpdlg h3 { margin:6px 0 0; font-size:14px; }
  #mcpdlg input, #mcpdlg select, #mcpdlg textarea { padding:8px 10px; border-radius:8px; border:1px solid var(--b2); background:var(--input); color:var(--text); font:inherit; }
  #mcpdlg textarea { min-height:64px; resize:vertical; font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; }
  .mcprow { display:flex; gap:8px; } .mcprow input { flex:1; }
  .live.ok { background:var(--ok); }
  #lightbox { position:fixed; inset:0; background:rgba(0,0,0,.85); display:none; align-items:center; justify-content:center; z-index:50; cursor:zoom-out; }
  #lightbox.show { display:flex; } #lightbox img { max-width:95vw; max-height:95vh; border-radius:6px; }

  /* ── small screens: the sidebar slides in, the bar is icons ── */
  #menubtn, #scrim { display:none; }
  .ico { display:none; }
  @media (hover:none) { .conv .del { opacity:1; } .actions { opacity:1; } }
  @media (max-width: 760px) {
    body { height:100dvh; }
    #side { position:fixed; left:0; top:0; bottom:0; width:min(84vw,300px); z-index:35; transform:translateX(-100%); transition:transform .22s ease; box-shadow:0 0 30px var(--shadow); }
    body.sideopen #side { transform:none; }
    body.sideopen #scrim { display:block; position:fixed; inset:0; background:rgba(0,0,0,.45); z-index:34; }
    #menubtn { display:inline-flex; padding:6px 10px; font-size:17px; line-height:1; }
    #bar { gap:6px; padding:6px 8px; }
    #modelsel { flex:1 1 90px; font-size:14px; padding:6px 4px; }
    #bar .btn { padding:6px 9px; }
    #bar .lbl { display:none; } #bar .ico { display:inline; }
    #status { flex:none; } #stxt { display:none; }
    #bar { flex-wrap:wrap; }
    #ctx { order:9; flex:1 0 100%; min-width:0; font-size:11px; flex-direction:row; align-items:center; gap:8px; }
    #ctx #ctxbar { flex:1; }
    #chat { padding:14px 10px; }
    .msg { gap:8px; margin-bottom:14px; } .msg .who { width:26px; height:26px; font-size:11px; }
    .body pre { font-size:12px; } .atts img { max-width:70vw; }
    #composer { padding:8px 8px calc(8px + env(safe-area-inset-bottom)); }
    #composer .row { gap:6px; } #inp { font-size:16px; padding:9px 10px; } #send { padding:10px 14px; }
    #composer .opts { flex-wrap:wrap; gap:6px 14px; font-size:12px; }
    #log { position:fixed; inset:0; width:auto; z-index:36; } #loghandle { display:none; }
    #toasts { left:8px; right:8px; bottom:calc(76px + env(safe-area-inset-bottom)); } .toast { max-width:none; }
    .banner, .askcard { font-size:12px; }
    #empty { margin-top:12vh; }
  }
</style>
</head>
<body>
  <div id="side">
    <h1><img src="/favicon.svg" alt="" width="22" height="22"> nurllama</h1>
    <button id="newbtn" onclick="newChat()">+ New chat</button>
    <div id="convs"></div>
 <div class="sechead none" id="remhead" title="ncode sessions this browser took with ncode's /remote link: follow them and write to them">Remote sessions</div>
    <div id="rems"></div>
    <div class="sechead none" id="apishead" title="Chats that API clients (ncode, the openai client …) are having with this server — follow them here, read-only">API sessions</div>
    <div id="apis"></div>
    <button id="movebtn" onclick="moveSession()" title="A link that opens this browser's conversations and sessions in another browser">⇄ Open these in another browser…</button>
  </div>
  <div id="main">
    <div id="bar">
      <button class="btn" id="menubtn" onclick="sideOpen(true)" title="Conversations">☰</button>
      <select id="modelsel" onchange="pickModel(this.value)" title="Model"></select>
      <button class="btn" onclick="openDl()" title="Download a GGUF model from Hugging Face"><span class="lbl">Download…</span><span class="ico">⤓</span></button>
      <button class="btn" id="sysbtn" onclick="openSys()" title="Your own system prompt, for every chat in this browser"><span class="lbl">System prompt…</span><span class="ico">✎</span></button>
      <button class="btn" id="mcpbtn" onclick="openMcp()" title="The MCP servers whose tools the model may call (in a remote session: ncode's)"><span class="lbl">MCP servers…</span><span class="ico">⚙</span></button>
      <div id="status"><span class="dot"></span><span id="stxt">connecting…</span></div>
      <div id="ctx"><span id="ctxt"></span><div id="ctxbar"><div></div></div></div>
      <button class="btn" id="themebtn" onclick="cycleTheme()">◐</button>
      <button class="btn" id="logbtn" onclick="toggleLog()" title="Side panel: thoughts, tool calls, messages, live log (L)"><span class="lbl">Panel</span><span class="ico">▤</span><span class="badge" id="logbadge" style="display:none"></span></button>
    </div>
    <div id="chat"><div id="empty">Start a conversation.</div></div>
    <div id="composer">
      <div id="pending"></div>
      <div class="row">
        <button id="attbtn" onclick="g('fileinp').click()" title="Attach files (or drop them here, or paste an image)">📎</button>
        <input type="file" id="fileinp" multiple style="display:none" onchange="addFiles(this.files); this.value = ''">
        <textarea id="inp" rows="1" placeholder="Message the model…  (Enter sends, Shift+Enter new line)" onkeydown="onKey(event)" oninput="grow()"></textarea>
        <button id="send" onclick="sendOrStop()">Send</button>
      </div>
      <div class="opts">
        <label><input type="checkbox" id="think" onchange="saveOpts()"> Think (stream the model's reasoning)</label>
        <label id="effortl" style="display:none" title="How long the model reasons before it answers (while Think is on)">Effort <select id="effort" onchange="saveEffort()"></select></label>
        <label title="The reply does not end before it has this many tokens, its reasoning among them. Empty: it ends when the model ends it.">Min tokens <input type="number" class="ntok" id="mintok" min="0" step="1" placeholder="none" onchange="saveOpts(this)"></label>
        <label title="The reply is cut at this many tokens, its reasoning among them. Empty: it may go on until the context is full.">Max tokens <input type="number" class="ntok" id="maxtok" min="1" step="1" value="8192" placeholder="no limit" list="maxtoks" onchange="saveOpts(this)"><datalist id="maxtoks"><option>1024</option><option>4096</option><option>8192</option><option>32768</option><option>65536</option><option>131072</option></datalist></label>
      </div>
      <div id="rono">Read-only: an API client drives this session. It updates here as the client works.</div>
    </div>
  </div>
  <div id="log" class="hidden">
    <div id="loghandle"></div>
    <div id="loghead"><div id="sptabs"><button data-t="think" onclick="paneTab('think')">Thinking</button><button data-t="tools" onclick="paneTab('tools')">Tool calls</button><button data-t="msgs" onclick="paneTab('msgs')">Messages</button><button data-t="log" onclick="paneTab('log')">Log</button></div><button class="btn" id="logclear" onclick="clearLog()">Clear</button><button class="btn" onclick="toggleLog()" title="Hide (L)">Hide</button></div>
    <div id="spnav"><button class="btn" id="spfirst" onclick="paneGo(-2)" title="The first">«</button><button class="btn" id="spprev" onclick="paneGo(-1)" title="The one before">‹</button><span class="pos" id="sppos"></span><button class="btn" id="spnext" onclick="paneGo(1)" title="The next">›</button><button class="btn" id="splast" onclick="paneGo(2)" title="The newest">»</button></div>
    <div id="spbody"></div>
    <div id="loglines"></div>
  </div>
  <div id="scrim" onclick="sideOpen(false)"></div>
  <div id="toasts"></div>
  <div id="lightbox" onclick="this.classList.remove('show')"><img id="lbimg" alt=""></div>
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
  <div id="mcpmodal" onclick="if (event.target === this) closeMcp()">
    <div id="mcpdlg">
      <h2><span id="mcptitle">MCP servers</span><button class="btn" onclick="closeMcp()">Close</button></h2>
      <div class="body2">
        <div class="hint" id="mcpnote"></div>
        <div id="mcplist"></div>
        <h3>Add a server</h3>
        <div class="mcprow"><input id="mcpname" placeholder="name, e.g. fs"><select id="mcptype" onchange="mcpType()"><option value="command">Command</option><option value="url">URL</option></select></div>
        <input id="mcpcmd" placeholder="command and arguments, e.g. npx -y @modelcontextprotocol/server-filesystem /tmp" onkeydown="if (event.key === 'Enter') addMcp()">
        <input id="mcpurl" placeholder="https://example.com/mcp" style="display:none" onkeydown="if (event.key === 'Enter') addMcp()">
        <textarea id="mcpkv"></textarea>
        <div class="hint" id="mcpwarn"></div>
        <div style="display:flex; gap:8px"><button class="btn primary" id="mcpadd" onclick="addMcp()">Add</button></div>
      </div>
    </div>
  </div>
<script>
  var NL = String.fromCharCode(10), TAB = String.fromCharCode(9), BT = String.fromCharCode(96), BS = String.fromCharCode(92), FENCE = BT + BT + BT;
  var MAXUP = 64 * 1024 * 1024;
  var MERMAID_SRC = "@MERMAID_SRC@";  // filled in by the server: the mermaid.js it serves
  var cur = null, busy = false, loading = false, ctl = null, models = [], current = "", logSeq = 0, unread = 0, pullTimer = null;
  var convList = [], pending = [], blobs = {}, apiCur = null, apiVer = -1, apiTimer = null, apiList = [], apiHead = null;
  var remList = [], remCur = null, remVer = -1, remSeq = 0, remTimer = null, remHead = null, clientId = "";
  var remMcp = null, remMcpTxt = "";

  function g(id) { return document.getElementById(id); }
  function val(id) { return g(id).value.trim(); }
  function tok() { return localStorage.getItem("nl_token") || ""; }
  function hdr() { var h = { "Content-Type": "application/json" }; if (tok()) h["Authorization"] = "Bearer " + tok(); return h; }
  // (a token refused and no new one given: the background polls wait
  // until a token is given for something the user does)
  var authPaused = false;
  function askToken() { var t = prompt("This server requires a token:"); if (t) { localStorage.setItem("nl_token", t.trim()); authPaused = false; return true; } authPaused = true; return false; }
  async function raw(method, url, body, signal) {
    var opt = { method: method, headers: hdr(), signal: signal };
    if (body) opt.body = JSON.stringify(body);
    var r = await fetch(url, opt);
    if (r.status === 401) {
      if (askToken()) return raw(method, url, body, signal);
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
  function esc(s) { return String(s).split("&").join("&amp;").split("<").join("&lt;").split(">").join("&gt;"); }
  function escA(s) { return esc(s).split('"').join("&quot;").split("'").join("&#39;"); }
  // A refused message back in the composer, beside what was typed while it
  // was out: neither is lost (the refused one first, as it was written first).
  function mergeDraft(refused, typed) {
    if (!String(typed).trim()) return refused;
    if (!String(refused).trim() || typed.indexOf(refused) === 0) return typed;
    return refused + NL + NL + typed;
  }
  function human(n) { if (!n) return ""; var u = ["B","KB","MB","GB","TB"], i = 0; while (n >= 1024 && i < 4) { n /= 1024; i++; } return n.toFixed(i ? 1 : 0) + " " + u[i]; }
  function fmt(n) { return Number(n).toLocaleString("en-US"); }
  function base(p) { var a = p.split("/"); return a[a.length - 1]; }

  // ── markdown (no regular expressions): blocks, then inline spans ──
  function isWS(c) { return c === undefined || c === " " || c === NL || c === TAB; }
  function isAlnum(c) { return !!c && ((c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || (c >= "0" && c <= "9") || c.charCodeAt(0) > 127); }
  var PUNCT = "!#()*+-.[]_{}|~<>:" + BT + BS;
  function safeUrl(u) {
    var t = u.trim(), l = t.toLowerCase();
    if (l.startsWith("http://") || l.startsWith("https://") || l.startsWith("mailto:") || t.startsWith("/") || t.startsWith("#")) return t;
    return null;
  }
  function linkHtml(url, inner) {
    var u = safeUrl(url); if (!u) return inner;
    return "<a href='" + escA(u) + "' target='_blank' rel='noopener noreferrer'>" + inner + "</a>";
  }
  // [text](url "title") at s[i] === "[": { text, url, end } or null
  function parseLink(s, i) {
    var d = 0, j = i;
    for (; j < s.length; j++) {
      var c = s[j];
      if (c === BS) { j++; continue; }
      if (c === "[") d++;
      else if (c === "]") { d--; if (d === 0) break; }
    }
    if (j >= s.length || s[j + 1] !== "(") return null;
    var k = j + 2, p = 1;
    for (; k < s.length; k++) { if (s[k] === "(") p++; else if (s[k] === ")") { p--; if (p === 0) break; } }
    if (k >= s.length) return null;
    var url = s.slice(j + 2, k).trim(), sp = url.indexOf(" ");
    if (sp > 0) url = url.slice(0, sp);
    if (url.startsWith("<") && url.endsWith(">")) url = url.slice(1, -1);
    return { text: s.slice(i + 1, j), url: url, end: k + 1 };
  }
  // where the closing delimiter d is (not after whitespace), skipping code spans and escapes; -1: none
  function findClose(s, from, d) {
    var j = from;
    while (j < s.length) {
      var c = s[j];
      if (c === BS) { j += 2; continue; }
      if (c === BT) {
        var r = 1; while (s[j + r] === BT) r++;
        var e = s.indexOf(BT.repeat(r), j + r);
        j = e < 0 ? j + r : e + r; continue;
      }
      // (looking for one * or _, a run of them is someone else's)
      if (d.length === 1 && s[j] === d && s[j + 1] === d) { while (s[j] === d) j++; continue; }
      if (s.startsWith(d, j) && !isWS(s[j - 1])) {
        if (d[0] === "_" && isAlnum(s[j + d.length])) { j++; continue; }
        return j;
      }
      j++;
    }
    return -1;
  }
  function inline(s) {
    var out = "", i = 0, n = s.length;
    while (i < n) {
      var c = s[i], c2 = s[i + 1];
      if (c === BS && c2 !== undefined && PUNCT.indexOf(c2) >= 0) { out += esc(c2); i += 2; continue; }
      if (c === BT) {
        var r = 1; while (s[i + r] === BT) r++;
        var e = s.indexOf(BT.repeat(r), i + r);
        if (e >= 0) { out += "<code>" + esc(s.slice(i + r, e)) + "</code>"; i = e + r; continue; }
        out += BT.repeat(r); i += r; continue;
      }
      if (c === "[" || (c === "!" && c2 === "[")) {
        var img = c === "!", L = parseLink(s, img ? i + 1 : i);
        if (L) { out += linkHtml(L.url, (img ? "🖼 " : "") + (inline(L.text) || esc(L.url))); i = L.end; continue; }
      }
      if (c === "<") {
        var gt = s.indexOf(">", i);
        if (gt > 0) { var au = s.slice(i + 1, gt); if (au.indexOf(" ") < 0 && (au.startsWith("http://") || au.startsWith("https://"))) { out += linkHtml(au, esc(au)); i = gt + 1; continue; } }
      }
      if (c === "h" && (s.startsWith("http://", i) || s.startsWith("https://", i)) && !isAlnum(s[i - 1])) {
        var ue = i; while (ue < n && !isWS(s[ue]) && s[ue] !== "<") ue++;
        while (ue > i && ".,;:!?)'*_".indexOf(s[ue - 1]) >= 0) ue--;
        var bu = s.slice(i, ue); out += linkHtml(bu, esc(bu)); i = ue; continue;
      }
      if (c === "~" && c2 === "~" && !isWS(s[i + 2])) {
        var se = findClose(s, i + 3, "~~");
        if (se > 0) { out += "<del>" + inline(s.slice(i + 2, se)) + "</del>"; i = se + 2; continue; }
      }
      if (c === "*" || c === "_") {
        var run = 1; while (s[i + run] === c) run++;
        var intra = c === "_" && isAlnum(s[i - 1]);
        if (!intra && !isWS(s[i + run])) {
          if (run >= 3) { var e3 = findClose(s, i + 4, c + c + c); if (e3 > 0) { out += "<strong><em>" + inline(s.slice(i + 3, e3)) + "</em></strong>"; i = e3 + 3; continue; } }
          if (run === 2) { var e2 = findClose(s, i + 3, c + c); if (e2 > 0) { out += "<strong>" + inline(s.slice(i + 2, e2)) + "</strong>"; i = e2 + 2; continue; } }
          if (run === 1) { var e1 = findClose(s, i + 2, c); if (e1 > 0) { out += "<em>" + inline(s.slice(i + 1, e1)) + "</em>"; i = e1 + 1; continue; } }
        }
        out += esc(s.slice(i, i + run)); i += run; continue;
      }
      out += esc(c); i++;
    }
    return out;
  }
  function indentOf(l) { var k = 0; while (k < l.length && l[k] === " ") k++; return k; }
  function listMark(l) {
    var ind = indentOf(l), t = l.slice(ind);
    if ((t[0] === "-" || t[0] === "*" || t[0] === "+") && (t[1] === " " || t.length === 1)) return { ind: ind, ord: false, len: ind + 2 };
    var k = 0; while (k < t.length && k < 9 && t[k] >= "0" && t[k] <= "9") k++;
    if (k > 0 && (t[k] === "." || t[k] === ")") && (t[k + 1] === " " || t.length === k + 1)) return { ind: ind, ord: true, start: parseInt(t.slice(0, k), 10), len: ind + k + 2 };
    return null;
  }
  function isHr(t) {
    if (t.length < 3) return false;
    var c = t[0], n = 0; if (c !== "-" && c !== "*" && c !== "_") return false;
    for (var k = 0; k < t.length; k++) { if (t[k] === c) n++; else if (t[k] !== " ") return false; }
    return n >= 3;
  }
  function isFence(t) { return t.startsWith(FENCE) || t.startsWith("~~~"); }
  function headLevel(t) { var h = 0; while (h < t.length && h < 7 && t[h] === "#") h++; return (h > 0 && h <= 6 && (t.length === h || t[h] === " ")) ? h : 0; }
  function isBlockStart(t) { return isFence(t) || headLevel(t) > 0 || t[0] === ">" || isHr(t) || t.startsWith("<tool_call>"); }
  function splitRow(t) {
    t = t.trim(); if (t[0] === "|") t = t.slice(1);
    if (t.length && t[t.length - 1] === "|" && t[t.length - 2] !== BS) t = t.slice(0, -1);
    var cells = [], cell = "", code = false;
    for (var k = 0; k < t.length; k++) {
      var c = t[k];
      if (c === BS && t[k + 1] === "|") { cell += "|"; k++; continue; }
      if (c === BT) code = !code;
      if (c === "|" && !code) { cells.push(cell); cell = ""; continue; }
      cell += c;
    }
    cells.push(cell); return cells;
  }
  function isSepRow(l) {
    if (l.indexOf("-") < 0) return false;
    var cells = splitRow(l);
    for (var k = 0; k < cells.length; k++) {
      var m = cells[k].trim(); if (m[0] === ":") m = m.slice(1); if (m[m.length - 1] === ":") m = m.slice(0, -1);
      if (!m.length) return false;
      for (var q = 0; q < m.length; q++) if (m[q] !== "-") return false;
    }
    return true;
  }
  function codeBlock(code, lang, closed) {
    // a finished mermaid block is drawn; one still streaming in is code
    if (closed && lang.toLowerCase() === "mermaid" && code.trim()) return mermaidBlock(code);
    if (closed && isSvg(lang, code)) return svgBlock(code);
    return "<div class='codewrap'><div class='codehead'><span>" + esc(lang || "code") + "</span><button class='copybtn' type='button' title='Copy the code'>Copy</button></div><pre><code>" + esc(code) + "</code></pre></div>";
  }
  function table(lines, i) {
    var head = splitRow(lines[i]), al = splitRow(lines[i + 1]).map(function (c) {
      c = c.trim(); var L = c[0] === ":", R = c[c.length - 1] === ":";
      return L && R ? "center" : R ? "right" : L ? "left" : "";
    });
    function cell(tag, txt, k) { return "<" + tag + (al[k] ? " style='text-align:" + al[k] + "'" : "") + ">" + inline(txt.trim()) + "</" + tag + ">"; }
    var h = "<div class='tablewrap'><table><thead><tr>" + head.map(function (c, k) { return cell("th", c, k); }).join("") + "</tr></thead><tbody>";
    i += 2;
    while (i < lines.length && lines[i].trim() && lines[i].indexOf("|") >= 0 && !isBlockStart(lines[i].trim())) {
      var row = splitRow(lines[i]), cs = "";
      for (var k = 0; k < head.length; k++) cs += cell("td", row[k] || "", k);
      h += "<tr>" + cs + "</tr>"; i++;
    }
    return { html: h + "</tbody></table></div>", next: i };
  }
  function list(lines, i, first) {
    var tag = first.ord ? "ol" : "ul", n = lines.length;
    var h = "<" + tag + (first.ord && first.start !== 1 ? " start='" + first.start + "'" : "") + ">";
    while (i < n) {
      if (!lines[i].trim()) {
        var j = i; while (j < n && !lines[j].trim()) j++;
        var nm = j < n ? listMark(lines[j]) : null;
        if (nm && nm.ind === first.ind && nm.ord === first.ord) { i = j; continue; }
        break;
      }
      var m = listMark(lines[i]);
      if (!m || m.ind !== first.ind || m.ord !== first.ord) break;
      var item = [lines[i].slice(m.len)]; i++;
      while (i < n) {
        var l = lines[i], t = l.trim();
        if (!t) {
          var j2 = i; while (j2 < n && !lines[j2].trim()) j2++;
          if (j2 < n && indentOf(lines[j2]) > m.ind) { while (i < j2) { item.push(""); i++; } continue; }
          break;
        }
        var mm = listMark(l);
        if (mm && mm.ind <= m.ind) break;
        if (indentOf(l) > m.ind) { item.push(l.slice(Math.min(indentOf(l), m.len))); i++; continue; }
        if (isBlockStart(t)) break;
        item.push(l); i++;
      }
      var k = 0; while (k < item.length && item[k].trim() && !listMark(item[k]) && !isBlockStart(item[k].trim())) k++;
      var lead = item.slice(0, k).map(function (x) { return x.trim(); }), box = "";
      if (lead.length && (lead[0].startsWith("[ ] ") || lead[0].startsWith("[x] ") || lead[0].startsWith("[X] "))) {
        box = "<input type='checkbox' disabled" + (lead[0][1] === " " ? "" : " checked") + ">"; lead[0] = lead[0].slice(4);
      }
      h += "<li>" + box + lead.map(inline).join("<br>") + blocks(item.slice(k)) + "</li>";
    }
    return { html: h + "</" + tag + ">", next: i };
  }
  function toolCall(lines, i) {
    var tl = lines[i].trim(), call = [], first = tl.slice(11), rest = "";
    var ce = first.indexOf("</tool_call>");
    if (ce >= 0) { call.push(first.slice(0, ce)); rest = first.slice(ce + 12); }
    else {
      if (first) call.push(first);
      i++;
      while (i < lines.length && lines[i].indexOf("</tool_call>") < 0) { call.push(lines[i]); i++; }
      if (i < lines.length) { var parts = lines[i].split("</tool_call>"); if (parts[0].trim()) call.push(parts[0]); rest = parts.slice(1).join("</tool_call>"); }
    }
    var h = "<div class='toolcall'><b>tool call</b><pre><code>" + esc(call.join(NL).trim()) + "</code></pre></div>";
    if (rest.trim() && i < lines.length) { lines[i] = rest; } else { i++; }
    return { html: h, next: i };
  }
  function blocks(lines) {
    var html = "", i = 0, para = [], n = lines.length;
    function flush() { if (para.length) { html += "<p>" + para.map(function (p) { return inline(p.trim()); }).join("<br>") + "</p>"; para = []; } }
    while (i < n) {
      var l = lines[i], tl = l.trim(), r;
      if (!tl) { flush(); i++; continue; }
      if (isFence(tl)) {
        flush();
        var mark = tl.slice(0, 3), lang = tl.slice(3).trim().split(" ")[0], code = [], ind = indentOf(l); i++;
        while (i < n && !lines[i].trim().startsWith(mark)) { var cl = lines[i]; code.push(cl.slice(Math.min(ind, indentOf(cl)))); i++; }
        var closed = i < n; i++;
        html += codeBlock(code.join(NL), lang, closed); continue;
      }
      if (tl.startsWith("<tool_call>")) { flush(); r = toolCall(lines, i); html += r.html; i = r.next; continue; }
      var h = headLevel(tl);
      if (h) {
        flush();
        var ht = tl.slice(h).trim(), e = ht.length;
        while (e > 0 && ht[e - 1] === "#") e--;
        if (e < ht.length && (e === 0 || ht[e - 1] === " ")) ht = ht.slice(0, e).trim();
        html += "<h" + h + ">" + inline(ht) + "</h" + h + ">"; i++; continue;
      }
      if (isHr(tl)) {
        // "text" over "---" or "===" is a heading (setext); a lone "---" a rule
        if (para.length === 1 && tl[0] === "-") { html += "<h2>" + inline(para[0].trim()) + "</h2>"; para = []; i++; continue; }
        flush(); html += "<hr>"; i++; continue;
      }
      if (para.length === 1 && tl.length >= 3 && tl.split("=").join("") === "") { html += "<h1>" + inline(para[0].trim()) + "</h1>"; para = []; i++; continue; }
      if (tl[0] === ">") {
        flush(); var q = [];
        while (i < n && lines[i].trim()[0] === ">") { var ql = lines[i].trim().slice(1); if (ql[0] === " ") ql = ql.slice(1); q.push(ql); i++; }
        html += "<blockquote>" + blocks(q) + "</blockquote>"; continue;
      }
      if (tl.indexOf("|") >= 0 && i + 1 < n && isSepRow(lines[i + 1]) && splitRow(lines[i + 1]).length === splitRow(l).length) {
        flush(); r = table(lines, i); html += r.html; i = r.next; continue;
      }
      var lm = listMark(l);
      if (lm) { flush(); r = list(lines, i, lm); html += r.html; i = r.next; continue; }
      para.push(l); i++;
    }
    flush();
    return html;
  }
  // (a tab is four spaces where it indents, outside fenced code; inside, a
  // tab is kept — a Makefile copied from a reply must keep its tabs)
  function md(src) {
    var ls = String(src).split(NL), fence = "";
    for (var k = 0; k < ls.length; k++) {
      var t = ls[k].trim();
      if (fence) { if (t.startsWith(fence)) fence = ""; continue; }
      if (isFence(t)) fence = t.slice(0, 3);
      var m = 0; while (m < ls[k].length && (ls[k][m] === " " || ls[k][m] === TAB)) m++;
      if (ls[k].slice(0, m).indexOf(TAB) >= 0) ls[k] = ls[k].slice(0, m).split(TAB).join("    ") + ls[k].slice(m);
    }
    return blocks(ls);
  }

  // ── SVG images: a finished svg block (or an xml/html one that is an
  // <svg>) is shown as an image of a data: URL — never put into the page
  // as markup, so a script or a link in it neither runs nor loads (an
  // image runs no script and fetches nothing) ──
  function isSvg(lang, code) {
    var l = lang.toLowerCase(), t = code.trim();
    if (!t) return false;
    if (l === "svg") return true;
    if (l !== "xml" && l !== "html") return false;
    if (t.indexOf("<?xml") === 0) t = t.slice(t.indexOf("?>") + 2).trim();
    return t.indexOf("<svg") === 0;
  }
  function svgUrl(code) { return "data:image/svg+xml;charset=utf-8," + encodeURIComponent(code.trim()); }
  function svgBlock(code) {
    return "<div class='codewrap mmwrap svgwrap'><div class='codehead'><span>svg</span>" +
      "<button class='copybtn mmtoggle' type='button' title='Show the image or its source'>Source</button>" +
      "<button class='copybtn mmsvg' type='button' title='Download the image as SVG'>SVG</button>" +
      "<button class='copybtn' type='button' title='Copy the source'>Copy</button></div><div class='mmd'><img class='svgimg' alt='SVG image' src='" + escA(svgUrl(code)) + "'></div><pre><code>" + esc(code) + "</code></pre></div>";
  }
  // an SVG that does not parse: its source, said so
  if (typeof document !== "undefined") document.addEventListener("error", function (e) {
    var t = e.target;
    if (!t || !t.classList || !t.classList.contains("svgimg")) return;
    var w = t.closest(".svgwrap"); if (!w) return;
    t.closest(".mmd").innerHTML = "<div class='mmerr'>This SVG does not draw (not well-formed SVG)</div>"; w.classList.add("failed");
  }, true);

  // ── mermaid diagrams: the library is loaded on the first diagram, and
  // each source is drawn once (a streaming reply re-renders on every
  // token; a drawn diagram comes back from mmCache) ──
  var mmCache = {}, mmLib = null, mmPending = false, mmSeq = 0, mmFailedAt = 0;
  // a library that would not load is tried again a while later (not on
  // every token of a streaming reply), its diagrams with it
  function mmExpire() {
    if (!mmFailedAt || Date.now() - mmFailedAt < 30000) return;
    mmLib = null; mmFailedAt = 0;
    for (var k in mmCache) if (mmCache[k].lib) delete mmCache[k];
  }
  function mermaidBlock(code) {
    mmExpire();
    var e = mmCache[code], ready = e && (e.svg || e.err);
    if (!ready) mmLater();
    var fig = !ready ? "<div class='mmwait'>drawing the diagram…</div>" : e.svg ? e.svg : "<div class='mmerr'>" + esc(e.err) + "</div>";
    return "<div class='codewrap mmwrap" + (ready && !e.svg ? " failed" : "") + "'" + (ready ? "" : " data-mm='1'") + "><div class='codehead'><span>mermaid</span>" +
      "<button class='copybtn mmtoggle' type='button' title='Show the diagram or its source'>Source</button>" +
      "<button class='copybtn mmsvg' type='button' title='Download the diagram as SVG'>SVG</button>" +
      "<button class='copybtn' type='button' title='Copy the source'>Copy</button></div><div class='mmd'>" + fig + "</div><pre><code>" + esc(code) + "</code></pre></div>";
  }
  function mmLater() { if (!mmPending && typeof document !== "undefined") { mmPending = true; setTimeout(mmDraw, 0); } }
  function mmLoad() {
    if (!mmLib) mmLib = new Promise(function (ok, no) {
      var sc = document.createElement("script"); sc.src = MERMAID_SRC; sc.async = true;
      sc.onload = function () {
        try { mmInit(); ok(); } catch (e) { no(e); }
      };
      sc.onerror = function () {
        sc.remove(); mmFailedAt = Date.now();
        fetch(MERMAID_SRC).then(function (r) { return r.text(); }).then(function (t) { no(new Error(t.trim() || "cannot load it")); }, function () { no(new Error("cannot load it")); });
      };
      document.head.appendChild(sc);
    });
    return mmLib;
  }
  function mmInit() { mermaid.initialize({ startOnLoad: false, securityLevel: "strict", theme: themeNow() === "light" ? "default" : "dark", fontFamily: "system-ui, sans-serif" }); }
  // another theme: the diagrams drawn again in it
  function mmRetheme() {
    if (!mmLib) return;
    mmLib.then(function () {
      mmInit(); mmCache = {};
      document.querySelectorAll(".mmwrap:not(.svgwrap)").forEach(function (w) { if (!w.classList.contains("failed")) w.setAttribute("data-mm", "1"); });
      mmDraw();
    }, function () {});
  }
  // the drawing of src: a promise of its cache entry
  function mmGet(src) {
    mmExpire();
    if (!mmCache[src]) {
      var e = mmCache[src] = {}, id = "mmd" + (++mmSeq);
      e.p = mmLoad().then(function () {
        return mermaid.render(id, src).then(function (r) { e.svg = r.svg; }, function (x) {
          e.err = "This diagram does not parse: " + String((x && x.message) || x);
          [id, "d" + id].forEach(function (k) { var j = g(k); if (j) j.remove(); });
        });
      }, function (x) { e.lib = true; e.err = "Diagrams are unavailable — mermaid.js: " + String((x && x.message) || x) + " (tried again in half a minute)"; })
        .then(function () { return e; });
    }
    return mmCache[src].p;
  }
  function mmDraw() {
    mmPending = false;
    document.querySelectorAll(".mmwrap[data-mm]").forEach(function (w) {
      var src = w.querySelector("code").textContent;
      w.removeAttribute("data-mm");
      mmGet(src).then(function (e) {
        // (drawn for a theme since replaced: the newer drawing decides)
        if (mmCache[src] !== e) return;
        var d = w.querySelector(".mmd");
        if (e.svg) { d.innerHTML = e.svg; w.classList.remove("failed"); }
        else { d.innerHTML = "<div class='mmerr'>" + esc(e.err) + "</div>"; w.classList.add("failed"); }
      });
    });
  }
  function mmClick(e) {
    var t = e.target.closest(".mmtoggle"), w;
    if (t) { w = t.closest(".mmwrap"); t.textContent = w.classList.toggle("showsrc") ? (w.classList.contains("svgwrap") ? "Image" : "Diagram") : "Source"; return true; }
    t = e.target.closest(".mmsvg");
    if (t) {
      // (an SVG block's file is its source; a diagram's, the drawing)
      var sw = t.closest(".mmwrap"), sv = sw.querySelector(".mmd svg"), txt = sw.classList.contains("svgwrap") ? sw.querySelector("code").textContent : sv ? sv.outerHTML : "";
      if (!txt) return true;
      var a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([txt], { type: "image/svg+xml" })); a.download = sw.classList.contains("svgwrap") ? "image.svg" : "diagram.svg";
      document.body.appendChild(a); a.click(); a.remove(); setTimeout(function () { URL.revokeObjectURL(a.href); }, 5000);
      return true;
    }
    t = e.target.closest(".mmd img.svgimg");
    if (t) { var li = g("lbimg"); li.className = "svg"; li.src = t.src; g("lightbox").classList.add("show"); return true; }
    t = e.target.closest(".mmd svg");
    if (t) {
      var c = t.cloneNode(true), vb = t.viewBox && t.viewBox.baseVal;
      if (vb && vb.width) { c.setAttribute("width", vb.width); c.setAttribute("height", vb.height); c.removeAttribute("style"); }
      var im = g("lbimg"); im.className = "svg"; im.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(c.outerHTML);
      g("lightbox").classList.add("show"); return true;
    }
    return false;
  }

  // ── clipboard ──
  function fallbackCopy(t) {
    var a = el("textarea"); a.value = t; a.style.position = "fixed"; a.style.opacity = "0"; document.body.appendChild(a); a.select();
    var ok = false; try { ok = document.execCommand("copy"); } catch (ignored) {}
    a.remove(); return ok;
  }
  function copyText(t, btn) {
    function done(ok) {
      if (!btn) { toast(ok ? "Copied" : "Could not copy", !ok); return; }
      var o = btn.dataset.l || (btn.dataset.l = btn.textContent);
      btn.textContent = ok ? "Copied ✓" : "Copy failed";
      setTimeout(function () { btn.textContent = o; }, 1500);
    }
    if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(t).then(function () { done(true); }, function () { done(fallbackCopy(t)); });
    else done(fallbackCopy(t));
  }
  document.addEventListener("click", function (e) {
    if (!e.target.closest || mmClick(e)) return;
    var b = e.target.closest(".copybtn");
    if (!b) return;
    var w = b.closest(".codewrap"); if (w) copyText(w.querySelector("code").textContent, b);
  });

  // ── attachments ──
  function blobUrl(id) {
    if (blobs[id]) return Promise.resolve(blobs[id]);
    var h = {}; if (tok()) h["Authorization"] = "Bearer " + tok();
    return fetch("/web/uploads/" + id, { headers: h }).then(function (r) {
      if (!r.ok) throw new Error("http " + r.status);
      return r.blob();
    }).then(function (b) { return blobPut(id, URL.createObjectURL(b)); });
  }
  // The files' object URLs, BLOBS_KEEP at most: the oldest one no picture
  // or video on the page shows is let go first (never the one just put:
  // it is about to be shown).
  var blobOrder = [], BLOBS_KEEP = 48;
  function blobPut(id, u) {
    if (blobs[id]) URL.revokeObjectURL(blobs[id]); else blobOrder.push(id);
    blobs[id] = u;
    for (var k = 0; blobOrder.length > BLOBS_KEEP && k < blobOrder.length; ) {
      var o = blobOrder[k], ou = blobs[o], shown = false;
      document.querySelectorAll("img, video, audio").forEach(function (m) { if (m.src === ou) shown = true; });
      if (shown || o === id) { k++; continue; }
      URL.revokeObjectURL(ou); delete blobs[o]; blobOrder.splice(k, 1);
    }
    return u;
  }
  function isImg(m) { return m.startsWith("image/") && m !== "image/svg+xml"; }
  // Which of these files the model learns only the name, type and size of,
  // said before they are sent and at the message: pictures and video, but
  // for a PNG or JPEG when the model sees (sees: null until it is loaded).
  // A remote session's files go to an agent with a model of its own.
  var sees = null;
  function unseen(files) {
    if (remCur !== null) return null;
    var l = files.filter(function (f) {
      var m = f.mime || "";
      return m.startsWith("video/") || (isImg(m) && !(sees !== false && (m === "image/png" || m === "image/jpeg")));
    });
    return l.length ? el("div", "unseen", "The model does not see " + l.map(function (f) { return f.name; }).join(", ") + ": it learns only the name, type and size.") : null;
  }
  function setSees(m) {
    var was = sees; sees = m.resident && m.resident === m.current && "sees" in m ? m.sees : null;
    if (was === sees) return;
    drawPending(); g("chat").querySelectorAll(".msg.user .col").forEach(noteUnseen);
  }
  // … at a message of this browser's own chat, for the model there is now
  function noteUnseen(col) {
    var o = col.querySelector(".unseen"); if (o) o.remove();
    var n = col.atts && apiCur === null ? unseen(col.atts) : null; if (n) col.appendChild(n);
  }
  function renderAtts(col, atts) {
    if (!atts || !atts.length) return;
    var box = el("div", "atts");
    atts.forEach(function (a) {
      var m = a.mime || "";
      if (isImg(m)) {
        var im = el("img"); im.alt = a.name; im.title = a.name + " · " + human(a.size); box.appendChild(im);
        blobUrl(a.id).then(function (u) { im.src = u; im.onclick = function () { g("lbimg").className = ""; g("lbimg").src = u; g("lightbox").classList.add("show"); }; }).catch(function () { im.alt = a.name + " (unavailable)"; });
      } else if (m.startsWith("video/") || m.startsWith("audio/")) {
        var v = el(m.startsWith("video/") ? "video" : "audio"); v.controls = true; v.preload = "metadata"; v.title = a.name; box.appendChild(v);
        blobUrl(a.id).then(function (u) { v.src = u; }).catch(function () {});
      } else {
        var c = el("a", "chip"); c.appendChild(el("span", "", "📄 " + a.name)); c.appendChild(el("small", "", human(a.size))); c.title = "Download " + a.name; c.href = "#";
        c.onclick = function (ev) {
          ev.preventDefault();
          blobUrl(a.id).then(function (u) { var d = el("a"); d.href = u; d.download = a.name; document.body.appendChild(d); d.click(); d.remove(); }).catch(function (e) { toast("Could not download: " + e.message, true); });
        };
        box.appendChild(c);
      }
    });
    col.insertBefore(box, col.firstChild);
  }
  function addFiles(files) {
    if (apiCur !== null) { toast("This API session is read-only.", true); return; }
    for (var k = 0; k < files.length; k++) upload(files[k]);
  }
  function upload(f) {
    if (!f.size) { toast((f.name || "the file") + " is empty.", true); return; }
    if (f.size > MAXUP) { toast(f.name + " is larger than 64 MiB.", true); return; }
    var p = { name: f.name || "pasted", size: f.size, mime: f.type || "application/octet-stream", id: null, pct: 0, err: "", file: f, url: "" };
    if (isImg(p.mime)) p.url = URL.createObjectURL(f);
    pending.push(p); drawPending();
    var x = new XMLHttpRequest(); p.xhr = x;
    x.open("POST", "/web/uploads?name=" + encodeURIComponent(p.name));
    x.setRequestHeader("Content-Type", p.mime);
    if (tok()) x.setRequestHeader("Authorization", "Bearer " + tok());
    x.upload.onprogress = function (e) { if (e.lengthComputable) { p.pct = e.loaded * 100 / e.total; drawPending(); } };
    x.onload = function () {
      if (x.status === 401 && askToken()) { dropPending(p); upload(f); return; }
      if (x.status !== 200) {
        var m = "http " + x.status; try { m = JSON.parse(x.responseText).error || m; } catch (ignored) {}
        p.err = m; drawPending(); toast("Upload failed: " + m, true); return;
      }
      var r = JSON.parse(x.responseText); p.id = r.id; p.name = r.name; p.mime = r.mime; p.pct = 100;
      blobPut(r.id, URL.createObjectURL(f));
      drawPending();
    };
    x.onerror = function () { p.err = "network error"; drawPending(); };
    x.send(f);
  }
  function dropPending(p) { if (p.xhr && !p.id && !p.err) p.xhr.abort(); unpreview([p]); pending = pending.filter(function (q) { return q !== p; }); drawPending(); }
  // chips that leave the composer let their previews go
  function unpreview(ps) { ps.forEach(function (p) { if (p.url) { URL.revokeObjectURL(p.url); p.url = ""; } }); }
  // … and come back with them (a message that did not go)
  function repending(ps) {
    ps.forEach(function (p) { if (!p.url && p.file && isImg(p.mime)) p.url = URL.createObjectURL(p.file); });
    pending = ps.concat(pending.filter(function (q) { return ps.indexOf(q) < 0; })); drawPending();
  }
  function drawPending() {
    var box = g("pending"); box.innerHTML = "";
    pending.forEach(function (p) {
      var c = el("div", "pchip" + (p.err ? " err" : ""));
      if (p.url) { var im = el("img"); im.src = p.url; c.appendChild(im); } else c.appendChild(el("span", "", "📄"));
      c.appendChild(el("span", "pn", p.name));
      c.appendChild(el("small", "", p.err ? p.err : (p.id ? human(p.size) : Math.floor(p.pct) + " %")));
      var x = el("button", "", "×"); x.title = "Remove"; x.onclick = function () { dropPending(p); }; c.appendChild(x);
      if (!p.id && !p.err) { var pr = el("div", "prog"); pr.style.width = p.pct + "%"; c.appendChild(pr); }
      box.appendChild(c);
    });
    var no = unseen(pending); if (no) box.appendChild(no);
  }

  // ── chat ──
  function addMsg(role) {
    var e = g("empty"); if (e) e.remove();
    var m = el("div", "msg " + role);
    m.appendChild(el("div", "who", { user: "You", assistant: "AI", system: "SYS", tool: "⚙" }[role] || "?"));
    var col = el("div", "col"); m.appendChild(col);
    g("chat").appendChild(m);
    return col;
  }
  function userMsg(text, atts, id) {
    var c = addMsg("user"); if (id) c.parentNode.dataset.id = id;
    if (text) c.appendChild(el("div", "body", text));
    renderAtts(c, atts); c.atts = atts; noteUnseen(c);
    scroll(true); return c;
  }
  function addActions(col, text, id) {
    var a = el("div", "actions");
    var cp = el("button", "act", "Copy"); cp.title = "Copy this reply (markdown)"; cp.onclick = function () { copyText(text, cp); }; a.appendChild(cp);
    if (id && apiCur === null && remCur === null) {
      var br = el("button", "act", "⎇ Branch"); br.title = "A new conversation with the turns up to this reply, and none after";
      br.onclick = function () { branch(id); }; a.appendChild(br);
    }
    col.appendChild(a);
  }
  function toolFold(col, name, args) {
    var a = args || ""; try { a = JSON.stringify(JSON.parse(a)); } catch (ignored) {}
    var d = el("details", "fold"), sm = el("summary", "", "● " + name + "(" + (a.length > 120 ? a.slice(0, 120) + "…" : a) + ")");
    sm.title = a; d.appendChild(sm); d.appendChild(el("div", "fbody", "(running…)")); col.appendChild(d); scroll(); return d;
  }
  function toolDone(d, text, err) {
    var sm = d.querySelector("summary"), first = (text.split(NL)[0] || "").trim();
    sm.textContent = (err ? "✗" : "●") + sm.textContent.slice(1) + "   ⎿ " + (first.length > 100 ? first.slice(0, 100) + "…" : first || "(empty)");
    d.querySelector(".fbody").textContent = text.length > 60000 ? text.slice(0, 60000) + NL + "… (" + fmt(text.length - 60000) + " more characters)" : text;
  }
  function aiMsg(text, id) {
    var c = addMsg("assistant"); if (id) c.parentNode.dataset.id = id;
    var b = el("div", "body"); b.innerHTML = md(text); b.dataset.raw = text; c.appendChild(b);
    addActions(c, text, id); return c;
  }
  function scroll(force) { var c = g("chat"); if (force || c.scrollHeight - c.scrollTop - c.clientHeight < 120) c.scrollTop = c.scrollHeight; }

  async function loadConvs() { convList = await api("GET", "/web/conversations"); drawConvs(); }
  function drawConvs() {
    // (a Delete that had the keyboard's focus gets it back after a redraw)
    var fa = document.activeElement, fdel = fa && fa.dataset ? fa.dataset.convdel : undefined;
    var box = g("convs"); box.innerHTML = "";
    var byId = {}, kids = {}, roots = [];
    convList.forEach(function (c) { byId[c.id] = c; });
    convList.forEach(function (c) { if (c.parent_id >= 0 && byId[c.parent_id]) (kids[c.parent_id] = kids[c.parent_id] || []).push(c); else roots.push(c); });
    function row(c, depth) {
      var d = el("div", "conv" + (c.id === cur ? " active" : ""));
      d.style.paddingLeft = (16 + Math.min(depth, 4) * 14) + "px";
      if (c.parent_id >= 0) { var ic = el("i", "", "⎇"); ic.title = "A branch"; d.appendChild(ic); }
      d.appendChild(el("span", "", c.title || "New chat"));
      var x = el("button", "del", "×"); x.type = "button"; x.title = "Delete"; x.dataset.convdel = String(c.id);
      x.onclick = async function (ev) {
        ev.stopPropagation(); if (busy) return;
        if (!confirm("Delete this conversation?" + (kids[c.id] ? " Its branches stay." : ""))) return;
        await api("DELETE", "/web/conversations/" + c.id); if (cur === c.id) newChat(); else loadConvs();
      };
      d.appendChild(x);
      d.onclick = function () { if (!busy) openConv(c.id); };
      box.appendChild(d);
      if (fdel === String(c.id)) x.focus({ preventScroll: true });
      (kids[c.id] || []).forEach(function (k) { row(k, depth + 1); });
    }
    roots.forEach(function (c) { row(c, 0); });
  }
  function readOnly(on) { g("composer").classList.toggle("ro", on); }
  function leaveApi() {
    apiCur = null; apiVer = -1; clearTimeout(apiTimer); readOnly(false); drawApis();
    remCur = null; remVer = -1; remMcp = null; remMcpTxt = ""; closeMcp(); clearTimeout(remTimer); g("composer").classList.remove("rem"); g("inp").placeholder = "Message the model…" + enterHint(); drawRems(); drawPending();
  }
  async function openConv(id) {
    leaveApi();
    cur = id;
    var msgs = await api("GET", "/web/conversations/" + id + "/messages");
    if (cur !== id) return;
    g("chat").innerHTML = "";
    var me = convList.filter(function (c) { return c.id === id; })[0];
    if (me && me.parent_id >= 0) {
      var p = convList.filter(function (c) { return c.id === me.parent_id; })[0], bn = el("div", "banner");
      bn.appendChild(document.createTextNode("⎇ A branch of "));
      if (p) { var a = el("a", "", p.title || "a conversation"); a.onclick = function () { if (!busy) openConv(p.id); }; bn.appendChild(a); }
      else bn.appendChild(document.createTextNode("a conversation since deleted"));
      g("chat").appendChild(bn);
    }
    // (a reply that called MCP tools is one column: its text, each call
    // with its result, and the text after them)
    var col = null, open = [];
    msgs.forEach(function (m) {
      if (m.role === "user") { col = null; open = []; userMsg(m.content, m.attachments, m.id); return; }
      if (!col) col = addMsg("assistant");
      if (m.role === "tool") {
        var bad = m.content.indexOf("Error: ") === 0;
        toolDone(open.shift() || toolFold(col, "tool", ""), bad ? m.content.slice(7) : m.content, bad); return;
      }
      if (m.content) { var b = el("div", "body"); b.innerHTML = md(m.content); b.dataset.raw = m.content; col.appendChild(b); }
      if (m.calls && m.calls.length) { m.calls.forEach(function (c) { open.push(toolFold(col, c.name, c.args)); }); return; }
      if (m.id) col.parentNode.dataset.id = m.id;
      addActions(col, m.content, m.id); col = null; open = [];
    });
    scroll(true); drawConvs(); updateCtx();
  }
  function newChat() { if (busy) return; leaveApi(); cur = null; g("chat").innerHTML = "<div id='empty'>Start a conversation.</div>"; drawConvs(); setCtx(null); g("inp").focus(); }
  async function branch(id) {
    if (busy || cur === null) return;
    try {
      var r = await api("POST", "/web/conversations/" + cur + "/branch", { message_id: id });
      await loadConvs(); await openConv(r.conversation_id);
      toast("Branched: this conversation goes on from that reply; the original is unchanged.");
    } catch (e) { toast("Could not branch: " + e.message, true); }
  }
  // (on a touch screen Enter is a new line: the Send button sends)
  function onKey(e) { if (e.key === "Enter" && !e.shiftKey && !coarse()) { e.preventDefault(); sendOrStop(); } }
  function grow() { var t = g("inp"); t.style.height = "auto"; t.style.height = Math.min(t.scrollHeight, window.innerHeight * 0.4) + "px"; }
  function setBusy(b) { busy = b; var s = g("send"); s.textContent = b ? "Stop" : "Send"; s.className = b ? "stop" : ""; g("modelsel").disabled = b; document.querySelectorAll(".usebtn").forEach(function (u) { u.disabled = b; }); }
  function sendOrStop() { if (busy) { if (ctl) ctl.abort(); return; } if (loading) return; send(); }
  // A stream frame's error that ends the stream ("" none): a frame of no
  // kind that says why. (A tool_result's error is true when the call
  // failed: the call's, shown with it, and the reply goes on.)
  function streamErr(f) { return !f.t && typeof f.error === "string" ? f.error : ""; }

  async function send() {
    if (remCur !== null) { remSay(); return; }
    if (apiCur !== null) return;
    var text = val("inp");
    if (pending.some(function (p) { return !p.id && !p.err; })) { toast("Wait for the uploads to finish.", true); return; }
    var ready = pending.filter(function (p) { return p.id && !p.err; });
    if (!text && !ready.length) return;
    if (!current) { toast("Pick a model first.", true); return; }
    var atts = ready.map(function (p) { return { id: p.id, name: p.name, mime: p.mime, size: p.size }; });
    // (the draft comes back if the server never took the turn)
    var sentFiles = pending.slice(), started = false;
    unpreview(sentFiles); pending = []; drawPending();
    g("inp").value = ""; grow();
    var ucol = userMsg(text, atts);
    var col = addMsg("assistant");
    // (the reasoning gathers in a fold either way; the Think box decides
    // whether the fold starts open — a click opens or shuts it any time)
    var think = null, tbody = null, thinkEnd = false, body = el("div", "body cursor"); col.appendChild(body);
    var answer = "", reasoning = "", t0 = performance.now(), firstTok = 0, call = null, called = 0;
    // a round of the reply is over (it called a tool): its text stays, the
    // next round's goes below the call
    function endRound() {
      body.classList.remove("cursor"); if (!answer) body.remove();
      if (think && !thinkEnd) { think.open = false; think.querySelector("summary").textContent = "Thoughts"; }
      think = null; tbody = null; thinkEnd = false; answer = ""; reasoning = "";
    }
    setBusy(true); status("busy", "generating…");
    ctl = new AbortController();
    try {
      var r = await raw("POST", "/web/chat/stream", { conversation_id: cur, content: text, attachments: atts.map(function (a) { return a.id; }), think: g("think").checked, effort: efforts.length ? g("effort").value : "", model: current, max_tokens: tokOpt("maxtok"), min_tokens: tokOpt("mintok") }, ctl.signal);
      var rd = r.body.getReader(), dec = new TextDecoder(), buf = "", done = null;
      for (;;) {
        var x = await rd.read(); if (x.done) break;
        buf += dec.decode(x.value, { stream: true });
        var k;
        while ((k = buf.indexOf(NL)) >= 0) {
          var line = buf.slice(0, k); buf = buf.slice(k + 1);
          if (!line.trim()) continue;
          var f = JSON.parse(line);
          if (streamErr(f)) throw new Error(streamErr(f));
          if (f.t === "start") {
            started = true;
            if (f.user_message_id > 0) ucol.parentNode.dataset.id = f.user_message_id;
            if (f.conversation_id >= 0 && cur !== f.conversation_id) { cur = f.conversation_id; loadConvs(); }
            status("busy", "prompt read (" + f.prompt_tokens + " new tokens), generating…");
            if (f.note) col.insertBefore(el("div", "stats", f.note), col.firstChild);
          } else if (f.t === "tool") {
            endRound(); call = toolFold(col, f.name, f.args); called++;
            body = el("div", "body cursor"); col.appendChild(body);
            status("busy", "running the tool " + f.name + "…");
          } else if (f.t === "tool_result") {
            if (call) toolDone(call, f.text, f.error); call = null;
            status("busy", "generating…");
          } else if (f.t === "note") {
            col.insertBefore(el("div", "stats", f.text), body);
          } else if (f.t === "think") {
            if (!think) { think = el("details", "think"); think.open = g("think").checked; think.appendChild(el("summary", "", "Thinking…")); tbody = el("div", "tbody"); think.appendChild(tbody); col.insertBefore(think, body); }
            reasoning += f.d; tbody.textContent = reasoning; if (!firstTok) firstTok = performance.now(); scroll();
          } else if (f.t === "text") {
            if (think && !thinkEnd && !answer) { thinkEnd = true; think.open = false; think.querySelector("summary").textContent = "Thought for " + ((performance.now() - (firstTok || t0)) / 1000).toFixed(1) + " s"; }
            answer += f.d; body.innerHTML = md(answer); body.dataset.raw = answer; if (!firstTok) firstTok = performance.now(); scroll();
          } else if (f.t === "done") { done = f; }
        }
      }
      body.classList.remove("cursor");
      if (think && !thinkEnd) { thinkEnd = true; think.open = false; think.querySelector("summary").textContent = "Thoughts"; }
      if (done) {
        var tps = done.gen_ms > 0 ? (done.tokens * 1000 / done.gen_ms).toFixed(1) : "–";
        if (done.message_id > 0) col.parentNode.dataset.id = done.message_id;
        addActions(col, answer, done.message_id > 0 ? done.message_id : 0);
        col.appendChild(el("div", "stats", done.tokens + " tokens · " + tps + " tok/s · prompt " + done.prompt_tokens + " new tokens in " + (done.prompt_ms / 1000).toFixed(1) + " s" + (done.finish === "length" ? " · stopped at the token limit" : "")));
      }
      if (!answer && !reasoning) { if (called) body.remove(); else body.innerHTML = "<span class='errtxt'>(no reply)</span>"; }
    } catch (err) {
      body.classList.remove("cursor");
      if (!started) {
        // not stored: the message and its files are the draft again
        g("inp").value = mergeDraft(text, g("inp").value); grow();
        repending(sentFiles);
      }
      if (err.name === "AbortError") col.appendChild(el("div", "stats", !started ? "stopped — the message was not sent" : called ? "stopped — the rest of the reply is not kept (its tool calls and their results are)" : "stopped — a stopped reply is not kept"));
      else { var e = el("div", "errtxt", "error: " + err.message + (started ? "" : " — the message was not sent; it is back in the box")); col.appendChild(e); toast(err.message, true); }
    }
    ctl = null; setBusy(false); refreshStatus(); loadConvs(); updateCtx(); g("inp").focus();
  }

  // ── how much of the context the conversation fills ──
  async function updateCtx() {
    if (cur === null) { setCtx(null); return; }
    var my = cur;
    try { var t = await api("GET", "/web/conversations/" + cur + "/tokens"); if (my === cur && apiCur === null) setCtx(t); } catch (ignored) {}
  }
  function setCtx(t) {
    var box = g("ctx");
    if (!t) { box.style.display = "none"; return; }
    box.style.display = "flex";
    var pct = t.n_ctx ? Math.min(100, t.tokens * 100 / t.n_ctx) : 0;
    g("ctxt").textContent = (t.exact ? "" : "≈ ") + fmt(t.tokens) + (t.n_ctx ? " / " + fmt(t.n_ctx) : "") + " tokens" + (t.total ? " · Σ " + fmt(t.total) : "");
    g("ctxbar").firstChild.style.width = pct + "%";
    box.className = pct > 95 ? "full" : pct > 80 ? "warn" : "";
    box.title = t.title || ("The whole conversation as the model reads it — your system prompt, every turn and the attached files" +
      (t.n_ctx ? ": " + pct.toFixed(1) + " % of the model's context" : "") + (t.exact ? "" : " (an estimate: no model is loaded)"));
  }

  // ── API sessions (read-only) ──
  async function pollApis() {
    if (authPaused) { setTimeout(pollApis, 4000); return; }
    try { apiList = await api("GET", "/web/api-sessions"); drawApis(); } catch (ignored) {}
    setTimeout(pollApis, apiList.some(function (s) { return s.state === "live"; }) ? 1500 : 4000);
  }
  function ago(ms) { var s = Math.max(0, (Date.now() - ms) / 1000); return s < 60 ? Math.floor(s) + " s" : s < 3600 ? Math.floor(s / 60) + " min" : s < 86400 ? Math.floor(s / 3600) + " h" : Math.floor(s / 86400) + " d"; }
  function drawApis() {
    var box = g("apis"); box.innerHTML = "";
    g("apishead").className = "sechead" + (apiList.length ? "" : " none");
    apiList.forEach(function (s) {
      var d = el("div", "conv" + (s.id === apiCur ? " active" : ""));
      var dot = el("span", "live" + (s.state === "live" ? " on" : s.state === "no reply" ? " bad" : "")); d.appendChild(dot);
      d.appendChild(el("span", "", s.title || "(no user message)"));
      d.appendChild(el("small", "", s.state === "live" ? "live" : ago(s.updated)));
      d.title = (s.client || "unknown client") + " · " + s.model + " · " + s.requests + " requests" + (s.named ? " · named by the client" : "");
      d.onclick = function () { if (!busy) openApi(s.id); };
      box.appendChild(d);
    });
  }
  function openApi(id) {
    leaveApi();
    cur = null; apiCur = id; apiVer = -1; apiHead = null;
    g("chat").innerHTML = "<div id='empty'>loading…</div>";
    readOnly(true); drawConvs(); drawApis(); setCtx(null); pollApi();
  }
  function textOf(c) {
    if (c === null || c === undefined) return "";
    if (typeof c === "string") return c;
    if (Array.isArray(c)) return c.map(function (p) { return p.type === "text" || p.text !== undefined ? (p.text || "") : "[" + (p.type || "part") + "]"; }).join(NL);
    return JSON.stringify(c);
  }
  function fold(col, title, text, open) {
    var d = el("details", "fold"); d.open = !!open; d.appendChild(el("summary", "", title));
    var t = text.length > 60000 ? text.slice(0, 60000) + NL + "… (" + fmt(text.length - 60000) + " more characters)" : text;
    d.appendChild(el("div", "fbody", t)); col.appendChild(d); return d;
  }
  function toolBox(col, tc) {
    var fn = tc.function || tc, args = fn.arguments;
    if (typeof args === "string") { try { args = JSON.stringify(JSON.parse(args), null, 2); } catch (ignored) {} } else args = JSON.stringify(args, null, 2);
    var b = el("div", "toolcall"); if (tc.id) b.dataset.id = tc.id; b.appendChild(el("b", "", "tool call · " + (fn.name || "?")));
    var pre = el("pre"); pre.appendChild(el("code", "", args || "")); b.appendChild(pre); col.appendChild(b);
  }
  function splitThink(rawt, open, tags) {
    var ot = tags ? tags[0] : "<think>", ct = tags ? tags[1] : "</think>", t = rawt.indexOf(ot);
    if (!open && !(t >= 0 && rawt.slice(0, t).trim() === "")) return { r: null, a: rawt, thinking: false };
    var from = open ? 0 : t + ot.length, e = rawt.indexOf(ct, from);
    if (e < 0) return { r: rawt.slice(from), a: "", thinking: true };
    return { r: rawt.slice(from, e), a: rawt.slice(e + ct.length), thinking: false };
  }
  function showReply(col, rawt, open, live, tags) {
    var keep = col.querySelector("details.think"), was = keep ? keep.open : live;
    col.innerHTML = "";
    var p = splitThink(rawt, open, tags);
    if (p.r !== null && p.r.trim()) {
      var th = el("details", "think"); th.open = keep ? was : (p.thinking ? (live ? g("think").checked : true) : false);
      th.appendChild(el("summary", "", p.thinking ? (live ? "Thinking…" : "Thoughts (the reply ended inside them)") : "Thoughts")); th.appendChild(el("div", "tbody", p.r.trim())); col.appendChild(th);
    }
    var b = el("div", "body" + (live ? " cursor" : "")); b.innerHTML = md(p.a.trim()); b.dataset.raw = p.a.trim(); col.appendChild(b);
    if (!live && p.a.trim()) addActions(col, p.a.trim(), 0);
  }
  function apiMsg(m) {
    var role = m.role, text = textOf(m.content), col;
    if (role === "system" || role === "developer") { col = addMsg("system"); fold(col, "System prompt · " + fmt(text.length) + " characters", text, false); return; }
    if (role === "user") { userMsg(text); return; }
    if (role === "tool" || role === "function") {
      // (a failed call's result begins "Error: ", as the web chat writes it)
      col = addMsg("tool");
      var bad = text.indexOf("Error: ") === 0;
      var rf = fold(col, (bad ? "✗ " : "") + "Tool result" + (m.name ? " · " + m.name : "") + " · " + fmt(text.length) + " characters", bad ? text.slice(7) : text, false);
      if (m.tool_call_id) rf.dataset.id = m.tool_call_id;
      return;
    }
    col = addMsg("assistant");
    var rs = m.reasoning_content || m.reasoning || m.thinking;
    if (rs) { var th = el("details", "think"); th.appendChild(el("summary", "", "Thoughts")); th.appendChild(el("div", "tbody", rs)); col.appendChild(th); }
    if (text) { var b = el("div", "body"); b.innerHTML = md(text); b.dataset.raw = text; col.appendChild(b); }
    (m.tool_calls || []).forEach(function (tc) { toolBox(col, tc); });
    if (text) addActions(col, text, 0);
  }
  function apiBanner(d) {
    var b = el("div", "banner");
    b.textContent = "API session · " + (d.client || "unknown client") + " · " + d.model + " · " + d.proto + " · " + d.requests + " request" + (d.requests === 1 ? "" : "s") +
      " · last: prompt " + fmt(d.prompt_tokens) + " + reply " + fmt(d.tokens) + " tokens · " + (d.state === "live" ? "generating now" : "updated " + ago(d.updated) + " ago");
    return b;
  }
  async function pollApi() {
    clearTimeout(apiTimer);
    if (apiCur === null) return;
    var my = apiCur, d;
    try { d = await api("GET", "/web/api-sessions/" + my + "?v=" + apiVer); }
    catch (e) {
      if (my !== apiCur) return;
      if (e.message.indexOf("no such") >= 0) { g("chat").innerHTML = "<div id='empty'>This API session is gone — the server keeps the last 40, in memory, until it restarts.</div>"; return; }
      apiTimer = setTimeout(pollApi, 3000); return;
    }
    if (my !== apiCur) return;
    var c = g("chat"), stick = apiVer < 0 || c.scrollHeight - c.scrollTop - c.clientHeight < 120;
    if (d.messages) {
      c.innerHTML = ""; apiHead = apiBanner(d); c.appendChild(apiHead);
      // (each message's number in the conversation: the server's count of
      // the oldest it left out, then its place — the side panel keeps to
      // an item by it as the oldest go)
      // (a leading system message is kept apart, as the server keeps it)
      var sysOff = d.messages.length && d.messages[0].role === "system" ? 1 : 0;
      d.messages.forEach(function (m, i) { apiMsg(m); paneSeq(i < sysOff ? "s" : "a" + ((d.first || 0) + i - sysOff)); });
      if (d.state !== "live" && d.reply) showReply(addMsg("assistant"), d.reply, d.think_open, false, d.think_tags);
      if (d.state === "no reply") { var nc = addMsg("assistant"); nc.appendChild(el("div", "stats", "(the last request got no reply: the client went away, or the request failed)")); }
      if (d.state === "live") { var lc = addMsg("assistant"); lc.id = "apilive"; }
      apiVer = d.version;
    } else if (apiHead) { var nb = apiBanner(d); apiHead.replaceWith(nb); apiHead = nb; }
    var lv = g("apilive");
    if (lv && d.live !== undefined) showReply(lv, d.live, d.think_open, true, d.think_tags);
    setCtx(d.prompt_tokens + d.tokens > 0 ? { tokens: d.prompt_tokens + d.tokens, n_ctx: d.n_ctx || 0, exact: true, total: d.total_tokens,
      title: "The conversation as the last finished request had it: its prompt and the reply" + (d.n_ctx ? " (of the loaded model's " + fmt(d.n_ctx) + ")" : "") +
        ". Σ: the tokens of all " + d.requests + " request" + (d.requests === 1 ? "" : "s") + " together, prompts and replies" } : null);
    if (stick) c.scrollTop = c.scrollHeight;
    apiTimer = setTimeout(pollApi, d.state === "live" ? 700 : 2000);
  }

  // ── remote sessions (ncode's /remote): followed and written to ──
  async function loadRems() { try { remList = await api("GET", "/web/remote"); drawRems(); } catch (ignored) {} }
  async function pollRems() {
    if (authPaused) { setTimeout(pollRems, 4000); return; }
    await loadRems();
    setTimeout(pollRems, remList.some(function (s) { return s.busy; }) ? 1500 : 4000);
  }
  function remState(s) { return s.closed ? "closed" : !s.connected ? "away" : s.busy ? "working" : "connected"; }
  function remName(s) { return s.title || ("ncode · " + base(s.cwd || "") ); }
  function drawRems() {
    // (the list is drawn anew every few seconds: a Delete that had the
    // keyboard's focus gets it back)
    var fa = document.activeElement, fdel = fa && fa.dataset ? fa.dataset.remdel : undefined;
    var box = g("rems"); box.innerHTML = "";
    g("remhead").className = "sechead" + (remList.length ? "" : " none");
    remList.forEach(function (s) {
      var st = remState(s), d = el("div", "conv" + (s.id === remCur ? " active" : ""));
      d.appendChild(el("span", "live" + (st === "working" ? " on" : st === "away" ? " away" : st === "closed" ? " gone" : "")));
      d.appendChild(el("span", "", remName(s)));
      d.appendChild(el("small", "", st === "working" ? "working" : st === "closed" ? "closed" : ago(s.updated)));
      d.title = (s.client || "ncode") + " · " + s.cwd + " · " + s.model + " · " + st;
      var x = el("button", "del", "×"); x.type = "button"; x.title = "Delete"; x.dataset.remdel = String(s.id);
      x.onclick = function (ev) { ev.stopPropagation(); remDelete(s.id); };
      d.appendChild(x);
      d.onclick = function () { if (!busy) openRem(s.id); };
      box.appendChild(d);
      if (fdel === String(s.id)) x.focus();
    });
  }
  function openRem(id) {
    leaveApi();
    cur = null; remCur = id; remVer = -1; remHead = null; drawPending();
    g("chat").innerHTML = "<div id='empty'>loading…</div>";
    g("composer").classList.add("rem"); g("inp").placeholder = "Write to ncode…" + (coarse() ? "" : "  (Enter sends; it takes the message when it is free)");
    drawConvs(); drawRems(); setCtx(null); pollRem(); g("inp").focus();
  }
  var remSending = false;
  async function remSay() {
    if (remSending) return;
    var text = val("inp"), my = remCur;
    if (pending.some(function (p) { return !p.id && !p.err; })) { toast("Wait for the uploads to finish.", true); return; }
    var ready = pending.filter(function (p) { return p.id && !p.err; });
    if (!text && !ready.length) return;
    remSending = true; g("send").disabled = true;
    try {
      await api("POST", "/web/remote/" + my + "/say", { text: text, attachments: ready.map(function (p) { return p.id; }) });
      // what was sent leaves the composer; what came after stays
      unpreview(ready); pending = pending.filter(function (p) { return ready.indexOf(p) < 0; }); drawPending();
      if (remCur === my && g("inp").value.trim() === text) { g("inp").value = ""; grow(); }
      pollRem();
    } catch (e) { toast("Could not send: " + e.message, true); }
    remSending = false; g("send").disabled = false;
  }
  function remTokens(t) {
    if (!t || !(t.context > 0)) { setCtx(null); return; }
    var tot = (t.prompt || 0) + (t.completion || 0);
    setCtx({ tokens: t.context, n_ctx: t.n_ctx || 0, exact: !t.estimate, total: tot,
      title: (t.estimate ? "ncode's conversation, estimated (no reply has counted it yet)" : "ncode's conversation as the model last read it") + (t.n_ctx ? ", of its " + fmt(t.n_ctx) + "-token context" : "") +
        ". Σ: every request's tokens together — prompts " + fmt(t.prompt || 0) + ", replies " + fmt(t.completion || 0) +
        (t.compressed ? ". Compressed " + t.compressed + " time" + (t.compressed === 1 ? "" : "s") : "") });
  }
  async function remDelete(id) {
    if (!confirm("Delete this remote session? ncode is disconnected, and what it said here is gone.")) return;
    try {
      await api("DELETE", "/web/remote/" + id);
      if (remCur === id) newChat();
      loadRems();
    } catch (e) { toast("Could not delete: " + e.message, true); }
  }
  async function remClose() {
    var my = remCur;
    if (my === null || !confirm("Disconnect ncode from this session? It stops mirroring here; the transcript stays.")) return;
    try { await api("POST", "/web/remote/" + my + "/close"); loadRems(); pollRem(); }
    catch (e) { toast("Could not disconnect: " + e.message, true); }
  }
  // what ncode says it is doing, what this server's model is doing (when
  // it is busy: ncode's request, most likely), and Stop
  var remStopping = null;
  function dur(sec) { sec = Math.max(0, Math.round(sec)); return sec < 90 ? sec + " s" : Math.round(sec / 60) + " min"; }
  function engineText(e) {
    if (!e) return "";
    var t = e.ms / 1000;
    if (e.phase === "loading") return "the server is loading " + (e.what || "the model") + " · " + dur(t);
    if (e.phase === "reading") {
      var s = "the model reads the prompt: " + fmt(e.done) + " / " + fmt(e.total) + " tokens" + (e.total ? " (" + Math.floor(100 * e.done / e.total) + " %)" : "");
      if (e.layers) s += " · layer " + e.layer + " / " + e.layers;
      if (e.done > 0 && e.total > e.done && t > 2) s += " · about " + dur((e.total - e.done) / (e.done / t)) + " left";
      return s;
    }
    if (e.phase === "writing") return "the model writes: " + fmt(e.done) + " tokens" + (t > 1 ? " · " + (e.done / t).toFixed(1) + " tok/s" : "");
    return "";
  }
  function remWork(d) {
    var w = el("div", "rnote work");
    w.appendChild(el("span", "", d.doing ? "ncode: " + d.doing : "ncode is working…"));
    var et = engineText(d.engine);
    if (et) { w.appendChild(el("br")); w.appendChild(el("span", "eng", et)); }
    w.appendChild(document.createTextNode(" · "));
    var b = el("button", "linkbtn", remStopping === remCur ? "stopping…" : "Stop"); b.type = "button";
    b.title = "Stop ncode's turn: it ends what it is doing (and this server stops generating its request)";
    b.disabled = remStopping === remCur; b.onclick = remStop; w.appendChild(b);
    return w;
  }
  async function remStop() {
    var id = remCur; if (id === null) return;
    remStopping = id;
    try { await api("POST", "/web/remote/" + id + "/stop", {}); pollRem(); }
    catch (e) { remStopping = null; toast("Could not stop: " + e.message, true); }
  }
  async function remAnswer(id, yes) {
    try { await api("POST", "/web/remote/" + remCur + "/answer", { id: id, yes: yes }); pollRem(); }
    catch (e) { toast("Could not answer: " + e.message, true); }
  }
  function remBanner(d) {
    var b = el("div", "banner"), st = remState(d);
    b.textContent = (d.client || "ncode") + " · " + d.cwd + " · " + d.model + " · " +
      (st === "closed" ? "closed: ncode left this session, or was disconnected" : st === "away" ? "ncode is not answering (away?)" : st === "working" ? "working" : "connected — write below");
    if (st !== "closed") {
      b.appendChild(document.createTextNode(" · "));
      var a = el("button", "linkbtn", "Disconnect"); a.type = "button"; a.id = "remdisc"; a.title = "Close the session: ncode stops mirroring it here"; a.onclick = remClose;
      b.appendChild(a);
    }
    return b;
  }
  function remEv(e) {
    var col;
    if (e.t === "user") { col = userMsg(e.text, e.files); if (e.via === "browser") col.appendChild(el("div", "stats", "sent from a browser")); return; }
    if (e.t === "assistant") {
      col = addMsg("assistant");
      if (e.think) { var th = el("details", "think"); th.appendChild(el("summary", "", "Thoughts")); th.appendChild(el("div", "tbody", e.think)); col.appendChild(th); }
      if (e.text) { var b = el("div", "body"); b.innerHTML = md(e.text); b.dataset.raw = e.text; col.appendChild(b); addActions(col, e.text, 0); }
      return;
    }
    if (e.t === "tool") {
      col = addMsg("tool");
      var tf = fold(col, (e.error ? "✗ " : "● ") + e.call + "   ⎿ " + e.text, e.output || e.text, false);
      // (the call whole — ncode 0.6.1 sends it — for the side panel)
      if (e.args !== undefined) { tf.querySelector("summary").title = e.args + (e.args_more ? NL + "… (" + fmt(e.args_more) + " more bytes not sent)" : ""); tf.dataset.name = e.name || ""; }
      return;
    }
    g("chat").appendChild(el("div", "rnote" + (e.t === "error" ? " err" : ""), (e.t === "error" ? "error: " : "") + e.text));
  }
  async function pollRem() {
    clearTimeout(remTimer);
    if (remCur === null) return;
    if (authPaused) { remTimer = setTimeout(pollRem, 4000); return; }
    // (only the newest poll's answer is shown: an older one finishing
    // late would bring back a question already answered)
    var my = remCur, seq = ++remSeq, d;
    try { d = await api("GET", "/web/remote/" + my + "?v=" + remVer); }
    catch (e) {
      if (my !== remCur || seq !== remSeq) return;
      if (e.message.indexOf("no such") >= 0) { g("chat").innerHTML = "<div id='empty'>This session is no longer available: the server keeps up to 40 sessions.</div>"; return; }
      remTimer = setTimeout(pollRem, 3000); return;
    }
    if (my !== remCur || seq !== remSeq) return;
    remTokens(d.tokens);
    if (d.mcp) {
      var mt = JSON.stringify(d.mcp);
      if (mt !== remMcpTxt) { remMcp = d.mcp; remMcpTxt = mt; if (g("mcpmodal").classList.contains("show")) drawMcp(remMcp); }
    }
    var c = g("chat"), stick = remVer < 0 || c.scrollHeight - c.scrollTop - c.clientHeight < 120;
    var old = g("remtail"); if (old) old.remove();
    // (the banner is drawn anew with each poll: a Disconnect that had the
    // keyboard's focus gets it back)
    var discF = document.activeElement && document.activeElement.id === "remdisc";
    if (d.events) {
      c.innerHTML = ""; remHead = remBanner(d); c.appendChild(remHead);
      d.events.forEach(function (e, i) { remEv(e); paneSeq("e" + ((d.efirst || 0) + i)); });
      if (!d.events.length) c.appendChild(el("div", "rnote", "Nothing yet: what ncode and you say shows here."));
      remVer = d.events_version;
    } else if (remHead) { var nb = remBanner(d); remHead.replaceWith(nb); remHead = nb; }
    if (discF && g("remdisc")) g("remdisc").focus({ preventScroll: true });
    var tail = el("div"); tail.id = "remtail"; c.appendChild(tail);
    if (d.busy && (d.live || d.think)) {
      var lc = addMsg("assistant"); tail.appendChild(lc.parentNode);
      if (d.think) { var th = el("details", "think"); th.open = !d.live && g("think").checked; th.appendChild(el("summary", "", d.live ? "Thoughts" : "Thinking…")); th.appendChild(el("div", "tbody", d.think)); lc.appendChild(th); }
      var lb = el("div", "body cursor"); lb.innerHTML = md(d.live || ""); lb.dataset.raw = d.live || ""; lc.appendChild(lb);
    }
    if (d.busy) tail.appendChild(remWork(d)); else remStopping = null;
    if (d.ask) {
      var ac = el("div", "askcard"); ac.appendChild(el("b", "", "ncode asks: may it go ahead?")); ac.appendChild(el("pre", "", d.ask.text));
      var y = el("button", "yes", "Allow"), n = el("button", "", "Deny"), aid = d.ask.id;
      y.onclick = function () { remAnswer(aid, true); }; n.onclick = function () { remAnswer(aid, false); };
      ac.appendChild(y); ac.appendChild(n); tail.appendChild(ac);
    }
    if (d.pending) tail.appendChild(el("div", "rnote", d.pending + " message" + (d.pending === 1 ? "" : "s") + " waiting for ncode to take " + (d.pending === 1 ? "it" : "them")));
    if (stick) c.scrollTop = c.scrollHeight;
    remTimer = setTimeout(pollRem, d.busy || d.pending ? 600 : 1500);
  }
  function moveSession() {
    if (!clientId) return;
    var link = location.origin + "/?nl_client=" + encodeURIComponent(clientId);
    copyText(link, g("movebtn"));
    prompt("Open this link in another browser: it gets this browser's conversations and remote sessions (whoever has the link does). Copied.", link);
  }

  // ── models ──
  // (each /web/models answer applies only if no later request was made:
  // an older one must not bring back the model a pick replaced)
  var modelsSeq = 0;
  async function loadModels() {
    var my = ++modelsSeq;
    var m = await api("GET", "/web/models");
    if (my !== modelsSeq) return;
    models = m.models; current = m.current; setSees(m);
    drawEfforts(m.efforts || []);
    var sel = g("modelsel"); sel.innerHTML = "";
    if (!current) { var o0 = el("option", "", "— pick a model —"); o0.value = ""; sel.appendChild(o0); }
    var groups = { file: "Models directory", hub: "Hugging Face cache", pulled: "nurllama pull store" }, seen = false;
    ["file", "hub", "pulled"].forEach(function (kind) {
      var list = models.filter(function (x) { return x.kind === kind; });
      if (!list.length) return;
      var gr = el("optgroup"); gr.label = groups[kind];
      list.forEach(function (x) { var o = el("option", "", x.label + (x.size ? "   (" + human(x.size) + ")" : "")); o.value = x.value; if (x.value === current) { o.selected = true; seen = true; } gr.appendChild(o); });
      sel.appendChild(gr);
    });
    if (current && !seen) { var o = el("option", "", base(current)); o.value = current; o.selected = true; sel.insertBefore(o, sel.firstChild); }
    sel.title = current;
    refreshStatus(m.resident);
  }
  // the reasoning efforts the model's template takes (none: Think is on/off only)
  var efforts = [];
  function drawEfforts(list) {
    efforts = list;
    var sel = g("effort"), want = localStorage.getItem("nl_effort") || "high";
    sel.innerHTML = "";
    list.forEach(function (e) { var o = el("option", "", e); o.value = e; sel.appendChild(o); });
    sel.value = list.indexOf(want) >= 0 ? want : (list.indexOf("high") >= 0 ? "high" : list[0] || "");
    g("effortl").style.display = list.length ? "" : "none";
    sel.disabled = !g("think").checked;
  }
  function refreshStatus(resident) {
    // (another browser may have changed the model: its menu and efforts then)
    if (resident === undefined) {
      var my = ++modelsSeq;
      api("GET", "/web/models").then(function (m) {
        if (my !== modelsSeq) return;
        setSees(m);
        if (m.current !== current || JSON.stringify(m.efforts || []) !== JSON.stringify(efforts)) loadModels(); else refreshStatus(m.resident);
      }).catch(function () {});
      return;
    }
    if (!current) status("err", "no model selected");
    else if (resident === current) status("ok", "ready · " + base(current));
    else status("", base(current) + " · loads on the first message");
  }
  function status(cls, text) { g("status").className = cls; g("stxt").textContent = text; g("status").title = text; }

  // ── theme: the system's, or the one picked (auto → light → dark) ──
  var themeMq = matchMedia("(prefers-color-scheme: light)");
  function themePick() { return localStorage.getItem("nl_theme") || "auto"; }
  function themeNow() { var t = themePick(); return t === "auto" ? (themeMq.matches ? "light" : "dark") : t; }
  function applyTheme() {
    var t = themeNow(), was = document.documentElement.dataset.theme;
    document.documentElement.dataset.theme = t;
    var mc = document.querySelector("meta[name=theme-color]"); if (mc) mc.content = t === "light" ? "#f6f7f9" : "#12161d";
    var p = themePick(), b = g("themebtn");
    b.textContent = p === "auto" ? "◐" : p === "light" ? "☀" : "☾";
    b.title = "Theme: " + (p === "auto" ? "as the system (" + t + ")" : p) + " — click for " + (p === "auto" ? "light" : p === "light" ? "dark" : "the system's");
    if (was !== t) mmRetheme();
  }
  function cycleTheme() { var p = themePick(); localStorage.setItem("nl_theme", p === "auto" ? "light" : p === "light" ? "dark" : "auto"); applyTheme(); }
  themeMq.addEventListener("change", applyTheme);

  // ── small screens: the sidebar as a drawer ──
  function sideOpen(on) { document.body.classList.toggle("sideopen", on); }
  function narrow() { return matchMedia("(max-width: 760px)").matches; }
  function coarse() { return matchMedia("(pointer: coarse)").matches; }
  function enterHint() { return coarse() ? "" : "  (Enter sends, Shift+Enter new line)"; }
  async function pickModel(v) {
    if (!v || v === current) return;
    if (busy) { toast("Wait for the reply to finish (or stop it) before switching models.", true); return; }
    if (loading) { toast("A model is still loading.", true); return; }
    var prev = current;
    loading = true;
    status("busy", "loading " + base(v) + "…"); g("modelsel").disabled = true; g("send").disabled = true;
    if (g("log").classList.contains("hidden")) toast("Loading " + base(v) + " — follow it in the log");
    try { await api("POST", "/web/model", { model: v }); current = v; toast("Model ready: " + base(v)); await loadModels(); updateCtx(); }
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
    if (!l.classList.contains("hidden")) paneTab(pane.tab);
  }

  // ── the side panel: the shown conversation's thoughts, tool calls and
  // messages (gathered from the page as it is drawn, so every view gives
  // them: a chat here, an API session, an ncode /remote session), each
  // browsed one at a time; and the live log ──
  var pane = { tab: localStorage.getItem("nl_pane") || "think", items: { think: [], tools: [], msgs: [] }, idx: { think: -1, tools: -1, msgs: -1 }, keys: { think: [], tools: [], msgs: [] }, drawn: "", at: "", view: "", timer: null };
  if (["think", "tools", "msgs", "log"].indexOf(pane.tab) < 0) pane.tab = "think";
  function paneOpen() { return !g("log").classList.contains("hidden"); }
  function txt(n) { return n ? n.textContent : ""; }
  // a call's command: run_command's command line as it is, any other
  // tool's arguments laid out whole
  function paneCall(name, args, out, err) {
    var a = args || "", c = a;
    try { var o = JSON.parse(a); c = name === "run_command" && o && typeof o.command === "string" ? o.command : JSON.stringify(o, null, 2); } catch (ignored) {}
    return { name: name, cmd: c, out: out, err: !!err };
  }
  // the view the panel gathers from: this browser's chat, an API session,
  // a remote session
  function paneView() { return remCur !== null ? "r" + remCur : apiCur !== null ? "a" + apiCur : "c" + cur; }
  // an item as itself (an index moves when items before it go)
  function paneKey(x) { if (!x) return ""; var c = {}; for (var f in x) if (f !== "seq") c[f] = x[f]; return JSON.stringify(c); }
  // whether the lists line up with the new one shifted by d (old item
  // j + d is new item j over all they share: alike, or grown)
  function paneLines(ok, nk, oi, ni, d) {
    for (var j = Math.max(0, -d); j + d < ok.length && j < nk.length; j++) if (ok[j + d] !== nk[j] && !paneGrew(oi[j + d], ni[j])) return false;
    return true;
  }
  // the message just drawn is number seq of its conversation
  function paneSeq(seq) { var l = g("chat").lastElementChild; if (l && l.classList.contains("msg") && l.dataset.seq === undefined) l.dataset.seq = seq; }
  // whether item b is item a grown: a reply or thought still streaming
  // that streamed on (the same role, its text as written going on from
  // a's), or a call still waiting whose result came (the same call: its
  // id, its tool and command). A finished item, a user's message, a call
  // with its result: never — another one alike is another one.
  function paneGrew(a, b) {
    if (!a || !b) return false;
    if (a.cmd !== undefined || b.cmd !== undefined) return (a.out === null || a.out === undefined || a.out === "(running…)") && a.id === b.id && a.name === b.name && a.cmd === b.cmd;
    return !!a.live && a.role === b.role && typeof a.text === "string" && typeof b.text === "string" && b.text.indexOf(a.text) === 0;
  }

  // how many items the old list lost from its start (the new one is its
  // rest, and perhaps more after): every item the two share is the same —
  // alike, or grown (paneGrew: a result came, a reply streamed on) — and
  // -1 when they do not line up
  function paneShift(ok, nk, oi, ni) {
    function lines(d) { return paneLines(ok, nk, oi, ni, d); }
    // (a shorter list lost its oldest — an API session keeps its last
    // ones: that shift first, as items alike line up at several)
    var lost = ok.length - nk.length;
    if (lost > 0 && lost < ok.length && lines(lost)) return lost;
    for (var d = 0; d < ok.length; d++) if (lines(d)) return d;
    return -1;
  }
  function paneScan() {
    // (byId without a prototype: a result's id is looked up as given —
    // "toString" names no call)
    var it = { think: [], tools: [], msgs: [] }, calls = [], byId = Object.create(null);
    g("chat").querySelectorAll(".msg").forEach(function (m) {
      var role = m.classList.contains("user") ? "user" : m.classList.contains("assistant") ? "assistant" : m.classList.contains("tool") ? "tool" : "";
      var col = m.querySelector(".col"); if (!role || !col) return;
      // (an item's number: its message's, and its place among that
      // message's items of its kind)
      var ms = m.dataset.seq, nth = { think: 0, tools: 0, msgs: 0 };
      function tag(k, x) { if (ms !== undefined) x.seq = ms + "." + (nth[k]++); return x; }
      Array.prototype.forEach.call(col.children, function (c) {
        if (c.matches("details.think")) {
          var tb = c.querySelector(".tbody");
          if (tb && tb.textContent.trim()) it.think.push(tag("think", { text: tb.textContent.trim(), live: txt(c.querySelector("summary")).indexOf("Thinking…") === 0 }));
          return;
        }
        if (c.matches(".body")) {
          // (its text as written, when the page kept it: markdown
          // rendered may lose what a reply streaming on still has)
          // (one still streaming is live: it alone may grow; one that
          // renders to nothing — a lone "---" — is still a reply)
          var raw = c.dataset.raw !== undefined ? c.dataset.raw : c.textContent;
          if (c.textContent.trim() || raw.trim()) it.msgs.push(tag("msgs", { role: role, html: role === "user" ? null : c.innerHTML, text: raw, live: c.classList.contains("cursor") }));
          return;
        }
        if (c.matches(".toolcall")) {
          // (an API session: the call here, its result a tool message after
          // — matched by the call's id, else in order)
          var t = paneCall(txt(c.querySelector("b")).split("· ").slice(1).join("· ") || "?", txt(c.querySelector("code")), null, false);
          if (c.dataset.id) t.id = c.dataset.id;
          tag("tools", t); it.tools.push(t); calls.push(t); if (c.dataset.id) byId[c.dataset.id] = t; return;
        }
        if (c.matches("details.fold")) {
          var sm = c.querySelector("summary"), st = txt(sm), out = txt(c.querySelector(".fbody")), err = st.charAt(0) === "✗";
          var rs = err ? st.slice(2) : st;
          if (role === "tool" && rs.indexOf("Tool result") === 0) {
            // (by its id; in order only when it has none — one whose id
            // names no call shown is an item of its own)
            var p = c.dataset.id ? byId[c.dataset.id] : calls[0];
            // (taken: out of both, so no result pairs with it again)
            if (p && calls.indexOf(p) >= 0) { calls.splice(calls.indexOf(p), 1); if (p.id) delete byId[p.id]; p.out = out; p.err = err; }
            else it.tools.push(tag("tools", { name: rs, cmd: "", out: out, err: err }));
            return;
          }
          var head = st.split("   ⎿ ")[0].slice(2);
          // (a chat here, or an ncode session: the arguments whole are the
          // summary's title; an older ncode's: the call as it wrote it)
          if (sm && sm.title) {
            var pi = head.indexOf("("), nm = c.dataset.name || (pi > 0 ? head.slice(0, pi) : head);
            it.tools.push(tag("tools", paneCall(nm, sm.title, out, err)));
          } else it.tools.push(tag("tools", { name: "", cmd: head, out: out, err: err }));
        }
      });
    });
    // (another conversation: its newest; on the newest, it follows the
    // newest; an item browsed to stays — found again as itself, the one
    // nearest where it was, else where it was)
    var view = paneView(), moved = view !== pane.view;
    pane.view = view;
    ["think", "tools", "msgs"].forEach(function (k) {
      var n = it[k].length, old = pane.items[k], at = pane.idx[k], nk = it[k].map(paneKey);
      if (moved || at < 0 || at >= old.length - 1) pane.idx[k] = n - 1;
      else {
        // (the items before it gone — an API session lets its oldest go —
        // shift the rest: found by lining the lists up, so a copy equal
        // to it elsewhere is not taken for it; else by its content, the
        // nearest; else where it was)
        var ok = pane.keys[k], key = ok[at], d = -1, best = -1, sq = old[at] ? old[at].seq : undefined;
        // (by its number when the server gave one, the item there still it
        // — alike, or grown — and the lists lining up at the shift that
        // number gives over all they share: a client may drop turns
        // itself, its numbers then naming others; else by lining up)
        if (sq !== undefined) for (var u = 0; u < n; u++) if (it[k][u].seq === sq && (nk[u] === key || paneGrew(old[at], it[k][u])) && paneLines(ok, nk, old, it[k], at - u)) { best = u; break; }
        if (best < 0) d = paneShift(ok, nk, old, it[k]);
        if (best >= 0) {} else if (d >= 0 && at - d >= 0 && at - d < n && (nk[at - d] === key || paneGrew(old[at], it[k][at - d]))) best = at - d;
        else for (var j = 0; j < n; j++) if (nk[j] === key && (best < 0 || Math.abs(j - at) < Math.abs(best - at))) best = j;
        pane.idx[k] = best >= 0 ? best : Math.min(at, n - 1);
      }
      pane.items[k] = it[k]; pane.keys[k] = nk;
    });
    if (moved) pane.drawn = "";
    paneDraw();
  }
  function paneBox(body, head, cls, text, html) {
    var b = el("div", "sbox " + cls); b.appendChild(el("div", "shead", head));
    var t = el("div", "stext" + (html !== undefined ? " md" : ""));
    if (html !== undefined) t.innerHTML = html; else t.textContent = text;
    b.appendChild(t); body.appendChild(b); return b;
  }
  function paneDraw() {
    var t = pane.tab, log = t === "log";
    document.querySelectorAll("#sptabs button").forEach(function (b) { b.classList.toggle("on", b.dataset.t === t); });
    g("loglines").style.display = log ? "" : "none"; g("spbody").style.display = log ? "none" : "";
    g("spnav").style.display = log ? "none" : ""; g("logclear").style.display = log ? "" : "none";
    if (log) return;
    var list = pane.items[t], n = list.length, i = pane.idx[t], x = n ? list[i] : null;
    g("sppos").textContent = n ? (i + 1) + " / " + n : "0 / 0";
    g("spfirst").disabled = g("spprev").disabled = i <= 0;
    g("spnext").disabled = g("splast").disabled = i >= n - 1;
    // (drawn again only when what it shows changed: the item whole)
    var at = pane.view + "|" + t + "|" + i, key = at + "|" + n + "|" + paneKey(x);
    if (key === pane.drawn) return;
    // (the same item drawn again — it grew, its result came: each box
    // keeps where it was scrolled, or stays at the end it was at)
    // (the same item: the same view and tab, and the item itself — its
    // number when it has one, alike or grown — wherever it now sits)
    // (an item with no number — this browser's own chat — is known by its
    // place too: two alike are two)
    var px = pane.item, same = pane.at === pane.view + "|" + t && !!px && !!x && px.seq === x.seq && (x.seq !== undefined || pane.itemAt === i) && (paneKey(px) === paneKey(x) || paneGrew(px, x));
    var body = g("spbody"), keep = [];
    if (same) body.querySelectorAll(".sbox").forEach(function (b) { keep.push({ top: b.scrollTop, end: b.scrollHeight - b.scrollTop - b.clientHeight < 8 }); });
    pane.drawn = key; pane.at = pane.view + "|" + t; pane.item = x; pane.itemAt = i; body.innerHTML = "";
    if (!x) { body.appendChild(el("div", "sempty", { think: "No thoughts in this conversation yet.", tools: "No tool calls in this conversation yet.", msgs: "No messages in this conversation yet." }[t])); return; }
    if (t === "think") paneBox(body, x.live ? "Thinking…" : "Thoughts", "grow", x.text);
    else if (t === "msgs") { if (x.html === null) paneBox(body, "You", "grow", x.text); else paneBox(body, "AI", "grow", "", x.html); }
    else {
      paneBox(body, "Command" + (x.name ? " · " + x.name : ""), "cmd mono", x.cmd || "(none)");
      paneBox(body, x.out === null || x.out === undefined ? "Output" : (x.err ? "✗ Output (failed)" : "Output"), "grow mono" + (x.err ? " err" : ""), x.out === null || x.out === undefined ? "(no result yet)" : x.out || "(empty)");
    }
    if (same) body.querySelectorAll(".sbox").forEach(function (b, k) { var w = keep[k]; if (w) b.scrollTop = w.end ? b.scrollHeight : w.top; });
  }
  function paneGo(d) {
    var t = pane.tab; if (t === "log") return;
    var n = pane.items[t].length; if (!n) return;
    pane.idx[t] = d === -2 ? 0 : d === 2 ? n - 1 : Math.max(0, Math.min(n - 1, pane.idx[t] + d));
    paneDraw();
  }
  // a tab opened: its newest
  function paneTab(t) {
    pane.tab = t; localStorage.setItem("nl_pane", t);
    if (t === "log") { unread = 0; badge(); paneDraw(); var ll = g("loglines"); ll.scrollTop = ll.scrollHeight; return; }
    paneScan(); pane.idx[t] = pane.items[t].length - 1; pane.drawn = ""; paneDraw();
  }
  new MutationObserver(function () {
    if (pane.timer) return;
    pane.timer = setTimeout(function () { pane.timer = null; if (paneOpen() && pane.tab !== "log") paneScan(); }, 250);
  }).observe(g("chat"), { childList: true, subtree: true, characterData: true });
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
      var stick = box.scrollHeight - box.scrollTop - box.clientHeight < 40, hidden = g("log").classList.contains("hidden") || pane.tab !== "log";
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
  (function () {
    var m = g("main"), depth = 0;
    function files(e) { return e.dataTransfer && Array.prototype.indexOf.call(e.dataTransfer.types || [], "Files") >= 0; }
    m.addEventListener("dragenter", function (e) { if (!files(e) || apiCur !== null) return; e.preventDefault(); depth++; m.classList.add("drop"); });
    m.addEventListener("dragover", function (e) { if (files(e) && apiCur === null) e.preventDefault(); });
    m.addEventListener("dragleave", function () { if (--depth <= 0) { depth = 0; m.classList.remove("drop"); } });
    m.addEventListener("drop", function (e) { depth = 0; m.classList.remove("drop"); if (!files(e)) return; e.preventDefault(); addFiles(e.dataTransfer.files); });
    g("inp").addEventListener("paste", function (e) {
      var fs = e.clipboardData ? e.clipboardData.files : null;
      if (fs && fs.length) { e.preventDefault(); addFiles(fs); }
    });
  })();

  function toast(msg, err) {
    var t = el("div", "toast" + (err ? " err" : ""), msg);
    t.onclick = function () { t.remove(); };
    g("toasts").appendChild(t);
    setTimeout(function () { t.style.opacity = "0"; setTimeout(function () { t.remove(); }, 500); }, err ? 8000 : 3500);
  }
  function markSys(t) { g("sysbtn").classList.toggle("on", !!t); g("sysbtn").querySelector(".lbl").textContent = t ? "System prompt ●" : "System prompt…"; }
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
      updateCtx();
    } catch (e) { toast("could not save: " + e.message, true); if (my === sysSeq) sysLock(false); }
  }
  // The MCP servers: the web chat's (nurllama runs them), or — in a remote
  // session — ncode's, which it keeps in its own config file. ncode does
  // what the dialog asks when it is free (asking its user first unless it
  // runs with --yes) and tells its servers back with its state.
  var mcpSeq = 0;
  function mcpRem() { return remCur !== null; }
  // (the dialog a request was made from: its opening and its session — an
  // answer that comes after the dialog was closed, or opened for another
  // session, draws, clears and closes nothing)
  function mcpAt() { return { seq: mcpSeq, rem: remCur }; }
  function mcpStill(at) { return at.seq === mcpSeq && at.rem === remCur && g("mcpmodal").classList.contains("show"); }
  // (a command line's words: white space apart, '…' or "…" one word)
  function words(line) {
    var out = [], w = "", inw = false, q = "";
    for (var i = 0; i < line.length; i++) {
      var c = line[i];
      if (q) { if (c === q) q = ""; else w += c; }
      else if (c === '"' || c === "'") { q = c; inw = true; }
      else if (c === " " || c === TAB) { if (inw) { out.push(w); w = ""; inw = false; } }
      else { w += c; inw = true; }
    }
    if (inw) out.push(w);
    return out;
  }
  function kvLines(text, sep) {
    var o = {}, n = 0;
    text.split(NL).forEach(function (l) { var k = l.indexOf(sep); if (k > 0) { o[l.slice(0, k).trim()] = l.slice(k + 1).trim(); n++; } });
    return n ? o : null;
  }
  function mcpType() {
    var url = g("mcptype").value === "url";
    g("mcpcmd").style.display = url ? "none" : ""; g("mcpurl").style.display = url ? "" : "none"; g("mcpwarn").style.display = url ? "none" : "";
    g("mcpkv").placeholder = url ? "Headers, one a line (optional), e.g.  Authorization: Bearer …" : "Environment, one a line (optional), e.g.  API_KEY=…";
  }
  function drawMcp(d) {
    var box = g("mcplist"), rem = mcpRem(), at = mcpAt(); box.innerHTML = "";
    g("mcpnote").textContent = rem ? "ncode's servers, saved in " + (d.file || "its config file") + (d.auto_yes ? ". It adds one at once (it runs with --yes)." : ". It asks before it adds one: answer in the session.")
      : d.model_tools === 0 ? "This model's chat template takes no tools: its chats are not offered these servers' tools."
      : "Every web chat offers the model these servers' tools" + (d.model_tools < 0 ? " (once a model whose template takes tools is loaded)." : ".");
    if (!d.servers.length) box.appendChild(el("div", "hint", "No servers yet."));
    d.servers.forEach(function (s) {
      var up = s.status === "running", r = el("div", "frow");
      r.appendChild(el("span", "live" + (up ? " ok" : s.status === "failed" ? " bad" : "")));
      var t = el("span", "", s.name + "  ·  " + s.line); t.title = s.line + (s.tools.length ? NL + "tools: " + s.tools.join(", ") : ""); r.appendChild(t);
      r.appendChild(el("small", "", up ? s.tools.length + " tool" + (s.tools.length === 1 ? "" : "s") : s.status));
      var own = !s.source || s.source === "user", x = el("button", "btn", own ? "Remove" : "Stop");
      x.title = own ? "Stop it and take it out of the config" : "Stop it for this session: a file of ncode's own names it";
      x.onclick = function () { delMcp(s.name, at); }; r.appendChild(x);
      box.appendChild(r);
      if (s.error) box.appendChild(el("div", "hint errtxt", s.error));
    });
  }
  async function openMcp() {
    var my = ++mcpSeq, rem = mcpRem();
    g("mcpmodal").classList.add("show");
    g("mcptitle").textContent = rem ? "MCP servers · ncode" : "MCP servers";
    g("mcpwarn").textContent = rem ? "A command runs on ncode's machine, as its user." : "A command runs on this server's machine, as nurllama's user: anyone with this page's token can start one.";
    mcpType(); g("mcplist").innerHTML = "";
    if (rem) {
      if (remMcp) drawMcp(remMcp); else g("mcpnote").textContent = "Asking ncode… (it answers when it is free)";
      try { await api("POST", "/web/remote/" + remCur + "/mcp", { op: "list" }); pollRem(); }
      catch (e) { if (my === mcpSeq) g("mcpnote").textContent = "Could not ask ncode: " + e.message; }
      return;
    }
    g("mcpnote").textContent = "loading…";
    try { var d = await api("GET", "/web/mcp"); if (my === mcpSeq) drawMcp(d); }
    catch (e) { if (my === mcpSeq) g("mcpnote").textContent = "Could not load the servers: " + e.message; }
  }
  function closeMcp() { if (g("mcpmodal").classList.contains("show")) mcpSeq++; g("mcpmodal").classList.remove("show"); }
  async function addMcp() {
    var name = val("mcpname"), url = g("mcptype").value === "url", srv = {}, kv, at = mcpAt();
    if (!name) { toast("Give the server a name.", true); return; }
    if (url) {
      srv.url = val("mcpurl"); if (!srv.url) { toast("Give the server's URL.", true); return; }
      kv = kvLines(g("mcpkv").value, ":"); if (kv) srv.headers = kv;
    } else {
      var w = words(val("mcpcmd")); if (!w.length) { toast("Give the command that starts it.", true); return; }
      srv.command = w[0]; srv.args = w.slice(1);
      kv = kvLines(g("mcpkv").value, "="); if (kv) srv.env = kv;
    }
    g("mcpadd").disabled = true;
    try {
      if (at.rem !== null) {
        var ra = remMcp;
        await api("POST", "/web/remote/" + at.rem + "/mcp", { op: "add", name: name, server: srv });
        // (ncode asks first: its question shows in the session)
        if (ra && ra.auto_yes) toast("Sent to ncode."); else toast("Sent to ncode: it asks you first, here in the session.");
        if (mcpStill(at)) { if (!(ra && ra.auto_yes)) closeMcp(); pollRem(); }
      } else {
        var d = await api("POST", "/web/mcp", { name: name, server: srv }), me = d.servers.filter(function (s) { return s.name === name; })[0];
        if (me && me.status === "running") toast(name + " added: " + me.tools.length + " tool" + (me.tools.length === 1 ? "" : "s")); else toast(name + " is saved, but it did not start" + (me && me.error ? ": " + me.error : ""), true);
        if (mcpStill(at)) drawMcp(d);
      }
      if (mcpStill(at)) { g("mcpname").value = ""; g("mcpcmd").value = ""; g("mcpurl").value = ""; g("mcpkv").value = ""; }
    } catch (e) { toast("Could not add it: " + e.message, true); }
    g("mcpadd").disabled = false;
  }
  // (at: the dialog the row was drawn in — a row of another one's list
  // removes nothing)
  async function delMcp(name, at) {
    if (!mcpStill(at)) return;
    if (!confirm("Remove the MCP server " + name + "?")) return;
    if (!mcpStill(at)) return;
    try {
      if (at.rem !== null) { await api("POST", "/web/remote/" + at.rem + "/mcp", { op: "remove", name: name }); if (mcpStill(at)) pollRem(); }
      else { var d = await api("DELETE", "/web/mcp/" + encodeURIComponent(name)); toast(name + " removed"); if (mcpStill(at)) drawMcp(d); }
    } catch (e) { toast("Could not remove it: " + e.message, true); }
  }
  // (0: no such limit)
  function tokOpt(id) { var n = Math.floor(+g(id).value); return n > 0 ? n : 0; }
  function saveOpts(by) {
    // the least is no more than the most: the one just changed holds
    var lo = tokOpt("mintok"), hi = tokOpt("maxtok");
    if (hi && lo > hi) { if (by === g("mintok")) g("maxtok").value = lo; else g("mintok").value = hi; }
    localStorage.setItem("nl_think", g("think").checked ? "1" : "0"); localStorage.setItem("nl_maxtok", g("maxtok").value); localStorage.setItem("nl_mintok", g("mintok").value);
    g("effort").disabled = !g("think").checked;
  }
  // (the effort only when it is picked: a model without the saved one shows
  // another without forgetting it)
  function saveEffort() { if (efforts.length) localStorage.setItem("nl_effort", g("effort").value); }
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") { closeDl(); closeSys(); closeMcp(); g("lightbox").classList.remove("show"); sideOpen(false); }
    if ((e.key === "l" || e.key === "L") && document.activeElement.tagName !== "TEXTAREA" && document.activeElement.tagName !== "INPUT" && document.activeElement.tagName !== "SELECT" && !e.ctrlKey && !e.metaKey) toggleLog();
  });

  async function init() {
    applyTheme();
    g("inp").placeholder = "Message the model…" + enterHint();
    // picking something in the drawer closes it
    g("side").addEventListener("click", function (e) { if (e.target.closest(".conv, #newbtn") && !e.target.closest(".del")) sideOpen(false); });
    if (localStorage.getItem("nl_log") === "1" && !narrow()) g("log").classList.remove("hidden");
    paneDraw();
    var w = localStorage.getItem("nl_logw"); if (w) document.documentElement.style.setProperty("--logw", w);
    g("think").checked = localStorage.getItem("nl_think") === "1";
    if (localStorage.getItem("nl_maxtok") !== null) g("maxtok").value = localStorage.getItem("nl_maxtok");
    if (localStorage.getItem("nl_mintok") !== null) g("mintok").value = localStorage.getItem("nl_mintok");
    // a session moved here (?nl_client=, the server took it) or an ncode
    // session to take (?pair=): the address bar is cleaned at once
    var q = new URLSearchParams(location.search), pair = q.get("pair"), moved = q.has("nl_client");
    if (pair || moved) history.replaceState(null, "", location.pathname);
    try {
      var ss = await api("GET", "/web/session"); clientId = ss.client;
      markSysOnly();
      await loadModels();
      await loadConvs();
      pollLog(); pollPull(); pollApis(); pollRems();
      if (moved) toast("This browser has the moved conversations now.");
      if (pair) {
        try { var pr = await api("POST", "/web/remote/pair", { code: pair }); await loadRems(); openRem(pr.id); toast("This browser took the ncode session."); }
        catch (e) { toast("Could not take the ncode session: " + e.message, true); }
      }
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
