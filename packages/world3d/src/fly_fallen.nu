// world3d/fly_fallen.nu — the page that flies through a made world: what has fallen in its woods.
//
// Trunks that fell long ago lie about by the ground's own numbers. Trees that fell of late are the
// trees of the wood themselves, laid down: some with their needles on and the plate of their roots
// on its edge, some bare, some silver, and some that never came down but hang in their neighbours.

@ fly_fallen → s {
    ^ `
<script>
'use strict';
// ── what has fallen ──
// (the way the wind comes from, as for what sways: trees go over along it, more or less)
const LOG = 16, TALLEST = 22, logs = new Map(), WINDWARD = Math.atan2(0.45, 0.8);
// Trunks of ten years and of a hundred: where the middle is, size, turn, lightness, which, and how steep it lies.
function log_of(i, j) { const key = i * 65536 + j; let l = logs.get(key); if (l === undefined) { l = log_at(i, j); if (l) { const w = W.log_ways[l[6]][0], c = Math.cos(l[4]), s = Math.sin(l[4]); if ([-1, -0.5, 0, 0.5, 1].some(k => near_people(l[0] + c * w * k, l[2] + s * w * k) < 0.6)) l = null; } logs.set(key, l); } return l; }
function log_at(i, j) {
    const h = mixed(i * 5 + 3, j * 11 + 7), g = mixed(h, 41), x = (i + (h & 1023) / 1024) * LOG, z = (j + (h >>> 10 & 1023) / 1024) * LOG, k = (g >>> 4) % W.log_ways.length, [half, thick, age] = W.log_ways[k], size = 0.72 + 0.5 * (g >>> 12 & 255) / 255;
    if (Math.abs(x) > HALF - 20 || Math.abs(z) > HALF - 20 || (mixed(h, 3) & 1023) / 1024 > 0.85 * wood_at(x, z)) return null;
    // it lies as it can between the trees, along the wind rather than across it, on the slope
    let best = null; for (let t = 0; t < 7; t++) { const turn = WINDWARD + (t + (h >>> 20 & 255) / 255) * 0.449, c = Math.cos(turn), s = Math.sin(turn), w = half * size; let low = 1e9, top = -1e9; const a = land_at(x - c * w, z - s * w), b = land_at(x + c * w, z + s * w), rise = (b - a) / (2 * w); for (const k of [-0.6, -0.2, 0.2, 0.6]) { const d = land_at(x + c * w * k, z + s * w * k) - (a + (b - a) * (k + 1) / 2); low = Math.min(low, d); top = Math.max(top, d); } if (top - Math.min(0, low) > 0.45 || Math.abs(rise) > 0.55) continue; const cost = (top - low) * 2 + Math.abs(rise) + Math.abs(Math.sin(turn - WINDWARD)) * 0.25; if (!best || cost < best[0]) best = [cost, turn, rise, a, b, top]; }
    if (!best) return null; const [, turn, rise, a, b, top] = best, y = (a + b) / 2 + Math.max(0, top) * 0.6; if (y - reads(Q, x, z) < 0.05) return null;
    return [x, y + thick * size * (0.62 - 0.85 * step(0.55, 1, age)), z, size, turn, 0.9, k, -Math.atan(rise)];
}
// One that fell of late: what it is and where it stands or lies (form, bare, where its foot is, size, turn, lean, lightness),
// and how it is met with: how long it reaches over the ground, how it rises on the way, how thick it is.
const fallen = new Map(); function fallen_of(s) {
    const had = fallen.get(s); if (had) return had; const out = [], T = trees_of(s), many = T.length / 9; if (fallen.size > 400) fallen.clear(); fallen.set(s, out); if (many < 40) return out;
    const dead = W.forms.flatMap((f, k) => f.dead ? [k] : []), pine = W.forms.findIndex(f => f.dead), alike = pine < 0 ? -1 : W.forms[pine].kind;
    const about = (x, z, R) => { const o = []; for (let q = 0; q < T.length; q += 9) if (T[q + 7] > 2.5 && Math.abs(T[q] - x) < R && Math.abs(T[q + 2] - z) < R) o.push(q); return o; };
    const met = (near, x, z, c, d, long_, but) => { let n = 0; for (const q of near) { if (q === but) continue; const u = T[q] - x, v = T[q + 2] - z, on = u * c + v * d; if (on > -0.8 && on < long_ && Math.abs(v * c - u * d) < 0.42) n++; } return n; }, floor_at = (x, z) => Math.max(land_at(x, z), reads(Q, x, z) - 0.25);
    // (what fell: a tree such as stand there, neither a small one nor the largest)
    const who = h => { for (let k = 0; k < 9; k++) { const q = 9 * (mixed(h, k) % many); if (T[q + 7] > 8 && T[q + 7] < TALLEST && !W.forms[T[q + 3]].dead) return q; } return -1; }, clear = (x, z) => Math.abs(x) < HALF - 45 && Math.abs(z) < HALF - 45 && near_people(x, z) > 1.2;
    for (let c = 0; c < 52; c++) { const h = mixed(s * 64 + c, 977), g = mixed(h, 5), a = (h & 1023) / 1024, b = (h >>> 10 & 1023) / 1024, q = who(h); if (q < 0) continue;
        if (c < 11) { // a stump of one that broke
            const t = h >>> 21 & 1023, x = T[q] + 2.2 * Math.cos(t), z = T[q + 2] + 2.2 * Math.sin(t); if (clear(x, z) && land_at(x, z) > reads(Q, x, z) + 0.1) out.push({ wreck: 1 + (g & 1), x, y: land_at(x, z) - 0.06, z, size: 0.75 + 0.6 * b, turn: 6.28 * a, lean: 0, light: 0.85 + 0.3 * b, mid: [x, z], trunk: 0.19 * (0.75 + 0.6 * b), high: (g & 1 ? 2.1 : 0.9) * (0.75 + 0.6 * b) }); continue; }
        // green, bare, silver
        let f = T[q + 3], size = T[q + 4], bare = c % 3 !== 0; if (c % 5 === 0 && dead.length && W.forms[f].kind === alike) { f = dead[g % dead.length]; size = clamp(T[q + 7] / W.forms[f].high, 0.6, 1.1); bare = false; } const high = W.forms[f].high * size, thick = clamp(high * 0.0075, 0.05, 0.3); if (high < 7 || high > TALLEST) continue;
        const green = !bare && !W.forms[f].dead, light = bare ? 1.0 + 0.25 * a : 0.85 + 0.2 * a;
        if (c < 47) { // it came down
            const t = 6.28 * b, x = T[q] + 2.4 * Math.cos(t), z = T[q + 2] + 2.4 * Math.sin(t); if (!clear(x, z) || land_at(x, z) < reads(Q, x, z) + 0.15) continue; const near = about(x, z, high + 1), L = high * 0.95; let best = null;
            for (let k = 0; k < 16; k++) { const turn = WINDWARD + k * 0.3927 + 0.3 * (a - 0.5), u = Math.cos(turn), v = Math.sin(turn), y0 = land_at(x, z) + thick + (green ? 0.3 : 0.1); let rise = -9, over = 0; for (const w of [0.2, 0.4, 0.6, 0.8, 1]) rise = Math.max(rise, (floor_at(x + u * L * w, z + v * L * w) + (green ? 0.35 : 0.12) * w - y0) / (L * w)); for (const w of [0.2, 0.4, 0.6, 0.8, 1]) over += (y0 + rise * L * w - floor_at(x + u * L * w, z + v * L * w)) / 5; if (Math.abs(rise) > 0.75 || over > 1.3 || !clear(x + u * L, z + v * L) || near_people(x + u * L / 2, z + v * L / 2) < 1.2) continue; const cost = met(near, x, z, u, v, L, -1) * 3 + over + 0.5 * (1 - Math.cos(turn - WINDWARD)); if (!best || cost < best[0]) best = [cost, turn, rise, y0]; }
            if (!best || best[0] > 5.5) continue; const [, turn, rise, y] = best, n = 1 / Math.hypot(1, rise); out.push({ f, bare, x, y, z, size, turn, lean: Math.PI / 2 - Math.atan(rise), light, plate: green ? 1 : a < 0.5 ? 0.8 : 0, high, thick, reach: L * n, rise, mid: [x + Math.cos(turn) * L / 2, z + Math.sin(turn) * L / 2] }); continue; }
        // it hangs in a neighbour: one higher than where it leans on it
        for (let k = 0; k < 14; k++) { const o = 9 * (mixed(g, k) % many), lean = 0.55 + 0.5 * (mixed(g, k + 40) & 255) / 255, along = high * (0.55 + 0.25 * a), d = along * Math.sin(lean); if (T[o + 7] < 11 || o === q || along * Math.cos(lean) > 0.72 * T[o + 7]) continue; const turn = WINDWARD + (mixed(g, k + 80) & 255) / 40.6, side = Math.asin(Math.min(0.9, (0.0075 * T[o + 7] + thick * 0.6 + 0.05) / d)), x = T[o] - Math.cos(turn) * d, z = T[o + 2] - Math.sin(turn) * d, y = land_at(x, z); if (!clear(x, z) || y < reads(Q, x, z) + 0.15 || Math.abs(y - T[o + 1]) > 1.6) continue; const near = about(x, z, high), w = turn + side; if (met(near, x, z, Math.cos(w), Math.sin(w), d, o) > 0) continue;
            out.push({ f, bare, x, y: y + 0.05, z, size, turn: w, lean, light, plate: 0.85, high, thick, reach: high * Math.sin(lean), rise: 1 / Math.tan(lean), mid: [x + Math.cos(w) * d / 2, z + Math.sin(w) * d / 2] }); break; }
    }
    return out;
}
// (one is kept with the square of the tree it was, and reaches out of that by its height at most, and the 2.4 m its foot is off)
function near_fallen(x, z, R, what) { const side = SIZE / W.squares, r = R + TALLEST + 2.4; for (let j = Math.max(0, Math.floor((z + HALF - r) / side)); j <= Math.min(W.squares - 1, (z + HALF + r) / side); j++) for (let i = Math.max(0, Math.floor((x + HALF - r) / side)); i <= Math.min(W.squares - 1, (x + HALF + r) / side); i++) for (const t of fallen_of(j * W.squares + i)) what(t); }
function gather_fallen(high) {
    const n = W.forms.length, BARE = THIN + 2 * n, L = Math.max(60, Math.min(120, FAR)); if (high > FAR + 40) return;
    if (high < L) for (let j = Math.floor((eye[2] - L) / LOG); j <= (eye[2] + L) / LOG; j++) for (let i = Math.floor((eye[0] - L) / LOG); i <= (eye[0] + L) / LOG; i++) { const l = log_of(i, j); if (!l) continue; const d = long(l[0] - eye[0], l[1] - eye[1], l[2] - eye[2]); if (d < L && seen(l[0] - 5, l[1] - 3, l[2] - 5, l[0] + 5, l[1] + 3, l[2] + 5)) put(mesh_near[2 * n + W.stones.length + l[6]], l[0], l[1], l[2], l[3], l[4], l[5], clamp((L - d) / 8, 0, 1), l[7]); }
    near_fallen(eye[0], eye[2], FAR, t => {
        const d = long(t.mid[0] - eye[0], t.y - eye[1], t.mid[1] - eye[2]), out = clamp((FAR - d) / 10, 0, 1); if (d > FAR) return; if (t.wreck) { if (seen(t.x - 1, t.y, t.z - 1, t.x + 1, t.y + 3, t.z + 1)) put(mesh_near[WRECKS + t.wreck], t.x, t.y, t.z, t.size, t.turn, t.light, out); return; }
        const c = Math.cos(t.turn) * t.reach, s = Math.sin(t.turn) * t.reach, top = t.y + t.rise * t.reach, r = 0.18 * t.high, shows = seen(Math.min(t.x, t.x + c) - r, Math.min(t.y, top) - r, Math.min(t.z, t.z + s) - r, Math.max(t.x, t.x + c) + r, Math.max(t.y, top) + r, Math.max(t.z, t.z + s) + r), on = (k, there) => put(mesh_near[k + t.f], t.x, t.y, t.z, t.size, t.turn, t.light, Math.min(1, there), t.lean);
        if (shade_near && !t.bare && d < 70) on(2 * n + W.stones.length + W.logs.length, 1); if (!shows) return; if (t.plate) put(mesh_near[WRECKS], t.x, t.y, t.z, t.plate * t.high / 20, t.turn, t.light, out, t.lean);
        if (t.bare) { const near = Math.min(NEAR, 13); if (d < near) on(BARE, (near - d) / 4); if (d > near - 4) on(BARE + n, out); return; } if (d < BY) on(0, (BY - d) / 3); if (d > BY - 3 && d < NEAR) on(THIN, (NEAR - d) / 4); if (d > NEAR - 4 && d < MID) on(n, (MID - d) / 4); if (d > MID - 4) on(THIN + n, out);
    });
}
// For feet: trunks that lie within a few metres, each from its one end: where, which way, how far, how it rises, how thick
// at both ends, how flat its back is, and for an old one how it bends.
function lying(x, z, R) {
    const o = []; for (let j = Math.floor((z - R) / LOG) - 1; j <= (z + R) / LOG + 1; j++) for (let i = Math.floor((x - R) / LOG) - 1; i <= (x + R) / LOG + 1; i++) { const l = log_of(i, j); if (!l) continue; const [half, thick, age, bends] = W.log_ways[l[6]], w = half * l[3], u = Math.cos(l[4]), v = Math.sin(l[4]), rise = Math.tan(-l[7]), n = w / Math.hypot(1, rise); if (Math.abs(l[0] - x) < R + n && Math.abs(l[2] - z) < R + n) o.push([l[0] - u * n, l[1] - rise * n, l[2] - v * n, u, v, 2 * n, rise, thick * l[3], thick * l[3] * 0.6, 1 - 0.5 * step(0.55, 1, age), bends.map(b => b * l[3])]); }
    near_fallen(x, z, R, t => { if (!t.wreck && Math.abs(t.mid[0] - x) < R + t.reach / 2 && Math.abs(t.mid[1] - z) < R + t.reach / 2) o.push([t.x, t.y, t.z, Math.cos(t.turn), Math.sin(t.turn), t.reach * 0.86, t.rise, t.thick, t.thick * 0.35, 1]); }); return o;
}
// …and what stands in the way as a trunk does: stumps, and plates of roots on their edge.
function standing(x, z, R) { const o = []; near_fallen(x, z, R, t => { if (Math.abs(t.x - x) > R || Math.abs(t.z - z) > R) return; if (t.wreck) o.push([t.x, t.z, t.trunk, t.y + t.high]); else if (t.plate) o.push([t.x, t.z, 0.42 * t.plate * t.high / 20 * 1.3, t.y + 1.1 * t.plate * t.high / 20]); }); return o; }
</script>
`
}
