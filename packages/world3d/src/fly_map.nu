// world3d/fly_map.nu — the page that flies through a made world: its map on paper.
//
// A topographic map at 1:25 000, drawn from the heights, waters and woods the page has. One
// kilometre is four centimetres of the screen. Where one stands is not on it.

@ fly_map → s {
    ^ `
<script type="x-shader" id="map_f">
// a pixel of the sheet: what grows there, contours every 5 m and a thick one every 20, water and its shore
out vec4 o; uniform sampler2D t_site, u_from; uniform float u_px, u_drawn; uniform vec2 u_tile; // the sheet's side and where this piece of it begins, in pixels
// the land made smooth, by cubic splines between its places
float soft(vec2 p) { vec2 q = clamp((p / land.x + 0.5) * (land.y - 1.0), vec2(1.0), vec2(land.y - 3.001)); ivec2 i = ivec2(q); vec2 f = q - vec2(i); vec2 g = 1.0 - f;
    vec4 wx = vec4(g.x * g.x * g.x, 3.0 * f.x * f.x * f.x - 6.0 * f.x * f.x + 4.0, 3.0 * g.x * g.x * g.x - 6.0 * g.x * g.x + 4.0, f.x * f.x * f.x) / 6.0; vec4 wy = vec4(g.y * g.y * g.y, 3.0 * f.y * f.y * f.y - 6.0 * f.y * f.y + 4.0, 3.0 * g.y * g.y * g.y - 6.0 * g.y * g.y + 4.0, f.y * f.y * f.y) / 6.0;
    float h = 0.0; for (int b = 0; b < 4; b++) { for (int a = 0; a < 4; a++) { h += wx[a] * wy[b] * texelFetch(u_from, i + ivec2(a - 1, b - 1), 0).r; } } return h; }
float line(float f, float wide) { float g = max(length(vec2(dFdx(f), dFdy(f))), 1e-6); return 1.0 - smoothstep(wide - 0.5, wide + 0.5, abs(fract(f - 0.5) - 0.5) / g); }
// (on the land of a map somebody brought: is there the face of a cliff?)
float face(vec2 p) { return u_drawn * smoothstep(0.945, 0.985, textureLod(t_kinds, to_uv(p), 0.0).x); }
void main() {
    vec2 p = ((gl_FragCoord.xy + u_tile) / u_px - 0.5) * land.x; float h = soft(p); float m = land.x / u_px; vec2 up = vec2(dFdx(h), dFdy(h)) / m; float steep = length(up);
    vec4 k = textureLod(t_kinds, to_uv(p), 1.0); vec4 nm = textureLod(t_normal, to_uv(p), 1.0); vec2 s = texture(t_site, p / land.x + 0.5).rg; float wood = smoothstep(0.25, 0.42, nm.a);
    vec3 c = mix(vec3(1.0, 0.965, 0.80), vec3(1.0), wood); c = mix(c, vec3(0.86, 0.855, 0.84), smoothstep(0.45, 0.7, k.x) * (1.0 - 0.7 * wood)); c = mix(c, vec3(0.94, 0.97, 1.0), smoothstep(0.4, 0.7, k.w));
    // mires: blue lines from west to east, broken where trees stand
    float mire = smoothstep(0.76, 0.82, s.g) * (1.0 - smoothstep(0.05, 0.10, steep)) * step(k.x, 0.4); float row = p.y / 28.0; float dash = step(fract(p.x / 90.0 + 0.5 * mod(floor(row), 2.0)), mix(1.0, 0.55, wood)); c = mix(c, vec3(0.25, 0.60, 0.86), mire * dash * line(row, 0.9) * 0.85);
    // cliffs: short strokes down the slope
    float cliff = smoothstep(1.35, 1.6, steep); vec2 along = vec2(-up.y, up.x) / max(steep, 1e-4); c = mix(c, vec3(0.12), cliff * 0.75 * smoothstep(0.35, 0.65, abs(fract(dot(p, floor(along * 4.0 + 0.5) / 4.0) / 11.0) - 0.5) * 2.0));
    // …and those that a map has drawn: a line, and teeth on its lower side
    vec2 uphill = up / max(steep, 1e-4); float tooth = step(fract(dot(p, floor(along * 4.0 + 0.5) / 4.0) / 17.0), 0.24) * max(face(p + uphill * 6.0), face(p + uphill * 10.0)); c = mix(c, vec3(0.08), max(face(p), tooth) * 0.9 * step(0.15, steep));
    vec3 brown = vec3(0.74, 0.42, 0.17); float room = 5.0 / max(steep, 1e-4) / m; c = mix(c, brown, line(h / 5.0, 0.5) * 0.85 * smoothstep(3.2, 6.0, room)); c = mix(c, brown, line(h / 20.0, mix(0.6, 1.15, smoothstep(1.5, 5.0, room))) * mix(0.75, 1.0, smoothstep(1.5, 5.0, room)) * smoothstep(0.5, 1.0, room));
    float over = grid(t_water, p) - grid(t_height, p) - 0.2; float g = max(length(vec2(dFdx(over), dFdy(over))), 1e-5); float in_water = smoothstep(-0.5, 0.5, over / g); c = mix(c, vec3(0.72, 0.89, 1.0), in_water); c = mix(c, vec3(0.0, 0.47, 0.78), (1.0 - smoothstep(0.5, 1.5, abs(over) / g)) * step(-0.12, over) * step(over, 0.6));
    o = vec4(c, 1.0);
}
</script>
<div id="map" hidden><canvas id="paper"></canvas></div>
<script>
'use strict';
// ── the map ──
const PER_KM = 96 / 2.54 * 4, EDGE = 74; let FOOT = 190; let paper_at = null, drawn_for = 0; const map_open = () => !$('map').hidden;
// (drawing it takes a moment: whoever changes their mind meanwhile, or opens the menu, does not get it)
let unfolding = 0; function map_show(on) { clearTimeout(unfolding); unfolding = 0; if (!on) { $('map').hidden = true; return; } if (!alive || bench) return; if (on && drawn_for !== W.seed) { say('Unfolding the map'); unfolding = setTimeout(() => { unfolding = 0; if (!alive) return; if (!draw_map()) { say('The map could not be drawn'); return; } drawn_for = W.seed; map_show(true); }, 30); return; } $('map').hidden = !on; if (on) map_pan(0, 0); }
// (it begins at the middle of the land, later where it was left, and as large)
let paper_size = 1; const MAP_MOST = 3, map_least = () => Math.min(1, innerWidth / ($('paper').clientWidth + 20), innerHeight / ($('paper').clientHeight + 20));
function map_pan(dx, dy) { const c = $('paper'); paper_size = clamp(paper_size, map_least(), MAP_MOST); const w = c.clientWidth * paper_size, h = c.clientHeight * paper_size, W0 = innerWidth, H0 = innerHeight; if (!paper_at) paper_at = [(W0 - w) / 2, (H0 - h + FOOT) / 2]; const fit = (a, size, room) => size < room ? (room - size) / 2 : clamp(a, room - size - 40, 40); paper_at = [fit(paper_at[0] + dx, w, W0), fit(paper_at[1] + dy, h, H0)]; c.style.transform = 'translate(' + Math.round(paper_at[0]) + 'px,' + Math.round(paper_at[1]) + 'px) scale(' + paper_size.toFixed(4) + ')'; }
// Nearer or farther by a factor: what is at a place of the screen stays there.
function map_zoom(by, x = innerWidth / 2, y = innerHeight / 2) { if (!paper_at) return; const was = paper_size; paper_size = clamp(was * by, map_least(), MAP_MOST); const k = paper_size / was; paper_at = [x - (x - paper_at[0]) * k, y - (y - paper_at[1]) * k]; map_pan(0, 0); }

const HILL = ['Kuusi', 'Hirvi', 'Karhu', 'Korppi', 'Honka', 'Louhi', 'Musta', 'Halla', 'Riekko', 'Susi', 'Rauta', 'Haukka', 'Kota', 'Naali', 'Ukko', 'Kettu', 'Tuuli', 'Paljas', 'Sora', 'Ahma'], LAKE = ['Ahven', 'Hauki', 'Kaisla', 'Pitk\u00e4', 'Valkea', 'Joutsen', 'Kuikka', 'Siika', 'Musta', 'Hein\u00e4', 'Saari', 'Pyh\u00e4', 'Umpi', 'Taimen', 'Kalaton', 'Lumme', 'Telkk\u00e4', 'Salmi', 'Kirkas', 'Vesi'];
const named = (list, k) => { const o = list.slice(); luck = W.seed * 7 + k; for (let i = o.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [o[i], o[j]] = [o[j], o[i]]; } return o; };
// the highest places with lower land all round
function summits() { const o = [], S = 16, M = Math.floor(N / S), top = new Float32Array(M * M), at = new Int32Array(M * M); for (let j = 0; j < M * S; j++) for (let i = 0; i < M * S; i++) { const q = Math.floor(j / S) * M + Math.floor(i / S), k = j * N + i; if (top[q] === 0 || H[k] > top[q]) { top[q] = H[k]; at[q] = k; } }
    for (let j = 2; j < M - 2; j++) for (let i = 2; i < M - 2; i++) { const q = j * M + i; let best = true, low = 1e9; for (let b = -2; b <= 2 && best; b++) for (let a = -2; a <= 2; a++) { const t = top[q + b * M + a]; if (t > top[q]) { best = false; break; } low = Math.min(low, t); } if (best) o.push([top[q], at[q] % N * CELL - HALF, Math.floor(at[q] / N) * CELL - HALF, top[q] - low]); } return o.sort((a, b) => b[3] - a[3]); }
// still waters: how large, how high, and a place well inside each
function lakes() { const S = 4, M = Math.floor(N / S), still = new Uint8Array(M * M), o = []; for (let j = 1; j < M - 1; j++) for (let i = 1; i < M - 1; i++) { const k = j * S * N + i * S; still[j * M + i] = Q[k] - H[k] > 0.3 && Math.abs(Q[k + S] - Q[k - S]) + Math.abs(Q[k + S * N] - Q[k - S * N]) < 0.05 ? 1 : 0; }
    for (let s = 0; s < M * M; s++) { if (still[s] !== 1) continue; const all = [s]; still[s] = 2; for (let n = 0; n < all.length; n++) for (const d of [1, -1, M, -M]) if (still[all[n] + d] === 1) { still[all[n] + d] = 2; all.push(all[n] + d); } if (all.length < 60) continue; let best = all[0], wide = -1; for (let t = 0; t < 120; t++) { const q = all[Math.floor(t / 120 * all.length)]; let r = 0; while (r < 60 && still[q + r] && still[q - r] && still[q + r * M] && still[q - r * M]) r++; if (r > wide) { wide = r; best = q; } } const k = Math.floor(best / M) * S * N + best % M * S; o.push([all.length * (S * CELL) ** 2 / 1e4, best % M * S * CELL - HALF, Math.floor(best / M) * S * CELL - HALF, Q[k]]); } return o.sort((a, b) => b[0] - a[0]); }

// (did the card draw it? one that did not may do so the next time)
function draw_map() {
    for (let k = 0; k < 9 && gl.getError(); k++); let drawn = true;
    const room_ = SIZE / 1000 * PER_KM + 2 * EDGE, slim = room_ < 1108, cols = clamp(Math.floor((room_ - 40) / 104), 1, 3), left = slim ? Math.min(EDGE, (room_ - 104 * cols) / 2 + 4) : EDGE, rows = Math.ceil(12 / cols), unit_ = room_ < 380 ? 0.25 : room_ < 560 ? 0.5 : 1; FOOT = slim ? 118 + 22 * rows + 22 : 190; const sharp = LITE ? 1.5 : 2, px = Math.round(SIZE / 1000 * PER_KM * sharp), km = PER_KM * sharp, full_w = px + 2 * EDGE * sharp, full_h = px + (EDGE + FOOT) * sharp, c = $('paper'); c.width = full_w; c.height = full_h; c.style.width = full_w / sharp + 'px'; c.style.height = full_h / sharp + 'px';
    if (!P.map) { P.map = program('screen_v', 'map_f'); P.map.done(); } const g = c.getContext('2d'); g.fillStyle = '#fdfcf7'; g.fillRect(0, 0, full_w, full_h);
    // the land, in pieces that any card can draw
    const sea = W.sea || 0, calm = H.map(y => y - sea), pass = (by, along) => { for (let j = 0; j < N; j++) { let k = j * along + 2 * by, a = calm[k - 2 * by], b = calm[k - by], c = calm[k]; for (let i = 2; i < N - 2; i++, k += by) { const d = calm[k + by], e = calm[k + 2 * by]; calm[k] = (a + 4 * b + 6 * c + 4 * d + e) / 16; a = b; b = c; c = d; } } }; for (let k = 0; k < 2; k++) { pass(1, N); pass(N, 1); }
    const even = picture(UNIT.u_from, gl.TEXTURE_2D, () => gl.texImage2D(gl.TEXTURE_2D, 0, gl.R32F, N, N, 0, gl.RED, gl.FLOAT, calm), false, false);
    const side = 512, t = picture(UNIT.u_glow, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, side, side), false, false), f = target(t), bytes = new Uint8ClampedArray(side * side * 4); words(); gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND); const X0 = EDGE * sharp, Y0 = EDGE * sharp;
    gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.viewport(0, 0, side, side); gl.useProgram(P.map.p); gl.uniform1f(P.map.u.u_px, px); gl.uniform1f(P.map.u.u_drawn, W.seed >= FIRST_MAP ? 1 : 0);
    for (let y = 0; y < px; y += side) for (let x = 0; x < px; x += side) { gl.uniform2f(P.map.u.u_tile, x, y); full(P.map); gl.readPixels(0, 0, side, side, gl.RGBA, gl.UNSIGNED_BYTE, bytes); g.putImageData(new ImageData(bytes, side, side), X0 + x, Y0 + y, 0, 0, Math.min(side, px - x), Math.min(side, px - y)); }
    drawn = gl.checkFramebufferStatus(gl.FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE && gl.getError() === gl.NO_ERROR && !gl.isContextLost(); gl.deleteFramebuffer(f); gl.deleteTexture(t); gl.deleteTexture(even); if (!drawn) return false;
    const at = (x, z) => [X0 + (x + HALF) / 1000 * km, Y0 + (z + HALF) / 1000 * km], text = (s, x, y, size, color, how = '', turn = 0, halo = true) => { g.save(); g.translate(x, y); g.rotate(turn); g.font = how + ' ' + size * sharp + 'px "Liberation Sans",Arial,sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; if (halo) { g.lineWidth = 2.6 * sharp; g.strokeStyle = '#ffffffd0'; g.lineJoin = 'round'; g.strokeText(s, 0, 0); } g.fillStyle = color; g.fillText(s, 0, 0); g.restore(); };
    g.save(); g.beginPath(); g.rect(X0, Y0, px, px); g.clip();
    // what people built
    map_stones(g, at, sharp); map_things(g, at, sharp, text);
    // heights written on thick contours, their heads uphill
    luck = W.seed * 3 + 1; const kept = [], free = (x, y, r) => { for (const [a, b, q] of kept) if (Math.hypot(a - x, b - y) < r + q) return false; kept.push([x, y, r]); return true; };
    const tops = summits().slice(0, 60), waters = lakes(), hills = named(HILL, 1), names = named(LAKE, 2); let h = 0, w = 0;
    for (const [size, x, z, y] of waters) { const [a, b] = at(x, z); if (w < names.length && size > 3 && free(a, b, 30 * sharp)) { text(names[w++] + (size > 12 ? 'j\u00e4rvi' : 'lampi'), a, b - 5 * sharp, size > 40 ? 13 : 10.5, '#0a5d94', 'italic'); text((y - sea).toFixed(1), a, b + 7 * sharp, 8, '#0a5d94'); } }
    for (const [y, x, z, over] of tops) { const [a, b] = at(x, z), big = over > 60 && h < hills.length; if (!free(a, b, (big ? 34 : 16) * sharp)) continue; g.fillStyle = '#222'; g.beginPath(); g.arc(a, b, 1.3 * sharp, 0, 7); g.fill(); text((y - sea).toFixed(0), a, b + 8 * sharp, 8.5, '#222'); if (big) text(hills[h++] + (y > W.tree_line + 40 ? 'tunturi' : over > 130 ? 'vaara' : 'm\u00e4ki'), a, b - 9 * sharp, over > 130 ? 13 : 11, '#111'); }
    for (let k = 0, done = 0; k < 6000 && done < 90; k++) { const x = (rnd() - 0.5) * SIZE * 0.96, z = (rnd() - 0.5) * SIZE * 0.96, y = land_at(x, z) - sea, e = 12, dx = (land_at(x + e, z) - land_at(x - e, z)) / (2 * e), dz = (land_at(x, z + e) - land_at(x, z - e)) / (2 * e), s = Math.hypot(dx, dz), to = Math.round(y / 20) * 20, off = (to - y) / (s * s || 1); if (s < 0.06 || s > 0.5 || Math.abs(to - y) > 4 || surface_at(x, z) - sea > y + 0.05) continue; const [a, b] = at(x + dx * off, z + dz * off); if (!free(a, b, 15 * sharp)) continue; text(String(to), a, b, 7.5, '#a4561c', '', Math.atan2(dx, -dz)); done++; }
    // kilometres
    g.strokeStyle = '#3b5f8a66'; g.lineWidth = 0.7 * sharp; const E0 = 352 + mixed(W.seed, 21) % 200, N0 = 7180 + mixed(W.seed, 22) % 420, whole = Math.floor(SIZE / 1000); g.beginPath(); for (let k = 0; k <= whole; k++) { const q = (k + 0.5 * (SIZE / 1000 - whole)) * km; g.moveTo(X0 + q, Y0); g.lineTo(X0 + q, Y0 + px); g.moveTo(X0, Y0 + q); g.lineTo(X0 + px, Y0 + q); } g.stroke(); g.restore();
    g.strokeStyle = '#111'; g.lineWidth = 1.4 * sharp; g.strokeRect(X0, Y0, px, px); g.lineWidth = 0.6 * sharp; g.strokeRect(X0 - 20 * sharp, Y0 - 20 * sharp, px + 40 * sharp, px + 40 * sharp);
    for (let k = 0; k <= whole; k++) { const q = (k + 0.5 * (SIZE / 1000 - whole)) * km, n = String(N0 + whole - k), e = String(E0 + k); for (const y of [Y0 - 10 * sharp, Y0 + px + 10 * sharp]) text(e, X0 + q, y, 8.5, '#234a75', '', 0, false); for (const [x, turn] of [[X0 - 10 * sharp, -1.5708], [X0 + px + 10 * sharp, 1.5708]]) text(n, x, Y0 + q, 8.5, '#234a75', '', turn, false); }
    // the sheet's head and foot
    const foot = Y0 + px + 48 * sharp, mid = full_w / 2; text('MAASTOKARTTA  1:25 000', mid, 27 * sharp, slim ? 13 : 17, '#111', 'bold', 0, false); if (slim) text('Contours every 5 m  ·  sheet ' + W.seed, mid, full_h - 14 * sharp, 8.5, '#333', '', 0, false); else { text('Sheet ' + W.seed, full_w - X0 - 40 * sharp, 27 * sharp, 11, '#333', '', 0, false); text('Contours every 5 m', X0 + 60 * sharp, 27 * sharp, 11, '#333', '', 0, false); }
    const bar = foot + (slim ? (22 * rows + 8) * sharp : 0), U = km * unit_, name = v => v === 0 ? '0' : v < 1 ? v * 1000 + ' m' : v + ' km'; g.strokeStyle = g.fillStyle = '#111'; g.lineWidth = sharp; for (let k = 0; k < 8; k++) { const x = mid - U + k * U / 4; g.strokeRect(x, bar, U / 4, 5 * sharp); if (k % 2 === 0) g.fillRect(x, bar, U / 4, 5 * sharp); } for (const k of [0, 0.5, 1, 2]) text(name(k * unit_), mid - U + k * U, bar + 15 * sharp, 9.5, '#111', '', 0, false); text('1 cm is 250 m', mid, bar + 33 * sharp, 10, '#333', '', 0, false);
    if (!slim || room_ > 104 * cols + 90) { const x = full_w - (slim ? 34 * sharp : X0 + 30 * sharp), y = foot + 22 * sharp; g.beginPath(); g.moveTo(x, y - 26 * sharp); g.lineTo(x + 7 * sharp, y + 14 * sharp); g.lineTo(x, y + 7 * sharp); g.lineTo(x - 7 * sharp, y + 14 * sharp); g.closePath(); g.fill(); text('N', x, y - 34 * sharp, 11, '#111', 'bold', 0, false); }
    const kinds = [['#fff', 'Forest'], ['#fff6cc', 'Open ground'], ['#dbdad6', 'Bare rock'], ['mire', 'Mire'], ['#b8e3ff', 'Water'], ['cliff', 'Cliff'], ['path', 'Path'], ['hut', 'Open hut'], ['lean', 'Lean-to'], ['road', 'Road'], ['stone', 'Large stone'], ['stony', 'Stony ground']]; kinds.forEach(([how, s], k) => { const x = (slim ? left * sharp : X0) + (k % cols) * 104 * sharp, y = foot + Math.floor(k / cols) * 22 * sharp, a = 26 * sharp, b = 13 * sharp; g.lineWidth = 0.7 * sharp; g.fillStyle = how[0] === '#' ? how : '#fff'; g.fillRect(x, y, a, b); g.save(); g.beginPath(); g.rect(x, y, a, b); g.clip(); if (how === 'mire') { g.strokeStyle = '#4099db'; for (let q = 2; q < 13; q += 4) { g.beginPath(); g.moveTo(x, y + q * sharp); g.lineTo(x + a, y + q * sharp); g.stroke(); } } if (how === 'cliff') { g.strokeStyle = '#222'; for (let q = 2; q < 26; q += 3) { g.beginPath(); g.moveTo(x + q * sharp, y + 3 * sharp); g.lineTo(x + q * sharp, y + 10 * sharp); g.stroke(); } } if (how === 'path') map_path(g, [[x, y + b / 2], [x + a, y + b / 2]], sharp); if (how === 'road') map_road(g, [[x, y + b / 2], [x + a * 0.72, y + b / 2]], [x + a * 0.72, y + b / 2], sharp); if (how === 'hut') map_hut(g, x + a / 2, y + b / 2, sharp); if (how === 'lean') map_lean(g, x + a / 2, y + b / 2, sharp); if (how === 'stone') map_stone(g, x + a / 2, y + b / 2 + 3 * sharp, sharp); if (how === 'stony') for (const [u, v] of [[0.28, 0.66], [0.52, 0.40], [0.76, 0.70]]) map_stony(g, x + a * u, y + b * v, sharp); g.restore(); g.strokeStyle = '#555'; g.strokeRect(x, y, a, b); g.textAlign = 'left'; g.textBaseline = 'middle'; g.font = 9.5 * sharp + 'px "Liberation Sans",Arial,sans-serif'; g.fillStyle = '#222'; g.fillText(s, x + a + 6 * sharp, y + b / 2); });
    return true;
}
function map_path(g, line, sharp) { g.strokeStyle = '#111'; g.lineWidth = 1.1 * sharp; g.setLineDash([5 * sharp, 2.6 * sharp]); g.beginPath(); line.forEach(([x, y], k) => k ? g.lineTo(x, y) : g.moveTo(x, y)); g.stroke(); g.setLineDash([]); }
// (with a white rim, or they drown among cliffs)
function map_hut(g, x, y, sharp) { g.fillStyle = '#fff'; g.fillRect(x - 5 * sharp, y - 5 * sharp, 10 * sharp, 10 * sharp); g.fillStyle = '#111'; g.fillRect(x - 3 * sharp, y - 3 * sharp, 6 * sharp, 6 * sharp); }
function map_lean(g, x, y, sharp) { g.beginPath(); g.moveTo(x - 4.5 * sharp, y + 3.5 * sharp); g.lineTo(x, y - 3.5 * sharp); g.lineTo(x + 4.5 * sharp, y + 3.5 * sharp); for (const [c, w] of [['#fff', 5.5], ['#111', 1.7]]) { g.strokeStyle = c; g.lineWidth = w * sharp; g.stroke(); } }
// (a dark rim and a red heart, and a ring where one can turn)
function map_road(g, line, end, sharp, track) { g.lineCap = 'round'; g.lineJoin = 'round'; for (const [c, w, r] of track ? [['#111', 1.3, 2]] : [['#ffffffd0', 7, 5.2], ['#3a1a10', 4, 3.7], ['#d9622f', 2.3, 2.8]]) { g.strokeStyle = g.fillStyle = c; g.lineWidth = w * sharp; g.beginPath(); line.forEach(([x, y], k) => k ? g.lineTo(x, y) : g.moveTo(x, y)); g.stroke(); if (end) { g.beginPath(); g.arc(end[0], end[1], r * sharp, 0, 7); g.fill(); } } if (end) { g.fillStyle = '#fff'; g.beginPath(); g.arc(end[0], end[1], 1.3 * sharp, 0, 7); g.fill(); } g.lineCap = 'butt'; }
// A large stone: an upright on a bar. Ground full of stones, or some together: a small triangle.
function map_stone(g, x, y, sharp) { g.beginPath(); g.moveTo(x - 3.4 * sharp, y); g.lineTo(x + 3.4 * sharp, y); g.moveTo(x, y); g.lineTo(x, y - 5 * sharp); for (const [c, w] of [['#ffffffb0', 3], ['#222', 1]]) { g.strokeStyle = c; g.lineWidth = w * sharp; g.stroke(); } }
function map_stony(g, x, y, sharp) { g.fillStyle = '#222'; g.beginPath(); g.moveTo(x, y - 1.9 * sharp); g.lineTo(x + 2 * sharp, y + 1.6 * sharp); g.lineTo(x - 2 * sharp, y + 1.6 * sharp); g.closePath(); g.fill(); }
// (each where there is room for it: a map shows that there are stones, not each of them)
function stones_shown() {
    const large = [], stony = [], room = (list, x, z, r) => !list.some(([a, b]) => Math.hypot(a - x, b - z) < r), heaps = new Map(); for (const s of landmarks.slice().sort((a, b) => b[3] - a[3])) if (s[3] > 2.6 && room(large, s[0], s[2], 45)) large.push([s[0], s[2]]);
    for (const list of boulders_in.values()) for (const s of list) { const k = Math.floor(s[0] / 20) + ' ' + Math.floor(s[2] / 20), h = heaps.get(k) || [0, 0, 0]; h[0]++; h[1] += s[0]; h[2] += s[2]; heaps.set(k, h); }
    for (const [n, x, z] of [...heaps.values()].sort((a, b) => b[0] - a[0])) if (n > 4 && room(stony, x / n, z / n, 30) && room(large, x / n, z / n, 30)) stony.push([x / n, z / n]); return { large, stony };
}
function map_stones(g, at, sharp) { const { large, stony } = stones_shown(); for (const [x, z] of stony) map_stony(g, ...at(x, z), sharp); for (const [x, z] of large) map_stone(g, ...at(x, z), sharp); }
function map_things(g, at, sharp, text) { for (const t of W.things || []) { const [x, y] = at(t.at[0], t.at[1]); if (t.road) map_road(g, t.road.map(p => at(p[0], p[1])), t.round ? [x, y] : null, sharp, t.wide < 3.8); else if (t.line) map_path(g, t.line.map(p => at(p[0], p[1])), sharp); else if (t.kind === 'hut') map_hut(g, x, y, sharp); else if (t.kind === 'lean') map_lean(g, x, y, sharp); } }
addEventListener('keydown', e => { if (e.code === 'KeyM' && !typed(e) && !e.repeat && !e.ctrlKey && !e.metaKey && !e.altKey && ($('sheet').hidden || map_open())) map_show(!map_open() && !unfolding); });
addEventListener('keydown', e => { if (map_open() && !typed(e) && !e.ctrlKey && !e.metaKey && !e.altKey) { if (e.key === '+' || e.key === '=') map_zoom(1.25); if (e.key === '-') map_zoom(0.8); } });
addEventListener('wheel', e => { if (!map_open() || e.ctrlKey) return; const held = document.pointerLockElement; map_zoom(Math.exp(-clamp(e.deltaY * (e.deltaMode ? 30 : 1), -240, 240) * 0.0015), held ? undefined : e.clientX, held ? undefined : e.clientY); }, { passive: true });
// One finger moves it, two hold it at two places; a tap with one alone folds it up.
{ const on = new Map(), m = $('map'); let far = 0, two = false; const drop = e => { const had = on.delete(e.pointerId); if (had && !on.size) { if (e.type === 'pointerup' && TOUCH && !two && far < 8) map_show(false); two = false; } };
    m.addEventListener('pointerdown', e => { if (!on.size) { far = 0; two = false; } if (on.size > 1) return; on.set(e.pointerId, [e.clientX, e.clientY]); two = two || on.size > 1; m.setPointerCapture(e.pointerId); });
    m.addEventListener('pointermove', e => { const was = on.get(e.pointerId); if (!was || document.pointerLockElement) return; const now = [e.clientX, e.clientY]; if (on.size === 1) { far += Math.abs(now[0] - was[0]) + Math.abs(now[1] - was[1]); map_pan(now[0] - was[0], now[1] - was[1]); }
        else { const [, other] = [...on].find(([id]) => id !== e.pointerId), long2 = a => Math.max(20, Math.hypot(a[0] - other[0], a[1] - other[1])); map_pan((now[0] - was[0]) / 2, (now[1] - was[1]) / 2); map_zoom(long2(now) / long2(was), (now[0] + other[0]) / 2, (now[1] + other[1]) / 2); } on.set(e.pointerId, now); });
    for (const k of ['pointerup', 'pointercancel', 'lostpointercapture']) m.addEventListener(k, drop); }
$('chart').onclick = () => map_show(!map_open() && !unfolding);
</script>
`
}
