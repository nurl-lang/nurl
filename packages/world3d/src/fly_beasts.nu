// world3d/fly_beasts.nu — the page that flies through a made world: who lives there.
//
// Hares, birds in the trees and on the ground, ducks on the water, a large one circling high up,
// flies and horseflies. They hear steps as far as those carry and see who comes near, and are off.

@ fly_beasts → s {
    ^ `
<script type="x-shader" id="beast_v">
layout(location = 0) in vec3 a_at; layout(location = 1) in vec3 a_nrm; layout(location = 2) in vec4 a_col; // in metres, ahead is +x, its right +z; colour and which part
layout(location = 3) in vec4 a_inst; layout(location = 4) in vec4 a_way; layout(location = 5) in vec4 a_move; // place, size; heading, pitch, roll, wings folded; wing's or legs' swing, how far out, lightness, there
out vec3 v_at; out vec3 v_n; out vec3 v_c; out float v_blur; out vec3 v_own;
mat2 turn2(float a) { float c = cos(a); float s = sin(a); return mat2(c, s, -s, c); }
void main() {
    vec3 p = a_at; vec3 n = a_nrm; int part = int(a_col.a + 0.5); float side = sign(p.z + 1e-6); v_blur = 0.0; v_own = a_at;
    if (part == 1 || part == 2) { // wings: the arm from the shoulder, the hand from the wrist, which comes a little after
        float a = a_move.x * side; if (part == 2) { vec2 w = vec2(0.05, 0.34 * side); float b = (a_move.x * 0.75 - a_move.y * 0.35) * side; mat2 m = turn2(b); p.yz = m * (p.yz - w) + w; n.yz = m * n.yz; } mat2 m = turn2(a); p.yz = m * p.yz; n.yz = m * n.yz; p *= 1.0 - a_way.w; }
    if (part == 3) { p *= a_way.w; } // the wings laid to the body
    if (part == 4 || part == 5) { vec2 hip = part == 4 ? vec2(0.52, 0.34) : vec2(-0.48, 0.42); float a = (part == 4 ? sin(a_move.x) * 0.95 : sin(a_move.x + 2.2) * 1.15) * a_move.y; mat2 m = turn2(a); p.xy = m * (p.xy - hip) + hip; n.xy = m * n.xy; }
    if (part == 6) { vec2 root = vec2(0.62, 0.80); mat2 m = turn2(1.05 * a_move.y); p.xy = m * (p.xy - root) + root; } // ears go back at a run
    if (part == 7) { v_blur = 1.0; }
    p.yz = turn2(a_way.z) * p.yz; n.yz = turn2(a_way.z) * n.yz; p.xy = turn2(a_way.y) * p.xy; n.xy = turn2(a_way.y) * n.xy; float s = sin(a_way.x); float c = cos(a_way.x); vec3 ahead = vec3(s, 0.0, -c); vec3 right = vec3(c, 0.0, s);
    v_n = ahead * n.x + vec3(0.0, n.y, 0.0) + right * n.z; v_at = a_inst.xyz + (ahead * p.x + vec3(0.0, p.y, 0.0) + right * p.z) * a_inst.w; v_c = a_col.rgb * a_col.rgb * a_move.z * 0.44; gl_Position = view_to_clip * vec4(v_at, 1.0);
}
</script>
<script type="x-shader" id="beast_f">
in vec3 v_at; in vec3 v_n; in vec3 v_c; in float v_blur; in vec3 v_own; out vec4 o;
void main() {
    if (v_blur > 0.0 && grain(gl_FragCoord.xy) > 0.32) { discard; } vec3 n = normalize(v_n); vec3 dir = normalize(v_at - eye.xyz); if (dot(n, dir) > 0.0) { n = -n; } float shade = hill_shade(v_at.xz) * cloud_shade(v_at) * map_shade(v_at, n, wood_shade(v_at.xz, max(v_at.y - grid(t_height, v_at.xz), 0.0)));
    float wood = textureLod(t_normal, to_uv(v_at.xz), 0.0).a; // (coat and feathers: tufts along the body, darker between them, and a finer grain)
    vec2 at = vec2(v_own.x * 1.0, atan(v_own.z, v_own.y) * 0.16); float tufts = texture(t_detail, at * vec2(1.3, 2.3)).b * 0.6 + texture(t_detail, at * vec2(3.9, 9.0) + 0.3).b * 0.4; vec3 own = v_c * (0.42 + 1.25 * tufts) * mix(0.72, 1.0, smoothstep(-0.6, 0.5, n.y)); vec3 c = own / PI * (sunlight.rgb * shade * (sat(dot(n, sun.xyz)) * 0.85 + 0.08) + dome(n) * mix(1.0, 0.6, wood) * under_leaves(wood)); o = vec4(in_air(c, v_at), 1.0);
}
</script>
<script>
'use strict';
// ── who lives here ──
P.beast = program('beast_v', 'lit beast_f');
// Bodies: balls drawn out, and flat pieces; all of it a few hundred triangles.
function body() {
    const v = [], add = (p, n, c, part) => v.push(...p, ...n, ...c, part), tri = (a, b, d, c, part) => { const n = unit(cross(sub(b, a), sub(d, a))); for (const p of [a, b, d]) add(p, n, c, part); };
    return { v, tri, quad: (a, b, d, e, c, part) => { tri(a, b, d, c, part); tri(a, d, e, c, part); },
        ball: (at, r, c, part, under = c, turn = 0, n = 9) => { const s = Math.sin(turn), k = Math.cos(turn), at_ = (i, j) => { const a = j / n * 6.2832, b = i / 6 * 3.1416, d = [Math.cos(b), Math.sin(b) * Math.cos(a), Math.sin(b) * Math.sin(a)], q = [d[0] * r[0], d[1] * r[1], d[2] * r[2]], m = unit([d[0] / r[0], d[1] / r[1], d[2] / r[2]]), t = w => [w[0] * k - w[1] * s, w[0] * s + w[1] * k, w[2]]; return [add3(at, t(q)), t(m), d[1] < -0.25 ? under : c]; }; for (let i = 0; i < 6; i++) for (let j = 0; j < n; j++) for (const [x, y] of [[i, j], [i + 1, j], [i + 1, j + 1], [i, j], [i + 1, j + 1], [i, j + 1]]) { const [p, m, col] = at_(x, y); add(p, m, col, part); } } };
}
const add3 = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
// A bird of length 1: back, belly, head and beak in their colours, wings so wide, its tail so broad.
function bird_body(back, belly, head, beak, wing, broad, fan, neck = 0) {
    const b = body(); b.ball([0, 0, 0], [0.30, 0.135, 0.125], back, 0, belly, 0.10); b.ball([0.30 + neck, 0.10 + neck * 1.2, 0], [0.105, 0.092, 0.085], head, 0, neck ? head : belly); if (neck) b.ball([0.27 + neck * 0.5, 0.05 + neck * 0.6, 0], [0.10 + neck * 0.7, 0.055, 0.055], head, 0, head, 0.9);
    b.tri([0.39 + neck, 0.115 + neck * 1.2, 0.03], [0.39 + neck, 0.115 + neck * 1.2, -0.03], [0.50 + neck, 0.085 + neck * 1.2, 0], beak, 0); b.tri([0.39 + neck, 0.07 + neck * 1.2, 0.03], [0.39 + neck, 0.07 + neck * 1.2, -0.03], [0.50 + neck, 0.085 + neck * 1.2, 0], beak, 0);
    b.quad([-0.22, 0.02, 0.05], [-0.22, 0.02, -0.05], [-0.58, 0.0, -fan], [-0.58, 0.0, fan], back, 0);
    const dark = wing.map(c => c * 0.72); for (const s of [1, -1]) { b.quad([0.16, 0.05, 0.08 * s], [0.20, 0.05, 0.34 * s], [-0.08, 0.05, 0.34 * s], [-0.14, 0.03, 0.08 * s], wing, 1); b.quad([0.20, 0.05, 0.34 * s], [0.10, 0.05, (0.34 + broad * 0.45) * s], [-0.10, 0.04, (0.34 + broad * 0.40) * s], [-0.08, 0.05, 0.34 * s], wing, 2); b.tri([0.10, 0.05, (0.34 + broad * 0.45) * s], [-0.10, 0.04, (0.34 + broad) * s], [-0.10, 0.04, (0.34 + broad * 0.40) * s], dark, 2); b.ball([-0.06, 0.035, 0.115 * s], [0.27, 0.085, 0.030], wing, 3, dark, 0.12, 6); }
    return b.v;
}
function hare_body(coat, belly) {
    const b = body(), dark = coat.map(c => c * 0.75); b.ball([0.02, 0.46, 0], [0.50, 0.215, 0.165], coat, 0, belly, 0.10); b.ball([-0.34, 0.46, 0], [0.27, 0.25, 0.185], coat, 0, belly); b.ball([0.60, 0.66, 0], [0.165, 0.125, 0.105], coat, 0, belly, -0.25); b.ball([0.46, 0.54, 0], [0.20, 0.13, 0.11], coat, 0, belly, 0.75); b.ball([-0.60, 0.50, 0], [0.085, 0.085, 0.06], [0.82, 0.80, 0.76], 0);
    for (const s of [1, -1]) { b.ball([0.56, 0.95, 0.055 * s], [0.045, 0.20, 0.026], coat, 6, coat, 0.16, 6); b.ball([0.52, 1.13, 0.057 * s], [0.026, 0.035, 0.022], [0.12, 0.10, 0.09], 6, [0.12, 0.10, 0.09], 0, 5); b.ball([0.66, 0.70, 0.092 * s], [0.022, 0.024, 0.014], [0.06, 0.05, 0.04], 0, [0.06, 0.05, 0.04], 0, 5); b.ball([0.50, 0.19, 0.085 * s], [0.050, 0.20, 0.042], coat, 4, dark, 0, 6); b.ball([0.55, 0.02, 0.085 * s], [0.085, 0.030, 0.042], dark, 4, dark, 0, 6); b.ball([-0.40, 0.28, 0.120 * s], [0.155, 0.185, 0.070], coat, 5, coat, 0.3, 7); b.ball([-0.34, 0.035, 0.125 * s], [0.20, 0.036, 0.048], dark, 5, dark, 0, 6); }
    return b.v;
}
function fly_body(coat, wing, long_) { const b = body(); b.ball([0, 0, 0], [0.5, 0.20 / long_, 0.22 / long_], coat, 0, coat, 0, 6); b.ball([0.5, 0.02, 0], [0.16, 0.17, 0.20], [0.30, 0.13, 0.08], 0, [0.30, 0.13, 0.08], 0, 6); for (const s of [1, -1]) b.quad([0.16, 0.16, 0.08 * s], [-0.20, 0.46, 0.75 * s], [-0.62, 0.34, 0.62 * s], [-0.22, 0.14, 0.06 * s], wing, 7); return b.v; }
const TIT = 0, THRUSH = 1, GROUSE = 2, DUCK = 3, EAGLE = 4, HARE = 5, FLY = 6, GADFLY = 7, SIZES = [0.145, 0.26, 0.56, 0.58, 0.88, 0.50, 0.0085, 0.019]; let herds = null;
function beasts_made() {
    const white = W.autumn > 0.75, hare = white ? [0.86, 0.85, 0.83] : [0.41, 0.325, 0.24], all = [bird_body([0.42, 0.46, 0.34], [0.72, 0.64, 0.42], [0.14, 0.15, 0.18], [0.12, 0.12, 0.12], [0.36, 0.41, 0.46], 0.34, 0.055), bird_body([0.46, 0.38, 0.32], [0.70, 0.62, 0.50], [0.47, 0.49, 0.52], [0.68, 0.52, 0.20], [0.38, 0.30, 0.25], 0.42, 0.075), bird_body([0.13, 0.14, 0.17], [0.20, 0.19, 0.19], [0.12, 0.13, 0.17], [0.20, 0.19, 0.18], [0.20, 0.17, 0.15], 0.40, 0.17), bird_body([0.43, 0.40, 0.37], [0.56, 0.54, 0.51], [0.07, 0.24, 0.17], [0.70, 0.62, 0.20], [0.46, 0.42, 0.40], 0.50, 0.06, 0.07), bird_body([0.34, 0.27, 0.20], [0.30, 0.24, 0.18], [0.66, 0.60, 0.50], [0.76, 0.64, 0.25], [0.30, 0.24, 0.18], 0.95, 0.16), hare_body(hare, white ? [0.88, 0.87, 0.85] : [0.60, 0.55, 0.48]), fly_body([0.16, 0.17, 0.18], [0.60, 0.62, 0.64], 1), fly_body([0.36, 0.31, 0.25], [0.56, 0.52, 0.46], 1.15)];
    herds = all.map(v => { const mesh = buffer(new Float32Array(v)), where = buffer(12 * 4 * 48, gl.ARRAY_BUFFER, gl.DYNAMIC_DRAW); return { n: v.length / 10, where, list: new Float32Array(12 * 48), many: 0, vao: array(() => { attr(0, mesh, 3, gl.FLOAT, false, 40, 0); attr(1, mesh, 3, gl.FLOAT, false, 40, 12); attr(2, mesh, 4, gl.FLOAT, false, 40, 24); attr(3, where, 4, gl.FLOAT, false, 48, 0, 1); attr(4, where, 4, gl.FLOAT, false, 48, 16, 1); attr(5, where, 4, gl.FLOAT, false, 48, 32, 1); }) }; });
}
// Each: what it is, where, where to, what it does (0 rests, 1 is off, 2 circles), and for how long.
let beasts = [], scouting = 0, buzz = [];
const out_of_sight = (x, z) => { const u = x - eye[0], v = z - eye[2], d = Math.hypot(u, v) || 1; return d > 52 || (u * Math.sin(yaw) - v * Math.cos(yaw)) / d < 0.25; };
// The trees within so far of a place, each: where, and how high.
const trees_by = (x, z, R) => { const side = SIZE / W.squares, last = W.squares - 1, at = a => Math.floor((a + HALF) / side), o = []; for (let j = Math.max(0, at(z - R)); j <= Math.min(last, at(z + R)); j++) for (let i = Math.max(0, at(x - R)); i <= Math.min(last, at(x + R)); i++) { const T = trees_of(j * W.squares + i); for (let q = 0; q < T.length; q += 9) if (Math.abs(T[q] - x) < R && Math.abs(T[q + 2] - z) < R) o.push([T[q], T[q + 1], T[q + 2], T[q + 7]]); } return o; };
// (two of three settle where one is going: some fifty metres on, and a little to the side)
function settle_in() {
    const of = k => beasts.filter(b => b.kind === k).length, goes = walking ? me.v : moved, ahead_ = Math.random() < 0.67, to = Math.hypot(goes[0], goes[2]) > 0.3 ? Math.atan2(goes[2], goes[0]) : yaw - 1.5708, a = ahead_ ? to + (Math.random() - 0.5) * 0.55 : Math.random() * 6.2832, r = ahead_ ? 42 + 34 * Math.random() : 24 + 62 * Math.random(), x = eye[0] + Math.cos(a) * r, z = eye[2] + Math.sin(a) * r; if (Math.abs(x) > HALF - 60 || Math.abs(z) > HALF - 60) return; const y = land_at(x, z), water = reads(Q, x, z), wood = wood_at(x, z), hidden_ = out_of_sight(x, z), base = { x, y, z, v: [0, 0, 0], head: Math.random() * 6.28, t: 0, state: 0, seed: Math.random() * 100, size: 0.9 + 0.2 * Math.random(), swing: 0 };
    if (water - y > 0.6) { if (of(DUCK) < 5 && hidden_) { const n = 1 + Math.floor(Math.random() * 3); for (let k = 0; k < n; k++) { const u = x + 2.5 * (Math.random() - 0.5), v = z + 2.5 * (Math.random() - 0.5); if (reads(Q, u, v) - land_at(u, v) > 0.4) beasts.push({ ...base, kind: DUCK, x: u, z: v, y: reads(Q, u, v), seed: Math.random() * 100 }); } } return; }
    if (water > y - 0.1 || !hidden_ || near_people(x, z) < 4) return;
    if (Math.random() < 0.34 && of(HARE) < 3 && wood < 0.75 && level(x, z)[1] > 0.93) { beasts.push({ ...base, kind: HARE }); return; }
    if (Math.random() < 0.18 && of(GROUSE) < 3 && wood > 0.25 && level(x, z)[1] > 0.88) { beasts.push({ ...base, kind: GROUSE, y: y + 0.13 }); return; }
    if (of(TIT) + of(THRUSH) < 18 && wood > 0.15) { const tree = trees_by(x, z, 9).find(t => t[3] > 5); if (!tree) return; const kind = Math.random() < 0.6 ? TIT : THRUSH, n = 1 + Math.floor(Math.random() * (kind === TIT ? 5 : 3)); for (let k = 0; k < n; k++) { const t = Math.random() * 6.28, h = tree[3], up = 0.28 + 0.45 * Math.random(), w = h * 0.10 * (1.1 - up) + 0.25; beasts.push({ ...base, kind, x: tree[0] + Math.cos(t) * w, z: tree[2] + Math.sin(t) * w, y: tree[1] + Math.min(h * up, 9), seed: Math.random() * 100, head: t }); } }
}
function be_off(b, loud) {
    if (b.state === 1) return; b.state = 1; b.t = 0; const a = Math.atan2(b.x - eye[0], -(b.z - eye[2])) + (Math.random() - 0.5) * 1.3, d = long(b.x - eye[0], b.y - eye[1], b.z - eye[2]), p = beside_ear(b.x, b.z), l = from_afar(d, 9); b.head = a;
    if (b.kind === HARE) { b.zig = 0.5; for (let k = 0; k < 7; k++) { puff('lowpass', 340, 150, 0.8, 0.20 * l / (1 + 0.35 * k), 0.004, 0.06, p, 0.02 + k * 0.17); } puff('bandpass', 2600, 1700, 0.8, 0.05 * l, 0.02, 0.5, p); return; }
    b.climb = b.kind === GROUSE ? 1.6 + Math.random() : b.kind === DUCK ? 1.9 : 1.2 + 2.2 * Math.random(); const beat = [26, 15, 11, 10, 3][b.kind], much = [0.10, 0.16, 0.62, 0.26, 0][b.kind] * l; for (let k = 0; k < (b.kind === GROUSE ? 22 : 12); k++) puff('bandpass', b.kind === GROUSE ? 620 : 1500 + 500 * Math.random(), b.kind === GROUSE ? 260 : 800, 0.9, much * Math.exp(-k * 0.11), 0.006, 0.9 / beat * 0.55, p, k / beat * 0.8);
    if (b.kind === THRUSH) for (let k = 0; k < 4; k++) tone('triangle', 2500, 1900, 0.05 * l, 0.006, 0.045, p, 0.1 + 0.11 * k); if (b.kind === TIT && loud) for (let k = 0; k < 3; k++) tone('sine', 6100, 5200, 0.022 * l, 0.006, 0.05, p, 0.05 + 0.12 * k); if (b.kind === DUCK) for (let k = 0; k < 4; k++) tone('sawtooth', 420, 300, 0.035 * l, 0.02, 0.11, p, 0.15 + 0.21 * k);
}
function live(dt) {
    if (!W || !herds || dt <= 0) return; const heard = walking ? me.heard : 0, low = eye[1] - surface_at(eye[0], eye[2]) < 90; me.heard = 0; scouting -= dt; if (scouting < 0) { scouting = 0.35; if (low && Math.abs(eye[0]) < HALF && Math.abs(eye[2]) < HALF && sun[1] > -0.02) settle_in(); if (!beasts.some(b => b.kind === EAGLE) && sun[1] > 0.05) { const a = Math.random() * 6.28; beasts.push({ kind: EAGLE, x: eye[0] + Math.cos(a) * 260, z: eye[2] + Math.sin(a) * 260, y: surface_at(eye[0], eye[2]) + 90 + 60 * Math.random(), v: [0, 0, 0], head: a, t: 0, state: 2, seed: Math.random() * 100, size: 2.2, swing: 0 }); } }
    for (const b of beasts) { b.t += dt; const dx = b.x - eye[0], dz = b.z - eye[2], d = long(dx, b.y - eye[1], dz);
        if (b.state === 2) { b.head += dt * 0.10; const u = Math.sin(b.head), v = -Math.cos(b.head); b.x += u * 11 * dt; b.z += v * 11 * dt; b.y += 0.5 * Math.sin(b.t * 0.11) * dt; b.roll = -0.30; b.swing = 0.10 + (b.t % 9 < 1.6 ? 0.45 * Math.sin(b.t * 13) : 0.02 * Math.sin(b.t)); if (d > 1400) b.gone = true; continue; }
        if (d > 150 || b.state === 0 && d > 88 && out_of_sight(b.x, b.z)) { b.gone = true; continue; }
        if (b.state === 0) { // it rests, listens, and looks about; who comes close is seen
            const sees = walking ? me.sneaks ? [4, 5, 5, 16, 0, 5][b.kind] : [7, 9, 9, 26, 0, 11][b.kind] : [10, 12, 14, 40, 0, 18][b.kind]; if (d < heard * [0.9, 1, 0.8, 1.7, 0, 1.15][b.kind] || d < sees) { be_off(b, true); for (const o of beasts) if (o !== b && o.state === 0 && o.kind === b.kind && long(o.x - b.x, o.y - b.y, o.z - b.z) < 9) { o.state = 0; setTimeout(() => be_off(o, false), 60 + 420 * Math.random()); } }
            if (b.kind === DUCK) { b.head += 0.25 * Math.sin(b.t * 0.31 + b.seed) * dt; const u = b.x + Math.sin(b.head) * 0.35 * dt, v = b.z - Math.cos(b.head) * 0.35 * dt; if (reads(Q, u, v) - land_at(u, v) > 0.35) { b.x = u; b.z = v; } else b.head += 2 * dt; b.y = reads(Q, b.x, b.z) + 0.03 + 0.012 * Math.sin(b.t * 1.7 + b.seed); } else if (b.kind !== HARE && Math.sin(b.t * 0.9 + b.seed) > 0.985) b.head += 1.6 * dt * (b.seed % 2 - 1); continue; }
        if (b.kind === HARE) { // in leaps, now to one side and now to the other, round trunks and not into water
            const fast = Math.min(11.5, 3 + 12 * b.t); b.zig -= dt; if (b.zig < 0) { b.zig = 0.35 + 0.8 * Math.random(); b.turns = (Math.random() - 0.5) * 2.6; const away = Math.atan2(dx, -dz), off = Math.atan2(Math.sin(away - b.head), Math.cos(away - b.head)); if (Math.abs(off) > 1.1) b.turns = Math.sign(off) * 2; for (const [tx, , tz] of trees_by(b.x + Math.sin(b.head) * 3, b.z - Math.cos(b.head) * 3, 2.6)) { const on = (tx - b.x) * Math.sin(b.head) - (tz - b.z) * Math.cos(b.head), aside = (tx - b.x) * Math.cos(b.head) + (tz - b.z) * Math.sin(b.head); if (on > 0 && Math.abs(aside) < 0.6) { b.turns = aside > 0 ? -2.6 : 2.6; b.zig = 0.3; } } }
            b.head += (b.turns || 0) * dt; const u = b.x + Math.sin(b.head) * fast * dt, v = b.z - Math.cos(b.head) * fast * dt; if (reads(Q, u, v) > land_at(u, v) + 0.05 || Math.abs(u) > HALF - 20 || Math.abs(v) > HALF - 20) b.head += 2.4; else { b.x = u; b.z = v; } b.swing = b.t * (9 + fast); const hop = Math.max(0, Math.sin(b.swing + 0.6)); b.y = land_at(b.x, b.z) + 0.24 * hop * Math.min(1, fast / 8); b.pitch = 0.22 * Math.cos(b.swing + 0.6); const n = level(b.x, b.z); b.pitch += Math.atan2(-(n[0] * Math.sin(b.head) - n[2] * Math.cos(b.head)), n[1]); if (b.t > 7 && d > 60 || b.t > 14) { if (d > 85 || out_of_sight(b.x, b.z)) b.gone = true; else if (b.t > 16) { b.state = 0; b.t = 0; b.pitch = 0; b.y = land_at(b.x, b.z); } } continue; }
        // a bird: up and away, and between the trunks where it is among them
        const top = [10, 11.5, 15, 15][b.kind], fast = top * Math.min(1, 0.25 + b.t * 1.3), ground = surface_at(b.x, b.z), up = b.climb * (b.y - ground < (b.kind === GROUSE ? 5 : 24) ? 1 : 0.05) * (b.kind === DUCK ? Math.min(1, b.t) : 1); if (b.t % 0.25 < dt && b.y - ground < 16) { b.turns = 0; for (const [tx, ty, tz, high] of trees_by(b.x + Math.sin(b.head) * 5, b.z - Math.cos(b.head) * 5, 4.5)) { const on = (tx - b.x) * Math.sin(b.head) - (tz - b.z) * Math.cos(b.head), aside = (tx - b.x) * Math.cos(b.head) + (tz - b.z) * Math.sin(b.head); if (on > 0 && Math.abs(aside) < 0.9 && b.y < ty + high) { b.turns = aside > 0 ? -2.2 : 2.2; break; } } }
        b.head += (b.turns || 0) * dt; b.roll = (b.roll || 0) + ((b.turns || 0) * 0.28 - (b.roll || 0)) * Math.min(1, 6 * dt); b.x += Math.sin(b.head) * fast * dt; b.z -= Math.cos(b.head) * fast * dt; b.y = Math.max(ground + 0.4, b.y + up * 2.2 * dt); b.pitch = clamp(up * 0.16, -0.2, 0.5); const rate = [13, 9.5, 8.5, 7.5][b.kind] * 6.2832, glides = b.kind === TIT ? b.t % 0.75 > 0.5 : b.kind === GROUSE ? b.t > 2.4 && b.t % 2 > 0.8 : false; b.swing = glides ? 0.06 : 0.85 * Math.sin(b.t * rate) + 0.15; b.glides = glides; if (b.t > 4 && (d > 95 || out_of_sight(b.x, b.z)) || b.t > 14) b.gone = true;
    }
    beasts = beasts.filter(b => !b.gone); swarm(dt);
}
// Flies come to who stands or walks in the warm half of the day, most by water and mires, and lose who runs. Horseflies are
// fewer, larger, and go round one's head.
let gathered = 0, hum = null; function swarm(dt) {
    const x = eye[0], z = eye[2], here = walking && under <= 0 && sun[1] > 0.12 && Math.abs(x) < HALF && Math.abs(z) < HALF, wet = here ? soil_at(x, z)[1] : 0, like = here ? clamp(0.22 + 0.9 * step(0.45, 0.9, wet) + 0.2 * me.effort, 0, 1) * (W.autumn > 0.5 ? 0.25 : 1) : 0, pace_now = Math.hypot(me.v[0], me.v[2]); gathered = clamp(gathered + dt * (like > 0 && pace_now < 2.6 ? 0.035 * like : -0.16 - 0.1 * (pace_now > 2.6)), 0, like);
    const want = [Math.round(9 * gathered), gathered > 0.25 ? 1 + Math.round(1.6 * gathered) : 0]; for (const kind of [0, 1]) { const own = buzz.filter(f => f.kind === kind); while (own.length < want[kind]) { const a = Math.random() * 6.28, f = { kind, at: [x + 4 * Math.cos(a), eye[1] + Math.random() - 0.6, z + 4 * Math.sin(a)], to: null, v: [0, 0, 0], t: 0, seed: Math.random() * 50 }; own.push(f); buzz.push(f); } while (own.length > want[kind]) { const f = own.pop(); f.leaves = true; } }
    for (const f of buzz) { f.t -= dt; if (!f.to || f.t < 0) { f.t = (f.kind ? 0.16 : 0.22) + 0.5 * Math.random(); const r = f.leaves ? 9 : f.kind ? 0.45 + 0.9 * Math.random() : 0.7 + 1.9 * Math.random(), a = f.kind ? (f.turn = (f.turn || f.seed) + 1.1 + 0.9 * Math.random()) : Math.random() * 6.28; f.to = [Math.cos(a) * r, f.leaves ? 2 : (Math.random() - 0.55) * (f.kind ? 0.5 : 1.3), Math.sin(a) * r]; } const top = f.kind ? 5.5 : 3.2, w = [0, 1, 2].map(i => (eye[i] + f.to[i] - f.at[i]) * (f.kind ? 7 : 4.5)), l = Math.hypot(...w) || 1, k = Math.min(1, top / l); for (let i = 0; i < 3; i++) { f.v[i] += (w[i] * k - f.v[i]) * Math.min(1, dt * 9); f.at[i] += f.v[i] * dt; } f.at[1] = Math.max(f.at[1], land_at(f.at[0], f.at[2]) + 0.1); }
    buzz = buzz.filter(f => !(f.leaves && Math.hypot(f.at[0] - x, f.at[2] - z) > 5) && Math.hypot(f.at[0] - x, f.at[2] - z) < 14); hums();
}
function hums() {
    const a = ear.a; if (!a || a.state !== 'running') return; if (!hum || hum.a !== a) hum = { a, of: [0, 1].map(k => { const o = a.createOscillator(), b = a.createBiquadFilter(), g = a.createGain(), p = a.createStereoPanner ? a.createStereoPanner() : a.createGain(); o.type = 'sawtooth'; o.frequency.value = k ? 128 : 205; b.type = 'bandpass'; b.frequency.value = k ? 420 : 760; b.Q.value = 0.8; g.gain.value = 0; o.connect(b); b.connect(g); g.connect(p); p.connect(ear.out); o.start(); return { o, g, p }; }) };
    for (const k of [0, 1]) { let near = null, d = 1e9; for (const f of buzz) if (f.kind === k) { const e = long(f.at[0] - eye[0], f.at[1] - eye[1], f.at[2] - eye[2]); if (e < d) { d = e; near = f; } } const h = hum.of[k], t = a.currentTime; h.g.gain.setTargetAtTime(near ? (k ? 0.055 : 0.016) * from_afar(d, 0.42) : 0, t, 0.05); if (near) { h.o.frequency.setTargetAtTime((k ? 128 : 205) * (1 + 0.05 * Math.sin(near.seed + time * 7) + 0.012 * Math.hypot(...near.v)), t, 0.04); if (h.p.pan) h.p.pan.setTargetAtTime(beside_ear(near.at[0], near.at[2]), t, 0.05); } }
}
function draw_beasts() {
    if (!herds) beasts_made(); for (const h of herds) h.many = 0; const put_in = (kind, x, y, z, size, head, pitch, roll, folded, swing, out_, light) => { const h = herds[kind]; if (h.many >= 48) return; h.list.set([x, y, z, size, head, pitch, roll, folded, swing, out_, light, 1], 12 * h.many++); };
    for (const b of beasts) { const s = SIZES[b.kind] * b.size, r = s + 1; if (!seen(b.x - r, b.y - r, b.z - r, b.x + r, b.y + r, b.z + r)) continue; if (b.kind === HARE) { const sits = b.state === 0; put_in(HARE, b.x, b.y - (sits ? 0.045 : 0.01), b.z, s, b.head, sits ? 0.30 + 0.03 * Math.sin(b.t * 0.7 + b.seed) : b.pitch || 0, 0, 0, sits ? 0.9 : b.swing, sits ? 0.16 : 1, 1); } else put_in(b.kind, b.x, b.y, b.z, s, b.head, b.state ? b.pitch || 0 : b.kind === DUCK ? 0.05 : 0.38, b.roll || 0, b.state === 0 || b.kind === TIT && b.glides ? 1 : 0, b.swing, b.glides ? 0 : Math.cos(b.t * 50), 1); }
    for (const f of buzz) { const head = Math.atan2(f.v[0], -f.v[2]); put_in(f.kind ? GADFLY : FLY, f.at[0], f.at[1], f.at[2], SIZES[f.kind ? GADFLY : FLY], head, 0, 0, 0, 0, 0, 1); }
    gl.useProgram(P.beast.p); for (const h of herds) if (h.many) { gl.bindBuffer(gl.ARRAY_BUFFER, h.where); gl.bufferSubData(gl.ARRAY_BUFFER, 0, h.list, 0, 12 * h.many); gl.bindVertexArray(h.vao); gl.drawArraysInstanced(gl.TRIANGLES, 0, h.n, h.many); drew(h.n / 3 * h.many); }
}
</script>
`
}
