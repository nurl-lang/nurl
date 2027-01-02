// world3d/fly_page.nu — the page that flies through a made world: what it does.
//
// It asks for `/world?seed=…` once and draws from what it got. Nothing is asked for
// again while one flies.

$ `fly_light.nu`

@ fly_head → s {
    ^ `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,viewport-fit=cover"><title>world3d</title><style>
html,body{margin:0;height:100%;background:#0b0f14;color:#e8ecef;font:14px/1.45 system-ui,sans-serif;overflow:hidden;user-select:none}
canvas{touch-action:none;position:fixed;inset:0;width:100%;height:100%;display:block;outline:none}
#said{position:fixed;left:50%;bottom:26px;transform:translateX(-50%);padding:7px 14px;border-radius:7px;background:#0d131ab3;opacity:0;transition:opacity .4s;pointer-events:none}#said.on{opacity:1}#tale{position:fixed;left:50%;bottom:13%;transform:translateX(-50%);width:min(36rem,84vw);text-align:center;font:500 18px/1.55 Georgia,'Times New Roman',serif;color:#f6f2e6;text-shadow:0 1px 3px #000,0 0 22px #000c,0 0 6px #0009;opacity:0;transition:opacity 1.4s;pointer-events:none;white-space:pre-line}#tale.on{opacity:1}
#stats{position:fixed;left:14px;top:12px;font-variant-numeric:tabular-nums;text-shadow:0 1px 3px #000b;white-space:pre;pointer-events:none}
#sheet{position:fixed;inset:0;display:grid;place-items:center;background:#0b0f1466;cursor:pointer}
#sheet.wait{background:#0b0f14;cursor:default}
#card{max-width:34rem;padding:28px 34px;text-align:center;text-shadow:0 1px 4px #000c}
h1{font-size:30px;font-weight:600;margin:0 0 6px}p{margin:6px 0;opacity:.9}
table{margin:18px auto 0;border-spacing:14px 5px;text-align:left}td:first-child{text-align:right;font-weight:600;white-space:nowrap}
#pads{position:fixed;inset:0;pointer-events:none;touch-action:none;-webkit-user-select:none;-webkit-touch-callout:none}
#pads .stick,#pads .key{position:absolute;pointer-events:auto;touch-action:none;border-radius:50%;display:grid;place-items:center;color:#fffc;background:#0d131a4d;border:2px solid #ffffff59}
#pads .stick{width:132px;height:132px;bottom:calc(22px + env(safe-area-inset-bottom))}#pads .stick::before{content:'';position:absolute;inset:-34px;border-radius:50%}
#pads .stick i{width:60px;height:60px;border-radius:50%;background:radial-gradient(circle at 50% 38%,#e8ecefd9,#aab3bbbf);box-shadow:0 2px 8px #0007;pointer-events:none}
#go{left:calc(26px + env(safe-area-inset-left))}
#pads .key{width:56px;height:56px;margin:0;padding:0;font-size:18px}#pads .key.on{background:#e8ecefb3;color:#10151b}
#fast{left:calc(64px + env(safe-area-inset-left));bottom:calc(196px + env(safe-area-inset-bottom))}#up{right:calc(30px + env(safe-area-inset-right));bottom:calc(106px + env(safe-area-inset-bottom))}#down{right:calc(30px + env(safe-area-inset-right));bottom:calc(28px + env(safe-area-inset-bottom))}#pads #up,#pads #down{width:66px;height:66px;font-size:21px}#snap{right:calc(84px + env(safe-area-inset-right));top:calc(12px + env(safe-area-inset-top))}#menu{right:calc(14px + env(safe-area-inset-right));top:calc(12px + env(safe-area-inset-top))}
.touch #stats{font-size:11px;max-width:70vw;white-space:pre-wrap}
button{margin-top:18px;background:#e8ecef;color:#10151b;border:0;border-radius:7px;padding:9px 18px;font:inherit;font-weight:600;cursor:pointer}button:hover{background:#fff}
#card{max-height:100vh;overflow:auto;box-sizing:border-box}#set{margin-top:14px;text-align:left;cursor:default}#set label{display:block;margin:9px 0;font-weight:600}#set b{float:right;font-weight:400;font-variant-numeric:tabular-nums}#from_map{margin-top:14px;text-align:left;cursor:default;max-width:27rem}#from_map label{display:block;margin:9px 0;font-weight:600}#from_map input{display:block;width:100%;box-sizing:border-box;margin-top:3px;font:inherit;color:inherit;background:#ffffff14;border:1px solid #ffffff40;border-radius:5px;padding:6px 8px}#set input{width:100%;accent-color:#e8ecef;display:block;margin-top:3px}#set button{margin-top:6px}
#bar{width:22rem;max-width:80vw;height:6px;margin:16px auto 0;border-radius:3px;background:#ffffff22;overflow:hidden}#bar i{display:block;height:100%;width:0;background:#e8ecef;transition:width .25s linear}
#needle{right:calc(224px + env(safe-area-inset-right));top:calc(12px + env(safe-area-inset-top))}#chart{right:calc(154px + env(safe-area-inset-right));top:calc(12px + env(safe-area-inset-top))}#map{position:fixed;inset:0;background:#0b0f14d9;overflow:hidden;touch-action:none}#paper{position:absolute;inset:auto;left:0;top:0;transform-origin:0 0;width:auto;height:auto;box-shadow:0 6px 40px #000c}#fit[aria-pressed=true]::before,#hear[aria-pressed=true]::before{content:'\2713\00a0'}button:disabled{opacity:.5;cursor:default}#more button{white-space:nowrap}#fit_says{font-size:13px;opacity:.75;min-height:1.4em}#modes button{margin:10px 4px 0;background:#ffffff1f;color:#e8ecef}#modes button[aria-pressed=true]{background:#e8ecef;color:#10151b}[hidden]{display:none!important}</style></head><body><canvas id="c" tabindex="0"></canvas><div id="stats"></div><div id="said" role="status"></div><div id="tale" role="status"></div>
<div id="pads" hidden><div class="stick" id="go" role="application" aria-label="fly: forward, back, sideways"><i></i></div><button class="key" id="fast" aria-label="fast">&#187;</button><button class="key" id="up" aria-label="up">&#9650;</button><button class="key" id="down" aria-label="down">&#9660;</button><button class="key" id="needle" aria-label="compass">&#129517;</button><button class="key" id="chart" aria-label="map">&#128506;</button><button class="key" id="snap" aria-label="save a picture">&#128247;</button><button class="key" id="menu" aria-label="menu">&#9776;</button></div>
<div id="sheet" class="wait"><div id="card"><h1 id="title">Making a world</h1><p id="note"></p><div id="bar" role="progressbar" aria-valuemin="0" aria-valuemax="100"><i></i></div>
<div id="modes" role="group" aria-label="how to go" hidden><button id="m_fly">Fly</button><button id="m_run">Run</button></div>
<div id="keys" hidden><table id="k_fly"><tr><td>Mouse</td><td>look</td></tr><tr><td>W A S D or arrows</td><td>fly</td></tr><tr><td>Space or Page Up</td><td>up (0 on the number pad, too)</td></tr><tr><td>C or Page Down</td><td>down (right Ctrl, too)</td></tr><tr><td>Shift, left or right</td><td>fast</td></tr><tr><td>Wheel</td><td>speed</td></tr><tr><td>[ ]</td><td>time of day</td></tr><tr><td>P</td><td>save a picture</td></tr><tr><td>F</td><td>numbers on and off</td></tr><tr><td>N</td><td>sound on and off</td></tr><tr><td>R</td><td>go on foot</td></tr><tr><td>M</td><td>map; the wheel makes it larger</td></tr><tr><td>K</td><td>compass; the wheel turns its dial</td></tr></table><table id="k_run" hidden><tr><td>Mouse</td><td>look</td></tr><tr><td>W A S D or arrows</td><td>walk, swim</td></tr><tr><td>Shift, left or right</td><td>run</td></tr><tr><td>Right button or Space</td><td>jump; in water, up</td></tr><tr><td>C or Page Down, held</td><td>sneak; in water, dive</td></tr><tr><td>M</td><td>map; the wheel makes it larger</td></tr><tr><td>K</td><td>compass; the wheel turns its dial</td></tr><tr><td>[ ]</td><td>time of day</td></tr><tr><td>P</td><td>save a picture</td></tr><tr><td>F</td><td>numbers on and off</td></tr><tr><td>N</td><td>sound on and off</td></tr><tr><td>R</td><td>fly</td></tr></table></div><div id="touch" hidden><table id="t_run" hidden><tr><td>Left stick</td><td>walk, swim</td></tr><tr><td>Right thumb</td><td>look around: drag anywhere on the picture</td></tr><tr><td>&#9650;</td><td>jump; in water, up</td></tr><tr><td>&#9660;, held</td><td>sneak; in water, dive</td></tr><tr><td>&#187;</td><td>run, on and off</td></tr><tr><td>&#128506;</td><td>map; two fingers make it larger</td></tr><tr><td>&#129517;</td><td>compass; a finger turns its dial</td></tr></table><table id="t_fly"><tr><td>Left stick</td><td>fly where you look; the further, the faster</td></tr><tr><td>Right thumb</td><td>look around: drag anywhere on the picture</td></tr><tr><td>&#9650; &#9660;</td><td>up, down</td></tr><tr><td>&#187;</td><td>fast, on and off</td></tr><tr><td>&#128247;</td><td>save a picture</td></tr></table></div><div id="more" hidden><button id="new">Another world</button> <button id="bring" aria-expanded="false">From a map</button> <button id="share">Share this world</button> <button id="again" hidden>Begin again here</button> <button id="fit" aria-pressed="false">Optimal settings</button> <button id="how" aria-expanded="false">Distances</button> <button id="hear" aria-pressed="true">Sound</button><p id="fit_says"></p><div id="from_map" hidden><p>A picture (PNG or JPEG) of a topographic map with contours every five metres, drawn like the Finnish Maastokartta, 0.7 to 8 km across. Its contours, waters, mires, rock, fields and roads become a land to walk in.</p><label>Picture <input type="file" id="map_file" accept="image/png,image/jpeg"></label><label>Metres to a dot <input type="number" id="map_m" min="0.2" max="50" step="0.01" placeholder="found by the kilometre crosses"></label><label>Where the map is from <input type="text" id="map_from" maxlength="120" placeholder="National Land Survey of Finland, 1/2027"></label><button id="map_go">Make a land of it</button> <span id="map_says" role="status"></span></div><div id="set" hidden><label>Trees in full <b></b><input type="range" id="s_trees" min="20" max="300" step="2"></label><label>Whole woods <b></b><input type="range" id="s_wood" min="200" max="6000" step="50"></label><label>Grass <b></b><input type="range" id="s_grass" min="0" max="160" step="2"></label><label>Sharpness <b></b><input type="range" id="s_sharp" min="0" max="150" step="5"></label></div></div></div></div>`
}

