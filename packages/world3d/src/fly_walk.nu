// world3d/fly_walk.nu — the page that flies through a made world: going there on foot.
//
// Somebody of 1.70 m who walks, runs, jumps, falls, wades, swims and dives. Feet have so much
// grip and no more: what is too steep for it is not forbidden, one slides down. Who falls far lies
// until the ground has taken the speed, and gets up again.

@ fly_walker → s {
    ^ `
<script>
'use strict';
// ── on foot ──
// p: the feet; v: m/s; on: stands on something; slip: the feet have lost their hold; fell: one lies; hurt: how long it
// will take to get up, and down: how much of that is left, s; asked: how long a jump asked for is still wanted, s;
// off: how long ago the feet left the ground, s; lie, roll: how far the head is down, and on its side
const TALL = 1.70, EYES = 1.60, WIDE = 0.28, FALL = 9.81, WALK = 1.6, RUN = 5.4, SNEAK = 0.8, GRIP = 0.95, SLIDE = 0.6, STEP = 0.45, JUMP = 3.45, LEGS = 5.5, DEEP = 1.25;
const me = { p: [0, 0, 0], v: [0, 0, 0], on: false, slip: false, swim: false, leap: false, dip: 0, low: 0, ease: 0, stride: 0, down: 0, fell: false, hurt: 0, asked: 0, off: 1, lie: 0, roll: 0, slid: 0, rest: 0, gait: 0, low_down: 0, bent: 0, heave: null, press: 0, by: null, sneaks: false, effort: 0, breath: 0, steps: 0, far: 0, heard: 0, near: null };

// What stands within a few metres: trunks as [x, z, radius, top], stones and logs to step on.
function around(x, z) {
    const had = me.near; if (had && Math.hypot(x - had.x, z - had.z) < 1.5) return had;
    const R = 5, side = SIZE / W.squares, k = side / 65535, at16 = new Uint16Array(tree_at.buffer, tree_at.byteOffset, W.trees * 4), trunks = [], rocks = [], logs = [];
    for (let j = Math.floor((z + HALF - R) / side); j <= (z + HALF + R) / side; j++) for (let i = Math.floor((x + HALF - R) / side); i <= (x + HALF + R) / side; i++) { if (i < 0 || j < 0 || i >= W.squares || j >= W.squares) continue; const s = j * W.squares + i, x0 = i * side - HALF, z0 = j * side - HALF;
        for (let t = tree_from[s]; t < tree_from[s + 1]; t++) { const a = x0 + at16[4 * t] * k, b = z0 + at16[4 * t + 1] * k; if (Math.abs(a - x) > R || Math.abs(b - z) > R) continue; const high = W.forms[tree_at[8 * t + 4]].high * tree_at[8 * t + 5] / 100; if (high > 2.5) trunks.push([a, b, clamp(high * 0.0075, 0.02, 0.5), land_at(a, b) + high]); } }
    for (let j = Math.floor((z - R) / STONE); j <= (z + R) / STONE; j++) for (let i = Math.floor((x - R) / STONE); i <= (x + R) / STONE; i++) for (const s of stones_of(i, j)) if (Math.hypot(s[0] - x, s[2] - z) < R + s[3]) rocks.push(s);
    trunks.push(...standing(x, z, R)); logs.push(...lying(x, z, R));
    return me.near = { x, z, trunks, rocks, logs, boards: boards.filter(b => Math.abs(b[0] - x) < 6 && Math.abs(b[2] - z) < 6) };
}
// Walls and floors of what people built, in the frame of each: x0, z0, x1, z1, how high.
const WALLS = [[[-2.35, -2.75, -2.05, 2.75], [2.05, -2.75, 2.35, 2.75], [-2.35, -2.75, 2.35, -2.45], [-2.35, 2.45, -0.47, 2.75], [0.47, 2.45, 2.35, 2.75], [1.22, 0.52, 1.88, 1.28], [-1.95, 0.15, -1.10, 1.55], [2.35, -2.2, 2.85, -0.5], [-2.05, 3.75, -1.85, 3.95], [1.85, 3.75, 2.05, 3.95]], [[-2.02, -1.45, -1.78, 1.25], [1.78, -1.45, 2.02, 1.25], [-2.1, -1.45, 2.1, -1.2]], [], [], [[-0.86, -1.34, -0.74, 1.15], [0.74, -1.34, 0.86, 1.15], [-0.86, -1.34, 0.86, -1.22]], [[-2.6, -1.45, 2.6, 1.45]]], FLOORS = [[[-2.1, -2.6, 2.1, 3.95, 0.16], [-2, -2.45, 2, -0.75, 0.56], [-0.75, 4, 0.75, 4.5, 0.05]], [[-1.9, -1.2, 1.9, 1.3, 0.31], [-2, 2.5, -1.45, 4.4, 0.34], [1.45, 2.5, 2, 4.4, 0.34]], [[-0.75, -2.2, 0.75, 2.3, 0.5]], [], [[-0.74, -1.24, 0.74, 1.2, 0.02]], []];
const house_by = (x, z) => houses.find(h => Math.abs(h.x - x) < 6 && Math.abs(h.z - z) < 6), into = (h, x, z) => { const s = Math.sin(h.turn), c = Math.cos(h.turn), a = x - h.x, b = z - h.z; return [a * c - b * s, a * s + b * c]; };
// How steep the ground may be for somebody who goes slowly, on hands and feet where need be: soil has roots and stems to
// hold on to, rock has edges up to some fifty degrees.
// (what a map draws as a cliff nobody gets up without a rope, though the land is laid out in squares too wide to have it as
// steep as it is: there, and only there, is the ground of a map's land all rock)
const holds = (x, z) => { const rock = rock_at(x, z); return 2.6 - 1.35 * step(0.35, 0.65, rock) - (W.seed >= FIRST_MAP ? 0.65 * step(0.96, 0.99, rock) : 0); };
// A trunk over a place: how high its back is there, and its underside. One with half a metre under it is gone under.
const BREAST = 1.05, CRAWL = 0.5, across = ([lx, ly, lz, u, v, far, rise, r0, r1, flat, bends], x, z) => { const dx = x - lx, dz = z - lz, on_it = dx * u + dz * v; if (on_it < 0 || on_it > far) return null; const k = 4 * on_it / far, i = Math.min(3, Math.floor(k)), bent = bends ? bends[i] + (bends[i + 1] - bends[i]) * (k - i) : 0, r = r0 + (r1 - r0) * on_it / far, off = (dz * u - dx * v - bent) / (r + 0.06), axis = ly + rise * on_it; return Math.abs(off) >= 1 ? null : [axis + r * flat * Math.sqrt(1 - off * off), axis - r]; };
// How high feet get at a place before one knocks against a trunk that one is under.
const headroom = (x, z) => { let most = Infinity; for (const l of around(x, z).logs) { const t = across(l, x, z); if (t && t[1] > me.p[1] + CRAWL) most = Math.min(most, Math.max(me.p[1], t[1] - BREAST - 0.01)); } return most; };
// How high the tent's cloth is over a place in it, as built_tent has it.
const cloth = (u, v) => { const t = (v + 1.28) / 2.5; if (t < 0 || t > 1) return 9; const sag = Math.sin(9.42 * t), high = (1 - 0.05 * sag) * (0.52 + 0.58 * step(-0.10, 0.72, t)), wide = (1 - 0.03 * sag) * (0.60 + 0.26 * step(-0.10, 0.60, t)), q = u / wide; return Math.abs(q) >= 1 ? 9 : high * Math.pow(1 - q * q, 0.36); };
// …and how much lower than upright one has to go there, and a little before and behind.
const bent_by = (x, z) => { let low = 0; for (const s of [-0.3, 0, 0.3, 0.6]) { const a = x + s * Math.sin(yaw), b = z - s * Math.cos(yaw); for (const l of around(x, z).logs) { const t = across(l, a, b); if (t && t[1] > me.p[1] + CRAWL) low = Math.max(low, me.p[1] + EYES + 0.15 - t[1]); } } const h = house_by(x, z); if (h && h.kind === 4) { const [u, v] = into(h, x, z); low = Math.max(low, EYES + 0.13 - cloth(u, v)); } return Math.min(low, 1.38); };
// How high one stands at a place, and whether on a stone or a log rather than on the ground.
function footing(x, z) {
    let y = land_at(x, z), on = false; const a = around(x, z);
    for (const [sx, sy, sz, s, turn, , which] of a.rocks) { const c = Math.cos(turn), n = Math.sin(turn), dx = (x - sx) / s, dz = (z - sz) / s, top = sy + s * stone_top(which, c * dx + n * dz, c * dz - n * dx); if (top > y) { y = top; on = true; } }
    for (const l of a.logs) { const t = across(l, x, z); if (t && t[1] <= me.p[1] + CRAWL && t[0] > y) { y = t[0]; on = true; } }
    const h = house_by(x, z); if (h) { const [u, v] = into(h, x, z); for (const [a, b, c, d, t] of FLOORS[h.kind]) if (u > a && u < c && v > b && v < d && h.y + t > y) { y = h.y + t; on = true; } }
    for (const [bx, by, bz, turn] of a.boards) { const s = Math.sin(turn), c = Math.cos(turn), u = (x - bx) * c - (z - bz) * s, v = (x - bx) * s + (z - bz) * c; if (Math.abs(u) < 0.3 && Math.abs(v) < 1.55 && by + 0.17 > y) { y = by + 0.17; on = true; } }
    return [y, on];
}
// which way the ground looks, over about a step
const steep_at = (x, z) => { const n = level(x, z)[1]; return Math.sqrt(1 - n * n) / n; };
function level(x, z) { const e = 0.5; return unit([land_at(x - e, z) - land_at(x + e, z), 2 * e, land_at(x, z - e) - land_at(x, z + e)]); }
// What the feet stand on: where the land bends away in front of them, still what is under the heel.
function foothold(p, v) { const here = level(p[0], p[2]), fast = Math.hypot(v[0], v[2]); if (me.slip || fast < 0.1) return here; const heel = level(p[0] - v[0] / fast * 0.6, p[2] - v[2] / fast * 0.6); return heel[1] > here[1] ? heel : here; }
// The eye keeps off the rock beside it, too, not only off the ground under it: nobody looks through a cliff.
function off_the_rock(least) { for (let k = 0; k < 2; k++) { const n = level(eye[0], eye[2]), gap = (eye[1] - land_at(eye[0], eye[2])) * n[1]; if (gap >= least) return; for (let i = 0; i < 3; i++) eye[i] += n[i] * (least - gap); } }
// which way a river runs there, m/s
function current(x, z) { const e = 4, a = [(reads(Q, x - e, z) - reads(Q, x + e, z)) / (2 * e), (reads(Q, x, z - e) - reads(Q, x, z + e)) / (2 * e)], l = Math.hypot(...a); if (l < 0.002) return [0, 0]; const fast = Math.min(2.2, 9 * Math.sqrt(l)) / l; return [a[0] * fast, a[1] * fast]; }

// Peat gives way under the feet: how fast one gets on there, as a share.
function soggy(x, z, ground, water) { return ground > water + 0.6 ? 1 : (me.near && me.near.boards.length && footing(x, z)[1]) ? 1 : 1 - 0.38 * step(0.72, 0.9, soil_at(x, z)[1]); }
// From flying to one's feet: one falls from where one is.
function set_mode(on) {
    if (on === walking) return; walking = on; me.near = null;
    if (on) { eye[0] = clamp(eye[0], 30 - HALF, HALF - 30); eye[2] = clamp(eye[2], 30 - HALF, HALF - 30); me.p = [eye[0], Math.max(eye[1] - EYES, land_at(eye[0], eye[2])), eye[2]]; me.v = [0, 0, 0]; me.on = me.slip = me.swim = me.leap = me.fell = false; me.heave = null; me.bent = 0; me.dip = me.low = me.ease = me.down = me.hurt = me.asked = me.lie = me.roll = 0; me.off = 1; }
    else { eye[1] = Math.max(eye[1], surface_at(eye[0], eye[2]) + 1.7); moved = [0, 0, 0]; stick.go = [0, 0, 0]; }
    document.body.classList.toggle('walks', on); shown_mode(); $('up').setAttribute('aria-label', on ? 'jump' : 'up'); $('down').setAttribute('aria-label', on ? 'dive' : 'down'); under = 0;
}
// Who begins on foot wakes in a tent; where there is no place for one, they stand in front of the hut, or on dry ground near by.
function at_home() {
    if (wake_up()) return;
    const h = houses.find(h => h.kind === 0) || houses.find(h => h.kind === 1); let x = eye[0], z = eye[2]; if (h) { x = h.x + 7 * Math.sin(h.turn) + 2 * Math.cos(h.turn); z = h.z + 7 * Math.cos(h.turn) - 2 * Math.sin(h.turn); yaw = Math.atan2(h.x - x, -(h.z - z)) + 0.35; }
    else for (let k = 0; k < 4000; k++) { const a = k * 2.39996, r = 4 * Math.sqrt(k), u = eye[0] + Math.cos(a) * r, v = eye[2] + Math.sin(a) * r; if (Math.abs(u) < HALF - 50 && Math.abs(v) < HALF - 50 && land_at(u, v) > reads(Q, u, v) + 0.5 && level(u, v)[1] > 0.95 && room(u, v, 3) > 1.5) { x = u; z = v; break; } }
    pitch = 0; eye = [x, land_at(x, z) + EYES, z]; set_mode(true); me.p = [x, footing(x, z)[0], z]; me.on = true;
}
function shown_mode() { $('m_fly').setAttribute('aria-pressed', !walking); $('m_run').setAttribute('aria-pressed', walking); $('k_fly').hidden = walking; $('k_run').hidden = !walking; $('t_fly').hidden = walking; $('t_run').hidden = !walking; if (!$('sheet').hidden && alive) $('note').textContent = (TOUCH ? 'Tap to ' : 'Click to ') + (walking ? 'run' : 'fly'); }

// What the hands ask for: forward and sideways, 1 at most; up; fast.
function wish() {
    let on = (keys.KeyW || keys.ArrowUp ? 1 : 0) - (keys.KeyS || keys.ArrowDown ? 1 : 0), side = (keys.KeyD || keys.ArrowRight ? 1 : 0) - (keys.KeyA || keys.ArrowLeft ? 1 : 0); on -= stick.y; side += stick.x; const l = Math.hypot(on, side); if (l > 1) { on /= l; side /= l; }
    const up = (held_up || keys.Space || keys.PageUp || keys.KeyE || keys.Numpad0 ? 1 : 0) - (keys.KeyC || keys.KeyQ || keys.PageDown || keys.ControlRight ? 1 : 0) + stick.rise;
    return { on, side, up: clamp(up, -1, 1), fast: !!(keys.ShiftLeft || keys.ShiftRight || stick.fast) };
}
// (the right button, while it is held)
let up_was = false, held_up = false;
function walk(dt) {
    pads(dt); stick.go = [0, 0, 0]; const w = wish(); if (w.up > 0.5 && !up_was) me.leap = true; up_was = w.up > 0.5; if (me.leap) me.asked = 0.15; me.leap = false; if (map_open()) w.on = w.side = w.up = me.asked = 0; me.sneaks = w.up < -0.5 && !me.swim && me.on && !me.slip;
    const was = me.p[1] + me.ease, n = Math.max(1, Math.ceil(dt * 120)); for (let i = 0; i < n; i++) pace(dt / n, w);
    // (the eye comes after the feet: over stones and out of the water there is no jolt)
    if (Math.abs(was - me.p[1] - me.ease) > 0.02 && me.on) me.ease = clamp(was - me.p[1], -0.7, 0.7); me.ease *= Math.exp(-dt * 9); me.dip += me.low * dt; me.low += (-90 * me.dip - 14 * me.low) * dt; me.down = Math.max(0, me.down - dt);
    // (stride counts steps: 1.6 a second at a walk and 2.3 at a run, over two metres each; the head is lowest as a foot
    // comes down, and goes a little to the side of it)
    const pace_now = me.on && !me.slip ? Math.hypot(me.v[0], me.v[2]) : 0, trod = Math.floor(me.stride); me.stride += dt * (pace_now > 0.15 ? (me.sneaks ? 0.95 : 1.26) + 0.2 * pace_now : 0); me.gait += ((pace_now > 0.15 ? me.sneaks ? 0.011 : 0.014 + 0.0042 * pace_now : 0) - me.gait) * (1 - Math.exp(-dt * 6)); const bob = -me.gait * Math.cos(me.stride * 6.2832), sway = 0.8 * me.gait * Math.sin(me.stride * 3.1416);
    if (Math.floor(me.stride) !== trod) trod_on(pace_now); breathe(dt, pace_now); me.low_down += ((me.sneaks ? 1 : 0) - me.low_down) * (1 - Math.exp(-dt * 7)); const bend = me.swim ? 0 : Math.max(bent_by(me.p[0], me.p[2]), me.heave ? 0.55 : me.on && !me.fell && !footing(me.p[0], me.p[2])[1] ? 0.75 * step(0.95, 1.45, steep_at(me.p[0], me.p[2])) : 0); me.bent += (bend - me.bent) * (1 - Math.exp(-dt * (bend > me.bent ? 11 : 4)));
    // (who falls sees the ground come near and lies on a side; up again it goes slowly)
    const lie = me.fell ? 1 : 0.8 * step(0, 0.9, me.down); me.lie += (lie - me.lie) * (1 - Math.exp(-dt * (lie > me.lie ? 7 : 3.5))); if (me.fell) me.slid += Math.hypot(...me.v) * dt; me.roll = me.lie * (0.3 + 0.14 * Math.sin(me.slid * 1.1));
    eye = [me.p[0] + sway * Math.cos(yaw), me.p[1] + EYES + me.ease + bob - Math.max(0.52 * me.low_down, me.bent) * (1 - me.lie) - Math.max(clamp(me.dip, -0.2, 1.1), 1.1 * me.lie), me.p[2] + sway * Math.sin(yaw)]; if (!me.swim) { eye[1] = Math.max(eye[1], land_at(eye[0], eye[2]) + 0.25); off_the_rock(0.32); }
    waking(dt); const water = reads(Q, eye[0], eye[2]), ground = land_at(eye[0], eye[2]); under = water > ground + 0.1 && water > eye[1] ? water - eye[1] : 0;
}
// The ground takes what of the speed goes into it. Legs take so much of a landing; what is more, and all of it where one
// slides, rubs off along the ground, too, and after some four metres' fall one lies.
function struck(m) {
    const v = me.v, hit = -dot(v, m); if (hit <= 0) return; if (hit > 2.2 && !me.slip) { step_sound(underfoot(), Math.min(1.6, hit / 4), 0); me.heard = Math.max(me.heard, hit * 4); } if (hit > 6.5) grunt(clamp((hit - 5) / 9, 0.25, 1)); for (let i = 0; i < 3; i++) v[i] += m[i] * hit; if (hit > 1) me.low += Math.min(7, hit * 0.55);
    const rubs = SLIDE * (me.slip ? hit : Math.max(0, hit - LEGS)), fast = Math.hypot(...v), left = fast > rubs ? 1 - rubs / fast : 0; for (let i = 0; i < 3; i++) v[i] *= left; if (hit > 9) tumble(0.6 + (hit - 9) * 0.25);
}
// A foot comes down: it is heard by oneself, and by what lives there as far as so many metres.
function trod_on(pace_now) { const what = underfoot(), loud = me.sneaks ? 0.10 : clamp(0.20 + 0.17 * pace_now, 0.3, 1.1); me.steps++; step_sound(what, loud, me.steps & 1 ? 1 : -1); me.heard = Math.max(me.heard, (me.sneaks ? 2.5 : 6 + 4.2 * pace_now) * (what === 'path' || what === 'moss' ? 0.8 : what === 'water' || what === 'deep' ? 1.5 : 1)); }
// One gets out of breath by running and up a slope, and has it back after half a minute.
function breathe(dt, pace_now) { me.far += pace_now * dt; const work = clamp((pace_now - 2.2) / 3.2, 0, 1) + clamp(me.v[1] / 1.2, 0, 0.6) + (me.swim ? 0.5 : 0); me.effort = clamp(me.effort + dt * (work > me.effort ? 0.045 * work : -0.032), 0, 1); const was = Math.floor(2 * me.breath); me.breath += dt * (0.22 + 0.42 * me.effort); if (Math.floor(2 * me.breath) !== was && under <= 0) breath_sound(Math.floor(2 * me.breath) & 1, me.effort); }
function tumble(hurt) { me.fell = me.slip = true; me.hurt = Math.min(3, Math.max(me.hurt, hurt)); }
// Up, as somebody fit does it and a tenth more: 0.61 m from standing, 0.7 m and some four metres on from a run.
function leap(wet) { const v = me.v; v[1] = Math.max(0, v[1]) + (JUMP + 0.05 * Math.hypot(v[0], v[2])) * (1 - 0.5 * wet); me.on = false; me.asked = 0; me.off = 1; }
function pace(h, w) {
    me.asked = Math.max(0, me.asked - h);
    const p = me.p, v = me.v, f = [Math.sin(yaw), -Math.cos(yaw)], r = [Math.cos(yaw), Math.sin(yaw)], go = [f[0] * w.on + r[0] * w.side, f[1] * w.on + r[1] * w.side], water = reads(Q, p[0], p[2]), ground = land_at(p[0], p[2]), deep = water - ground, sunk = clamp(water - p[1], 0, Math.max(deep, 0)); // (sunk: how far the legs are in it; on boards one is dry)
    if (!me.swim && deep > DEEP && p[1] < water - DEEP) { me.swim = true; me.on = me.slip = me.fell = false; me.hurt = 0; }
    if (me.swim && deep < DEEP - 0.1) { me.swim = false; me.ease += p[1] - Math.max(p[1], ground); p[1] = Math.max(p[1], ground); v[1] = Math.min(v[1], 0); }
    if (me.swim) { me.heave = null; swim(h, w, go, water, ground); return; }
    if (me.heave) { heaved(h); return; }
    const [n, , slope] = me.on ? (() => { const on = footing(p[0], p[2])[1], n = on ? [0, 1, 0] : foothold(p, v); return [n, 0, Math.sqrt(1 - n[1] * n[1]) / n[1]]; })() : [[0, 1, 0], 0, 0];
    if (me.on) {
        // (a wall of rock is not stepped onto to slide down again: one goes along its foot)
        const wants = Math.hypot(...go); if (wants > 0.1 && !me.slip && !me.fell && Math.hypot(...v) < 2.4) { const a = p[0] + go[0] / wants * 0.45, b = p[2] + go[1] / wants * 0.45, m = level(a, b), flat_ = Math.hypot(m[0], m[2]); if (flat_ / m[1] > 0.97 * holds(a, b) && !footing(a, b)[1]) { const into = (m[0] * go[0] + m[2] * go[1]) / flat_; if (into < 0) { go[0] -= into * m[0] / flat_; go[1] -= into * m[2] / flat_; } } }
        const rise = -(n[0] * go[0] + n[2] * go[1]) / n[1], wade = 1 - 0.74 * clamp(sunk / DEEP, 0, 1), fast = Math.hypot(...v), slow = fast < 2.4 && !me.fell, grip = slow ? Math.max(GRIP, holds(p[0], p[2])) : GRIP, goes = me.fell ? 0 : me.sneaks ? SNEAK : w.fast && !me.slip ? RUN : WALK,
            // (up where it is steep one goes on hands and feet: slowly, but one goes)
            top = Math.max(goes * Math.exp(rise > 0 ? -1.6 * rise : 0.6 * rise), rise > 0 ? 0.46 * Math.sqrt(goes) / Math.sqrt(1 + rise * rise) : 0) * (1 - 0.5 * clamp(me.bent / 1.25, 0, 1) * (rise > 0.9 ? 0 : 1)) * wade * soggy(p[0], p[2], ground, water) * (me.down > 0 ? 0.15 : 1), drift = sunk > 0.3 ? current(p[0], p[2]).map(c => c * clamp(sunk / DEEP, 0, 1) * 0.5) : [0, 0];
        // gravity along the slope, and what the feet do against it as far as they hold
        const t = [go[0] * top + drift[0], rise * top, go[1] * top + drift[1]], g = [FALL * n[1] * n[0], FALL * (n[1] * n[1] - 1), FALL * n[1] * n[2]], a = [0, 1, 2].map(i => (t[i] - v[i]) * 10 - g[i]), held = FALL * n[1] * grip, pull = Math.hypot(...g);
        // (and who goes slowly pushes off no harder than the ground bears)
        if (slow && !me.slip && pull < 0.96 * held) { const d = a.map((c, i) => c + g[i]), most = Math.hypot(...d), least = 0.98 * held - pull; if (most > least) for (let i = 0; i < 3; i++) a[i] = d[i] * least / most - g[i]; } const need = Math.hypot(...a);
        // (who slides slowly finds something to hold on to; who slides fast falls over, and bushes and stones slow them;
        // who lies gets up where they have come to rest, and be it against a trunk on a steep slope, or go no faster than
        // the stream they lie in)
        me.rest = Math.min(fast, Math.hypot(v[0] - drift[0], v[1], v[2] - drift[1])) < 0.7 ? me.rest + h : 0; if (me.fell && (me.rest > 0.5 || me.rest > 0 && slope < GRIP * 0.92)) { me.fell = false; me.down = Math.max(me.down, me.hurt); me.hurt = 0; } if (me.slip && !me.fell && (slope < grip * 0.92 && fast < 2.5 || slope < grip && me.rest > 0)) me.slip = false; const hold = FALL * n[1] * (me.slip ? GRIP + (SLIDE - GRIP) * step(1.5, 6, fast) : grip); if (need > hold && slope > 0.75) me.slip = true; if (me.slip && fast > 4.5) tumble(0.3 + 0.07 * fast);
        const k = need > hold ? hold / need : 1; for (let i = 0; i < 3; i++) v[i] += (g[i] + a[i] * k - (me.slip ? 0.03 * fast * v[i] : 0)) * h;
        me.off = 0; if (me.asked > 0 && !me.slip && me.down === 0) leap(clamp(sunk / DEEP, 0, 1));
    } else { me.off += h; if (me.asked > 0 && me.off < 0.12 && !me.slip && me.down === 0) leap(0); v[1] -= FALL * h; const drag = Math.max(0, 1 - 0.0035 * Math.hypot(...v) * h); for (let i = 0; i < 3; i++) v[i] *= drag; v[0] += go[0] * 1.6 * h; v[2] += go[1] * 1.6 * h; if (p[1] < water && deep > 0.3) { const slow = Math.exp(-2.5 * h); v[0] *= slow; v[1] *= slow; v[2] *= slow; } }
    const was = footing(p[0], p[2])[0]; me.by = null; const wants = Math.hypot(...go), stopped_ = onward(p, v, h, was); if (me.by && wants > 0.3 && me.on && !me.slip) round(me.by, go, wants, h); me.press = stopped_ && me.on && !me.slip && !me.fell && me.down === 0 && wants > 0.3 && (v[0] * go[0] + v[2] * go[1]) / wants < 0.4 ? me.press + h : 0; if (me.press > 0.12) { me.press = 0; if (heave_up(go, w.fast)) return; } if (!me.on && v[1] > 0) { const most = headroom(p[0], p[2]); if (p[1] + v[1] * h > most) { if (v[1] > 1.5) { grunt(0.35); me.heard = Math.max(me.heard, 22); } v[1] = Math.max(0, most - p[1]) / h; } } const now = footing(p[0], p[2])[0], free = p[1] + v[1] * h, far = Math.hypot(v[0], v[2]) * h;
    const m = () => footing(p[0], p[2])[1] ? [0, 1, 0] : level(p[0], p[2]);
    // (off an edge, where the ground bends away faster than one falls: feet reach down some way, who slides does not)
    if (me.on) { const T = 0.15; if (now < free - 0.02 - 0.9 * far) { me.on = false; p[1] = free; } else { p[1] = now; const n = m(), out = dot(v, n); if (out <= 0) struck(n); else if (land_at(p[0] + v[0] * T, p[2] + v[2] * T) < now + v[1] * T - 0.5 * FALL * T * T - (me.slip ? 0.05 : 0.25)) me.on = false; else for (let i = 0; i < 3; i++) v[i] -= n[i] * out; } }
    else if (free <= now) { p[1] = now; me.on = true; if (!me.fell) me.slip = false; struck(m()); }
    else p[1] = free;
}
// Who walks straight into a trunk goes round it, to the side that is the nearer one.
function round([x, z], go, wants, h) { const v = me.v, into = -(x * go[0] + z * go[1]) / wants; if (into < 0.5) return; const aside = z * go[0] - x * go[1] < 0 ? -1 : 1, s = [aside * z, -aside * x], fast = v[0] * s[0] + v[2] * s[1]; if (fast < 0.9) { v[0] += s[0] * 14 * h; v[2] += s[1] * 14 * h; } }
// What is higher than a step and no higher than one's breast is got over on one's hands: where to, if there is room to
// stand, and then up first and forward after.
const REACH = 1.35;
function heave_up(go, fast) {
    const l = Math.hypot(...go), u = go[0] / l, v = go[1] / l, [x, y, z] = me.p; let from = 0; for (let s = 0.05; s < 1.3; s += 0.1) { const a = x + u * s, b = z + v * s, top = footing(a, b)[0], up = top - y; if (up > REACH) return false; if (!from) { if (up > STEP) from = s; else if (s > 0.6) return false; continue; }
        if (up < 0.1 || s < from + 0.08 || Math.abs(footing(a + 0.08 * u, b + 0.08 * v)[0] - top) > 0.3 && s < from + 0.35 || house_by(a, b) || around(a, b).trunks.some(t => top < t[3] && Math.hypot(t[0] - a, t[1] - b) < t[2] + WIDE)) continue; me.heave = { from: [x, y, z], to: [a, top, b], t: 0, long: (0.3 + 0.75 * up) * (fast ? 0.7 : 1) }; me.v = [0, 0, 0]; me.asked = 0; me.heard = Math.max(me.heard, 9); step_sound(underfoot(), 0.5, 1); return true; }
    return false;
}
function heaved(h) { const e = me.heave, t = (e.t += h) / e.long, up = step(0, 0.75, t), on = step(0.35, 1, t); me.p = [e.from[0] + (e.to[0] - e.from[0]) * on, e.from[1] + (e.to[1] - e.from[1]) * up, e.from[2] + (e.to[2] - e.from[2]) * on]; me.v = [0, 0, 0]; me.on = true; me.effort = Math.min(1, me.effort + 0.05 * h); if (t >= 1) { me.p = e.to.slice(); me.heave = null; } }
// One step sideways: trunks turn one aside, and so does a stone that is higher than a step. Whether that stopped one.
function onward(p, v, h, was) {
    const E = HALF - 20, tries = [[v[0], v[2]], [v[0], 0], [0, v[2]]]; let x = p[0], z = p[2], stopped_ = false; const high = a => me.on ? a - was > STEP : a > p[1] + STEP;
    for (const [a, b] of tries) { const nx = clamp(p[0] + a * h, -E, E), nz = clamp(p[2] + b * h, -E, E), [y, stone] = footing(nx, nz); if (stone && high(y)) { stopped_ = true; continue; } x = nx; z = nz; if (a !== v[0]) v[0] = 0; if (b !== v[2]) v[2] = 0; break; }
    if (x === p[0] && z === p[2] && footing(x, z)[1] === false) { const [y, stone] = footing(p[0] + v[0] * h, p[2] + v[2] * h); if (stone && high(y)) v[0] = v[2] = 0; }
    for (const [a, b, r, top] of around(x, z).trunks) { const dx = x - a, dz = z - b, d = Math.hypot(dx, dz), want = r + WIDE; if (d >= want || p[1] > top) continue; const ux = d > 1e-6 ? dx / d : 1, uz = d > 1e-6 ? dz / d : 0, into = v[0] * ux + v[2] * uz; x = a + ux * want; z = b + uz * want; me.by = [ux, uz]; if (into < 0) { v[0] -= into * ux; v[2] -= into * uz; if (into < -2.4 && !me.swim) { grunt(clamp(-into / 7, 0.3, 1)); me.heard = Math.max(me.heard, 22); } if (into < -6 && !me.swim) tumble(0.6 - into * 0.1); } }
    const home = house_by(x, z); if (home && p[1] < home.y + 2.2) { const s = Math.sin(home.turn), c = Math.cos(home.turn); for (const [a, b, e, d] of WALLS[home.kind]) { const [u, w] = into(home, x, z), nu = clamp(u, a, e), nw = clamp(w, b, d); let du = u - nu, dw = w - nw, l = Math.hypot(du, dw); if (l >= WIDE) continue; if (l < 1e-6) { const out = [u - a, e - u, w - b, d - w], k = out.indexOf(Math.min(...out)); du = k === 0 ? -1 : k === 1 ? 1 : 0; dw = k === 2 ? -1 : k === 3 ? 1 : 0; l = -out[k]; } else { du /= l; dw /= l; } const go = WIDE - l, wx = du * c + dw * s, wz = dw * c - du * s, in_to = v[0] * wx + v[2] * wz; x += wx * go; z += wz * go; if (in_to < 0) { v[0] -= in_to * wx; v[2] -= in_to * wz; } } }
    p[0] = x; p[2] = z; return stopped_;
}
// In deep water one goes where one looks; with the head above it, along it, and it carries.
function swim(h, w, go, water, ground) {
    const p = me.p, v = me.v, head = p[1] + EYES, out = head > water - 0.05, top = w.fast ? 1.9 : 1.1, a = ahead(), dive = !out || (a[1] < -0.35 && w.on > 0) ? a[1] * w.on : 0, flat = dive ? Math.sqrt(1 - a[1] * a[1]) : 1, run = current(p[0], p[2]), float = water + 0.12 + 0.02 * Math.sin(time * 1.7);
    const t = [go[0] * top * (w.on ? flat : 1) + run[0], dive * top + w.up * 1.6, go[1] * top * (w.on ? flat : 1) + run[1]]; if (!dive && !w.up) t[1] = clamp((float - head) * 2, -0.6, 0.6); if (w.up > 0 || dive > 0) t[1] = Math.min(t[1], (float - head) * 6);
    const k = 1 - Math.exp(-3 * h); for (let i = 0; i < 3; i++) v[i] += (t[i] - v[i]) * k; if (head > float + 0.05 && v[1] > -3) v[1] -= FALL * h; me.asked = 0;
    const was = [p[0], p[2]]; onward(p, v, h, water); const bank = land_at(p[0], p[2]); if (bank > reads(Q, p[0], p[2]) + 0.5) { p[0] = was[0]; p[2] = was[1]; v[0] = v[2] = 0; }
    p[1] += v[1] * h; const least = land_at(p[0], p[2]) + 0.35 - EYES; if (p[1] < least) { p[1] = least; v[1] = Math.max(0, v[1]); }
}
// (the right button jumps)
canvas.addEventListener('mousedown', e => { if (e.button === 2 && walking && document.pointerLockElement === canvas) me.leap = held_up = true; }); addEventListener('mouseup', e => { if (e.button === 2) held_up = false; }); addEventListener('blur', () => { held_up = false; }); document.addEventListener('pointerlockchange', () => { held_up = false; }); canvas.addEventListener('contextmenu', e => e.preventDefault());
addEventListener('keydown', e => { if (typed(e) || e.repeat || !alive || e.ctrlKey || e.metaKey || e.altKey || bench) return; if (e.code === 'KeyR') { set_mode(!walking); say(walking ? 'On foot' : 'Flying'); } });
$('m_fly').onclick = () => set_mode(false); $('m_run').onclick = () => { if (went || walking) set_mode(true); else at_home(); };
</script>
`
}
