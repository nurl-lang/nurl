// world3d/fly_hold.nu — the page that flies through a made world: what is held in the hand, a compass.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `hand.nu`

// The hand for the page: how many vertices and corners; then for each vertex where it is (a 1/100,000 m, 16 bits each), how
// open to the sky it is, its normal, its colour and what it is; then the corners.
@ hand_bytes → ( Vec u ) {
    : Part p ( holding_hand 2.2 )
    : i n ( part_vertices p )
    : ~ ( Vec u ) out ( vec_new [u] )
    ( bytes_push_u32_le out # u32 n )
    ( bytes_push_u32_le out # u32 ( vec_len [u32] . p idx ) )
    : ~ i k 0
    ~ < k n {
        : V3 q ( at3 . p pos k )
        : V3 m ( at3 . p nrm k )
        ( __short out * 100000.0 . q x ) ( __short out * 100000.0 . q y ) ( __short out * 100000.0 . q z )
        ( __short out * 32767.0 # f ( vec_at [f32] . p uv + * 2 k 1 ) )
        ( __short out * 32767.0 . m x ) ( __short out * 32767.0 . m y ) ( __short out * 32767.0 . m z ) ( __short out 0.0 )
        : ~ i c 0
        ~ < c 3 { ( __share out ( float_sqrt # f ( vec_at [f32] . p col + * 4 k c ) ) ) = c + c 1 }
        ( __share out * 0.5 # f ( vec_at [f32] . p uv * 2 k ) )
        = k + k 1
    }
    ~ x . p idx { ( bytes_push_u16_le out # u16 # i x ) }
    ^ out
}

@ __short ( Vec u ) out f x → v { ( bytes_push_u16_le out # u16 & 65535 # i ( float_round x ) ) }

@ __share ( Vec u ) out f x → v { ( vec_push [u] out # u # i ( float_round * 255.0 ( f_clamp x 0.0 1.0 ) ) ) }

@ fly_holding → s {
    ^ `
<script type="x-shader" id="held_v">
// what is held, as it lies round the middle of the dial: metres, x right, y up, z towards who holds it
layout(location = 0) in vec4 a_at; layout(location = 1) in vec4 a_nrm; layout(location = 2) in vec4 a_col; layout(location = 3) in vec2 a_uv; layout(location = 4) in vec2 a_part; // open to the sky; what it turns with, and how it looks
uniform mat4 u_clip; uniform vec3 u_place, u_turns; uniform vec2 u_heading; uniform float u_whole, u_hand; out vec3 v_at; out vec3 v_n; out vec3 v_own; out vec4 v_c; out vec2 v_uv; out float v_open; flat out int v_kind;
vec3 turned(vec3 p, float a) { float s = sin(a); float c = cos(a); return vec3(p.x * c - p.z * s, p.y, p.x * s + p.z * c); }
void main() {
    vec3 p = a_at.xyz * u_whole; vec3 n = a_nrm.xyz; v_own = p; int part = int(a_part.x + 0.5); if (part > 0) { float a = part == 1 ? u_turns.x : u_turns.y; p = turned(p, a); n = turned(n, a); }
    if (part == 3) { p.y = 0.00375; p.xz += u_turns.z * vec2(0.0006, 0.0004); }
    vec3 w = vec3(p.x * u_heading.y - p.z * u_heading.x, p.y, p.x * u_heading.x + p.z * u_heading.y); v_n = vec3(n.x * u_heading.y - n.z * u_heading.x, n.y, n.x * u_heading.x + n.z * u_heading.y);
    v_at = u_place + w; v_c = a_col; v_uv = a_uv; v_open = a_at.w; v_kind = u_hand > 0.5 ? int(a_col.a * 2.0 + 0.5) : int(a_part.y + 0.5); if (u_hand > 0.5) { v_c = vec4(a_col.rgb * a_col.rgb, 1.0); } gl_Position = u_clip * vec4(v_at, 1.0);
}
</script>
<script type="x-shader" id="held_f">
in vec3 v_at; in vec3 v_n; in vec3 v_own; in vec4 v_c; in vec2 v_uv; in float v_open; flat in int v_kind; out vec4 o; uniform sampler2D u_face; uniform vec2 u_seat; uniform vec3 u_low;
float gleam(float nh, float r) { float a = r * r; float d = nh * nh * (a * a - 1.0) + 1.0; return a * a / (PI * d * d); }
void main() {
    vec3 n = normalize(v_n); vec3 to = normalize(-v_at); if (!gl_FrontFacing && v_kind > 3) { n = -n; } vec3 here = eye.xyz + v_at; float wood = textureLod(t_normal, to_uv(here.xz), 0.0).a;
    float lit = hill_shade(here.xz) * cloud_shade(here) * map_shade(here, vec3(0.0, 1.0, 0.0), wood_shade(here.xz, 1.3)); vec3 skin = v_c.rgb; float rough = 0.5; float shine = 0.028; float open = v_open; float alpha = 1.0; float soft = 0.0;
    if (v_kind == 0 || v_kind == 2) { // skin, and the nail
        float pores = texture(t_detail, v_own.xz * 14.0 + v_own.y * 9.0).b; float mottle = texture(t_detail, v_own.xz * 2.3 + v_own.y).g; skin *= v_kind == 0 ? 0.86 + 0.28 * pores : 1.0; skin = mix(skin, skin * vec3(1.10, 0.90, 0.86), smoothstep(0.3, 0.8, mottle) * 0.5);
        if (v_kind == 0) { vec2 e = vec2(0.0009, 0.0); n = normalize(n + 0.28 * vec3(pores - texture(t_detail, (v_own.xz + e.xy) * 14.0 + v_own.y * 9.0).b, 0.0, pores - texture(t_detail, (v_own.xz + e.yx) * 14.0 + v_own.y * 9.0).b)); } rough = v_kind == 2 ? 0.28 : 0.46; soft = 0.32;
        // (what lies on it takes its light: the dial most of it, the clear plate a little)
        vec3 q = v_own + u_low * max(0.002 - v_own.y, 0.0); float under_it = smoothstep(0.004, -0.001, v_own.y); lit *= 1.0 - under_it * 0.85 * smoothstep(0.029, 0.022, length(q.xz)); float plate = smoothstep(0.030, 0.027, abs(q.x)) * smoothstep(-0.083, -0.079, q.z) * smoothstep(0.040, 0.034, q.z); lit *= 1.0 - 0.22 * under_it * plate; open *= 1.0 - 0.55 * under_it * smoothstep(0.034, 0.018, length(v_own.xz));
    } else if (v_kind == 1) { skin *= 0.72 + 0.56 * texture(t_detail, v_own.xy * 31.0 + v_own.zx * 17.0).b; rough = 0.85; shine = 0.02; }
    else if (v_kind == 4) { vec4 t = texture(u_face, v_uv); skin = t.rgb / max(t.a, 1e-3); skin *= skin; alpha = t.a; rough = 0.55; shine = 0.02; }
    else if (v_kind == 5) { alpha = v_c.a; rough = 0.10; shine = 0.04; }
    else if (v_kind == 6) { alpha = v_c.a * lit; }
    vec3 h = normalize(sun.xyz + to); float nl = dot(n, sun.xyz); float nv = max(dot(n, to), 0.02); float glance = shine + (1.0 - shine) * pow(1.0 - nv, 5.0);
    vec3 sunny = sunlight.rgb * lit * 0.66 * (sat(nl) + soft * vec3(1.0, 0.35, 0.2) * sat((nl + 0.5) / 1.5) * (1.0 - sat(nl))); vec3 sky = dome(n) * mix(1.0, 0.6, wood) * open; sky = mix(sky, vec3(lum(sky)), 0.65); vec3 c = skin * 0.52 / PI * (sunny + sky);
    vec3 mirror = reflect(-to, n); vec3 seen_in = sky_at(normalize(vec3(mirror.x, abs(mirror.y) + 0.02, mirror.z)), 1.0 + 6.0 * rough) * mix(1.0, 0.25, wood) * open; vec3 gloss = mix(seen_in, vec3(lum(seen_in)), 0.5) * glance * (1.0 - 0.9 * rough) * 0.6 + sunlight.rgb * lit * sat(nl) * gleam(max(dot(n, h), 0.0), rough) * shine * 0.6;
    if (v_kind == 6) { o = vec4(0.0, 0.0, 0.0, alpha); return; } if (v_kind == 5) { float a = sat(alpha + glance); o = vec4(film(c * alpha + gloss, gl_FragCoord.xy / u_seat) * 1.0, a); return; }
    o = vec4(film(c + gloss, gl_FragCoord.xy / u_seat) * alpha, alpha);
}
</script>
<script type="x-shader" id="over_f">
in vec2 uv; out vec4 o; uniform sampler2D u_from; void main() { o = texture(u_from, uv); }
</script>
<script>
'use strict';
// ── what is held: a compass ──
// The plate points where one looks. The needle swims: it goes back to the north by itself, turns with the housing a little
// and comes to rest. The dial is turned by hand, and stays.
const palm = { out: false, up: 0, gear: null, wanted: false, dial: 0, needle: 0.7, spin: 0, was: null, look: 0, asks: 0, at: null, w: 0, h: 0, f: null, flat: null, tex: null, parts: [], steps: 0, lag: [0, 0] };
const DIAL = 0.0248, PLATE = [0.0285, 0.080, 0.038]; // the dial's radius; half the plate's width, and how far it goes before and behind the dial's middle
P.held = program('held_v', 'lit film held_f'); P.over = program('screen_v', 'over_f');
function take_out(on) { if (on && (!alive || bench)) return; palm.out = on; if (on) { palm.wanted = true; palm.asks = pitch > -0.34 ? 0.7 : 0; if (palm.was === null) palm.was = yaw; fetch_hand(); } $('needle').classList.toggle('on', on); }
async function fetch_hand() { if (palm.gear || palm.coming) return; palm.coming = true; try { const r = await fetch('/hand'); if (!r.ok) throw 0; gear_up(await r.arrayBuffer()); } catch (e) { palm.out = false; $('needle').classList.remove('on'); say('The compass could not be fetched'); } palm.coming = false; }
// what is printed on the plate and on the dial, sharp enough to be read: 18 and 20 dots a millimetre
function plate_face() {
    const k = fine ? 18 : 12, W0 = 57, H0 = 118, c = document.createElement('canvas'); c.width = W0 * k; c.height = H0 * k; const g = c.getContext('2d'); g.scale(k, k); const red = '#b3152a', line = (x0, y0, x1, y1, w) => { g.lineWidth = w; g.beginPath(); g.moveTo(x0, y0); g.lineTo(x1, y1); g.stroke(); }, text = (s, x, y, size, turn = 0) => { g.save(); g.translate(x, y); g.rotate(turn); g.font = '600 ' + size + 'px "Liberation Sans",Arial,sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(s, 0, 0); g.restore(); };
    const shape = () => { g.beginPath(); g.moveTo(1.5, 0); g.lineTo(W0 - 1.5, 0); g.quadraticCurveTo(W0, 0, W0, 1.5); g.lineTo(W0, H0 - 31); g.bezierCurveTo(W0, H0 - 12, W0 * 0.78, H0, W0 / 2, H0); g.bezierCurveTo(W0 * 0.22, H0, 0, H0 - 12, 0, H0 - 31); g.lineTo(0, 1.5); g.quadraticCurveTo(0, 0, 1.5, 0); g.closePath(); };
    shape(); g.fillStyle = 'rgba(226,234,226,0.16)'; g.fill(); g.save(); shape(); g.clip(); g.strokeStyle = 'rgba(245,250,246,0.55)'; g.lineWidth = 1.1; shape(); g.stroke(); g.restore(); g.strokeStyle = g.fillStyle = red;
    // centimetres down the left side, kilometres of 1:25 000 down the right, of 1:50 000 along the front
    for (let m = 1; m < 84; m++) { const l = m % 10 === 0 ? 3.4 : m % 5 === 0 ? 2.6 : 1.7; line(0, m, l, m, m % 10 === 0 ? 0.28 : 0.16); if (m % 10 === 0 && m < 76) text(String(m / 10) + (m === 10 ? ' cm' : ''), 5.4, m, 2.5, -Math.PI / 2); }
    for (let m = 1; m < 42; m++) { const l = m % 5 === 0 ? 3.4 : 1.9; line(W0, m * 2, W0 - l, m * 2, m % 5 === 0 ? 0.28 : 0.16); if (m % 5 === 0 && m < 40) text((m * 0.05).toFixed(2).replace(/0$/, '') + (m === 10 ? ' km' : ''), W0 - 5.4, m * 2, 2.4, Math.PI / 2); } text('1:25 000', W0 - 8.2, 20, 1.9, Math.PI / 2);
    for (let m = 1; m < 28; m++) { const l = m % 5 === 0 ? 3.2 : 1.7; line(m * 2, 0, m * 2, l, m % 5 === 0 ? 0.28 : 0.16); if (m % 10 === 0) text((m * 0.1).toFixed(0) + (m === 10 ? ' km' : ''), m * 2, 4.8, 2.4); } text('1:50 000', 11, 4.8, 1.9);
    // the arrow one walks after, the glass to read small things with, the hole for the cord
    g.beginPath(); g.moveTo(W0 / 2, 8); g.lineTo(W0 / 2 + 3.4, 13.6); g.lineTo(W0 / 2 - 3.4, 13.6); g.closePath(); g.fill(); line(W0 / 2, 13, W0 / 2, 16.6, 0.5);
    g.strokeStyle = 'rgba(250,255,252,0.75)'; g.lineWidth = 0.7; g.beginPath(); g.arc(W0 / 2, 33, 15.2, 0, 7); g.stroke(); g.strokeStyle = 'rgba(40,60,50,0.35)'; g.lineWidth = 0.3; g.beginPath(); g.arc(W0 / 2, 33, 15.7, 0.3, 2.9); g.stroke(); g.fillStyle = 'rgba(255,255,255,0.07)'; g.beginPath(); g.arc(W0 / 2, 33, 15.2, 0, 7); g.fill();
    g.fillStyle = red; text('NURL  K-25  MADE OF NUMBERS', W0 / 2, 51.6, 1.9); g.globalCompositeOperation = 'destination-out'; g.beginPath(); g.arc(W0 / 2, H0 - 5, 2.3, 0, 7); g.fill(); g.globalCompositeOperation = 'source-over'; g.strokeStyle = 'rgba(250,255,252,0.7)'; g.lineWidth = 0.5; g.beginPath(); g.arc(W0 / 2, H0 - 5, 2.6, 0, 7); g.stroke(); return c;
}
function dial_face() {
    const k = fine ? 20 : 13, R = 25, c = document.createElement('canvas'); c.width = c.height = 2 * R * k; const g = c.getContext('2d'); g.scale(k, k); g.translate(R, R); const red = '#b3152a', at = (a, r) => [Math.sin(a) * r, -Math.cos(a) * r], line = (a, r0, r1, w) => { const [x, y] = at(a, r0), [u, v] = at(a, r1); g.lineWidth = w; g.beginPath(); g.moveTo(x, y); g.lineTo(u, v); g.stroke(); }, text = (s, a, r, size, how = '600') => { g.save(); g.rotate(a); g.translate(0, -r); g.font = how + ' ' + size + 'px "Liberation Sans",Arial,sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(s, 0, 0); g.restore(); }, D = Math.PI / 180;
    g.fillStyle = '#b5b09c'; g.beginPath(); g.arc(0, 0, R, 0, 7); g.fill(); g.strokeStyle = g.fillStyle = '#111'; for (let d = 0; d < 360; d += 2) line(d * D, d % 10 === 0 ? 21.6 : 22.5, 24.4, d % 10 === 0 ? 0.28 : 0.15); for (let d = 0; d < 360; d += 20) if (d % 90) text(String(d), d * D, 20.0, 2.7); for (const [d, s] of [[0, 'N'], [90, 'E'], [180, 'S'], [270, 'W']]) text(s, d * D, 20.0, 3.4, '700');
    // the floor of the housing, which turns with the dial: lines to lay along those of a map, and the arrow the needle is brought into
    g.fillStyle = '#f4f3ee'; g.beginPath(); g.arc(0, 0, 17.9, 0, 7); g.fill(); g.strokeStyle = red; g.save(); g.beginPath(); g.arc(0, 0, 14.6, 0, 7); g.clip(); g.lineWidth = 0.2; for (const x of [-10.5, -6.3, 6.3, 10.5]) { g.beginPath(); g.moveTo(x, -15); g.lineTo(x, 15); g.stroke(); } g.beginPath(); g.moveTo(-15, 0); g.lineTo(15, 0); g.stroke(); g.restore();
    g.fillStyle = red; for (let d = -90; d <= 90; d += 2) line(d * D, d % 10 === 0 ? 15.0 : 15.6, 16.6, d % 10 === 0 ? 0.22 : 0.12); for (const d of [-80, -60, -40, -20, 20, 40, 60, 80]) text(String(Math.abs(d)), d * D, 13.8, 1.5); g.lineWidth = 0.75; g.beginPath(); g.moveTo(-1.9, 11); g.lineTo(-1.9, -10.8); g.lineTo(0, -14.2); g.lineTo(1.9, -10.8); g.lineTo(1.9, 11); g.stroke(); g.fillStyle = '#111'; text('NURL', Math.PI, 9.6, 2.6, '700'); return c;
}
function gear_up(bytes) {
    const n = new Uint32Array(bytes, 0, 2), hand = new Uint8Array(bytes, 8, n[0] * 20), idx = new Uint16Array(bytes, 8 + n[0] * 20, n[1]), face = (c, unit_) => picture(UNIT.u_from, gl.TEXTURE_2D, () => { gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, c); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false); gl.generateMipmap(gl.TEXTURE_2D); if (aniso) gl.texParameterf(gl.TEXTURE_2D, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 8); }, true, true);
    const hb = buffer(hand), ib = buffer(idx, gl.ELEMENT_ARRAY_BUFFER); palm.hand = { n: n[1], vao: array(() => { attr(0, hb, 4, gl.SHORT, true, 20, 0); attr(1, hb, 4, gl.SHORT, true, 20, 8); attr(2, hb, 4, gl.UNSIGNED_BYTE, true, 20, 16); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ib); }) };
    // the compass: corners as [x, y, z, open, normal, 0, colour, place in the picture, turns with, looks like]
    const v = [], parts = []; let from = 0; const part = (tex, back) => { const k = v.length / 16; parts.push({ tex, from, n: k - from, back }); from = k; }, corner = (p, n, c, uv, turns, kind) => v.push(...p, 1, ...n, 0, ...c, ...uv, turns, kind), quad = (a, b, c, d, m, col, turns, kind, uv = [[0, 0], [0, 0], [0, 0], [0, 0]]) => { for (const k of [0, 1, 2, 0, 2, 3]) corner([a, b, c, d][k], Array.isArray(m[0]) ? m[k] : m, col, uv[k], turns, kind); };
    const [hw, front, rear] = PLATE, up = [0, 1, 0], clear = [0.62, 0.68, 0.63, 0.30];
    quad([-hw, 0.0002, -front], [hw, 0.0002, -front], [hw, 0.0002, rear], [-hw, 0.0002, rear], up, clear, 0, 4, [[0, 0], [1, 0], [1, 1], [0, 1]]); part('plate');
    { const line = []; const bez = (a, b, c, d, t) => a * (1 - t) ** 3 + 3 * b * t * (1 - t) ** 2 + 3 * c * t * t * (1 - t) + d * t ** 3; line.push([-hw, -front], [hw, -front], [hw, rear - 0.031]); for (let k = 1; k <= 12; k++) { const t = k / 12; line.push([bez(1, 1, 0.56, 0, t) * hw, rear - bez(0.031, 0.012, 0, 0, t)]); } for (let k = 1; k <= 12; k++) { const t = k / 12; line.push([-bez(0, 0.56, 1, 1, t) * hw, rear - bez(0, 0, 0.012, 0.031, t)]); } for (let k = 0; k < line.length; k++) { const [x, z] = line[k], [u, w] = line[(k + 1) % line.length], m = unit([w - z, 0, x - u]), out = m[0] * (x + u) + m[2] * (z + w + front - rear) < 0 ? [-m[0], 0, -m[2]] : m; quad([x, 0, z], [u, 0, w], [u, 0.003, w], [x, 0.003, z], out, [0.80, 0.88, 0.82, 0.38], 0, 5); } part(null); }
    const ring = (r0, y0, r1, y1, col, turns, kind, tex, way, teeth = 0) => { const S = 96; for (let k = 0; k < S; k++) { const at = (j, r, y) => { const a = j / S * 6.2832, q = r + (teeth ? teeth * (j & 1 ? 1 : 0) : 0); return [Math.sin(a) * q, y, -Math.cos(a) * q]; }, uv = p => [0.5 + p[0] / 0.05, 0.5 + p[2] / 0.05], nr = j => { const a = j / S * 6.2832; return unit([Math.sin(a) * way[0], way[1], -Math.cos(a) * way[0]]); }, a = at(k, r0, y0), b = at(k + 1, r0, y0), c = at(k + 1, r1, y1), d = at(k, r1, y1); quad(a, b, c, d, [nr(k), nr(k + 1), nr(k + 1), nr(k)], col, turns, kind, tex ? [a, b, c, d].map(uv) : undefined); } };
    ring(DIAL, 0.003, DIAL, 0.0082, [0.50, 0.48, 0.42, 1], 1, 3, false, [1, 0.15], 0.0005); part(null); ring(0, 0.0036, 0.0179, 0.0036, clear, 1, 4, true, [0, 1]); part('dial'); ring(0.0179, 0.0036, 0.0184, 0.0080, [0.70, 0.69, 0.64, 1], 1, 3, false, [-1, 0.4]); part(null); ring(0.0183, 0.0080, DIAL + 0.0002, 0.0083, clear, 1, 4, true, [0.05, 1]); part('dial');
    // the needle, red to the north with a pale stripe, its shadow under it, and the pin it turns on
    const needle = (y, turns, kind, dark) => { const c = (r, g, b) => dark ? [0, 0, 0, 0.30] : [r, g, b, 1], side = (z0, z1, w0, w1, col, lift = 0) => { for (const s of [1, -1]) quad([0, y + 0.0004 + lift, z0], [0, y + 0.0004 + lift, z1], [w1 * s, y + lift, z1], [w0 * s, y + lift, z0], unit([0.35 * s, 1, 0]), col, turns, kind); }; side(0, -0.0125, 0.0015, 0.0013, c(0.55, 0.035, 0.05)); side(-0.0125, -0.0162, 0.0013, 0.0001, c(0.55, 0.035, 0.05)); if (!dark) side(-0.0045, -0.0118, 0.0006, 0.0005, c(0.80, 0.80, 0.74), 0.0001); side(0, 0.0125, 0.0015, 0.0013, c(0.025, 0.025, 0.028)); side(0.0125, 0.0162, 0.0013, 0.0001, c(0.025, 0.025, 0.028)); };
    needle(0.0038, 3, 6, true); part(null); needle(0.0058, 2, 3, false); ring(0, 0.0070, 0.0021, 0.0068, [0.34, 0.27, 0.13, 1], 2, 3, false, [0.3, 1]); ring(0.0021, 0.0068, 0.0023, 0.0050, [0.05, 0.05, 0.05, 1], 2, 3, false, [1, 0.3]); part(null);
    // the mark that the dial is read at, and the glass over all
    quad([-0.00028, 0.0085, -0.0250], [0.00028, 0.0085, -0.0250], [0.00028, 0.0085, -0.0212], [-0.00028, 0.0085, -0.0212], up, [0.60, 0.03, 0.05, 1], 0, 3); part(null); ring(0, 0.0086, 0.0184, 0.0083, [0.9, 0.95, 0.92, 0.02], 0, 5, false, [0.06, 1]); part(null);
    const cb = buffer(new Float32Array(v)); palm.gear = { parts, plate: face(plate_face()), dial: face(dial_face()), vao: array(() => { attr(0, cb, 4, gl.FLOAT, false, 64, 0); attr(1, cb, 4, gl.FLOAT, false, 64, 16); attr(2, cb, 4, gl.FLOAT, false, 64, 32); attr(3, cb, 2, gl.FLOAT, false, 64, 48); attr(4, cb, 2, gl.FLOAT, false, 64, 56); }) };
}
// The needle is a small magnet in a liquid: pulled to the north, held back by the liquid, which turns with the housing.
function swing(dt) {
    if (palm.was === null) palm.was = yaw; const turn = clamp((yaw - palm.was) / Math.max(dt, 1e-3), -12, 12); palm.was = yaw; if (me.steps !== palm.steps) { palm.steps = me.steps; if (walking) palm.spin += (Math.random() - 0.5) * (me.sneaks ? 0.15 : 0.35 + 0.35 * Math.hypot(me.v[0], me.v[2])); }
    const n = Math.max(1, Math.ceil(dt * 240)), h = dt / n; for (let k = 0; k < n; k++) { palm.spin += (-26 * Math.sin(palm.needle) - 3.6 * (palm.spin - 0.55 * turn)) * h; palm.needle += palm.spin * h; } palm.needle = Math.atan2(Math.sin(palm.needle), Math.cos(palm.needle));
}
function hold(dt) {
    const shown = palm.out && palm.gear && !me.swim && !me.fell && !me.heave ? 1 : 0; palm.up += (shown - palm.up) * (1 - Math.exp(-dt * (shown ? 7 : 11))); if (palm.up < 0.003 && !shown) { palm.up = 0; if (palm.f && !palm.out) put_by(); } if (palm.out || palm.up > 0) swing(dt); else palm.was = null;
    // (whoever takes it out looks down at it)
    if (palm.asks > 0 && palm.gear) { palm.asks -= dt; pitch += (-0.44 - pitch) * (1 - Math.exp(-dt * 6)); } palm.look = step(-0.05, -0.42, pitch);
}
function put_by() { for (const r of palm.f.bufs) gl.deleteRenderbuffer(r); gl.deleteFramebuffer(palm.f.many); gl.deleteFramebuffer(palm.flat); gl.deleteTexture(palm.tex); palm.f = null; }
function seat() {
    if (palm.f && palm.w === wide && palm.h === tall) return; if (palm.f) put_by(); palm.w = wide; palm.h = tall; const many = gl.createFramebuffer(), bufs = [gl.RGBA8, gl.DEPTH_COMPONENT24].map(f => { const r = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, r); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, SAMPLES, f, wide, tall); return r; });
    gl.bindFramebuffer(gl.FRAMEBUFFER, many); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, bufs[0]); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, bufs[1]); palm.tex = picture(UNIT.u_from, gl.TEXTURE_2D, () => gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, wide, tall), false, false); palm.flat = target(palm.tex); palm.f = { many, bufs };
}
// It lies level in the hand, and is drawn by itself over the picture: as near as one holds it up to read, its middle low in
// the picture, and the steeper one looks down the more from above.
function draw_held() {
    if (!palm.up || !palm.gear) return; seat(); const steep = clamp(0.28 - pitch, 0.74, 1.45), f = [Math.sin(yaw), -Math.cos(yaw)], dir = [f[0] * Math.cos(steep), -Math.sin(steep), f[1] * Math.cos(steep)], far = 0.38, from = dir.map(c => c * far), small = Math.min(wide, tall * 1.25), across_ = small * (0.32 + 0.15 * palm.look), S = across_ / (2 * DIAL / far) * 2 / tall;
    const bob = walking && me.on ? me.gait : 0, cx = 0.5 * bob * Math.sin(me.stride * 3.1416) + clamp(-drawn_turn() * 0.012, -0.05, 0.05), low = across_ * 1.05 / tall, cy = (-0.98 + (0.80 + 0.10 * step(0.9, 1.3, steep)) * palm.look) + bob * 1.2 * Math.cos(me.stride * 6.2832) - (1 - palm.up) * (1.2 + 2 * low), pr = new Float32Array(16); pr[0] = S * tall / wide; pr[5] = S; pr[8] = -cx; pr[9] = -cy; const near = 0.06, away = 3; pr[10] = (away + near) / (near - away); pr[11] = -1; pr[14] = 2 * away * near / (near - away);
    const b = basis(dir), view = mul(pr, looking(b, [0, 0, 0])); palm.at = [(cx * 0.5 + 0.5) * innerWidth, (0.5 - cy * 0.5) * innerHeight, across_ / 2 * innerHeight / tall];
    gl.bindFramebuffer(gl.FRAMEBUFFER, palm.f.many); gl.viewport(0, 0, wide, tall); gl.clearColor(0, 0, 0, 0); gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.depthFunc(gl.LEQUAL); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); const u = P.held.u; gl.useProgram(P.held.p); gl.uniformMatrix4fv(u.u_clip, false, view); gl.uniform3f(u.u_place, ...from); gl.uniform2f(u.u_heading, Math.sin(yaw), Math.cos(yaw)); gl.uniform2f(u.u_seat, wide, tall);
    // (where the light falls from, as the hand sees it, for what lies on it to shade it)
    const s = [sun[0] * Math.cos(yaw) + sun[2] * Math.sin(yaw), Math.max(sun[1], 0.25), -sun[0] * Math.sin(yaw) + sun[2] * Math.cos(yaw)]; gl.uniform3f(u.u_low, s[0] / s[1], 1, s[2] / s[1]); gl.uniform3f(u.u_turns, -palm.dial, palm.needle - yaw, clamp(1 / s[1], 1, 3));
    gl.activeTexture(gl.TEXTURE0 + UNIT.u_bright); gl.bindTexture(gl.TEXTURE_2D, bright.t); gl.activeTexture(gl.TEXTURE0 + UNIT.u_from); gl.uniform1i(u.u_face, UNIT.u_from); gl.bindTexture(gl.TEXTURE_2D, palm.gear.plate);
    gl.uniform1f(u.u_whole, 32767 / 100000); gl.bindVertexArray(palm.hand.vao); gl.vertexAttrib2f(4, 0, 0); gl.vertexAttrib2f(3, 0, 0); gl.uniform1f(u.u_hand, 1); gl.drawElements(gl.TRIANGLES, palm.hand.n, gl.UNSIGNED_SHORT, 0); drew(palm.hand.n / 3);
    gl.uniform1f(u.u_hand, 0); gl.uniform1f(u.u_whole, 1); gl.bindVertexArray(palm.gear.vao); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); for (const p of palm.gear.parts) { if (p.tex) gl.bindTexture(gl.TEXTURE_2D, palm.gear[p.tex]); gl.drawArrays(gl.TRIANGLES, p.from, p.n); drew(p.n / 3); }
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, palm.f.many); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, palm.flat); gl.blitFramebuffer(0, 0, wide, tall, 0, 0, wide, tall, gl.COLOR_BUFFER_BIT, gl.NEAREST); gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.disable(gl.DEPTH_TEST); gl.bindTexture(gl.TEXTURE_2D, palm.tex); full(P.over); gl.disable(gl.BLEND); gl.bindTexture(gl.TEXTURE_2D, null);
}
let turn_was = null; const drawn_turn = () => { const t = turn_was === null ? 0 : clamp((yaw - turn_was) * 60, -6, 6); turn_was = yaw; palm.lag[0] += (t - palm.lag[0]) * 0.15; return palm.lag[0]; };
// The dial, turned by so many degrees: by the wheel, or round and round with a finger on it.
function turn_dial(deg) { const round_ = 2 * Math.PI; palm.dial = ((palm.dial + deg * Math.PI / 180) % round_ + round_) % round_; }
const held_dial = a => { palm.dial = a; }, on_dial = (x, y) => palm.out && palm.up > 0.9 && palm.at && Math.hypot(x - palm.at[0], (y - palm.at[1]) * 1.3) < palm.at[2] * 1.15;
addEventListener('wheel', e => { if (palm.out && !map_open() && document.pointerLockElement === canvas) turn_dial(Math.sign(e.deltaY) * (e.shiftKey ? 10 : 2)); }, { passive: true });
addEventListener('keydown', e => { if (e.code === 'KeyK' && !typed(e) && !e.repeat && !e.ctrlKey && !e.metaKey && !e.altKey && $('sheet').hidden && !map_open()) take_out(!palm.out); });
$('needle').onclick = () => take_out(!palm.out);
{ let finger = null, was = 0; const angle = e => Math.atan2(e.clientX - palm.at[0], -(e.clientY - palm.at[1]) * 1.3); canvas.addEventListener('pointerdown', e => { if (!TOUCH || finger !== null || !on_dial(e.clientX, e.clientY)) return; finger = e.pointerId; was = angle(e); canvas.setPointerCapture(e.pointerId); e.stopImmediatePropagation(); }, true);
    canvas.addEventListener('pointermove', e => { if (e.pointerId !== finger) return; const a = angle(e), d = Math.atan2(Math.sin(a - was), Math.cos(a - was)); was = a; turn_dial(-d * 180 / Math.PI); e.stopImmediatePropagation(); }, true); for (const k of ['pointerup', 'pointercancel', 'lostpointercapture']) canvas.addEventListener(k, e => { if (e.pointerId === finger) finger = null; }, true); }
</script>
`
}