@ fly_engine → s {
    ^ `
<script>
'use strict';
const $ = id => document.getElementById(id), ask = new URLSearchParams(location.search), canvas = $('c');
const gl = canvas.getContext('webgl2', { antialias: false, alpha: false, depth: false, powerPreference: 'high-performance' });
let stopped = false; const stop = why => { stopped = true; if ($('map')) $('map').hidden = true; $('sheet').hidden = false; $('sheet').className = 'wait'; $('title').textContent = 'No world'; $('note').textContent = why; $('bar').hidden = true; throw new Error(why); };
if (!gl) stop('This browser has no WebGL 2.');
// (phones may have the smaller of the two only)
const floats = gl.getExtension('EXT_color_buffer_float'); if (!floats && !gl.getExtension('EXT_color_buffer_half_float')) stop('This graphics card cannot draw to float pictures.');
const HDR = floats ? gl.R11F_G11F_B10F : gl.RGBA16F;
// how many samples a pixel may have: four, or what there is; with one, leaves are cut out hard
const SAMPLES = Math.min(4, ...[HDR, gl.DEPTH_COMPONENT24].map(f => Math.max(0, ...(gl.getInternalformatParameter(gl.RENDERBUFFER, f, gl.SAMPLES) || []))));
// a hand-held thing: sticks on the glass, and less of what takes memory and time
const TOUCH = ask.has('touch') || matchMedia('(hover: none) and (pointer: coarse)').matches, LITE = TOUCH && !ask.has('full'); let fine = !LITE; if (TOUCH) document.body.className = 'touch';
const aniso = gl.getExtension('EXT_texture_filter_anisotropic'), clock = gl.getExtension('EXT_disjoint_timer_query_webgl2');
gl.getExtension('OES_texture_float_linear');

// ── vectors; matrices are lists of 16, column after column ──
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]], dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]], unit = a => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), step = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let s = 0; for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = s; } return o; };
const basis = to => { const z = unit([-to[0], -to[1], -to[2]]), x = unit(Math.abs(z[1]) > 0.999 ? [1, 0, 0] : cross([0, 1, 0], z)); return [x, cross(z, x), z]; };
const looking = ([x, y, z], e) => new Float32Array([x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, e), -dot(y, e), -dot(z, e), 1]);
const lens = (fov, asp, n, f) => { const t = 1 / Math.tan(fov / 2); return new Float32Array([t / asp, 0, 0, 0, 0, t, 0, 0, 0, 0, (f + n) / (n - f), -1, 0, 0, 2 * f * n / (n - f), 0]); };
const flat = (r, n, f) => new Float32Array([1 / r, 0, 0, 0, 0, 1 / r, 0, 0, 0, 0, -2 / (f - n), 0, 0, 0, -(f + n) / (f - n), 1]);
let luck = 1; const rnd = () => { luck = (Math.imul(luck, 1664525) + 1013904223) >>> 0; return luck / 4294967296; };
const mixed = (a, b) => { let h = Math.imul(a | 0, 374761393) + Math.imul(b | 0, 668265263) | 0; h = Math.imul(h ^ h >>> 13, 1274126177); return (h ^ h >>> 16) >>> 0; };

// ── programs ──
const UNIT = { t_height: 0, t_water: 1, t_normal: 2, t_kinds: 3, t_skin: 4, t_sky: 5, t_cloud_a: 6, t_cloud_b: 7, t_shade: 8, t_noise: 9, t_detail: 10, t_cards: 11, t_cards_n: 12, t_shadow_near: 13, t_shadow_wide: 14, u_from: 15, u_glow: 4, u_wood_map: 15, t_site: 16, t_spray: 17, t_trees: 18, t_tread: 19, t_seen: 20, t_deep: 21, u_bright: 22, u_past: 23 };
const frame = new Float32Array(16 * 4 + 7 * 4), frame_buf = gl.createBuffer(); gl.bindBuffer(gl.UNIFORM_BUFFER, frame_buf); gl.bufferData(gl.UNIFORM_BUFFER, frame.byteLength, gl.DYNAMIC_DRAW); gl.bindBufferBase(gl.UNIFORM_BUFFER, 0, frame_buf);
const programs = [];
function program(vs, fs, how = '') {
    const p = gl.createProgram(), text = id => $(id).textContent, build = (kind, body) => { const s = gl.createShader(kind); gl.shaderSource(s, '#version 300 es' + String.fromCharCode(10) + (SAMPLES > 1 ? '' : '#define HARD' + String.fromCharCode(10)) + how + String.fromCharCode(10) + text('common') + body); gl.compileShader(s); gl.attachShader(p, s); return s; };
    const a = build(gl.VERTEX_SHADER, text(vs)), b = build(gl.FRAGMENT_SHADER, fs.split(' ').map(text).join('')); gl.linkProgram(p);
    const o = { p, u: {}, done() { if (!gl.getProgramParameter(p, gl.LINK_STATUS)) stop(vs + ' ' + fs + ': ' + (gl.getShaderInfoLog(a) || '') + (gl.getShaderInfoLog(b) || '') + (gl.getProgramInfoLog(p) || ''));
        gl.useProgram(p); const i = gl.getUniformBlockIndex(p, 'Frame'); if (i !== gl.INVALID_INDEX) gl.uniformBlockBinding(p, i, 0); const n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); for (let k = 0; k < n; k++) { const w = gl.getActiveUniform(p, k), name = w.name.replace('[0]', ''), at = gl.getUniformLocation(p, w.name); if (at) { o.u[name] = at; if (name in UNIT) gl.uniform1i(at, UNIT[name]); } } } };
    programs.push(o); return o;
}
const P = { sky_make: program('screen_v', 'sky_make_f'), cloud_make: program('screen_v', 'cloud_make_f'), sky: program('screen_v', 'sky_f'), normal_make: program('screen_v', 'normal_make_f'), shade_make: program('screen_v', 'shade_make_f'), beyond: program('beyond_v', 'beyond_f'), water: program('patch_v', 'lit water_f'), mesh_shadow: program('mesh_v', 'mesh_shadow_f', '#define SHADOW'), card_make: program('card_make_v', 'needles card_make_f'), card: program('card_v', 'lit card_f'), card_shadow: program('card_v', 'card_f', '#define SHADOW'), grass: program('grass_v', 'lit grass_f'), steady: program('screen_v', 'steady_f'), less: program('screen_v', 'less_f'), bright: program('screen_v', 'bright_f'), tone: program('screen_v', 'film tone_f') };
// What is small and near, the shoots of moss and the plates of bark, is not even in the program of a card that has no
// time for it: to step over it takes time, too.
const suits = {}; let dressed = false; function suited() { const k = fine ? '#define SMALL' : ''; if (!suits[k]) { suits[k] = { ground: program('patch_v', 'lit ground_f', k), mesh: program('mesh_v', 'needles lit mesh_f', k) }; if (dressed) for (const n in suits[k]) suits[k][n].done(); } Object.assign(P, suits[k]); if (dressed) dress(); }
function dress() { dressed = true; for (const o of [P.ground, P.water]) { gl.useProgram(o.p); if (o.u.u_layer) gl.uniform4fv(o.u.u_layer, W.layers.slice(1).flatMap(l => [...l.base, l.across || 1])); if (o.u.u_wood) gl.uniform3fv(o.u.u_wood, W.autumn > 0.5 ? [0.085, 0.066, 0.022] : [0.040, 0.058, 0.021]); } }
// (begun once it is known what was found here before, at the end of fly_fit.nu)

// ── pictures and buffers ──
function picture(unit, kind, make, lin, mips, wrap) { const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(kind, t); make(); gl.texParameteri(kind, gl.TEXTURE_MAG_FILTER, lin ? gl.LINEAR : gl.NEAREST); gl.texParameteri(kind, gl.TEXTURE_MIN_FILTER, mips ? gl.LINEAR_MIPMAP_LINEAR : lin ? gl.LINEAR : gl.NEAREST); for (const a of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T, gl.TEXTURE_WRAP_R]) gl.texParameteri(kind, a, wrap ? gl.REPEAT : gl.CLAMP_TO_EDGE); return t; }
function target(...pics) { const f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f); pics.forEach((t, k) => gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0 + k, gl.TEXTURE_2D, t, 0)); return f; }
function buffer(data, kind = gl.ARRAY_BUFFER, use = gl.STATIC_DRAW) { const b = gl.createBuffer(); gl.bindVertexArray(null); gl.bindBuffer(kind, b); gl.bufferData(kind, data, use); return b; }
function attr(at, buf, n, type, norm, stride, off, per = 0, whole = false) { gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.enableVertexAttribArray(at); if (whole) gl.vertexAttribIPointer(at, n, type, stride, off); else gl.vertexAttribPointer(at, n, type, norm, stride, off); gl.vertexAttribDivisor(at, per); }
const array = fill => { const v = gl.createVertexArray(); gl.bindVertexArray(v); fill(); gl.bindVertexArray(null); return v; };
const none = gl.createVertexArray(), full = p => { gl.useProgram(p.p); gl.bindVertexArray(none); gl.drawArrays(gl.TRIANGLES, 0, 3); };

// ── the world as it comes ──
const wild = () => 1 + Math.floor(Math.random() * 999999);
// (who comes back goes on in the world they were in; a seed in the address, or one the server was told, comes first)
const KEEP = 'world3d game', is_in = (v, most) => Number.isFinite(v) && Math.abs(v) <= most, is_place = a => Array.isArray(a) && a.length === 3 && a.every(v => is_in(v, 1e4)), kept_games = () => { const worlds = {}; let last = 0; try { const k = JSON.parse(localStorage.getItem(KEEP)); for (const [s, g] of Object.entries(k.worlds)) if (g && is_place(g.at) && is_in(g.yaw, 10) && is_in(g.pitch, 1.56)) worlds[s] = { at: g.at, feet: is_place(g.feet) ? g.feet : null, yaw: g.yaw, pitch: g.pitch, sun: is_in(g.sun, 1.2) ? g.sun : null, steps: is_in(g.steps, 1e9) ? g.steps : 0, far: is_in(g.far, 1e9) ? g.far : 0, tent: is_place(g.tent) ? g.tent : null, time: is_in(g.time, 1e9) ? g.time : 0, done: g.done === true, when: is_in(g.when, 1e15) ? g.when : 0 }; last = parseInt(k.last) || 0; } catch (e) { } return { last, worlds }; };
let seed = parseInt(ask.get('seed')) || SEED || parseInt(kept_games().last) || wild(), W = null, raw = null;
let came = '';
// how far it is, 0 … 1, and what is said of it
const far = (part, what) => { const p = Math.round(100 * Math.min(1, Math.max(0, part))); $('bar').firstChild.style.width = p + '%'; $('bar').setAttribute('aria-valuenow', p); $('note').textContent = what; };
const left = s => s < 1.5 ? 'about a second left' : s < 90 ? 'about ' + Math.round(s) + ' s left' : 'about ' + Math.round(s / 60) + ' min left';
// (numbers from here on are those of maps that people brought)
const FIRST_MAP = 2 ** 40;
async function fetch_world() {
    const t0 = performance.now(); let got = 0, begun = 0, took = 0, waiting = false;
    const making = () => { if (got) return; if (waiting) { far(0, 'Step 1 of 2: another world is being made first'); return; } const s = (performance.now() - (begun || t0)) / 1000, all = took / 1000 || 18; far(s < all ? 0.95 * s / all : 0.99 - 0.04 * all / s, (seed < FIRST_MAP ? 'Step 1 of 2: mountains rise, rivers cut, a forest grows; ' : 'Step 1 of 2: contours are followed, waters laid, a forest grows; ') + (s < all ? left(all - s) : 'a little longer than usual')); };
    const say = setInterval(making, 250); $('title').textContent = seed < FIRST_MAP ? 'Making world ' + seed : 'A land out of a map'; making();
    // asked for once a second until it is there: nothing on the way has to wait long, and what
    // breaks off (a network that changes, a server that begins anew) is asked for again
    let parts = [], t1 = t0; for (let failed = 0; ; ) {
        try {
            got = 0; parts = []; const r = await fetch('/world?seed=' + seed); if (r.status === 202) { failed = 0; const word = (await r.text()).split(' '); waiting = word[0] === 'waiting'; if (word[0] === 'making') { begun = performance.now() - word[1]; took = +word[2]; } if (word[0] === 'none') { const asked = await fetch('/make?seed=' + seed); waiting = asked.status === 503; if (asked.status >= 400 && asked.status < 500) { clearInterval(say); stop(await asked.text()); } } await new Promise(y => setTimeout(y, 1000)); continue; }
            if (!r.ok) { const why = await r.text(); if (r.status < 500) { clearInterval(say); stop(why); } throw 0; }
            t1 = performance.now(); const all = +r.headers.get('content-length'), read = r.body.getReader(); for (;;) { const { done, value } = await read.read(); if (done) break; parts.push(value); got += value.length; const s = (performance.now() - t1) / 1000, mb = x => (x / 1048576).toFixed(0); far(all ? got / all : 0, 'Step 2 of 2: ' + mb(got) + (all ? ' of ' + mb(all) : '') + ' MB' + (all ? ', ' + Math.floor(100 * got / all) + ' %' : '') + (s > 0.5 ? ', ' + (got * 8e-6 / s).toFixed(0) + ' Mbit/s' + (all ? ', ' + left((all - got) * s / got) : '') : '')); } if (all && got !== all) throw 0; break;
        } catch (e) { if ($('title').textContent === 'No world') throw e; got = 0; if (++failed > 30) { clearInterval(say); stop('The server does not answer.'); } await new Promise(y => setTimeout(y, 1000)); }
    }
    clearInterval(say); const t2 = performance.now(); came = 'made in ' + ((t1 - t0) / 1000).toFixed(1) + ' s, ' + (got / 1048576).toFixed(0) + ' MB in ' + ((t2 - t1) / 1000).toFixed(1) + ' s (' + (got * 8e-3 / (t2 - t1)).toFixed(0) + ' Mbit/s)'; const b = new Uint8Array(got); let at = 0; for (const p of parts) { b.set(p, at); at += p.length; }
    far(1, 'Planting it'); await new Promise(y => setTimeout(y, 30)); await laid_back(b);
}
// what fly_wire made small, laid back as fly_pack has it
async function laid_back(b) {
    const n = new DataView(b.buffer).getUint32(0, true); W = JSON.parse(new TextDecoder().decode(b.subarray(4, 4 + n))); W.start = 0; const all = new Uint8Array(W.whole), N = W.n; let at = 4 + n; raw = all.buffer;
    const pieces = W.wire.map(l => b.subarray(at, at += l)), open = async p => new Uint8Array(await new Response(new Blob([p]).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer());
    const planes = async (p, to, wide) => { const s = await open(p), n = s.length / wide; for (let c = 0, k = 0; c < wide; c++) for (let i = 0, q = to + c; i < n; i++, q += wide) all[q] = s[k++]; };
    const slopes = async (p, to) => { const s = await open(p), o = new Uint16Array(raw, to, N * N), M = N * N, up = new Uint16Array(N); for (let y = 0, k = 0; y < N; y++) { let left = 0, corner = 0; for (let x = 0; x < N; x++, k++) { const z = s[k] | s[M + k] << 8, over = up[x], v = (left + over - corner + (z & 1 ? -(z + 1 >> 1) : z >> 1)) & 65535; o[k] = v; corner = over; left = v; up[x] = v; } } };
    const covers = async (p, to) => { const s = await open(p), M = N * N; for (let k = 0; k < M; k++) { const a = s[k] * 4.048, c = s[M + k] * 4.048, d = s[2 * M + k] * 4.048; all[to + 4 * k] = a; all[to + 4 * k + 1] = Math.max(0, 255 - a - c - d); all[to + 4 * k + 2] = c; all[to + 4 * k + 3] = d; } };
    const skin = async (p, to) => { const m = await createImageBitmap(new Blob([p], { type: 'image/jpeg' }), { colorSpaceConversion: 'none' }), c = document.createElement('canvas'); c.width = m.width; c.height = m.height; const g = c.getContext('2d', { willReadFrequently: true }); g.drawImage(m, 0, 0); const d = g.getImageData(0, 0, m.width, m.height).data; for (let k = 0, q = to; k < d.length; k += 4) { all[q++] = d[k]; all[q++] = d[k + 1]; all[q++] = d[k + 2]; } };
    const P = pieces, skins = W.layers.slice(1, 4); await Promise.all([slopes(P[0], W.height), slopes(P[1], W.water), covers(P[2], W.kinds), ...skins.map((l, k) => skin(P[3 + k], l.skin)), planes(P[6], W.site, 2), planes(P[7], W.beyond, 20), planes(P[8], W.beyond_idx, 4), planes(P[9], W.corners, 16), planes(P[10], W.tree_from, 4), planes(P[12], W.boulders, 8)]);
    // the trees: sorted in each square; shuffled here, so that the first tenth is a thinner wood of the same kind
    const s = await open(P[11]), T = W.trees, from = new Uint32Array(raw, W.tree_from, W.squares * W.squares + 1), o16 = new Uint16Array(raw, W.tree_at, 4 * T), o8 = new Uint8Array(raw, W.tree_at, 8 * T); luck = W.seed;
    for (let q = 0; q < W.squares * W.squares; q++) { const a = from[q], n = from[q + 1] - a, order = new Uint32Array(n); for (let i = 0; i < n; i++) { const j = Math.floor(rnd() * (i + 1)); order[i] = order[j]; order[j] = i; } let z = 0; for (let i = 0; i < n; i++) { const k = a + i, t = a + order[i]; z += s[k] | s[T + k] << 8; o16[4 * t] = s[2 * T + k] << 8 | s[3 * T + k] << 4 | 8; o16[4 * t + 1] = z << 2 | 2; o8[8 * t + 4] = s[4 * T + k]; o8[8 * t + 5] = s[5 * T + k]; o8[8 * t + 6] = rnd() * 255; o8[8 * t + 7] = rnd() * 255; } }
    // water goes on under the shore, so that a coarse surface meets the land where a fine one does
    const h = new Uint16Array(raw, W.height, N * N), w = new Uint16Array(raw, W.water, N * N), under = Math.ceil(0.5 / (W.high - W.low) * 65535), told = new Uint8Array(N * N); for (let k = 0; k < N * N; k++) told[k] = w[k] > 0 ? 1 : 0;
    const sweep = (k, by, n) => { let level = 0, far = 99; for (let i = 0; i < n; i++, k += by) { if (told[k]) { level = w[k]; far = 0; } else if (++far <= 48) w[k] = Math.max(w[k], Math.min(level, Math.max(0, h[k] - under))); } };
    for (let i = 0; i < N; i++) { sweep(i * N, 1, N); sweep(i * N + N - 1, -1, N); } for (let i = 0; i < N; i++) { sweep(i, N, N); sweep(N * (N - 1) + i, -N, N); }
}
const list = (Kind, at, n) => new Kind(raw, W.start + at, n);

let H, Q, K, N, SIZE, HALF, CELL, tree_from, tree_at, low_of, high_of, wet_of; let LEAF = 64; // (the smallest piece of land that is drawn by itself: 128 of them a side)
const reads = (g, x, z) => { const u = clamp((x / SIZE + 0.5) * (N - 1), 0, N - 1.001), v = clamp((z / SIZE + 0.5) * (N - 1), 0, N - 1.001), i = u | 0, j = v | 0, a = u - i, b = v - j, k = j * N + i; return (g[k] * (1 - a) + g[k + 1] * a) * (1 - b) + (g[k + N] * (1 - a) + g[k + N + 1] * a) * b; };
// the height of the land at a place, and of what one sees from above: what a game stands on
const land_at = (x, z) => reads(H, x, z), surface_at = (x, z) => Math.max(reads(H, x, z), reads(Q, x, z));

let site, woods, water_tex, height_tex, patch_vao, patch_buf, patch_idx, patch_n, beyond_vao, grass_vao, grass_buf, card_vaos, mesh_near = [], THIN = 0, WRECKS = 0, corner_buf, sky_fbo, cloud = [], shade_fbo, shade_tex, card_count, form_words, skins, noise_tex; const GRASS = 26;
function plant() {
    N = W.n; SIZE = W.size; LEAF = SIZE / 128; HALF = SIZE / 2; CELL = SIZE / (N - 1); const h16 = list(Uint16Array, W.height, N * N), q16 = list(Uint16Array, W.water, N * N), k = (W.high - W.low) / 65535; H = new Float32Array(N * N); Q = new Float32Array(N * N); for (let i = 0; i < N * N; i++) { H[i] = W.low + k * h16[i]; Q[i] = W.low + k * q16[i]; } K = list(Uint8Array, W.kinds, 4 * N * N);
    const f32 = (unit, v) => picture(unit, gl.TEXTURE_2D, () => gl.texImage2D(gl.TEXTURE_2D, 0, gl.R32F, N, N, 0, gl.RED, gl.FLOAT, v), false, false); height_tex = f32(UNIT.t_height, H); water_tex = f32(UNIT.t_water, Q);
    picture(UNIT.t_kinds, gl.TEXTURE_2D, () => { gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, N, N, 0, gl.RGBA, gl.UNSIGNED_BYTE, K); gl.generateMipmap(gl.TEXTURE_2D); }, true, true);
    // the trees, and how thick the wood is
    tree_from = list(Uint32Array, W.tree_from, W.squares * W.squares + 1); tree_at = list(Uint8Array, W.tree_at, W.trees * 8); const at16 = new Uint16Array(tree_at.buffer, tree_at.byteOffset, W.trees * 4), M = 1024, thick = new Float32Array(M * M), side = SIZE / W.squares;
    for (let s = 0; s < W.squares * W.squares; s++) { const x0 = (s % W.squares) * side, z0 = Math.floor(s / W.squares) * side; for (let t = tree_from[s]; t < tree_from[s + 1]; t++) { const x = (x0 + at16[t * 4] / 65535 * side) / SIZE * M - 0.5, z = (z0 + at16[t * 4 + 1] / 65535 * side) / SIZE * M - 0.5, big = W.forms[tree_at[t * 8 + 4]].high * tree_at[t * 8 + 5] / 100, a = Math.min(1.1, big * big * 0.0042), i = Math.max(0, x | 0), j = Math.max(0, z | 0), u = x - i, v = z - j; for (const [p, q, w] of [[i, j, (1 - u) * (1 - v)], [i + 1, j, u * (1 - v)], [i, j + 1, (1 - u) * v], [i + 1, j + 1, u * v]]) if (p < M && q < M) thick[q * M + p] += a * w; } }
    const wood8 = new Uint8Array(M * M); for (let i = 0; i < M * M; i++) wood8[i] = 255 * (1 - Math.exp(-1.5 * thick[i])); woods = wood8; to_light(at16, side); site = list(Uint8Array, W.site, 2 * W.sites * W.sites).slice(); picture(UNIT.t_site, gl.TEXTURE_2D, () => { gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RG8, W.sites, W.sites, 0, gl.RG, gl.UNSIGNED_BYTE, site); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4); }, true, false); const wood = picture(UNIT.u_from, gl.TEXTURE_2D, () => gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, M, M, 0, gl.RED, gl.UNSIGNED_BYTE, wood8), true, false);
    const nt = picture(UNIT.t_normal, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 11, gl.RGBA8, N, N), true, true); words(); gl.useProgram(P.normal_make.p); gl.uniform1i(P.normal_make.u.u_wood, UNIT.u_from); const nf = target(nt); gl.viewport(0, 0, N, N); gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND); full(P.normal_make); gl.activeTexture(gl.TEXTURE0 + UNIT.t_normal); gl.generateMipmap(gl.TEXTURE_2D); gl.deleteFramebuffer(nf); gl.deleteTexture(wood);
    shade_tex = [0, 1].map(() => picture(UNIT.t_shade, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RG8, 1024, 1024), true, false)); shade_fbo = shade_tex.map(t => target(t));
    // the ground's skins
    const wide = W.layers[1].wide; skins = picture(UNIT.t_skin, gl.TEXTURE_2D_ARRAY, () => { gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 11, gl.SRGB8, wide, wide, 3); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1); for (let l = 0; l < 3; l++) gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, 0, 0, 0, l, wide, wide, 1, gl.RGB, gl.UNSIGNED_BYTE, list(Uint8Array, W.layers[l + 1].skin, 3 * wide * wide)); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4); }, true, true, true); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MAX_LEVEL, 10);
    make_skin_mips(wide); if (aniso) gl.texParameterf(gl.TEXTURE_2D_ARRAY, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 8);
    // squares of ground: how high, how low, any water
    lay();
    const S = SIZE / LEAF; low_of = [new Float32Array(S * S).fill(1e9)]; high_of = [new Float32Array(S * S).fill(-1e9)]; wet_of = [new Uint8Array(S * S)];
    for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) { const h = H[j * N + i], q = Q[j * N + i], a = Math.min(S - 1, Math.floor(i * S / (N - 1))), b = Math.min(S - 1, Math.floor(j * S / (N - 1))), top = Math.max(h, q); for (let y = (j * S % (N - 1) < S ? Math.max(0, b - 1) : b); y <= b; y++) for (let x = (i * S % (N - 1) < S ? Math.max(0, a - 1) : a); x <= a; x++) { const c = y * S + x; if (h < low_of[0][c]) low_of[0][c] = h; if (top > high_of[0][c]) high_of[0][c] = top; if (q > h) wet_of[0][c] = 1; } }
    for (let n = S / 2, l = 1; n >= 1; n /= 2, l++) { const a = new Float32Array(n * n), b = new Float32Array(n * n), w = new Uint8Array(n * n); for (let j = 0; j < n; j++) for (let i = 0; i < n; i++) { const m = 2 * n, c = [2 * j * m + 2 * i, 2 * j * m + 2 * i + 1, (2 * j + 1) * m + 2 * i, (2 * j + 1) * m + 2 * i + 1]; a[j * n + i] = Math.min(...c.map(q => low_of[l - 1][q])); b[j * n + i] = Math.max(...c.map(q => high_of[l - 1][q])); w[j * n + i] = c.some(q => wet_of[l - 1][q]) ? 1 : 0; } low_of.push(a); high_of.push(b); wet_of.push(w); }
    // a patch of 32 × 32 squares
    const at = [], idx = []; for (let j = 0; j <= 32; j++) for (let i = 0; i <= 32; i++) at.push(i / 32, j / 32); for (let j = 0; j < 32; j++) for (let i = 0; i < 32; i++) { const a = j * 33 + i; idx.push(a, a + 33, a + 1, a + 1, a + 33, a + 34); } patch_n = idx.length; patch_buf = buffer(4 * 4 * 2048, gl.ARRAY_BUFFER, gl.DYNAMIC_DRAW); const ab = buffer(new Float32Array(at)), ib = buffer(new Uint16Array(idx), gl.ELEMENT_ARRAY_BUFFER); patch_vao = array(() => { attr(0, ab, 2, gl.FLOAT, false, 0, 0); attr(1, patch_buf, 4, gl.FLOAT, false, 0, 0, 1); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ib); });
    // the land beyond
    const bb = buffer(new Uint8Array(raw, W.start + W.beyond, W.beyond_idx - W.beyond)), bi = buffer(by_side(new DataView(raw, W.start + W.beyond), list(Uint32Array, W.beyond_idx, W.beyond_corners)), gl.ELEMENT_ARRAY_BUFFER); beyond_vao = array(() => { attr(0, bb, 3, gl.FLOAT, false, 20, 0); attr(1, bb, 4, gl.BYTE, true, 20, 12); attr(2, bb, 4, gl.UNSIGNED_BYTE, true, 20, 16); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, bi); });
    // trees and stones as they are, each kind with a list of where it stands
    const [welded, thin] = thinner(weld(new Uint32Array(raw, W.start + W.corners, (W.tree_from - W.corners) >> 2)), [...W.forms.map(f => [...f.near, 0.4]), ...W.forms.map(f => [...f.far, 0.36]), ...W.forms.map(f => [...f.near, 0]), ...W.forms.map(f => [...f.far, 0])]); corner_buf = buffer(welded.corners); const index_buf = buffer(welded.index, gl.ELEMENT_ARRAY_BUFFER); stone_tops = W.stones.map(s => tops_of(welded, s)); const mesh = (at, size, high, through, spray = -1) => { const where = buffer(32 * 64, gl.ARRAY_BUFFER, gl.DYNAMIC_DRAW); return { at, size, high, through, spray, full: 0.16, where, room: 64, n: 0, list: new Float32Array(8 * 64), vao: array(() => { gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, index_buf); attr(0, corner_buf, 4, gl.SHORT, true, 16, 0); attr(1, corner_buf, 4, gl.BYTE, true, 16, 8); attr(2, corner_buf, 4, gl.UNSIGNED_BYTE, true, 16, 12); attr(3, where, 4, gl.FLOAT, false, 32, 0, 1); attr(4, where, 4, gl.FLOAT, false, 32, 16, 1); }) }; };
    make_sprays(); mesh_near = [...W.forms.map(f => mesh(f.near, f.size, f.high, f.through, f.spray)), ...W.forms.map(f => mesh(f.far, f.size, f.high, f.through, f.spray)), ...W.stones.map(s => mesh(s, 1, 0, 0)), ...W.logs.map(s => mesh(s, 5, 0, 0)), ...W.forms.map((f, k) => mesh(thin[W.forms.length + k], f.size, f.high, f.through, f.spray)), ...W.floor.map(f => mesh(f.near, f.size, f.high, f.through)), ...W.floor.map(f => mesh(f.mid, f.size, f.high, f.through)), ...W.floor.map(f => mesh(f.far, f.size, f.high, f.through)), ...W.built.map(s => mesh(s, 6, 0, 0)), ...thin.map((at, k) => { const f = W.forms[k % W.forms.length]; return mesh(at, f.size, f.high, f.through, f.spray); }), ...W.wrecks.map(s => mesh(s, 3, 0, 0))]; WRECKS = mesh_near.length - W.wrecks.length; THIN = WRECKS - thin.length; settle(); seen_to();
    { const n = W.forms.length, own = 2 * n + W.stones.length + W.logs.length; W.forms.forEach((f, k) => { if (needled(f)) for (const q of [k, n + k, own + k, THIN + k, THIN + n + k]) mesh_near[q].full = 0.12; }); mesh_near.forEach((m, k) => { m.wind = !m.high ? 0 : k < own + n || k >= THIN ? 1 : 0.28; }); }
    make_cards();
    // blades of grass for a square, the first of them thinly spread over all of it
    luck = 5; const g = [], order = []; for (let j = 0; j < GRASS; j++) for (let i = 0; i < GRASS; i++) order.push([(i + rnd()) / GRASS, (j + rnd()) / GRASS]); for (let i = order.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [order[i], order[j]] = [order[j], order[i]]; }
    for (const [x, z] of order) { const which = rnd(); for (let b = 0; b < 7; b++) { const a = (b + rnd()) / 7 * 6.2832, bend = 0.25 + 0.75 * rnd(), ox = x + Math.cos(a) * 0.006 * (0.4 + rnd()), oz = z + Math.sin(a) * 0.006 * (0.4 + rnd()), v = (s, u) => g.push(s, u, bend, b, ox, oz, a, which); v(-1, 0); v(1, 0); v(1, 0.5); v(-1, 0.5); v(0, 1); } }
    // (five corners a blade; three triangles of it near by, and one further off: those come second)
    const gi = new Uint16Array(GRASS * GRASS * 84); for (let b = 0, n = GRASS * GRASS * 7; b < n; b++) { const k = 5 * b; gi.set([k, k + 1, k + 2, k, k + 2, k + 3, k + 3, k + 2, k + 4], 9 * b); gi.set([k, k + 1, k + 4], 9 * n + 3 * b); } const gib = buffer(gi, gl.ELEMENT_ARRAY_BUFFER);
    grass_buf = buffer(16 * 1024, gl.ARRAY_BUFFER, gl.DYNAMIC_DRAW); const gb = buffer(new Float32Array(g)); grass_vao = array(() => { gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gib); attr(0, gb, 4, gl.FLOAT, false, 32, 0); attr(1, gb, 4, gl.FLOAT, false, 32, 16); attr(2, grass_buf, 4, gl.FLOAT, false, 0, 0, 1); });
    dress(); gl.useProgram(P.grass.p); for (const c of ['grass', 'berry', 'heather']) gl.uniform3fv(P.grass.u['u_' + c], W[c]); lay_boulders(); logs.clear(); stands.clear(); fallen.clear(); rooting = null; kept.clear(); gone.fill(1e9); floors.clear(); shallows.clear(); shores_at = null; sun_moved = true; sky_age = 0;
}
// sRGB8 has mipmaps made by the card only where it can be drawn to: made here, layer by layer
function make_skin_mips(wide) { for (let l = 0; l < 3; l++) { let from = list(Uint8Array, W.layers[l + 1].skin, 3 * wide * wide), n = wide; for (let level = 1; n > 1; level++) { const m = n / 2, to = new Uint8Array(3 * m * m); for (let j = 0; j < m; j++) for (let i = 0; i < m; i++) for (let c = 0; c < 3; c++) { const a = 3 * (2 * j * n + 2 * i) + c; to[3 * (j * m + i) + c] = Math.sqrt((from[a] ** 2 + from[a + 3] ** 2 + from[a + 3 * n] ** 2 + from[a + 3 * n + 3] ** 2) / 4) + 0.5; } gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1); gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, level, 0, 0, l, m, m, 1, gl.RGB, gl.UNSIGNED_BYTE, to); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4); from = to; n = m; } } }

// The two trapezoids that cover a tree as closely as may be, seen from any side: a card is
// mostly air, and air costs as much to draw as leaves do. pix: its 8 by 4 pictures.
function hulls(pix, n) {
    const w = n / 8, h = n / 4, out = new Uint32Array(8), wide = [0, 1, 2, 3].map(e => { const p = new Float32Array(h); for (let y = 0; y < h; y++) for (let x = 0; x < n; x++) if (pix[4 * ((e * h + y) * n + x) + 3] > 12) { const c = x % w; p[y] = Math.max(p[y], Math.min(1, Math.abs((c + 0.5) / w * 2 - 1) + 3 / w)); } return p.map((v, y) => Math.max(v, p[Math.max(0, y - 1)], p[Math.min(h - 1, y + 1)])); });
    // the lowest line over p from row a to row b: its width at both ends
    const over = (p, a, b) => { let best = [1, 1], low = 2; for (let k = -64; k <= 64; k++) { const s = k / 32; let c = -9; for (let y = a; y < b; y++) c = Math.max(c, p[y] - s * (y - a) / (b - a), p[y] - s * (y + 1 - a) / (b - a)); const l = c, r = c + s; if (l <= 1 && r <= 1 && l + r < low) { low = l + r; best = [l, r]; } } return best; };
    for (let e = 0; e < 4; e++) {
        // (the picture blends into the one from higher up)
        const p = wide[e].map((v, y) => Math.max(v, wide[Math.min(3, e + 1)][y])); let least = 9, got = [255, 255, 255, 255, 255]; for (let c = 2; c < h - 1; c += 2) { const a = over(p, 0, c), b = over(p, c, h), area = (a[0] + a[1]) * c / h + (b[0] + b[1]) * (h - c) / h; if (area < least) { least = area; got = [c / h, ...a, ...b].map((v, k) => k ? Math.ceil(clamp(v, 0, 1) * 255) : Math.round(v * 255)); } }
        out[2 * e] = (got[0] | got[1] << 8 | got[2] << 16 | got[3] << 24) >>> 0; out[2 * e + 1] = got[4];
    }
    return out;
}

// ── cards: every tree from 8 sides at 4 heights of the eye ──
let lost_cards = 0; const CUT = 700;
// Corners that are the same are one: the card works a corner out once then, not once for each triangle at it.
// (Alike ones lie near each other, so that what was met lately is enough to look at.)
function weld(words) {
    const n = words.length >> 2, index = new Uint32Array(n), corners = new Uint32Array(words.length), last = new Int32Array(65536).fill(-1); let m = 0;
    for (let k = 0, q = 0; k < n; k++, q += 4) {
        const a = words[q], b = words[q + 1], c = words[q + 2], d = words[q + 3], h = (Math.imul(a, 0x9e3779b1) ^ Math.imul(b, 0x85ebca77) ^ Math.imul(c, 0xc2b2ae3d) ^ Math.imul(d, 0x27d4eb2f)) >>> 16; let at = last[h];
        if (at < 0 || corners[4 * at] !== a || corners[4 * at + 1] !== b || corners[4 * at + 2] !== c || corners[4 * at + 3] !== d) { at = last[h] = m++; corners[4 * at] = a; corners[4 * at + 1] = b; corners[4 * at + 2] = c; corners[4 * at + 3] = d; }
        index[k] = at;
    }
    return { corners: corners.subarray(0, 4 * m), index };
}
// The triangles of the land beyond the world, by which way from its middle they lie (32 ways) and whether near or far;
// of each such part, where its triangles are and the box it lies in.
let sides = []; function by_side(at, index) {
    const n = index.length / 3, which = new Uint8Array(n), start = new Uint32Array(65), out = new Uint32Array(index.length), place = (c, q) => at.getFloat32(20 * c + 4 * q, true);
    for (let t = 0; t < n; t++) { const c = index[3 * t], x = place(c, 0), z = place(c, 2), a = Math.floor((Math.atan2(x, z) / 6.2831853 + 0.5) * 32) & 31; which[t] = 2 * a + (Math.max(Math.abs(x), Math.abs(z)) > SIZE ? 1 : 0); start[which[t] + 1]++; } for (let k = 0; k < 64; k++) start[k + 1] += start[k];
    const fill = start.slice(), low = Array.from({ length: 64 }, () => [1e9, 1e9, 1e9]), top = Array.from({ length: 64 }, () => [-1e9, -1e9, -1e9]); for (let t = 0; t < n; t++) { const w = which[t], k = 3 * fill[w]++; for (let j = 0; j < 3; j++) { const c = out[k + j] = index[3 * t + j]; for (let q = 0; q < 3; q++) { const v = place(c, q); if (v < low[w][q]) low[w][q] = v; if (v > top[w][q]) top[w][q] = v; } } }
    sides = low.map((a, w) => [3 * start[w], 3 * (start[w + 1] - start[w]), a, top[w]]).filter(s => s[1]); return out;
}
// Trees for further off: of the leaves of each (pieces of four corners, two triangles one after the other) only a share,
// and those as much larger, so that the crown stays as dense; the wood as it is. Gives where each one's triangles are.
function thinner(w, trees) {
    const bytes = new Uint8Array(w.corners.buffer, w.corners.byteOffset, w.corners.byteLength), index = [], corners = [], had = w.corners.length >> 2, old = new Int16Array(w.corners.buffer, w.corners.byteOffset, w.corners.byteLength >> 1), word = new Uint32Array(4), part = new Int16Array(word.buffer), where = [];
    for (const [from, n, share] of trees) { const begins = w.index.length + index.length, large = Math.pow(1 / share, 0.47); let k = 0;
        for (let t = from; t < from + n; t += 3) { const tri = [w.index[t], w.index[t + 1], w.index[t + 2]]; if (!tri.some(c => bytes[16 * c + 15])) { index.push(...tri); continue; }
            const more = t + 5 < from + n ? [w.index[t + 3], w.index[t + 4], w.index[t + 5]] : [], both = more.filter(c => tri.includes(c)).length === 2, all = both ? [...tri, ...more] : tri; if (both) t += 3; if (k++ * 0.618034 % 1 >= share) continue;
            const own = [...new Set(all)], mid = [0, 1, 2].map(q => own.reduce((s, c) => s + old[8 * c + q], 0) / own.length), first = had + (corners.length >> 2);
            for (const c of own) { for (let q = 0; q < 4; q++) word[q] = w.corners[4 * c + q]; for (let q = 0; q < 3; q++) part[q] = clamp(Math.round(mid[q] + (part[q] - mid[q]) * large), -32767, 32767); corners.push(...word); } for (const c of all) index.push(first + own.indexOf(c)); }
        where.push([begins, w.index.length + index.length - begins]); }
    const more = new Uint32Array(w.corners.length + corners.length), on = new Uint32Array(w.index.length + index.length); more.set(w.corners); more.set(corners, w.corners.length); on.set(w.index); on.set(index, w.index.length); return [{ corners: more, index: on }, where];
}

// ── a tree's sprays ──
// Of each leafy species one picture, foot at the left and tip at the right: a twig, its side twigs, and leaves
// on stalks, each as the species has them and each turned its own way. Only leaves that lie whole on the blade
// (four corners: foot, two sides, tip) are drawn. Red: how much is there; green: how light, blue: wood, both times red.
const needled = f => f.leaf && f.leaf[0] < 0.03;
let spray_tex = null;
function make_sprays() {
    if (spray_tex) gl.deleteTexture(spray_tex); const kinds = [], X = fine ? 512 : 256, Y = X / 2, levels = Math.log2(X) + 1; for (const f of W.forms) { f.spray = -1; if (f.leaf) { f.spray = kinds.findIndex(k => k.kind === f.kind); if (f.spray < 0) { f.spray = kinds.length; kinds.push(f); } } } if (!kinds.length) return;
    spray_tex = picture(UNIT.t_spray, gl.TEXTURE_2D_ARRAY, () => gl.texStorage3D(gl.TEXTURE_2D_ARRAY, levels, gl.RGBA8, X, Y, kinds.length), true, true); if (aniso) gl.texParameterf(gl.TEXTURE_2D_ARRAY, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 4);
    const paper = (w, h) => { const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d', { alpha: false }); g.fillStyle = '#000'; g.fillRect(0, 0, w, h); return g; };
    gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE); kinds.forEach((f, layer) => { const g = paper(X, Y); draw_spray(g, X, Y, f); let from = g.canvas; for (let l = 0; l < levels; l++) { const w = Math.max(1, X >> l), h = Math.max(1, Y >> l); if (l) { const s = paper(w, h); s.imageSmoothingEnabled = true; s.imageSmoothingQuality = 'medium'; s.drawImage(from, 0, 0, w, h); from = s.canvas; } gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, l, 0, 0, layer, w, h, 1, gl.RGBA, gl.UNSIGNED_BYTE, from); } });
    gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.BROWSER_DEFAULT_WEBGL);
}
// the edge of one leaf, from its foot (0, 0) to its tip (1, 0): a birch's is a rhomb with a point, an alder's round
function leaf_edge(wide, broad, teeth, lobes) {
    if (lobes === 5) { const out = []; for (let k = 0; k <= 44; k++) { const a = Math.PI * (1 - k / 22), far = [[0, 0.62], [0.95, 0.58], [-0.95, 0.58], [1.85, 0.36], [-1.85, 0.36]].reduce((m, [b, l]) => Math.max(m, l * Math.pow(Math.max(0, Math.cos(a - b)), 7)), 0.27) * (k % 2 ? 1 : 0.93); out.push([0.30 + far * Math.cos(a) * 1.1, far * Math.sin(a) * wide]); } return out; }
    const side = [], round = step(0.35, 0.56, broad), n = 22; for (let k = 0; k <= n; k++) { const t = k / n, u = t < broad ? 1 - t / broad : (t - broad) / (1 - broad), w = t < broad ? Math.pow(1 - u * u, 0.62) : (1 - u) * (1 - round) * (1 + 0.25 * u) + Math.sqrt(1 - u * u) * round; side.push([t, wide / 2 * w * (1 + (k % 2 ? teeth : 0)) * (lobes ? 0.80 + 0.20 * Math.cos(6.2831853 * lobes * (t - 0.1)) : 1)]); }
    return [...side, ...side.slice(1, -1).reverse().map(([x, y]) => [x, -y])];
}
// A spruce's twig: side shoots to both sides, the longer ones with side shoots of their own, needles along all.
function draw_twig(g, X, Y, f) {
    const spray = f.leaf[4], H = 0.24, S = X / 512; luck = 700 + f.kind; const px = (x, y) => [x * X, (y / H * 0.5 + 0.5) * Y], inside = (x, y) => x > 0 && x < 1 && Math.abs(y) < H * 0.97 * (x < 0.42 ? x / 0.42 : (1 - x) / 0.58);
    const shade = (v, wood = 0) => 'rgb(255,' + Math.round(255 * clamp(v / 1.5, 0, 1)) + ',' + Math.round(255 * wood) + ')', shoots = []; g.lineCap = 'round';
    const shoot = (x, y, turn, len, bend, deep) => { const n = Math.max(4, Math.round(len / 0.03)), pts = [[x, y]]; let a = turn; for (let k = 0; k < n; k++) { x += Math.cos(a) * len / n; y += Math.sin(a) * len / n; a += bend / n; if (!inside(x, y)) break; pts.push([x, y]); } shoots.push({ pts, deep, light: 0.80 + 0.35 * rnd() });
        if (deep < 2) for (let q = 0.16, k = 0; q < 0.92; q += (deep ? 0.22 : 0.082) * (0.8 + 0.4 * rnd()), k++) { const i = Math.floor(q * n); if (i >= pts.length - 1) break; const p = pts[i], up = k & 1 ? 1 : -1; const l = deep ? len * 0.34 * (1.1 - q) : 0.36 * Math.min(2.6 * q, 1.25 - q) * (0.75 + 0.4 * rnd()); if (l > 0.03) shoot(p[0], p[1], turn + up * (0.82 + 0.25 * rnd()), l, -up * 0.35, deep + 1); } };
    shoot(0, 0, 0, 0.97, 0, 0);
    // (needles are two centimetres long; a small twig has as many on its picture as there is room for)
    const long = clamp(0.018 / spray, 0.026, 0.045); shoots.sort((a, b) => b.deep - a.deep);
    for (const s of shoots) {
        const px_len = s.pts.length; g.strokeStyle = shade(0.9, 0.9); g.lineWidth = (s.deep ? 1.5 : 2.4) * S; g.beginPath(); s.pts.forEach((p, k) => k ? g.lineTo(...px(...p)) : g.moveTo(...px(...p))); g.stroke();
        g.lineWidth = 1.35 * S; for (let k = 0; k + 1 < px_len; k++) { const [a, b] = [s.pts[k], s.pts[k + 1]], d = Math.hypot(b[0] - a[0], b[1] - a[1]), turn = Math.atan2(b[1] - a[1], b[0] - a[0]), many = Math.max(1, Math.round(d / 0.0058)); for (let j = 0; j < many; j++) for (const side of [-1, 1]) {
            const r = (j + rnd()) / many, x = a[0] + (b[0] - a[0]) * r, y = a[1] + (b[1] - a[1]) * r, w = turn + side * (0.62 + 0.55 * rnd()), l = long * (0.75 + 0.45 * rnd()), tip = (k + r) / px_len; g.strokeStyle = shade(s.light * (0.72 + 0.45 * rnd()) * (tip > 0.6 ? 1.28 : 1)); g.beginPath(); g.moveTo(...px(x, y)); g.lineTo(...px(x + Math.cos(w) * l, y + Math.sin(w) * l)); g.stroke(); } }
    }
}
function draw_spray(g, X, Y, f) {
    if (needled(f)) return draw_twig(g, X, Y, f);
    const [long, whole, broad, leaflets, spray, lobes] = f.leaf, wide = leaflets > 1 ? 0.36 : whole, one = clamp(long / spray, 0.07, 0.45), H = 0.40, edge = leaf_edge(wide, broad, lobes ? 0 : 0.09, lobes), all = []; luck = 900 + f.kind;
    // (in shares of the spray's length; y from -H to H)
    const inside = (x, y) => x > 0 && x < 1 && Math.abs(y) < H * 0.985 * (x < 0.42 ? x / 0.42 : (1 - x) / 0.58), px = (x, y) => [x * X, (y / H * 0.5 + 0.5) * Y], line = (pts, w) => { g.lineWidth = w; g.beginPath(); pts.forEach((p, k) => k ? g.lineTo(...px(...p)) : g.moveTo(...px(...p))); g.stroke(); };
    const leaf = (x, y, turn, s, thin) => { const c = Math.cos(turn), d = Math.sin(turn), stalk = s * 0.34, at = ([a, b]) => [x + c * (stalk + a * s) - d * b * s * thin, y + d * (stalk + a * s) + c * b * s * thin]; if (edge.every(p => inside(...at(p)))) all.push({ at, x, y, area: s * s * thin * wide * 0.62, order: rnd(), light: 0.60 + 0.46 * rnd() }); };
    // a stalk with leaflets on both sides and one at its end
    const frond = (x, y, turn, s) => { const c = Math.cos(turn), d = Math.sin(turn), pairs = leaflets >> 1, part = s * 0.36, set = [], order = rnd(), light = 0.68 + 0.34 * rnd(); for (let k = 0; k < leaflets; k++) { const last = k === leaflets - 1, a = last ? 0.68 * s : s * (0.26 + 0.42 * (k >> 1) / Math.max(1, pairs - 1)), w = turn + (last ? 0 : (k & 1 ? 1 : -1) * (1.05 + 0.15 * rnd())), e = Math.cos(w), h = Math.sin(w), x0 = x + c * a, y0 = y + d * a, at = ([p, q]) => [x0 + part * (e * p - h * q), y0 + part * (h * p + e * q)]; if (!edge.every(p => inside(...at(p)))) return; set.push({ at, x: x + c * a * 0.5, y: y + d * a * 0.5, area: part * part * wide * 0.62, order: order + k * 1e-4, light: light * (0.92 + 0.16 * rnd()) }); } all.push(...set); };
    const grow = (x, y, turn, s) => { const n = all.length; for (let k = 0; k < 4 && n === all.length; k++) { const w = turn + (k ? 1.6 * (rnd() - 0.5) : 0) , z = s * (1 - 0.08 * k); if (leaflets > 1) frond(x, y, w, z * (0.8 + 0.3 * rnd())); else leaf(x, y, w, z * (0.74 + 0.40 * rnd()), 0.70 + 0.30 * rnd()); } };
    const twigs = [], sway = 0.02 * (rnd() - 0.5), main = [...Array(12)].map((_, k) => [k / 11 * (1 - 0.75 * one), sway * Math.sin(k * 0.9) * H * 4]); twigs.push(main);
    for (let x = 0.10, k = 0; x < Math.min(0.80, 0.96 - 0.75 * one); x += one * (0.20 + 0.14 * rnd()), k++) { const up = k & 1 ? 1 : -1, turn = up * (0.65 + 0.4 * rnd()), room = H * (x < 0.42 ? (x + 0.1) / 0.52 : (1 - x) / 0.58) / Math.sin(Math.abs(turn)), n = 7, way = clamp(room - one * 0.75, 0.02, 0.4), t = [...Array(n)].map((_, i) => { const a = i / (n - 1) * way; return [x + Math.cos(turn - up * a) * a, Math.sin(turn - up * a) * a]; }); twigs.push(t); }
    for (const t of twigs) { const [a, b] = [t[0], t[t.length - 1]], len = Math.hypot(b[0] - a[0], b[1] - a[1]), turn = Math.atan2(b[1] - a[1], b[0] - a[0]), apart = one * (leaflets > 1 ? 0.30 : 0.24); let k = 0; for (let s = 0.3 * apart; s < len; s += apart * (0.7 + 0.6 * rnd()), k++) { const q = s / len * (t.length - 1), i = Math.min(t.length - 2, q | 0), r = q - i; grow(t[i][0] + (t[i + 1][0] - t[i][0]) * r, t[i][1] + (t[i + 1][1] - t[i][1]) * r, turn + (k & 1 ? 1 : -1) * (0.55 + 0.85 * rnd()), one); } grow(b[0], b[1], turn + 0.5 * (rnd() - 0.5), one); }
    const shade = (v, wood = 0) => 'rgb(255,' + Math.round(255 * clamp(v / 1.5, 0, 1)) + ',' + Math.round(255 * wood) + ')'; g.lineCap = g.lineJoin = 'round'; g.strokeStyle = shade(1, 1); twigs.forEach((t, k) => line(t, (k ? 1.1 : 2.0) * X / 512));
    // (as many as hide a little less than half of the blade)
    let hidden = 0; all.sort((a, b) => a.order - b.order); for (const l of all) { if ((hidden += l.area) > 0.60 * H) break;
        const v = l.light * 1.2, draw = pts => { g.beginPath(); pts.forEach((p, k) => k ? g.lineTo(...px(...l.at(p))) : g.moveTo(...px(...l.at(p)))); }; g.strokeStyle = shade(v * 0.8, 0.45); line([[l.x, l.y], l.at([0, 0])], 1.2 * X / 512);
        // the two halves of a leaf lie a little askew, and its veins are lighter
        g.fillStyle = shade(v * 1.06); draw(edge); g.closePath(); g.fill(); g.strokeStyle = shade(v * 0.62); g.lineWidth = 1.3 * X / 512; g.stroke(); g.fillStyle = shade(v * 0.90); draw(edge.slice(0, edge.length + 1 >> 1)); g.closePath(); g.fill(); if (leaflets === 1) { g.strokeStyle = shade(v * 1.22); line([l.at([0, 0]), l.at([0.94, 0])], 1.1 * X / 512); for (let k = 1; k < 6; k++) for (const s of [-1, 1]) line([l.at([k * 0.13, 0]), l.at([k * 0.13 + 0.20, s * wide * 0.5 * (0.80 - 0.12 * Math.abs(k - 2))])], 0.6 * X / 512); }
    }
}

function make_cards() {
    const C = LITE ? 512 : 1024;
    const n = W.forms.length, make = unit => picture(unit, gl.TEXTURE_2D_ARRAY, () => gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 6, gl.RGBA8, C, C, n), true, true), a = make(UNIT.t_cards), b = make(UNIT.t_cards_n); for (const u of [UNIT.t_cards, UNIT.t_cards_n]) { gl.activeTexture(gl.TEXTURE0 + u); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MAX_LEVEL, 5); }
    const ms = gl.createFramebuffer(), rb = [0, 1, 2].map(k => { const r = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, r); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, 4, k < 2 ? gl.RGBA8 : gl.DEPTH_COMPONENT24, C, C); return r; }); gl.bindFramebuffer(gl.FRAMEBUFFER, ms); rb.forEach((r, k) => gl.framebufferRenderbuffer(gl.FRAMEBUFFER, k < 2 ? gl.COLOR_ATTACHMENT0 + k : gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, r));
    const one = [0, 1].map(() => gl.createFramebuffer()), sheets = [0, 1].map(() => picture(UNIT.u_from, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 6, gl.RGBA8, C, C), true, true)); lost_cards = 0; form_words = new Float32Array(64 * 4); const hull_words = new Uint32Array(128 * 4), H = LITE ? 1 : 2; gl.useProgram(P.card_make.p); const u = P.card_make.u; gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.disable(gl.CULL_FACE);
    W.forms.forEach((f, k) => {
        const c = list(Int16Array, W.corners, (W.tree_from - W.corners) >> 1); let r = 0.2; for (let v = f.near[0]; v < f.near[0] + f.near[1]; v += 3) { const x = c[v * 8], z = c[v * 8 + 2], q = Math.hypot(x, z) / 32767 * f.size; if (q > r) r = q; } const tall = f.high * 1.06; form_words.set([r, tall, 1.6 * f.through, 0], 4 * k);
        gl.bindFramebuffer(gl.FRAMEBUFFER, ms); gl.drawBuffers([gl.COLOR_ATTACHMENT0, gl.COLOR_ATTACHMENT1]); gl.viewport(0, 0, C, C); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); gl.bindVertexArray(mesh_near[k].vao); gl.uniform1f(u.u_size, f.size); gl.uniform1f(u.u_spray, f.spray); gl.uniform1f(u.u_full, needled(f) ? 0.12 : 0.16); gl.uniform4f(u.u_box, r, tall, 0, 0);
        for (let e = 0; e < 4; e++) for (let s = 0; s < 8; s++) { gl.viewport(s * C / 8, e * C / 4, C / 8, C / 4); gl.uniform2f(u.u_turn, s * Math.PI / 4, e * Math.PI / 6); gl.drawElements(gl.TRIANGLES, f.near[1], gl.UNSIGNED_INT, 4 * f.near[0]); }
        // (some phones draw to the first layer only, or make the smaller pictures of that one alone: each is
        // made flat, copied layer by layer, looked at, and carried over by hand where nothing came)
        [a, b].forEach((t, q) => {
            gl.bindFramebuffer(gl.READ_FRAMEBUFFER, ms); gl.readBuffer(gl.COLOR_ATTACHMENT0 + q); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, one[q]); gl.framebufferTexture2D(gl.DRAW_FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sheets[q], 0); gl.blitFramebuffer(0, 0, C, C, 0, 0, C, C, gl.COLOR_BUFFER_BIT, gl.NEAREST);
            gl.activeTexture(gl.TEXTURE0 + UNIT.u_from); gl.bindTexture(gl.TEXTURE_2D, sheets[q]); gl.generateMipmap(gl.TEXTURE_2D); gl.bindTexture(gl.TEXTURE_2D, null); gl.activeTexture(gl.TEXTURE0 + (q ? UNIT.t_cards_n : UNIT.t_cards)); gl.bindTexture(gl.TEXTURE_2D_ARRAY, t); gl.bindFramebuffer(gl.FRAMEBUFFER, one[q]);
            for (let l = 0; l < 6; l++) { const n = C >> l; gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sheets[q], l); gl.copyTexSubImage3D(gl.TEXTURE_2D_ARRAY, l, 0, 0, k, 0, 0, n, n); }
            if (!q) { const n = C >> H, p = new Uint8Array(4 * n * n); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sheets[q], H); gl.readPixels(0, 0, n, n, gl.RGBA, gl.UNSIGNED_BYTE, p); hull_words.set(hulls(p, n), 8 * k); }
            const n = C >> 3, look = () => { const p = new Uint8Array(4 * n * n); gl.readPixels(0, 0, n, n, gl.RGBA, gl.UNSIGNED_BYTE, p); let s = 0; for (let i = 3; i < p.length; i += 4) s += p[i]; return s; };
            gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sheets[q], 3); const want = look(); gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, t, 3, k); const has = gl.checkFramebufferStatus(gl.FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE ? look() : -1;
            if (has !== want || ask.has('byhand')) { if (!q) lost_cards++; for (let l = 0; l < 6; l++) { const n = C >> l, p = new Uint8Array(4 * n * n); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sheets[q], l); gl.readPixels(0, 0, n, n, gl.RGBA, gl.UNSIGNED_BYTE, p); gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, l, 0, 0, k, n, n, 1, gl.RGBA, gl.UNSIGNED_BYTE, p); } }
        });
    });
    sheets.forEach(s => gl.deleteTexture(s)); rb.forEach(r => gl.deleteRenderbuffer(r)); one.concat(ms).forEach(f => gl.deleteFramebuffer(f)); gl.disable(gl.DEPTH_TEST);
    // the trees as a picture of numbers, and the triangles of as many cards as the fullest square has: cut ones, plain ones
    { const rows = Math.ceil(W.trees / 2048), words = new Uint32Array(4096 * rows); words.set(new Uint32Array(tree_at.buffer.slice(tree_at.byteOffset, tree_at.byteOffset + 8 * W.trees))); picture(UNIT.t_trees, gl.TEXTURE_2D, () => gl.texImage2D(gl.TEXTURE_2D, 0, gl.RG32UI, 2048, rows, 0, gl.RG_INTEGER, gl.UNSIGNED_INT, words), false, false); }
    let fullest = 1; for (let s = 0; s < W.squares * W.squares; s++) fullest = Math.max(fullest, tree_from[s + 1] - tree_from[s]);
    card_vaos = [8, 4].map(corners => { const each = 3 * (corners - 2), index = new Uint32Array(each * fullest); for (let t = 0, q = 0; t < fullest; t++) for (let k = 0; k < corners - 2; k++) { const a = t * corners + k; index[q++] = a + (k & 1); index[q++] = a + 1 - (k & 1); index[q++] = a + 2; } const b = buffer(index, gl.ELEMENT_ARRAY_BUFFER); return array(() => gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, b)); });
    for (const p of [P.card, P.card_shadow]) { gl.useProgram(p.p); gl.uniform4fv(p.u.u_form, form_words); gl.uniform4uiv(p.u.u_hull, hull_words); }
}

// ── what no world is without: noise, sky, shadow maps ──
function fixed() {
    const S = 64, lat = (m, s) => { const v = new Float32Array(m * m * m); luck = s; for (let i = 0; i < v.length; i++) v[i] = rnd(); return (x, y, z) => { x *= m; y *= m; z *= m; const i = Math.floor(x), j = Math.floor(y), k = Math.floor(z), f = t => t * t * (3 - 2 * t), a = f(x - i), b = f(y - j), c = f(z - k), g = (p, q, r) => v[((r % m) * m + q % m) * m + p % m], l = (p, q, t) => p + (q - p) * t; return l(l(l(g(i, j, k), g(i + 1, j, k), a), l(g(i, j + 1, k), g(i + 1, j + 1, k), a), b), l(l(g(i, j, k + 1), g(i + 1, j, k + 1), a), l(g(i, j + 1, k + 1), g(i + 1, j + 1, k + 1), a), b), c); }; };
    const lo = [4, 8, 16, 32].map((m, k) => lat(m, 11 + k)), hi = [8, 16, 32].map((m, k) => lat(m, 31 + k)), v = new Uint8Array(S * S * S * 4); let at = 0;
    for (let z = 0; z < S; z++) for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) { const p = [(x + 0.5) / S, (y + 0.5) / S, (z + 0.5) / S]; let a = 0, w = 0.53; for (const f of lo) { a += w * f(...p); w *= 0.5; } let b = 0; w = 0.57; for (const f of hi) { b += w * Math.abs(2 * f(...p) - 1); w *= 0.5; } v[at++] = 255 * clamp((a - 0.5) * 1.7 + 0.5, 0, 1); v[at++] = 255 * clamp(b * 1.3, 0, 1); v[at++] = 0; v[at++] = 255; }
    noise_tex = picture(UNIT.t_noise, gl.TEXTURE_3D, () => gl.texImage3D(gl.TEXTURE_3D, 0, gl.RGBA8, S, S, S, 0, gl.RGBA, gl.UNSIGNED_BYTE, v), true, false, true);
    const D = 512, h = new Float32Array(D * D), layers = [8, 16, 32, 64, 128].map((m, k) => { const t = new Float32Array(m * m); luck = 51 + k; for (let i = 0; i < t.length; i++) t[i] = rnd(); return [m, t]; }); let w = 0.42; for (const [m, t] of layers) { for (let j = 0; j < D; j++) for (let i = 0; i < D; i++) { const x = i / D * m, y = j / D * m, a = x | 0, b = y | 0, f = q => q * q * (3 - 2 * q), u = f(x - a), r = f(y - b), g = (p, q) => t[(q % m) * m + p % m]; h[j * D + i] += w * ((g(a, b) * (1 - u) + g(a + 1, b) * u) * (1 - r) + (g(a, b + 1) * (1 - u) + g(a + 1, b + 1) * u) * r); } w *= 0.56; }
    const d = new Uint8Array(D * D * 4); for (let j = 0; j < D; j++) for (let i = 0; i < D; i++) { const g = (a, b) => h[((b + D) % D) * D + (a + D) % D], k = 4 * (j * D + i); d[k] = 255 * clamp(0.5 + (g(i - 1, j) - g(i + 1, j)) * 9, 0, 1); d[k + 1] = 255 * clamp(0.5 + (g(i, j - 1) - g(i, j + 1)) * 9, 0, 1); d[k + 2] = 255 * clamp(0.5 + (g(i, j) - 0.46) * 1.9, 0, 1); d[k + 3] = 255; } picture(UNIT.t_detail, gl.TEXTURE_2D, () => { gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, D, D, 0, gl.RGBA, gl.UNSIGNED_BYTE, d); gl.generateMipmap(gl.TEXTURE_2D); }, true, true, true); if (aniso) gl.texParameterf(gl.TEXTURE_2D, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 8);
    const sky = picture(UNIT.t_sky, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 9, gl.RGBA16F, 512, 256), true, true); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT); sky_fbo = target(sky);
    for (let k = 0; k < 3; k++) { const t = picture(UNIT.t_cloud_a, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA16F, 1024, 384), true, false); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT); cloud.push({ t, f: target(t), moment: 0 }); }
    make_shadow_maps();
}
let SHADE = 0; const shadow_fbo = [], shadow_tex = [];
function make_shadow_maps() {
    shadow_tex.splice(0).forEach(t => gl.deleteTexture(t)); shadow_fbo.splice(0).forEach(f => gl.deleteFramebuffer(f)); SHADE = fine ? 2048 : 1024; wide_map = near_map = false; coming = null;
    for (const u of [UNIT.t_shadow_near, UNIT.t_shadow_wide, UNIT.t_shadow_wide]) { const t = picture(u, gl.TEXTURE_2D, () => { gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT24, SHADE, SHADE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL); }, true, false); const f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, t, 0); gl.drawBuffers([gl.NONE]); shadow_fbo.push(f); shadow_tex.push(t); }
}
// With more in the pictures and the shadows that are near, or less.
function refine(on) { if (fine === on) return; fine = on; suited(); make_sprays(); make_shadow_maps(); floors.clear(); begun = null; }

// ── the picture's own targets ──
// (taking: a picture is being saved, as sharp as the screen is)
// (steady: one picture out of several, where the card has time for it; so, and out of sixteen, when one is saved)
const steady = { on: false, share: 0.3, loose: false, w: 0, h: 0, pics: [], n: 0, then: null }, gathers = () => steady.on || taking;
let taking = false; let scale = LITE ? 0.7 : 1, wide = 0, tall = 0, msaa, flat_tex, flat_fbo, deep_tex, glow = [], held = [];
function targets() {
    const dots = taking ? devicePixelRatio : Math.min(devicePixelRatio, DOTS), w = Math.max(320, Math.round(canvas.clientWidth * dots * scale)), h = Math.max(200, Math.round(canvas.clientHeight * dots * scale)); if (w === wide && h === tall) return; wide = w; tall = h; canvas.width = w; canvas.height = h; for (const [kind, x] of held) gl['delete' + kind](x); held = []; glow = [];
    msaa = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, msaa); [HDR, gl.DEPTH_COMPONENT24].forEach((f, k) => { const r = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, r); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, SAMPLES, f, w, h); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, k ? gl.DEPTH_ATTACHMENT : gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, r); held.push(['Renderbuffer', r]); }); held.push(['Framebuffer', msaa]); if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE && !gl.isContextLost()) stop('This graphics card cannot draw the picture.');
    const pic = (a, b) => { const t = picture(UNIT.u_from, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, HDR, a, b), true, false), f = target(t); held.push(['Texture', t], ['Framebuffer', f]); return { t, f, w: a, h: b }; }; const m = pic(w, h); flat_tex = m.t; flat_fbo = m.f; deep_tex = picture(UNIT.t_deep, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT24, w, h), false, false); gl.bindFramebuffer(gl.FRAMEBUFFER, flat_fbo); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, deep_tex, 0); held.push(['Texture', deep_tex]); for (let k = 0, a = w >> 1, b = h >> 1; k < 5; k++, a >>= 1, b >>= 1) glow.push(pic(Math.max(1, a), Math.max(1, b)));
}

// ── where one is ──
let eye = [0, 50, 0], yaw = 0, pitch = 0, speed = 24, moved = [0, 0, 0], keys = {}, sun_h = 0.62, sun_moved = true, sky_age = 0, sky_turn = 0, sunlight = [1, 1, 1], exposure = 1, sun = [0, 1, 0], cover = 0.42, time = 0; const sun_turn = 2.2;
// how much open room there is above the water or between the trees round a place, m
function room(x, z, most) { const side = SIZE / W.squares, at16 = new Uint16Array(tree_at.buffer, tree_at.byteOffset, W.trees * 4), k = side / 65535; let r = most; for (let j = Math.floor((z + HALF - most) / side); j <= (z + HALF + most) / side; j++) for (let i = Math.floor((x + HALF - most) / side); i <= (x + HALF + most) / side; i++) { if (i < 0 || j < 0 || i >= W.squares || j >= W.squares) continue; const s = j * W.squares + i; for (let t = tree_from[s]; t < tree_from[s + 1]; t++) r = Math.min(r, Math.hypot(i * side - HALF + at16[4 * t] * k - x, j * side - HALF + at16[4 * t + 1] * k - z)); } return r; }
function place() { const d = sub(W.to, W.eye); let [x, , z] = W.eye, best = -1; const u = Math.hypot(d[0], d[2]) || 1; for (let s = 0; s <= 160; s += 8) { const a = W.eye[0] + d[0] / u * s, b = W.eye[2] + d[2] / u * s, r = room(a, b, 40) - s * 0.05; if (r > best) { best = r; x = a; z = b; } } eye = [x, surface_at(x, z) + (best > 14 ? 9 : 34), z]; yaw = Math.atan2(d[0], -d[2]); pitch = -0.02; const at = (ask.get('at') || '').split(',').map(Number); if (at.length >= 5 && at.every(isFinite)) { eye = at.slice(0, 3); yaw = at[3]; pitch = at[4]; } if (ask.get('sun')) sun_h = parseFloat(ask.get('sun')); cover = 0.30 + 0.28 * (mixed(W.seed, 3) / 4294967296); }
const rolled = (b, a) => { const c = Math.cos(a), s = Math.sin(a); return a ? [b[0].map((v, i) => c * v + s * b[1][i]), b[1].map((v, i) => c * v - s * b[0][i]), b[2]] : b; };
const ahead = () => [Math.sin(yaw) * Math.cos(pitch), Math.sin(pitch), -Math.cos(yaw) * Math.cos(pitch)];
function fly(dt) {
    const f = ahead(), r = [Math.cos(yaw), 0, Math.sin(yaw)], v = [0, 0, 0], go = (a, k) => { for (let i = 0; i < 3; i++) v[i] += a[i] * k; }; if (keys.KeyW || keys.ArrowUp) go(f, 1); if (keys.KeyS || keys.ArrowDown) go(f, -1); if (keys.KeyD || keys.ArrowRight) go(r, 1); if (keys.KeyA || keys.ArrowLeft) go(r, -1); if (keys.Space || keys.KeyE || keys.PageUp || keys.Numpad0) v[1] += 1; if (keys.KeyC || keys.KeyQ || keys.PageDown || keys.ControlRight) v[1] -= 1;
    const l = Math.hypot(...v), k = l ? speed * (keys.ShiftLeft || keys.ShiftRight || stick.fast ? 6 : 1) / l : 0, ease = 1 - Math.exp(-dt * 7); pads(dt); for (let i = 0; i < 3; i++) { moved[i] += (v[i] * k - moved[i]) * ease; eye[i] += (moved[i] + stick.go[i]) * dt; }
    eye[0] = clamp(eye[0], -HALF * 1.6, HALF * 1.6); eye[2] = clamp(eye[2], -HALF * 1.6, HALF * 1.6); eye[1] = clamp(eye[1], (Math.abs(eye[0]) < HALF && Math.abs(eye[2]) < HALF ? surface_at(eye[0], eye[2]) : W.high * 0.4) + 1.7, 3500); if (Math.abs(eye[0]) < HALF - 2 && Math.abs(eye[2]) < HALF - 2) off_the_rock(0.9);
}
function hours(dt) { const s = (keys.BracketRight ? 1 : 0) - (keys.BracketLeft ? 1 : 0); if (s) { sun_h = clamp(sun_h + s * dt * 0.22, -0.12, 1.15); sun_moved = true; } }
// on foot, and how much water there is over the eye, m
let walking = false, under = 0;
// how much of the sun's light comes down
function sun_through(h) { const R = 6360, s = [0, 0, 0], b = (R + 0.3) * h, l = -b + Math.sqrt(b * b - (R + 0.3) ** 2 + (R + 60) ** 2); for (let i = 0; i < 24; i++) { const t = ((i + 0.5) / 24) ** 2 * l, dt = 2 * (i + 0.5) / 576 * l, y = Math.sqrt((R + 0.3) ** 2 + 2 * t * (R + 0.3) * h + t * t) - R; s[0] += Math.exp(-y / 8) * dt; s[1] += Math.exp(-y / 1.2) * dt; s[2] += Math.max(0, 1 - Math.abs(y - 25) / 15) * dt; } return [[5.8e-3, 0.65e-3], [13.5e-3, 1.88e-3], [33.1e-3, 0.085e-3]].map(([r, o]) => Math.exp(-(r * s[0] + 6.6e-3 * s[1] + o * s[2])) * step(-0.035, 0.01, h)); }

// ── the sky, kept fresh a little each time ──
function sky_work() {
    if (sun_moved) { sun = unit([Math.cos(sun_h) * Math.sin(sun_turn), Math.sin(sun_h), -Math.cos(sun_h) * Math.cos(sun_turn)]); sunlight = sun_through(sun[1]).map(c => c * 22); const e = (0.2126 * sunlight[0] + 0.7152 * sunlight[1] + 0.0722 * sunlight[2]) * Math.max(sun[1], 0) + 0.9 + 6 * Math.max(sun[1], 0); exposure = 5.6 / Math.pow(e, 0.80) * step(-0.25, 0.10, sun[1] + 0.02) + 0.35; }
    words(); gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND);
    if (sun_moved) { gl.useProgram(P.sky_make.p); gl.uniform3fv(P.sky_make.u.u_sun, sun); gl.bindFramebuffer(gl.FRAMEBUFFER, sky_fbo); gl.viewport(0, 0, 512, 256); full(P.sky_make); gl.activeTexture(gl.TEXTURE0 + UNIT.t_sky); gl.generateMipmap(gl.TEXTURE_2D); shade_work = 0; if (sky_age === 0) { shade_all(); shade_all(); for (let k = 0; k < 3; k++) { for (let s = 0; s < VEILS; s++) cloud_strip(cloud[k], s, k * 0.0); } sky_age = 1; } sun_moved = false; }
    if (shade_work < 16) { shade_strip(shade_work++); if (shade_work === 16) { shade_tex.reverse(); shade_fbo.reverse(); } }
    if (sky_turn % 4 === 0) cloud_strip(cloud[2], sky_turn / 4 % VEILS, time + VEILS / 15); sky_turn++; if (sky_turn % (4 * VEILS) === 0) cloud.push(cloud.shift()); cloud_mix = (sky_turn % (4 * VEILS)) / (4 * VEILS);
}
// What is made ready aside is made by turns, one thing a picture: a strip of the clouds, the near shadows, a strip of
// the wide shadows, the near shadows again. (A picture of the clouds has so many strips; it moves on with the wind.)
const VEILS = 128; let shade_work = 16, cloud_mix = 0;
function shade_strip(k) { gl.useProgram(P.shade_make.p); gl.uniform3fv(P.shade_make.u.u_sun, sun); gl.bindFramebuffer(gl.FRAMEBUFFER, shade_fbo[1]); gl.viewport(0, 0, 1024, 1024); gl.enable(gl.SCISSOR_TEST); gl.scissor(0, k * 64, 1024, 64); full(P.shade_make); gl.disable(gl.SCISSOR_TEST); }
function shade_all() { for (let k = 0; k < 16; k++) shade_strip(k); shade_tex.reverse(); shade_fbo.reverse(); shade_work = 16; }
function cloud_strip(c, s, t) { if (s === 0) c.moment = t; gl.useProgram(P.cloud_make.p); gl.uniform3f(P.cloud_make.u.u_drift, c.moment * 9, 0, c.moment * 5); gl.uniform1f(P.cloud_make.u.u_cover, cover); gl.bindFramebuffer(gl.FRAMEBUFFER, c.f); gl.viewport(0, 0, 1024, 384); gl.enable(gl.SCISSOR_TEST); gl.scissor(s * 1024 / VEILS, 0, 1024 / VEILS, 384); full(P.cloud_make); gl.disable(gl.SCISSOR_TEST); }
let clip = new Float32Array(16), dirs = new Float32Array(16), shadow = [new Float32Array(16), new Float32Array(16)], maps_on = 0;
function words() { frame.set(clip, 0); frame.set(dirs, 16); frame.set(shadow[0], 32); frame.set(shadow[1], 48); frame.set([...eye, time, ...sun, exposure, ...sunlight, maps_on, W.size, W.n, W.squares, 1.0, cloud_mix, cover, time * 9 / 7000 % 1, time * 5 / 7000 % 1, under, ...tread, cloud.length ? time - cloud[0].moment : 0, cloud.length ? time - cloud[1].moment : 0, gathers() ? steady.n % 64 : 0, 0], 64); gl.bindBuffer(gl.UNIFORM_BUFFER, frame_buf); gl.bufferSubData(gl.UNIFORM_BUFFER, 0, frame); }

// ── what is in sight ──
let planes = []; const seen = (x0, y0, z0, x1, y1, z1) => { for (const p of planes) if (p[0] * (p[0] > 0 ? x1 : x0) + p[1] * (p[1] > 0 ? y1 : y0) + p[2] * (p[2] > 0 ? z1 : z0) + p[3] < 0) return false; return true; };
// (long: Math.hypot, without the care it takes for numbers that nothing here has, and several times as quick)
const long = (x, y, z) => Math.sqrt(x * x + y * y + z * z), beside = (a, b, at) => at < a ? a - at : at > b ? at - b : 0;
const far_from = (x, y, z, s, y1) => long(beside(x, x + s, eye[0]), beside(y, y1, eye[1]), beside(z, z + s, eye[2]));
const patches = new Float32Array(4 * 2048), wet_patches = new Float32Array(4 * 2048); let n_patches = 0, n_wet = 0;
// The lowest land in each of 512 squares a side and round their rims, then in squares twice as large, and so on.
const LOWS = 512, lows = [];
function lay() {
    const least = new Float32Array(LOWS * LOWS).fill(1e9), to = (k, n) => [Math.max(0, Math.ceil((k - 1.5) / (N - 1) * LOWS) - 1), Math.min(LOWS - 1, Math.floor((k + 1.5) / (N - 1) * LOWS))]; lows.length = 0; lows.push(least);
    for (let j = 0; j < N; j++) { const [v0, v1] = to(j); for (let i = 0; i < N; i++) { const h = H[j * N + i], [u0, u1] = to(i); for (let v = v0; v <= v1; v++) for (let u = u0; u <= u1; u++) if (h < least[v * LOWS + u]) least[v * LOWS + u] = h; } }
    for (let n = LOWS / 2, was = least; n >= 16; n /= 2) { const a = new Float32Array(n * n); for (let j = 0; j < n; j++) for (let i = 0; i < n; i++) { let low = 1e9; for (let v = Math.max(0, 2 * j - 1); v <= Math.min(2 * n - 1, 2 * j + 2); v++) for (let u = Math.max(0, 2 * i - 1); u <= Math.min(2 * n - 1, 2 * i + 2); u++) low = Math.min(low, was[v * 2 * n + u]); a[j * n + i] = low; } lows.push(a); was = a; }
}
// How high the land stands against the sky, as one sees it from the eye: for each of 256 ways round, the steepest rise up
// to each of 80 distances, every one a twelfth further than the last. A way is as wide as it is there, and the lowest land
// across it counts, so that an opening in a ridge is never lost between two of them: three places, in squares so large
// that they cover it. Only ways that are asked for are gone, and anew only when one has come a metre on: so much lower the
// land is taken, for what it hides to be hidden from there, too.
const ROUND = 256, STEPS = 80, FURTHER = 1.085, rises = new Float32Array(ROUND * STEPS), gone = new Float32Array(4 * ROUND).fill(1e9), NEARBY = 1;
const PER_STEP = 1 / Math.log(FURTHER), been = (at, k) => Math.abs(eye[0] - at[k]) + Math.abs(eye[1] - at[k + 1]) + Math.abs(eye[2] - at[k + 2]) < NEARBY;
function rise_of(w) {
    if (been(gone, 4 * w)) return; gone.set(eye, 4 * w); const a = (w + 0.5) / ROUND * 6.2831853, third = 2.0943951 / ROUND, x = Math.sin(a), z = Math.cos(a), cell = SIZE / LOWS; let most = -Infinity, r = 10, l = 0;
    for (let s = 0, k = w * STEPS; s < STEPS; s++, k++, r *= FURTHER) {
        while (4 * (third / 2 * r + NEARBY) > cell * (1 << l) && l < lows.length - 1) l++; const n = LOWS >> l, g = lows[l], one = l === 0 && 4 * (1.5 * third * r + NEARBY) <= cell; let low = 1e9;
        for (let q = one ? 0 : -1, to = one ? 1 : 2; q < to; q++) { const u = ((eye[0] + (x + q * third * z) * r) / SIZE + 0.5) * n, v = ((eye[2] + (z - q * third * x) * r) / SIZE + 0.5) * n, h = u > 0 && u < n && v > 0 && v < n ? g[(v | 0) * n + (u | 0)] : -1e9; if (h < low) low = h; }
        if (low < -1e8) { rises.fill(most, k, (w + 1) * STEPS); return; } // (the world ends there)
        const up = (low - eye[1] - 2.5 * NEARBY) / r; if (up > most) most = up; rises[k] = most; }
}
// Whether the land hides all of a box, seen from the eye: that is not drawn. What is found is kept for a metre's way, too,
// the k-th of a list of boxes.
const kept = new Map(); function hidden(list, k, x0, z0, x1, z1, y1) {
    let l = kept.get(list); if (!l) kept.set(list, l = []); let had = l[k]; if (!had) had = l[k] = [1e9, 1e9, 1e9, false]; if (been(had, 0)) return had[3]; had[0] = eye[0]; had[1] = eye[1]; had[2] = eye[2]; return had[3] = behind_land(x0, z0, x1, z1, y1 + 2);
}
function behind_land(x0, z0, x1, z1, y1) {
    const near = long(beside(x0, x1, eye[0]), 0, beside(z0, z1, eye[2])) - 2 * NEARBY; if (near < 120) return false; const x = (x0 + x1) / 2 - eye[0], z = (z0 + z1) / 2 - eye[2], d = long(x, 0, z), wide = 0.5 * long(x1 - x0, 0, z1 - z0); if (wide >= d) return false; const top = y1 + 2 * NEARBY - eye[1], up = top / (top > 0 ? near : d + wide) + 0.002, s = Math.min(STEPS, Math.floor(Math.log(near / 10) * PER_STEP)) - 1;
    // (the way to its middle first: where that is free, and mostly it is, nothing more has to be asked)
    const mid = Math.atan2(x, z) / 6.2831853 * ROUND - 0.5, hides = w => { const k = (w + 2 * ROUND) % ROUND; rise_of(k); return rises[k * STEPS + s] >= up; }; if (!hides(Math.round(mid))) return false;
    // (all ways into the circle round the box, and so into the box)
    const aside = Math.asin(wide / d) / 6.2831853 * ROUND; for (let w = Math.floor(mid - aside), to = Math.ceil(mid + aside); w <= to; w++) if (!hides(w)) return false; return true;
}
function cut(l, i, j) { const n = SIZE / LEAF >> l, s = LEAF << l, x = i * s - HALF, z = j * s - HALF, k = j * n + i, y0 = low_of[l][k], y1 = high_of[l][k]; if (!seen(x, y0, z, x + s, y1, z + s) || hidden(l, k, x, z, x + s, z + s, y1)) return; const reach = s * 2.6, d = far_from(x, y0, z, s, y1); if (l > 0 && d < reach * 0.5) { for (let q = 0; q < 4; q++) cut(l - 1, 2 * i + (q & 1), 2 * j + (q >> 1)); return; } if (n_patches < 2048) { patches.set([x, z, s, reach], 4 * n_patches++); if (wet_of[l][k]) wet_patches.set([x, z, s, reach], 4 * n_wet++); } }

const stones = new Map(), STONE = 16;
// (where somebody has put up a tent there was no stone)
const clear_of_people = (x, z, s) => near_people(x, z) > 1 + 0.5 * s;
// the large stones that have their own places: by the same squares as all others, and those to be seen from afar
const boulders_in = new Map(), landmarks = [];
function lay_boulders() { const n = W.boulder_count, o8 = list(Uint8Array, W.boulders, 8 * n), o16 = new Uint16Array(o8.buffer, o8.byteOffset, 4 * n); stones.clear(); boulders_in.clear(); landmarks.length = 0; for (let k = 0; k < n; k++) { const x = (o16[4 * k] / 65535 - 0.5) * SIZE, z = (o16[4 * k + 1] / 65535 - 0.5) * SIZE, size = o8[8 * k + 4] / 25, e = 0.3 * size, y = Math.min(land_at(x, z), land_at(x - e, z), land_at(x + e, z), land_at(x, z - e), land_at(x, z + e)) * 0.85 + land_at(x, z) * 0.15, which = o8[8 * k + 6], s = [x, y + (0.44 - o8[8 * k + 7] / 256) * size, z, size, o8[8 * k + 5] / 40.7436654, 0.8 + 0.4 * (mixed(k, 3) & 255) / 255, which], key = Math.floor(x / STONE) * 65536 + Math.floor(z / STONE); if (boulders_in.has(key)) boulders_in.get(key).push(s); else boulders_in.set(key, [s]); if (size > 1.6) landmarks.push(s); } }
// how high a stone is over each place of the square round it, for feet: 32 places a side, -9 beside it
let stone_tops = [];
function tops_of(w, [from, n]) { const c = new Int16Array(w.corners.buffer, w.corners.byteOffset, w.corners.byteLength >> 1), o = new Float32Array(1024).fill(-9), at = i => [0, 1, 2].map(q => c[8 * w.index[i] + q] / 32767); for (let t = from; t < from + n; t += 3) { const [a, b, d] = [at(t), at(t + 1), at(t + 2)]; for (let u = 0; u <= 8; u++) for (let v = 0; v <= 8 - u; v++) { const p = [0, 1, 2].map(q => a[q] + (b[q] - a[q]) * u / 8 + (d[q] - a[q]) * v / 8), k = clamp(Math.floor((p[2] + 1) * 16), 0, 31) * 32 + clamp(Math.floor((p[0] + 1) * 16), 0, 31); if (p[1] > o[k]) o[k] = p[1]; } } return o; }
function stone_top(which, x, z) { if (Math.abs(x) >= 1 || Math.abs(z) >= 1) return -99; const t = stone_tops[which], u = clamp((x + 1) * 16 - 0.5, 0, 30.999), v = clamp((z + 1) * 16 - 0.5, 0, 30.999), i = u | 0, j = v | 0, a = u - i, b = v - j, k = j * 32 + i; return (t[k] * (1 - a) + t[k + 1] * a) * (1 - b) + (t[k + 32] * (1 - a) + t[k + 33] * a) * b; }
function stones_of(i, j) { const key = i * 65536 + j; let s = stones.get(key); if (s) return s; s = []; for (let k = 0; k < 3; k++) { const h = mixed(i * 7 + k, j * 13 + k * 5), u = (h & 1023) / 1024, v = (h >>> 10 & 1023) / 1024, w = (h >>> 20 & 1023) / 1024, x = (i + u) * STONE, z = (j + v) * STONE; if (Math.abs(x) > HALF - 20 || Math.abs(z) > HALF - 20) continue; const y = land_at(x, z), q = Math.round((z / SIZE + 0.5) * (N - 1)) * N + Math.round((x / SIZE + 0.5) * (N - 1)), rock = K[4 * q] / 255, near = Math.abs(reads(Q, x, z) - y) < 1.2; if (w < 0.10 + 0.5 * rock + (near ? 0.35 : 0) && near_people(x, z) > 2.5) { const g = (mixed(h, 9) & 1023) / 1024, size = 0.35 + 3.2 * g * g * g * g; s.push([x, y - 0.12 * size, z, size, w * 40, 0.75 + 0.5 * u, h & 3]); } } s.push(...(boulders_in.get(key) || []).filter(b => clear_of_people(b[0], b[2], b[3]))); if (stones.size > 6000) stones.clear(); stones.set(key, s); return s; }
// ── the forest's floor ──
// How rich and wet the soil is at a place, 0 … 1, and how much of the light the wood takes.
// (how much of the ground is bare rock, 0 … 1)
const rock_at = (x, z) => { const u = clamp((x / SIZE + 0.5) * (N - 1), 0, N - 1.001), v = clamp((z / SIZE + 0.5) * (N - 1), 0, N - 1.001), i = u | 0, j = v | 0, a = u - i, b = v - j, k = 4 * (j * N + i), n = 4 * N; return ((K[k] * (1 - a) + K[k + 4] * a) * (1 - b) + (K[k + n] * (1 - a) + K[k + n + 4] * a) * b) / 255; };
const soil_at = (x, z) => { const n = W.sites, u = clamp((x / SIZE + 0.5) * n - 0.5, 0, n - 1.001), v = clamp((z / SIZE + 0.5) * n - 0.5, 0, n - 1.001), i = u | 0, j = v | 0, a = u - i, b = v - j, k = 2 * (j * n + i), at = q => ((site[k + q] * (1 - a) + site[k + 2 + q] * a) * (1 - b) + (site[k + 2 * n + q] * (1 - a) + site[k + 2 * n + 2 + q] * a) * b) / 255; return [at(0), at(1)]; };
// A spruce's limbs are longest at its +x: it is turned to where the wood is thinner and the sun comes from (+z), give
// or take a little.
function to_light(at16, side) {
    const M = 1024, at = (i, j) => woods[clamp(j, 0, M - 1) * M + clamp(i, 0, M - 1)]; for (let s = 0; s < W.squares * W.squares; s++) for (let t = tree_from[s]; t < tree_from[s + 1]; t++) { if (!needled(W.forms[tree_at[8 * t + 4]])) continue;
        const i = ((s % W.squares) + at16[4 * t] / 65535) * side / SIZE * M | 0, j = (Math.floor(s / W.squares) + at16[4 * t + 1] / 65535) * side / SIZE * M | 0, a = Math.atan2(70 + at(i, j - 2) - at(i, j + 2), at(i - 2, j) - at(i + 2, j)) / 6.2831853 + 0.14 * (tree_at[8 * t + 6] / 255 - 0.5); tree_at[8 * t + 6] = 255 * (a - Math.floor(a)); }
}
const wood_at = (x, z) => woods[clamp((z / SIZE + 0.5) * 1024 | 0, 0, 1023) * 1024 + clamp((x / SIZE + 0.5) * 1024 | 0, 0, 1023)] / 255;
const patchy = (k, x, z) => { const i = Math.floor(x), j = Math.floor(z), a = x - i, b = z - j, u = a * a * (3 - 2 * a), v = b * b * (3 - 2 * b), h = (p, q) => (mixed(p * 31 + k, q) & 1023) / 1024; return (h(i, j) * (1 - u) + h(i + 1, j) * u) * (1 - v) + (h(i, j + 1) * (1 - u) + h(i + 1, j + 1) * u) * v; };
const within = (x, [lo, hi]) => step(lo - 0.10, lo + 0.035, x) * (1 - step(hi - 0.035, hi + 0.10, x));
// What stands on 8 × 8 m: place, size, turn, lightness and kind of each plant. Kinds keep together
// in patches of some metres; where little suits, the ground stays bare.
// ── what people left ──
// Dwellings, boats and boards, each a mesh, a place, a turn; and the paths, as pieces by the square they lie in.
let houses = [], boards = [], ways = new Map(); const WAY = 16, way_key = (x, z) => Math.floor(x / WAY) * 65536 + Math.floor(z / WAY);
// (in every square that a piece goes through)
function along(a, b, half) { const n = Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 4) || 1, all = new Set(); for (let k = 0; k <= n; k++) all.add(way_key(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n)); const piece = [...a, ...b, half]; for (const q of all) { if (!ways.has(q)) ways.set(q, []); ways.get(q).push(piece); } }
function settle() {
    houses = W.people.map(p => ({ kind: p.kind, x: p.x, z: p.z, turn: p.turn, y: land_at(p.x, p.z) })); boards = []; ways = new Map(); W.things = houses.filter(h => h.kind < 2).map(h => ({ kind: h.kind ? 'lean' : 'hut', at: [h.x, h.z] }));
    for (const line of W.paths) { const at = []; for (let k = 0; k + 1 < line.length; k += 2) at.push([line[k] / 10, line[k + 1] / 10]); W.things.unshift({ at: at[0], line: at }); let gone = 0;
        for (let k = 0; k + 1 < at.length; k++) { const [a, b] = [at[k], at[k + 1]], l = Math.hypot(b[0] - a[0], b[1] - a[1]); along(a, b, 0.32);
            // (over wet ground there are boards, end to end)
            for (; gone < l; gone += 3.02) { const x = a[0] + (b[0] - a[0]) * gone / l, z = a[1] + (b[1] - a[1]) * gone / l; if (soil_at(x, z)[1] > 0.74 && land_at(x, z) - reads(Q, x, z) < 0.5) boards.push([x, Math.max(land_at(x, z), reads(Q, x, z) + 0.02) - 0.03, z, Math.atan2(b[0] - a[0], b[1] - a[1])]); } gone -= l; } }
    // the roads, and the logs that wait where one ends
    for (const r of W.roads) { const l = r.line, at = []; for (let k = 0; k + 1 < l.length; k += 2) at.push([l[k] / 10, l[k + 1] / 10]); W.things.unshift({ at: [r.x, r.z], road: at, round: r.round, wide: r.wide }); for (let k = 0; k + 1 < at.length; k++) { along(at[k], at[k + 1], r.wide / 2 + 0.2); }
        if (!r.round) continue; const [a, b] = at.slice(-2), d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, u = (b[1] - a[1]) / d, v = (a[0] - b[0]) / d, far = r.round + 2.1, x = r.x + u * far, z = r.z + v * far; houses.push({ kind: 5, x, z, turn: Math.atan2(u, v), y: land_at(x, z) }); }
}
// Where lorries can turn.
const turning = () => W.turning || (W.turning = W.roads.filter(r => r.round > 0));
// How far it is to what people made, m, from a path's or a floor's edge; 9 where that is further.
function near_people(x, z) {
    let r = 9; for (const h of houses) { const d = Math.hypot(x - h.x, z - h.z); if (d < 14) r = Math.min(r, d - [3.9, 3.1, 1.6, 0, 1.45, 2.9][h.kind]); } for (const t of turning()) r = Math.min(r, Math.hypot(x - t.x, z - t.z) - t.round);
    for (let j = -1; j < 2; j++) for (let i = -1; i < 2; i++) for (const [a, b, c, d, half] of ways.get(way_key(x + i * 9, z + j * 9)) || []) { const u = c - a, v = d - b, t = clamp(((x - a) * u + (z - b) * v) / (u * u + v * v || 1), 0, 1); r = Math.min(r, Math.hypot(x - a - u * t, z - b - v * t) - half); } return r;
}
function gather_people(first) {
    for (const h of houses) if (Math.hypot(h.x - eye[0], h.y - eye[1], h.z - eye[2]) < 700) put(mesh_near[first + h.kind], h.x, h.y, h.z, 1, -h.turn, 1, 1);
    for (const [x, y, z, turn] of boards) if (Math.hypot(x - eye[0], y - eye[1], z - eye[2]) < 120) put(mesh_near[first + 3], x, y, z, 1, -turn, 1, 1);
}
// The ground that is trodden, round the eye: 256 m at half a metre, painted anew when one has gone some way; and how far
// the road's middle is, up to five metres.
let tread = [0, 0, 0], tread_tex = null, tread_at = null; const TREAD = 512;
function tread_work() {
    if (tread_at && tread_at[2] === W.seed && Math.hypot(eye[0] - tread_at[0], eye[2] - tread_at[1]) < 36) return; tread_at = [eye[0], eye[2], W.seed]; const x0 = Math.round(eye[0] - TREAD / 4), z0 = Math.round(eye[2] - TREAD / 4), d = new Uint8Array(2 * TREAD * TREAD); tread = [x0, z0, 2 / TREAD]; let any = false;
    const dab = (x, z, r, most) => { const u = (x - x0) * 2, v = (z - z0) * 2, R = r * 2; for (let j = Math.max(0, Math.floor(v - R)); j <= Math.min(TREAD - 1, v + R); j++) for (let i = Math.max(0, Math.floor(u - R)); i <= Math.min(TREAD - 1, u + R); i++) { const a = most * clamp(1.5 - 1.5 * Math.hypot(i + 0.5 - u, j + 0.5 - v) / R, 0, 1); const q = 2 * (j * TREAD + i); if (a > d[q]) d[q] = a; } any = true; };
    const far_of = (u0, v0, u1, v1, how) => { for (let j = Math.max(0, Math.floor(v0)); j <= Math.min(TREAD - 1, v1); j++) for (let i = Math.max(0, Math.floor(u0)); i <= Math.min(TREAD - 1, u1); i++) { const q = 2 * (j * TREAD + i) + 1, a = 255 * (1 - how(x0 + (i + 0.5) / 2, z0 + (j + 0.5) / 2) / 5); if (a > d[q]) { d[q] = a; any = true; } } };
    const drive = (a, b, c, e) => far_of((Math.min(a, c) - 5 - x0) * 2, (Math.min(b, e) - 5 - z0) * 2, (Math.max(a, c) + 5 - x0) * 2, (Math.max(b, e) + 5 - z0) * 2, (x, z) => { const u = c - a, v = e - b, t = clamp(((x - a) * u + (z - b) * v) / (u * u + v * v || 1), 0, 1); return Math.hypot(x - a - u * t, z - b - v * t); });
    for (const r of turning()) { const R = r.round + 5; far_of((r.x - R - x0) * 2, (r.z - R - z0) * 2, (r.x + R - x0) * 2, (r.z + R - z0) * 2, (x, z) => 0.95 + Math.max(0, Math.hypot(x - r.x, z - r.z) - r.round + 1.25)); }
    // (each piece once, in however many squares it is)
    const trod = new Set(); for (let j = Math.floor(z0 / WAY); j <= (z0 + TREAD / 2) / WAY; j++) for (let i = Math.floor(x0 / WAY); i <= (x0 + TREAD / 2) / WAY; i++) for (const piece of ways.get(i * 65536 + j) || []) { if (trod.has(piece)) continue; trod.add(piece); const [a, b, c, e, half] = piece; if (half > 1) { drive(a, b, c, e); continue; } const l = Math.hypot(c - a, e - b), n = Math.ceil(l / 0.4); for (let k = 0; k <= n; k++) dab(a + (c - a) * k / n, b + (e - b) * k / n, 0.60, 255); }
    for (const h of houses) if (h.kind === 4) for (const v of [-0.7, 0, 0.7]) dab(h.x + v * Math.sin(h.turn), h.z + v * Math.cos(h.turn), 1.25, 255); else if (h.kind < 2 && Math.abs(h.x - eye[0]) < TREAD / 4 + 9 && Math.abs(h.z - eye[2]) < TREAD / 4 + 9) { const s = Math.sin(h.turn), c = Math.cos(h.turn); dab(h.x + s * 3.6, h.z + c * 3.6, 2.6, 235); dab(h.x, h.z, h.kind ? 2.6 : 3.4, 210); }
    if (!tread_tex) tread_tex = picture(UNIT.t_tread, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RG8, TREAD, TREAD), true, false); gl.activeTexture(gl.TEXTURE0 + UNIT.t_tread); gl.bindTexture(gl.TEXTURE_2D, tread_tex); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, TREAD, TREAD, gl.RG, gl.UNSIGNED_BYTE, d); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4); if (!any) tread = [0, 0, 0];
}
const floors = new Map(), PLOT = 8, each_side = () => fine ? 20 : 14;
// (made a few rows at a time; until, in ms, says when to stop for this picture; null: not all yet)
function* floor_rows(i, j) {
    const out = [], odds = [], EACH = each_side();
    for (let q = 0; q < 4; q++) { const x = (i + (q & 1) * 0.5 + 0.25) * PLOT, z = (j + (q >> 1) * 0.5 + 0.25) * PLOT, [rich, wet] = soil_at(x, z), wood = wood_at(x, z), lit = 1 - wood, above = land_at(x, z) - reads(Q, x, z), damp = Math.max(step(0.74, 0.90, wet), step(2.4, 0.7, above)), up = 0.30 + 0.62 * step(W.tree_line - 190, W.tree_line, land_at(x, z)); odds.push(W.floor.map((f, k) => [k, f.deep, (f.reeds ? 0.03 + 0.97 * damp : 1) * f.often * within(rich, f.rich) * within(f.deep > 0 ? Math.max(wet, 0.97) : wet, f.wet) * step(f.north[0] - 0.16, f.north[0] + 0.06, up) * (1 - step(f.north[1] - 0.06, f.north[1] + 0.16, up)) * (0.25 + 0.75 * f.shade + 0.75 * (1 - f.shade) * step(0.05, 0.45, lit)) * (1 - 0.75 * f.shade + 0.75 * f.shade * step(0.75, 0.35, lit))]).filter(o => o[2] > 0.01)); }
    for (let b = 0; b < EACH; b++) { yield null; for (let a = 0; a < EACH; a++) {
        const h = mixed(i * EACH + a, j * EACH + b), g = mixed(h, 77), u = (h & 1023) / 1024, v = (h >>> 10 & 1023) / 1024, w = (h >>> 20 & 1023) / 1024, x = (i + (a + u) / EACH) * PLOT, z = (j + (b + v) / EACH) * PLOT; if (Math.abs(x) > HALF - 20 || Math.abs(z) > HALF - 20) continue;
        const y = land_at(x, z), over = y - reads(Q, x, z); const dip = over < 0.05; if (over < -3) continue; const at = 4 * (Math.round((z / SIZE + 0.5) * (N - 1)) * N + Math.round((x / SIZE + 0.5) * (N - 1))), soil = (K[at + 1] + K[at + 2]) / 255; if (soil < 0.35 && !dip) { const steep = level(x, z)[1], k = on_rock(mixed(h, 31), wood_at(x, z), x, z); if (k >= 0 && w < 0.55 && steep > (W.floor[k].rock === 1 ? 0.35 : 0.60) && near_people(x, z) > 0.15) out.push(x, y - 0.02, z, 0.70 + 0.45 * (g & 255) / 255, (g >>> 8 & 255) / 40.58, 0.80 + 0.4 * (g >>> 16 & 255) / 255, k); continue; }
        const o = odds[(a * 2 >= EACH ? 1 : 0) + (b * 2 >= EACH ? 2 : 0)]; let sum = 0; const each = []; for (const [k, deep, much] of o) { if (dip ? -over <= deep : deep === 0 || over < 0.25) sum += much * (0.12 + 2.2 * step(0.42, 0.72, patchy(k, x / 3.4 + k * 7.7, z / 3.4))); each.push(sum); }
        const t = w * Math.max(1.15, sum) / (dip ? 1 : soil); if (t >= sum) continue; let i0 = 0; while (each[i0] <= t) i0++; const k = o[i0][0]; if (near_people(x, z) < 0.15) continue; out.push(x, dip && W.floor[k].floats ? y - over + 0.01 : y - 0.015, z, 0.78 + 0.5 * (g & 255) / 255, (g >>> 8 & 255) / 40.58, 0.80 + 0.4 * (g >>> 16 & 255) / 255, k);
    }
    }
    // on the backs of the larger stones, too: mosses, lichens, and polypody where there is shade
    for (let c = Math.floor((j * PLOT - 2) / STONE); c <= ((j + 1) * PLOT + 2) / STONE; c++) for (let b = Math.floor((i * PLOT - 2) / STONE); b <= ((i + 1) * PLOT + 2) / STONE; b++) for (const [sx, sy, sz, s, turn, , which] of stones_of(b, c)) { if (s < 0.5 || Math.floor(sx / PLOT) !== i || Math.floor(sz / PLOT) !== j) continue; const co = Math.cos(turn), si = Math.sin(turn), shade = wood_at(sx, sz), many = Math.round(3 + 7 * Math.min(s, 2.2) * s); for (let q = 0; q < many; q++) { const h = mixed(Math.round(sx * 64) + q * 13, Math.round(sz * 64) + 7), g = mixed(h, 91), a = (h & 1023) / 163, r = Math.sqrt((h >>> 10 & 1023) / 1024) * 0.72, u = Math.cos(a) * r, v = Math.sin(a) * r, top = stone_top(which, co * u + si * v, co * v - si * u); if (top < 0.1) continue; const k = on_rock(g, shade, sx, sz); if (k >= 0) out.push(sx + u * s, sy + s * top - 0.02, sz + v * s, 0.62 + 0.45 * (g & 255) / 255, (g >>> 8 & 255) / 40.58, 0.80 + 0.4 * (g >>> 16 & 255) / 255, k); } }
    yield new Float32Array(out);
}
// What roots on bare rock: which of them, or -1; patch by patch the same ones, polypody and moss in the shade, lichens in
// the sun.
let rooting = null; function on_rock(h, shade, x, z) {
    if (!rooting) rooting = W.floor.flatMap((f, k) => f.rock ? [[k, f.rock * f.often, f.rock === 1 ? 1 : f.rock === 0.5 ? 0.9 : f.rock === 0.35 ? 0.7 : 0]] : []); let sum = 0; const each = rooting.map(([k, much, dark]) => sum += much * (dark ? 0.12 + dark * step(0.15, 0.6, shade) : 1.1 - step(0.25, 0.8, shade)) * (0.10 + 2.4 * step(0.50, 0.72, patchy(k, x / 2.1 + k * 3.1, z / 2.1)))), t = (h & 65535) / 65536 * Math.max(sum, 0.9); for (let q = 0; q < each.length; q++) if (t < each[q]) return rooting[q][0]; return -1;
}
let begun = null;
function floor_of(i, j, until) {
    const key = i * 65536 + j, had = floors.get(key); if (had) return had; if (performance.now() >= until) return null;
    if (!begun || begun.key !== key) begun = { key, rows: floor_rows(i, j) }; for (;;) { const made = begun.rows.next().value; if (made) { begun = null; if (floors.size > 3000) { let k = 0; for (const old of floors.keys()) { if (k++ > 600) break; floors.delete(old); } } floors.set(key, made); made.wet = wet_of_plot(made); return made; } if (performance.now() >= until) return null; }
}
// (a few new plots a picture, the nearest first)
const floor_reach = () => FLOOR_R;
// (what stands in water or lies on it is seen over the open water from far: fewer and larger the further off, the same
// ones at the same places)
const shallows = new Map(); function shallow(i, j) { const key = i * 65536 + j; let had = shallows.get(key); if (had === undefined) { had = false; for (let q = 0; q < 9 && !had; q++) { const x = (i + (q % 3) * 0.5) * PLOT, z = (j + Math.floor(q / 3) * 0.5) * PLOT, over = land_at(x, z) - reads(Q, x, z); had = over < 0.05 && over > -3; } if (shallows.size > 20000) shallows.clear(); shallows.set(key, had); } return had; }
// Of a plot those that stand in water, each with a rank between 0 and 1, by which it is among the first that stay.
function wet_of_plot(all) { const on = []; for (let q = 0; q < all.length; q += 7) if (W.floor[all[q + 6]].deep > 0) on.push([q / 7 * 0.61803 % 1, q]); on.sort((a, b) => a[0] - b[0]); const out = new Float32Array(8 * on.length); on.forEach(([rank, q], k) => { for (let c = 0; c < 7; c++) out[8 * k + c] = all[q + c]; out[8 * k + 7] = rank; }); return out; }
// the shallow plots round the eye, looked for anew when it has gone some metres
let shores = [], shores_at = null; function shores_near(far) { if (shores_at && far <= shores_at[2] && Math.hypot(eye[0] - shores_at[0], eye[2] - shores_at[1]) < 6) return shores; shores_at = [eye[0], eye[2], far]; shores = []; const most = far + 8; for (let j = Math.floor((eye[2] - most) / PLOT); j <= (eye[2] + most) / PLOT; j++) for (let i = Math.floor((eye[0] - most) / PLOT); i <= (eye[0] + most) / PLOT; i++) if (Math.hypot((i + 0.5) * PLOT - eye[0], (j + 0.5) * PLOT - eye[2]) < most && shallow(i, j)) shores.push([i, j, surface_at((i + 0.5) * PLOT, (j + 0.5) * PLOT)]); return shores; }
// (what is low is seen less far: to where it is some three pixels high)
function seen_to() { for (const f of W.floor) f.seen = Math.max(9, 135 * f.high); }
function gather_floor(high, first) {
    const R = high > floor_reach() ? 0 : floor_reach(), far = GRASS_R < 4 || high > 90 ? 0 : WATER_R, F = W.floor.length, close = floor_reach() * 0.24, until = eager ? Infinity : performance.now() + 1.2, due = [], there = (i, j, y) => seen(i * PLOT - 1, y - 6, j * PLOT - 1, (i + 1) * PLOT + 1, y + 7, (j + 1) * PLOT + 1);
    if (R >= 4) for (let j = Math.floor((eye[2] - R) / PLOT); j <= (eye[2] + R) / PLOT; j++) for (let i = Math.floor((eye[0] - R) / PLOT); i <= (eye[0] + R) / PLOT; i++) { const y = land_at((i + 0.5) * PLOT, (j + 0.5) * PLOT), d = far_from(i * PLOT, y - 3, j * PLOT, PLOT, y + 3); if (d < R && there(i, j, y)) due.push([d, i, j]); }
    due.sort((a, b) => a[0] - b[0]);
    for (const [, i, j] of due) { const p = floor_of(i, j, until); if (!p) continue; for (let q = 0; q < p.length; q += 7) { if (far && W.floor[p[q + 6]].deep > 0) continue; const dx = p[q] - eye[0], dy = p[q + 1] - eye[1], dz = p[q + 2] - eye[2], dd = dx * dx + dy * dy + dz * dz; if (dd >= R * R) continue; const d = Math.sqrt(dd), k = p[q + 6], top = Math.min(R, W.floor[k].seen); if (d >= top) continue; let size = p[q + 3]; if (d > 12) { const share = Math.pow(12 / d, 0.7), rank = q / 7 * 0.61803 % 1; if (rank > share) continue; size *= Math.pow(share, -0.40) * Math.min(1, (share - rank) / (0.15 * share)); } put(mesh_near[first + p[q + 6] + (d < 0.45 * close ? 0 : d < close ? F : 2 * F)], p[q], p[q + 1], p[q + 2], size, p[q + 4], p[q + 5], clamp((top - d) / (0.2 * top), 0, 1)); } }
    if (!far) return; const wet = []; for (const [i, j, y] of shores_near(far)) { const d = far_from(i * PLOT, y - 1, j * PLOT, PLOT, y + 1); if (d < far && there(i, j, y)) wet.push([d, i, j]); } wet.sort((a, b) => a[0] - b[0]);
    for (const [at, i, j] of wet) { const whole = floor_of(i, j, until); if (!whole) continue; const p = whole.wet, top = at > 30 ? Math.pow(30 / at, 1.25) : 1; for (let q = 0; q < p.length; q += 8) {
        const rank = p[q + 7]; if (rank > top) break; const d = long(p[q] - eye[0], p[q + 1] - eye[1], p[q + 2] - eye[2]); if (d >= far) continue; let size = p[q + 3]; if (d > 30) { const share = Math.pow(30 / d, 1.25); if (rank > share) continue; size *= Math.pow(share, -0.42) * Math.min(1, (share - rank) / (0.12 * share)); }
        put(mesh_near[first + p[q + 6] + (d < 0.45 * close ? 0 : d < close ? F : 2 * F)], p[q], p[q + 1], p[q + 2], size, p[q + 4], p[q + 5], clamp((far - d) / 30, 0, 1)); } }
}
// Trunks that fell, in woods, on ground that is level along them.

// how far things are drawn: trees in full, a whole wood, grass (m), and how sharp; kept in the browser
const FAR_0 = { trees: LITE ? 46 : 58, wood: 650, grass: LITE ? 38 : 72, sharp: 0 }, dist = { ...FAR_0 }; try { Object.assign(dist, JSON.parse(localStorage.getItem('world3d far') || '{}')); } catch (e) { }
for (const k in FAR_0) { const v = parseFloat(ask.get(k)); if (isFinite(v)) dist[k] = v; if (!isFinite(dist[k])) dist[k] = FAR_0[k]; }
// (what is set by hand, or what fits the machine: fly_fit.nu; eager: what stands near is made at once, whatever it takes)
let BY, NEAR, MID, FAR, GRASS_R, FLOOR_R, WATER_R, WOOD_R, DOTS = 1.5, eager = false; const by_hand = () => ({ floor: LITE ? 20 : 34, water: LITE ? 100 : 190, dots: 1.5, steady: false, ...dist });
const measured = (v = by_hand()) => { FAR = clamp(v.trees, 20, 300); NEAR = FAR * 0.36; BY = Math.min(NEAR, Math.max(9, NEAR * 0.45)); MID = Math.max(FAR * 0.46, Math.min(FAR * 0.6, 34)); GRASS_R = clamp(v.grass, 0, 160); FLOOR_R = Math.min(GRASS_R, clamp(v.floor, 0, 60)); WATER_R = clamp(v.water, 0, 300); WOOD_R = v.wood; DOTS = clamp(v.dots, 1, 3); if (steady.on !== !!v.steady) { steady.on = !!v.steady; steady.then = null; if (!steady.on) let_go(); } }; measured(); let shown = 0;
function put(m, x, y, z, s, turn, light, there, lean = 0) { if (m.n === m.room) { m.room *= 2; const l = new Float32Array(8 * m.room); l.set(m.list); m.list = l; m.grown = true; } const l = m.list, k = 8 * m.n++; l[k] = x; l[k + 1] = y; l[k + 2] = z; l[k + 3] = s; l[k + 4] = turn; l[k + 5] = light; l[k + 6] = there; l[k + 7] = lean; }
// Does a tree throw its shadow on the near map, which is drawn this time? (seen from the sun, its height and width)
const NEAR_MAP = 34; let shade_near = false, near_map = false, from_sun = null;
function throws(x, y, z, h, r) {
    const [a, b, c] = from_sun, dx = x - c[0], dy = y - c[1], dz = z - c[2]; let u = dx * a[0] + dy * a[1] + dz * a[2], v = dx * b[0] + dy * b[1] + dz * b[2]; const hu = 0.5 * h * a[1], hv = 0.5 * h * b[1]; u += hu; v += hv;
    return Math.abs(u) < NEAR_MAP + r + Math.abs(hu) && Math.abs(v) < NEAR_MAP + r + Math.abs(hv);
}
// The trees of a square as they stand, nine numbers each: where, which form, size, turn, lightness, how high, how wide.
const stands = new Map(); function trees_of(s) {
    const had = stands.get(s); if (had) return had; const side = SIZE / W.squares, k = side / 65535, x0 = (s % W.squares) * side - HALF, z0 = Math.floor(s / W.squares) * side - HALF, from = tree_from[s], n = tree_from[s + 1] - from, at16 = new Uint16Array(tree_at.buffer, tree_at.byteOffset, W.trees * 4), out = new Float32Array(9 * n);
    for (let q = 0, t = from; q < 9 * n; q += 9, t++) { const x = x0 + at16[4 * t] * k, z = z0 + at16[4 * t + 1] * k, f = tree_at[8 * t + 4], size = tree_at[8 * t + 5] / 100, h = W.forms[f].high * size; out.set([x, land_at(x, z) - 0.08, z, f, size, tree_at[8 * t + 6] / 255 * 6.2831853, 0.78 + 0.44 * tree_at[8 * t + 7] / 255, h, h * 0.3], q); }
    if (stands.size > 400) stands.clear(); stands.set(s, out); return out;
}
function gather(high) {
    // (the two shadow maps are drawn by turns: the near one every second time, the wide one every fourth)
    shade_near = sun[1] > 0.02 && high <= 60 && (!near_map || sky_turn % (fine ? 2 : 4) === (fine ? 0 : 3)); if (shade_near) { const b = basis([-sun[0], -sun[1], -sun[2]]), f = ahead(); from_sun = [b[0], b[1], [eye[0] + f[0] * 20, surface_at(eye[0], eye[2]) + 5, eye[2] + f[2] * 20]]; }
    for (const m of mesh_near) m.n = 0; const due = [], n = W.forms.length, side = SIZE / W.squares, thrown = 2 * n + W.stones.length + W.logs.length, whole = FAR * FAR;
    if (high < FAR + 40) for (let j = Math.max(0, Math.floor((eye[2] + HALF - FAR) / side)); j <= Math.min(W.squares - 1, (eye[2] + HALF + FAR) / side); j++) for (let i = Math.max(0, Math.floor((eye[0] + HALF - FAR) / side)); i <= Math.min(W.squares - 1, (eye[0] + HALF + FAR) / side); i++) { const s = trees_of(j * W.squares + i);
        for (let q = 0; q < s.length; q += 9) { const x = s[q], y = s[q + 1], z = s[q + 2], dx = x - eye[0], dy = y - eye[1], dz = z - eye[2], dd = dx * dx + dy * dy + dz * dz; if (dd > whole) continue; const h = s[q + 7], r = s[q + 8]; if (shade_near && throws(x, y, z, h, r)) put(mesh_near[thrown + s[q + 3]], x, y, z, s[q + 4], s[q + 5], s[q + 6], 1); if (seen(x - r, y, z - r, x + r, y + h, z + r)) due.push([Math.sqrt(dd), s, q]); } }
    // the nearest first: what they hide is not drawn
    due.sort((a, b) => a[0] - b[0]); for (const [d, s, q] of due) { const f = s[q + 3], on = (k, there) => put(mesh_near[k + f], s[q], s[q + 1], s[q + 2], s[q + 4], s[q + 5], s[q + 6], there > 1 ? 1 : there); if (d < BY) on(0, (BY - d) / 3); if (d > BY - 3 && d < NEAR) on(THIN, (NEAR - d) / 4); if (d > NEAR - 4 && d < MID) on(n, (MID - d) / 4); if (d > MID - 4) on(THIN + n, (FAR - d) / 10); }
    const R = 150; if (high < R) for (let j = Math.floor((eye[2] - R) / STONE); j <= (eye[2] + R) / STONE; j++) for (let i = Math.floor((eye[0] - R) / STONE); i <= (eye[0] + R) / STONE; i++) for (const [x, y, z, s, turn, light, which] of stones_of(i, j)) { const d = long(x - eye[0], y - eye[1], z - eye[2]); if (d < Math.min(R, 25 + 60 * s) && seen(x - s, y - s, z - s, x + s, y + s, z + s)) put(mesh_near[2 * n + which], x, y, z, s, turn, light, 1); }
    for (const [x, y, z, s, turn, light, which] of landmarks) { const d = long(x - eye[0], y - eye[1], z - eye[2]); if ((high >= R || d >= Math.min(R, 25 + 60 * s)) && d < 110 * s && seen(x - s, y - s, z - s, x + s, y + s, z + s) && clear_of_people(x, z, s)) put(mesh_near[2 * n + which], x, y, z, s, turn, light, clamp((110 * s - d) / 20, 0, 1)); }
    gather_fallen(high);
    gather_floor(high, 3 * n + W.stones.length + W.logs.length); gather_people(3 * n + W.stones.length + W.logs.length + 3 * W.floor.length); tread_work();
    for (const m of mesh_near) if (m.n) { gl.bindBuffer(gl.ARRAY_BUFFER, m.where); if (m.grown) { gl.bufferData(gl.ARRAY_BUFFER, 32 * m.room, gl.DYNAMIC_DRAW); m.grown = false; } gl.bufferSubData(gl.ARRAY_BUFFER, 0, m.list, 0, 8 * m.n); }
}
let triangles = 0, calls = 0; const drew = n => { triangles += n; calls++; };
// (of the kinds, too, the one whose first stands nearest is drawn first)
const off_by = m => { const l = m.list, x = l[0] - eye[0], y = l[1] - eye[1], z = l[2] - eye[2]; return x * x + y * y + z * z; };
function meshes(p, from, to) { const due = mesh_near.slice(from, to).filter(m => m.n); for (const m of due) m.off = off_by(m); due.sort((a, b) => a.off - b.off); for (const m of due) { gl.uniform1f(p.u.u_size, m.size); if (p.u.u_wind) gl.uniform1f(p.u.u_wind, m.wind); if (p.u.u_tree) gl.uniform1f(p.u.u_tree, m.wind === 1 ? 1 : m.high ? 0 : m.size === 6 ? 2 : m.size === 5 ? 3 : m.size === 3 ? 4 : 0); if (p.u.u_through) gl.uniform1f(p.u.u_through, 1.6 * m.through); if (p.u.u_spray) { gl.uniform1f(p.u.u_spray, m.spray); gl.uniform1f(p.u.u_full, m.full); } gl.bindVertexArray(m.vao); gl.drawElementsInstanced(gl.TRIANGLES, m.at[1], gl.UNSIGNED_INT, 4 * m.at[0], m.n); drew(m.at[1] / 3 * m.n); } }
function in_strip(m, x0, y0, z0, x1, y1, z1, strip) { let lo = 9, hi = -9, left = 9, right = -9; for (let k = 0; k < 8; k++) { const x = k & 1 ? x1 : x0, y = k & 2 ? y1 : y0, z = k & 4 ? z1 : z0, u = m[0] * x + m[4] * y + m[8] * z + m[12], v = m[1] * x + m[5] * y + m[9] * z + m[13]; if (u < left) left = u; if (u > right) right = u; if (v < lo) lo = v; if (v > hi) hi = v; } if (strip < 0) return right > -1 && left < 1 && hi > -1 && lo < 1; const a = 2 * strip / STRIPS - 1; return right > -1 && left < 1 && hi > a && lo < a + 2 / STRIPS; }
// (strip: of a shadow map, the one that is drawn: squares beside it are left out, -1: all of it; from: how near trees begin)
function cards(p, m, reach, dark, strip = 0, from = 0) {
    gl.useProgram(p.p); gl.uniformMatrix4fv(p.u.u_clip, false, m); const S = W.squares, side = SIZE / S, l = Math.log2(side / LEAF), due = [];
    for (let k = 0; k < S * S; k++) { const x = (k % S) * side - HALF, z = Math.floor(k / S) * side - HALF, all = tree_from[k + 1] - tree_from[k]; if (!all) continue; const y0 = low_of[l][k], y1 = high_of[l][k] + 26, d = far_from(x, y0, z, side, y1); if (d > reach || !dark && (!seen(x - 5, y0, z - 5, x + side + 5, y1, z + side + 5) || hidden('woods', k, x - 5, z - 5, x + side + 5, z + side + 5, y1)) || dark && !in_strip(m, x - 5, y0, z - 5, x + side + 5, y1, z + side + 5, strip)) continue; due.push([d, x, z, all, k]); }
    // the nearest first: what they hide is not drawn
    if (!dark) due.sort((a, b) => a[0] - b[0]);
    for (const [d, x, z, all, k] of due) { const share = dark ? 1 : clamp(Math.pow(WOOD_R / Math.max(d, 1), 0.85), 0.10, 1), n = Math.ceil(all * share), cut = !dark && d < CUT; gl.uniform4f(p.u.u_square, x, z, side, all); gl.uniform4f(p.u.u_near, dark ? from : FAR - 10, share, from ? 2 : dark ? 1 : 0, 0); gl.uniform3i(p.u.u_which, tree_from[k], cut ? 8 : 4, cut ? 0 : 4); gl.bindVertexArray(card_vaos[cut ? 0 : 1]); gl.drawElements(gl.TRIANGLES, (cut ? 18 : 6) * n, gl.UNSIGNED_INT, 0); drew((cut ? 6 : 2) * n); }
}
// The near map goes with the eye. The wide one stays where it is until one has gone on some way or the sun has; then a
// new one is made beside it, a strip a picture, and takes its place when it is whole.
// (the wide map reaches a good way further than it is needed: it is begun anew only after some way, and drawn a strip at a time)
const STRIPS = 16; let wide_map = false, coming = null;
function shadow_view(b, r, out) { const f = ahead(), y = surface_at(eye[0], eye[2]), c = [eye[0] + f[0] * out, y + 5, eye[2] + f[2] * out], t = 2 * r / SHADE, u = Math.round(dot(c, b[0]) / t) * t, v = Math.round(dot(c, b[1]) / t) * t, w = dot(c, b[2]); return { c, m: mul(flat(r, -400, 400), looking(b, [0, 1, 2].map(i => b[0][i] * u + b[1][i] * v + b[2][i] * w))) }; }
function shadows(high) {
    maps_on = step(500, 260, high) * step(0.02, 0.08, sun[1]); if (maps_on <= 0) { wide_map = near_map = false; coming = null; return; }
    gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(2, 3); gl.viewport(0, 0, SHADE, SHADE); const b = basis([-sun[0], -sun[1], -sun[2]]), n = W.forms.length, own = 2 * n + W.stones.length + W.logs.length;
    if (high > 60) { near_map = false; shadow[0] = mul(flat(1, 0, 1), looking(b, [1e6, 0, 0])); }
    else if (shade_near) { near_map = true; shadow[0] = shadow_view(b, NEAR_MAP, 20).m; gl.bindFramebuffer(gl.FRAMEBUFFER, shadow_fbo[0]); gl.clear(gl.DEPTH_BUFFER_BIT); gl.useProgram(P.mesh_shadow.p); gl.uniformMatrix4fv(P.mesh_shadow.u.u_clip, false, shadow[0]); meshes(P.mesh_shadow, own, own + n); meshes(P.mesh_shadow, 2 * n, own); meshes(P.mesh_shadow, THIN - W.built.length, THIN); meshes(P.mesh_shadow, THIN + 2 * n, mesh_near.length);
        // (trees that are too far to stand there in full throw their shadows on it, too: the low sun's map reaches far)
        cards(P.card_shadow, shadow[0], 400, true, -1, FAR); }
    // (one strip in four pictures, but one in two where one has gone on a good way since it was begun)
    const view = shadow_view(b, 230, 130), far_off = !wide_map || Math.hypot(...sub(view.c, wide_map.c)) > 18 || dot(wide_map.sun, sun) < 0.9999995; if (!coming && far_off) coming = { ...view, sun: sun.slice(), from: eye.slice(), strip: 0 };
    if (coming && (!wide_map || sky_turn % 4 === 3 || !shade_near && Math.hypot(...sub(view.c, coming.c)) > 12)) {
        gl.bindFramebuffer(gl.FRAMEBUFFER, shadow_fbo[2]); gl.enable(gl.SCISSOR_TEST);
        do { gl.scissor(0, coming.strip * SHADE / STRIPS, SHADE, SHADE / STRIPS); gl.clear(gl.DEPTH_BUFFER_BIT); cards(P.card_shadow, coming.m, 360, true, coming.strip++); } while (!wide_map && coming.strip < STRIPS);
        gl.disable(gl.SCISSOR_TEST); if (coming.strip === STRIPS) { shadow_fbo.splice(1, 2, shadow_fbo[2], shadow_fbo[1]); shadow_tex.splice(1, 2, shadow_tex[2], shadow_tex[1]); gl.activeTexture(gl.TEXTURE0 + UNIT.t_shadow_wide); gl.bindTexture(gl.TEXTURE_2D, shadow_tex[1]); shadow[1] = coming.m; wide_map = coming; coming = null; }
    }
    gl.disable(gl.POLYGON_OFFSET_FILL);
}

// How bright the picture is, 64 by 36 places and less of them: what is new is laid over what was there before.
let bright = null; function bright_work(dt) {
    const first = !bright; if (first) { const t = picture(UNIT.u_bright, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 7, gl.RGBA16F, 64, 36), true, true); bright = { t, f: target(t), n: 0 }; }
    gl.useProgram(P.bright.p); gl.activeTexture(gl.TEXTURE0 + UNIT.u_from); gl.bindTexture(gl.TEXTURE_2D, flat_tex); gl.activeTexture(gl.TEXTURE0 + UNIT.u_bright); gl.bindTexture(gl.TEXTURE_2D, bright.t); gl.uniform3f(P.bright.u.u_now, bright.n++ % 64, 1 / 64, 1 / 36); gl.bindFramebuffer(gl.FRAMEBUFFER, bright.f); gl.viewport(0, 0, 64, 36);
    if (!first) { gl.enable(gl.BLEND); gl.blendColor(0, 0, 0, 1 - Math.exp(-Math.max(dt, 0.008) * 2.5)); gl.blendFunc(gl.CONSTANT_ALPHA, gl.ONE_MINUS_CONSTANT_ALPHA); } full(P.bright); gl.disable(gl.BLEND); gl.generateMipmap(gl.TEXTURE_2D);
}
function let_go() { for (const p of steady.pics) { gl.deleteTexture(p.t); gl.deleteFramebuffer(p.f); } Object.assign(steady, { pics: [], w: 0, h: 0, then: null }); }
function steady_work(still, aside, pr) {
    const s = steady; if (s.w !== wide || s.h !== tall) { let_go(); s.pics = [0, 1].map(() => { const t = picture(UNIT.u_past, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA16F, wide, tall), true, false); return { t, f: target(t) }; }); s.w = wide; s.h = tall; s.then = null; }
    const u = P.steady.u, put_in = (k, t) => { gl.activeTexture(gl.TEXTURE0 + k); gl.bindTexture(gl.TEXTURE_2D, t); }; gl.useProgram(P.steady.p); put_in(UNIT.u_from, flat_tex); put_in(UNIT.t_deep, deep_tex); put_in(UNIT.u_past, s.pics[0].t); gl.uniformMatrix4fv(u.u_then, false, s.then || still); gl.uniform4f(u.u_size, wide, tall, aside[0], aside[1]); gl.uniform2f(u.u_lens, pr[10], pr[14]); gl.uniform1f(u.u_share, s.then ? s.share : 1); gl.uniform1f(u.u_loose, s.loose ? 1 : 0);
    gl.bindFramebuffer(gl.FRAMEBUFFER, s.pics[1].f); full(P.steady); s.pics.reverse(); s.then = still; return s.pics[0].t;
}
// Whether water was to be seen when the card was last asked.
const shows = { q: null, asked: false, yes: true }; function water_shows() { if (shows.asked && gl.getQueryParameter(shows.q, gl.QUERY_RESULT_AVAILABLE)) { shows.yes = gl.getQueryParameter(shows.q, gl.QUERY_RESULT) > 0; shows.asked = false; } return shows.yes; }
function draw(dt) {
    targets(); const b = rolled(basis(ahead()), walking ? me.roll : 0), near = walking ? 0.16 : 0.35, asp = wide / tall, fov = 1.08, pr = lens(fov, asp, near, 60000), still = gathers() ? mul(pr, looking(b, eye)) : null, t = Math.tan(fov / 2); let aside = [0, 0]; if (still) { const k = 1 + steady.n++ % 24, part = (i, of) => { let f = 1, r = 0; for (; i > 0; i = Math.floor(i / of)) { f /= of; r += f * (i % of); } return r - 0.5; }; aside = [part(k, 2), part(k, 3)]; pr[8] = -2 * aside[0] / wide; pr[9] = -2 * aside[1] / tall; } clip = mul(pr, looking(b, eye)); const ax = 2 * aside[0] / wide * t * asp, ay = 2 * aside[1] / tall * t;
    dirs = new Float32Array([b[0][0] * t * asp, b[0][1] * t * asp, b[0][2] * t * asp, 0, b[1][0] * t, b[1][1] * t, b[1][2] * t, 0, 0, 0, 0, 0, ...[0, 1, 2].map(i => -b[2][i] - b[0][i] * ax - b[1][i] * ay), 1]);
    planes = []; for (let k = 0; k < 5; k++) { const i = k >> 1, s = k & 1 ? -1 : 1, p = [0, 1, 2, 3].map(c => clip[c * 4 + 3] + s * clip[c * 4 + i]); planes.push(p); } triangles = calls = 0; const high = eye[1] - surface_at(eye[0], eye[2]); sky_work(); gather(high); shadows(high); words();
    gl.activeTexture(gl.TEXTURE0 + UNIT.t_cloud_a); gl.bindTexture(gl.TEXTURE_2D, cloud[0].t); gl.activeTexture(gl.TEXTURE0 + UNIT.t_cloud_b); gl.bindTexture(gl.TEXTURE_2D, cloud[1].t); gl.activeTexture(gl.TEXTURE0 + UNIT.t_shade); gl.bindTexture(gl.TEXTURE_2D, shade_tex[0]); gl.activeTexture(gl.TEXTURE0 + UNIT.t_skin); gl.bindTexture(gl.TEXTURE_2D_ARRAY, skins);
    gl.bindFramebuffer(gl.FRAMEBUFFER, msaa); gl.viewport(0, 0, wide, tall); gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.depthFunc(gl.LEQUAL); gl.clear(gl.DEPTH_BUFFER_BIT);
    const n = W.forms.length, own = 2 * n + W.stones.length + W.logs.length; gl.useProgram(P.mesh.p); gl.uniformMatrix4fv(P.mesh.u.u_clip, false, clip); gl.enable(gl.SAMPLE_ALPHA_TO_COVERAGE); meshes(P.mesh, 0, own); meshes(P.mesh, own + n, mesh_near.length); gl.disable(gl.SAMPLE_ALPHA_TO_COVERAGE);
    if (high < Math.max(70, GRASS_R) && GRASS_R > 4) { const G = 8, R = GRASS_R; let g = []; for (let j = Math.floor((eye[2] - R) / G); j <= (eye[2] + R) / G; j++) for (let i = Math.floor((eye[0] - R) / G); i <= (eye[0] + R) / G; i++) { const x = i * G, z = j * G, y = land_at(x + G / 2, z + G / 2), d = far_from(x, y - 2, z, G, y + 2); if (d < R && Math.abs(x) < HALF - G && Math.abs(z) < HALF - G && seen(x, y - 4, z, x + G, y + 4, z + G)) g.push([d, x, z]); } g.sort((a, b) => a[0] - b[0]); g = g.slice(0, 1024); if (g.length) { const v = new Float32Array(g.flatMap(q => [q[1], q[2], G, R])); gl.bindBuffer(gl.ARRAY_BUFFER, grass_buf); gl.bufferSubData(gl.ARRAY_BUFFER, 0, v); gl.useProgram(P.grass.p); gl.uniform1f(P.grass.u.u_plants, floor_reach()); gl.bindVertexArray(grass_vao); const all = GRASS * GRASS; let from = 0; for (const [to, share, whole] of [[16, 1, 1], [R * 0.25, 1, 0], [R * 0.53, 0.5, 0], [R + 1, 0.22, 0]]) { let k = from; while (k < g.length && g[k][0] < to) k++; if (k > from) { attr_grass(from); const c = Math.floor(all * share) * (whole ? 63 : 21); gl.uniform1f(P.grass.u.u_plain, whole ? 0 : 1); gl.drawElementsInstanced(gl.TRIANGLES, c, gl.UNSIGNED_SHORT, whole ? 0 : 2 * 63 * all, k - from); drew(c / 3 * (k - from)); } from = k; } } }
    n_patches = n_wet = 0; const top = Math.log2(SIZE / LEAF); cut(top, 0, 0); const ground = (p, unit, list, k) => { gl.useProgram(p.p); gl.uniform1i(p.u.u_top, unit); gl.bindBuffer(gl.ARRAY_BUFFER, patch_buf); gl.bufferSubData(gl.ARRAY_BUFFER, 0, list, 0, 4 * k); gl.bindVertexArray(patch_vao); gl.drawElementsInstanced(gl.TRIANGLES, patch_n, gl.UNSIGNED_SHORT, 0, k); drew(patch_n / 3 * k); }; 
    draw_beasts();
    // the land's depth goes first: the woods behind a hill are not drawn, nor the land behind trees
    const land = () => { gl.enable(gl.CULL_FACE); if (n_patches) ground(P.ground, UNIT.t_height, patches, n_patches); gl.disable(gl.CULL_FACE); }; gl.colorMask(false, false, false, false); land(); gl.colorMask(true, true, true, true);
    gl.enable(gl.SAMPLE_ALPHA_TO_COVERAGE); cards(P.card, clip, 7000, false); gl.disable(gl.SAMPLE_ALPHA_TO_COVERAGE);
    land();
    gl.useProgram(P.beyond.p); gl.bindVertexArray(beyond_vao); let first = 0, last = 0; for (const [from, n, a, b] of [...sides, [-1, 0]]) { if (n && !seen(...a, ...b)) continue; if (from === last) { last = from + n; continue; } if (last > first) { gl.drawElements(gl.TRIANGLES, last - first, gl.UNSIGNED_INT, 4 * first); drew((last - first) / 3); } first = from; last = from + n; } gl.depthMask(false); full(P.sky);
    const resolve = what => { gl.bindFramebuffer(gl.READ_FRAMEBUFFER, msaa); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, flat_fbo); gl.blitFramebuffer(0, 0, wide, tall, 0, 0, wide, tall, what, gl.NEAREST); };
    // (water mirrors what has been drawn so far, and has to know how far off that is; where all of it is hidden, as
    // the picture before tells, that is not made ready)
    gl.depthMask(true); if (n_wet) { const mirrors = fine && water_shows(); if (mirrors) resolve(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); gl.bindFramebuffer(gl.FRAMEBUFFER, msaa); for (const [u, t] of [[UNIT.t_seen, flat_tex], [UNIT.t_deep, deep_tex]]) { gl.activeTexture(gl.TEXTURE0 + u); gl.bindTexture(gl.TEXTURE_2D, t); } gl.useProgram(P.water.p); gl.uniform1f(P.water.u.u_mirrors, mirrors ? 1 : 0); gl.uniform2f(P.water.u.u_lens, pr[10], pr[14]); gl.uniform1f(P.water.u.u_highest, high_of[high_of.length - 1][0] + 26); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); const asks = !shows.asked; if (asks) gl.beginQuery(gl.ANY_SAMPLES_PASSED_CONSERVATIVE, shows.q || (shows.q = gl.createQuery())); ground(P.water, UNIT.t_water, wet_patches, n_wet); if (asks) { gl.endQuery(gl.ANY_SAMPLES_PASSED_CONSERVATIVE); shows.asked = true; } gl.disable(gl.BLEND); }
    resolve(gl.COLOR_BUFFER_BIT | (still ? gl.DEPTH_BUFFER_BIT : 0)); gl.disable(gl.DEPTH_TEST); const whole = still ? steady_work(still, aside, pr) : flat_tex;
    const read = (u, t) => { gl.activeTexture(gl.TEXTURE0 + u); gl.bindTexture(gl.TEXTURE_2D, t); }; gl.useProgram(P.less.p); let from = { t: flat_tex, w: wide, h: tall }; glow.forEach((g, k) => { read(UNIT.u_from, from.t); gl.uniform2f(P.less.u.u_step, 0.75 / from.w, 0.75 / from.h); gl.uniform1f(P.less.u.u_first, k ? 0 : 1); gl.bindFramebuffer(gl.FRAMEBUFFER, g.f); gl.viewport(0, 0, g.w, g.h); full(P.less); from = g; });
    if (!steady.loose) bright_work(dt); gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, wide, tall); read(UNIT.u_bright, bright.t); read(UNIT.u_from, whole); gl.activeTexture(gl.TEXTURE0 + UNIT.u_glow); gl.bindTexture(gl.TEXTURE_2D_ARRAY, null); read(UNIT.u_glow, glow[3].t); gl.useProgram(P.tone.p); fade = Math.min(1, fade + dt * 1.5); gl.uniform1f(P.tone.u.u_fade, fade); gl.uniform1f(P.tone.u.u_edge, still ? 0.3 : 0); full(P.tone); gl.bindTexture(gl.TEXTURE_2D, null); draw_held();
}
let fade = 0; function attr_grass(k) { gl.bindBuffer(gl.ARRAY_BUFFER, grass_buf); gl.vertexAttribPointer(2, 4, gl.FLOAT, false, 0, 16 * k); }

// ── how fast it goes ──
// the way to the server and back, once a second: the last, the middle and the longest of a minute
const trips = []; let trip = 0, lost = 0; async function ping() { const t0 = performance.now(); try { const r = await fetch('/ping', { cache: 'no-store', signal: AbortSignal.timeout(5000) }); await r.text(); if (!r.ok) throw 0; trip = performance.now() - t0; trips.push(trip); if (trips.length > 60) trips.shift(); } catch (e) { lost++; } setTimeout(ping, 1000); }
const network = () => { if (!trips.length) return 'network: no answer yet'; const s = trips.slice().sort((a, b) => a - b); return 'network ' + trip.toFixed(1) + ' ms there and back   middle ' + s[s.length >> 1].toFixed(1) + '   longest ' + s[s.length - 1].toFixed(1) + (lost ? '   lost ' + lost : ''); };
const asked = [], idle = []; let gpu = 0, cpu = 0, fps = 60, wait_ms = 16.7, stats = ask.get('stats') !== '0', tuned = -100; const fixed_scale = parseFloat(ask.get('scale')) || 0;
function clock_read() { while (asked.length && gl.getQueryParameter(asked[0], gl.QUERY_RESULT_AVAILABLE)) { const q = asked.shift(); if (!gl.getParameter(clock.GPU_DISJOINT_EXT)) { const ms = gl.getQueryParameter(q, gl.QUERY_RESULT) / 1e6; gpu += (ms - gpu) * (gpu ? 0.08 : 1); if (bench) bench.gpu.push(ms); } idle.push(q); } }
// how long the screen shows a picture: 16.7 ms, or what a faster one was seen to do some dozens of times (120 a second at most)
let beat = 16.7, quick = 0, quick_ms = 0; function beat_of(ms) { if (ms > 4 && ms < 14.5) { quick_ms += (ms - quick_ms) * (quick ? 0.1 : 1); if (++quick > 40) beat = clamp(quick_ms, 8.3, 16.7); } }
// fewer pixels when the card cannot keep up, more when it can
// (where the card has no clock, the pictures' own pace tells: late ones ask for fewer pixels, and
// more are tried only after a long good while)
let good = 0, most = 1;
function tune_by_pace() { if (++tuned < 40) return; if (tuned === 40) { wait_ms = beat; return; } if (tuned < 75) return; if (wait_ms > 1.23 * beat) { most = Math.max(0.35, scale - 0.05); scale = Math.round(clamp(scale * Math.sqrt(1.02 * beat / wait_ms), 0.35, 1) * 20) / 20; good = 0; tuned = 0; } else if (++good > 600 && scale < most) { scale = Math.round((scale + 0.05) * 20) / 20; good = 0; tuned = 0; } }
function tune(ms) { if (fit.on && !bench) { fit_step(ms); return; } const asked_for = fixed_scale || dist.sharp / 100; if (asked_for) { scale = asked_for; return; } if (!clock) { tune_by_pace(); return; } if (++tuned === 0) gpu = 0; if (tuned < 20 || !gpu) return; const slow = gpu > 0.84 * beat; if (!slow && tuned < 90) return; tuned = 0; const s = slow ? scale * Math.sqrt(0.72 * beat / gpu) : gpu < 0.57 * beat ? scale * Math.min(1.12, Math.sqrt(0.72 * beat / gpu)) : scale; scale = Math.round(clamp(s, LITE ? 0.35 : 0.55, 1) * 20) / 20; }
let bench = null, last = 0, seen_last = 0, alive = false;
// a picture of what is seen, as a file: drawn once as sharp as the screen is, without anything over
// it. Its name tells the way back: ?seed=…&at=…
let snap = false;
function save_picture() {
    const at = [...eye.map(v => v.toFixed(1)), yaw.toFixed(3), pitch.toFixed(3)].join(','), name = 'nurl-world-seed=' + W.seed + '-at=' + at + '.png';
    canvas.toBlob(b => { if (!b) { say('The picture could not be saved'); return; } const a = document.createElement('a'); a.href = URL.createObjectURL(b); a.download = name; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 10000); say('Picture saved, ' + canvas_was); }, 'image/png'); const canvas_was = wide + ' × ' + tall;
}
let said = 0; const say = text => { $('said').textContent = text; $('said').className = 'on'; clearTimeout(said); said = setTimeout(() => { $('said').className = ''; }, 1800); };
function loop(now) {
    if (!alive) return; requestAnimationFrame(loop); beat_of(now - seen_last); if (fit.raw.length < 900 && now - seen_last > 2) fit.raw.push(now - seen_last); seen_last = now; if (fit.busy) { last = now; return; }
    // (sixty even pictures a second are better than some that come now sooner, now later)
    if (fit.still) { stood_still(); return; } if (fit.on && !bench && fit.every > 1 && now - last < (fit.every - 0.5) * fit.period) return; const gap = Math.min(0.1, (now - last) / 1000 || 0.016); last = now; const dt = bench ? 1 / 60 : gap; wait_ms += (gap * 1000 - wait_ms) * 0.05; fps = 1000 / wait_ms; time += dt; const t0 = performance.now(); if (bench) bench_step(gap); else if (walking) walk(dt); else if (!map_open()) fly(dt); else { pads(dt); moved = [0, 0, 0]; stick.go = [0, 0, 0]; } if (!bench && !map_open()) hours(dt); if (!bench) { sounds(dt); if (!map_open()) { live(dt); hold(dt); go_on_telling(dt); } }
    const was = scale, taken = snap; if (taken) { snap = false; taking = true; scale = Math.max(1, scale); fade = 1; steady.then = null; } let q = null; if (clock) { clock_read(); if (asked.length < 4) { q = idle.pop() || gl.createQuery(); gl.beginQuery(clock.TIME_ELAPSED_EXT, q); } } draw(dt); if (q) { gl.endQuery(clock.TIME_ELAPSED_EXT); asked.push(q); } if (taken) { steady.loose = true; for (let k = 1; k < 16; k++) { steady.share = 1 / (k + 1); draw(0); } steady.loose = false; steady.share = 0.3; save_picture(); if (!steady.on) let_go(); scale = was; taking = false; } tune(gap * 1000); const c = performance.now() - t0; cpu += (c - cpu) * 0.05; if (bench) bench.cpu.push(c);
    if (stats && (sky_turn & 15) === 0) $('stats').textContent = [fps.toFixed(0) + ' pictures/s', (gpu ? 'graphics ' + gpu.toFixed(1) + ' ms   ' : '') + 'script ' + cpu.toFixed(1) + ' ms', wide + ' × ' + tall + '   ' + (triangles / 1e6).toFixed(2) + ' M triangles   ' + calls + ' draws' + (fit.on ? '   detail ' + Math.round(100 * fit.at) + ' %' : ''), 'seed ' + W.seed + '   ' + speed.toFixed(0) + ' m/s   ' + (eye[1] - surface_at(eye[0], eye[2])).toFixed(0) + ' m up', network(), came + (lost_cards ? '   ' + lost_cards + ' cards by hand' : '')].join(String.fromCharCode(10)); else if (!stats && !window.result) $('stats').textContent = '';
}
// a flight that is the same every time: low over the land, then high above it
function bench_step(gap) { const b = bench, u = b.k / b.n, turn = u * 6.2832; if (b.k > 20) b.gap.push(gap * 1000); eye[0] = b.at[0] + Math.sin(turn) * 1100; eye[2] = b.at[2] + (1 - Math.cos(turn)) * 1100; eye[1] = surface_at(eye[0], eye[2]) + (u < 0.45 ? 3 : u < 0.8 ? 25 : 25 + (u - 0.8) * 2500); yaw = Math.PI / 2 + turn; pitch = u < 0.8 ? -0.03 : -0.25; if (++b.k > b.n) { const say = v => { const s = v.slice().sort((a, b) => a - b), p = q => +(s[Math.min(s.length - 1, Math.floor(q * s.length))] || 0).toFixed(2); return { middle: p(0.5), p95: p(0.95), p99: p(0.99), worst: p(1) }; }; const w = gl.getExtension('WEBGL_debug_renderer_info'), o = { card: w ? gl.getParameter(w.UNMASKED_RENDERER_WEBGL) : '', size: wide + 'x' + tall, pictures: b.n, picture_ms: say(b.gap), graphics_ms: say(b.gpu), script_ms: say(b.cpu) }; bench = null; window.result = o; stats = false; $('stats').textContent = JSON.stringify(o, null, 1); } }

// ── hands ──
const sheet = () => { keep_game(); map_show(false); $('map').hidden = true; $('sheet').className = ''; $('sheet').hidden = false; $('title').textContent = W.seed < FIRST_MAP ? 'Seed ' + W.seed : 'A land out of a map'; $('modes').hidden = false; shown_mode(); shown_set(); $('bar').hidden = true; $(TOUCH ? 'touch' : 'keys').hidden = false; $('more').hidden = false; $('pads').hidden = true; };
let went = false; const begin = () => { went = true; listen(); $('sheet').hidden = true; if (TOUCH) $('pads').hidden = false; canvas.focus(); };
$('sheet').onclick = e => { if (!alive || e.target.closest('button,#set,#from_map')) return; if (TOUCH) { begin(); const d = document.documentElement; if (d.requestFullscreen) d.requestFullscreen({ navigationUI: 'hide' }).then(() => screen.orientation && screen.orientation.lock && screen.orientation.lock('landscape')).catch(() => {}); return; } const p = canvas.requestPointerLock({ unadjustedMovement: true }); if (p && p.catch) p.catch(() => canvas.requestPointerLock()); };
// (what is set; with the optimal settings on, what they are now)
const set_now = () => { if (!fit.on) return dist; const v = levels(fit.q); return { trees: 2 * Math.round(v.trees / 2), wood: 50 * Math.round(v.wood / 50), grass: 2 * Math.round(v.grass / 2), sharp: Math.round(100 * v.scale) }; };
const shown_set = () => { const v = set_now(); $('fit').setAttribute('aria-pressed', fit.on); $('fit_says').textContent = fit.on ? fit_words() : 'Set by hand'; for (const [k, unit] of [['trees', ' m'], ['wood', ' m'], ['grass', ' m'], ['sharp', ' %']]) { const s = $('s_' + k); s.value = v[k]; s.parentNode.querySelector('b').textContent = k === 'sharp' && !v[k] ? 'as fast as it goes' : v[k] + unit; } };
for (const k in FAR_0) $('s_' + k).oninput = e => { if (fit.on) { const { floor, water, dots, steady } = levels(fit.q); Object.assign(dist, set_now(), { floor, water, dots, steady }); fit.on = false; keep_fit(); tuned = 0; } dist[k] = +e.target.value; if (k === 'sharp' && dist[k] < 30) dist[k] = 0; measured(); shown_set(); try { localStorage.setItem('world3d far', JSON.stringify(dist)); } catch (e) { } };
$('how').onclick = () => { $('set').hidden = !$('set').hidden; $(TOUCH ? 'touch' : 'keys').hidden = !$('set').hidden; $('how').setAttribute('aria-expanded', !$('set').hidden); shown_set(); };
// A map that is brought: read by the server, which answers with the number of its world.
$('bring').onclick = () => { const on = $('from_map').hidden; $('from_map').hidden = !on; $(TOUCH ? 'touch' : 'keys').hidden = on || !$('set').hidden; $('bring').setAttribute('aria-expanded', on); };
$('map_go').onclick = async () => {
    const f = $('map_file').files[0], says = t => { $('map_says').textContent = t; }; if (!f) { says('Choose a picture first.'); return; } if (f.size > 1e7) { says('The picture is larger than ten megabytes.'); return; }
    $('map_go').disabled = true; says('The map is being read …'); try { const r = await fetch('/map?m=' + (parseFloat($('map_m').value) || 0), { method: 'POST', headers: { 'X-Map-From': $('map_from').value.replace(/[^\x20-\x7e]/g, c => c.normalize('NFD').replace(/[^\x20-\x7e]/g, '')) }, body: f }), t = await r.text(); if (r.ok) { says('It is land now.'); location.href = '?seed=' + t; return; } says(t === 'scale' ? 'How many metres there are to a dot is not to be seen from this map: write it above.' : 'Not taken: ' + t + '.'); } catch (e) { says('The server does not answer.'); } $('map_go').disabled = false;
};
// The address of this world, for another machine.
$('share').onclick = async () => { const url = location.origin + location.pathname + '?seed=' + W.seed; try { if (navigator.share && TOUCH) { await navigator.share({ title: 'A world to walk in', url }); return; } await navigator.clipboard.writeText(url); $('share').textContent = 'The link is copied'; } catch (e) { if (e.name === 'AbortError') return; prompt('The link to this world', url); } setTimeout(() => { $('share').textContent = 'Share this world'; }, 2500); };
$('new').onclick = () => { seed = wild(); history.replaceState(null, '', '?seed=' + seed); location.reload(); };
document.addEventListener('pointerlockchange', () => { const on = document.pointerLockElement === canvas; keys = {}; if (on) begin(); else if (alive) sheet(); });
document.addEventListener('mousemove', e => { if (document.pointerLockElement !== canvas) return; if (map_open()) { map_pan(-e.movementX, -e.movementY); return; } yaw += e.movementX * 0.0019; pitch = clamp(pitch - e.movementY * 0.0019, -1.55, 1.55); });
// (the right Ctrl flies down; the left one stays the browser's)
const typed = e => e.target.closest && e.target.closest('input,button');
addEventListener('keydown', e => { if (typed(e)) return; if (e.ctrlKey && !keys.ControlRight && e.code !== 'ControlRight' || e.metaKey || e.altKey) return; keys[e.code] = 1; if (e.code === 'KeyF' && !e.repeat) stats = !stats; if (e.code === 'KeyP' && !e.repeat) snap = true; if (['Space', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'PageUp', 'PageDown', 'Numpad0', 'ControlRight'].includes(e.code)) e.preventDefault(); }); addEventListener('keyup', e => { delete keys[e.code]; }); addEventListener('blur', () => { keys = {}; });
// ── a stick and a thumb on the glass, and a game pad's sticks ──
// As the keys and the mouse: the stick flies where the camera looks, back and sideways, the faster the further it is
// pushed, and stops where it is let go, after a little way. A game pad's right stick turns the camera.
const stick = { go: [0, 0, 0], turn: 0, tilt: 0, x: 0, y: 0, rise: 0, fast: false }, glass = { x: 0, y: 0, up: 0, down: 0, fast: false };
{ let thumb = null; const s = $('go'), knob = s.firstChild, put = (x, y) => { knob.style.transform = 'translate(' + x * 48 + 'px,' + y * 48 + 'px)'; glass.x = x; glass.y = y; };
    const move = e => { const b = s.getBoundingClientRect(); let x = (e.clientX - b.left - b.width / 2) / 48, y = (e.clientY - b.top - b.height / 2) / 48; const l = Math.hypot(x, y); if (l > 1) { x /= l; y /= l; } put(x, y); };
    s.addEventListener('pointerdown', e => { e.preventDefault(); thumb = e.pointerId; s.setPointerCapture(e.pointerId); move(e); }); s.addEventListener('pointermove', e => { if (thumb === e.pointerId) move(e); }); for (const w of ['pointerup', 'pointercancel', 'lostpointercapture']) s.addEventListener(w, e => { if (thumb === e.pointerId) { thumb = null; put(0, 0); } }); }
for (const id of ['up', 'down']) { const k = $(id), set = on => { glass[id] = on ? 1 : 0; k.classList.toggle('on', on); }; k.addEventListener('pointerdown', e => { e.preventDefault(); k.setPointerCapture(e.pointerId); set(true); }); for (const w of ['pointerup', 'pointercancel', 'lostpointercapture']) k.addEventListener(w, () => set(false)); }
$('fast').addEventListener('pointerdown', e => { e.preventDefault(); glass.fast = !glass.fast; $('fast').classList.toggle('on', glass.fast); }); $('snap').onclick = () => { snap = true; }; $('menu').onclick = () => { if (document.fullscreenElement) document.exitFullscreen(); sheet(); }; $('pads').addEventListener('contextmenu', e => e.preventDefault());
// A thumb drawn over the picture turns the camera the way it goes, from wherever it was put down, and from the buttons
// for up and down as well, which the same thumb holds. Across the lower side of the glass it is 100 degrees, and up to
// twice that when drawn fast. Each finger counts for itself: one that only rests does not get in another's way.
const drawn = { x: 0, y: 0 }; if (TOUCH) { const at = new Map(); for (const c of [canvas, $('up'), $('down')]) {
    c.addEventListener('pointerdown', e => { at.set(e.pointerId, [e.clientX, e.clientY, e.timeStamp]); c.setPointerCapture(e.pointerId); });
    c.addEventListener('pointermove', e => { const was = at.get(e.pointerId); if (!was) return; const dx = e.clientX - was[0], dy = e.clientY - was[1], side = Math.min(innerWidth, innerHeight), quick = Math.hypot(dx, dy) / side / Math.max(1, e.timeStamp - was[2]) * 1000, k = 1.75 / side * (1 + clamp((quick - 1) / 4, 0, 1)); drawn.x += dx * k; drawn.y += dy * k; at.set(e.pointerId, [e.clientX, e.clientY, e.timeStamp]); });
    for (const w of ['pointerup', 'pointercancel', 'lostpointercapture']) c.addEventListener(w, e => at.delete(e.pointerId)); } }
let pad_was = false;
function pads(dt) {
    const still = map_open(); let { x, y, fast } = glass, lx = 0, ly = 0, rise = glass.up - glass.down; const dead = a => Math.abs(a) < 0.12 ? 0 : (a - Math.sign(a) * 0.12) / 0.88;
    for (const p of navigator.getGamepads ? navigator.getGamepads() : []) { if (!p || !p.connected || p.axes.length < 4) continue; const b = k => p.buttons[k] ? p.buttons[k].value : 0; if (!$('sheet').hidden) { if (b(0) && !pad_was) begin(); } else if (b(9) && !pad_was) { sheet(); if (document.pointerLockElement) document.exitPointerLock(); } pad_was = b(0) > 0 || b(9) > 0; x += dead(p.axes[0]); y += dead(p.axes[1]); lx += dead(p.axes[2]); ly += dead(p.axes[3]); rise += b(7) - b(6) + (walking ? b(0) - b(1) : 0); fast = fast || b(4) > 0 || b(5) > 0 || b(10) > 0; }
    if (!$('sheet').hidden) { x = y = lx = ly = rise = 0; } const soft = a => { a = clamp(a, -1, 1); return a * (0.35 + 0.65 * Math.abs(a)); }, near = (a, b, k) => a + (b - a) * (1 - Math.exp(-dt * k)), top = speed * (fast ? 6 : 1);
    const f = ahead(), on = -soft(y) * top, side = soft(x) * top, to = [f[0] * on + Math.cos(yaw) * side, f[1] * on + clamp(rise, -1, 1) * top * 0.6, f[2] * on + Math.sin(yaw) * side]; stick.fast = fast; stick.x = soft(x); stick.y = soft(y); stick.rise = clamp(rise, -1, 1);
    for (let i = 0; i < 3; i++) stick.go[i] = near(stick.go[i], to[i], 4.5); stick.turn = near(stick.turn, soft(lx) * 2.0, 12); stick.tilt = near(stick.tilt, -soft(ly) * 1.4, 12);
    // (behind an open map one looks where one looked)
    if (still) stick.turn = stick.tilt = drawn.x = drawn.y = 0;
    // (fingers report when they like and pictures come when they do: what was drawn is spread over two or three of them)
    const now = 1 - Math.exp(-dt * 40), dx = drawn.x * now, dy = drawn.y * now; drawn.x -= dx; drawn.y -= dy;
    yaw += stick.turn * dt + dx; pitch = clamp(pitch + stick.tilt * dt - dy, -1.55, 1.55);
}
addEventListener('wheel', e => { if (document.pointerLockElement === canvas && !map_open() && !palm.out) speed = clamp(speed * Math.exp(-e.deltaY * 0.0012), 1.5, 600); }, { passive: true });
canvas.addEventListener('webglcontextlost', e => { e.preventDefault(); alive = false; stop('The graphics card was reset. Load the page again.'); });
(async () => { await fetch_world(); if (stopped) return; for (const p of programs) p.done(); fixed(); plant(); place(); tree_at = tree_at.slice(); K = K.slice(); raw = null; seen_last = last = performance.now(); if (fit.on) { if (fit.known) set_pace(await screen_pace()); else await fit_now(); } if (stopped) return; alive = true; if (!ask.get('bench')) ping(); if (ask.get('bench')) { bench = { k: 0, n: parseInt(ask.get('bench')) || 1200, at: eye.slice(), gap: [], gpu: [], cpu: [] }; $('sheet').hidden = true; } else { if (ask.get('mode') === 'run') { if (ask.get('at')) set_mode(true); else at_home(); } const on = go_on(); if (ask.get('at')) begin(); else { sheet(); if (on) $('note').textContent += ', from where you were'; if (W.from) $('note').textContent += ' · map: ' + W.from; } } requestAnimationFrame(loop); })();
</script>
`
}
