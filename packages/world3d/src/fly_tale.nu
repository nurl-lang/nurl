// world3d/fly_tale.nu — the page that flies through a made world: what somebody on foot is there for.
//
// One wakes in a tent, somewhere. In a land that is made up there is one road, a forest road that comes in over an edge of it and
// ends a few hundred metres on. It is on the map; where one is is not.

@ fly_telling → s {
    ^ `
<script>
'use strict';
// ── the tale ──
const tale = { tent: null, wake: -1, done: false, time: 0, look: 0, hush: 0 }, WAKES = 4.8;
function tell(words, secs) { const t = $('tale'); t.textContent = words; t.classList.add('on'); clearTimeout(tale.hush); tale.hush = setTimeout(() => t.classList.remove('on'), secs * 1000); }
// Where the address says that the tent stands: ?tent=x,z and which way its door looks, in degrees from the north.
function told_tent() { const t = (ask.get('tent') || '').split(','), v = t.map(Number); return t.length >= 2 && t.every(s => s.trim() !== '') && v.every(Number.isFinite) && Math.max(Math.abs(v[0]), Math.abs(v[1])) < HALF - 40 ? [v[0], v[1], Math.PI - (v[2] || 0) * Math.PI / 180] : null; }
// As if there had been no tale, nor a tent.
function untold() { houses = houses.filter(h => h.kind !== 4); Object.assign(tale, { tent: null, wake: -1, done: false, time: 0 }); me.near = tread_at = null; }
// A tent is put up: what grew or lay there is not there any more.
function pitch_tent([x, z, turn]) { houses = houses.filter(h => h.kind !== 4); const c = Math.cos(turn), s = Math.sin(turn); houses.push({ kind: 4, x, z, turn, y: Math.max(...[[0, 0], [-0.8, -1.25], [0.8, -1.25], [-0.8, 1.2], [0.8, 1.2], [-0.8, 0], [0.8, 0]].map(([u, v]) => land_at(x + u * c + v * s, z - u * s + v * c))) }); tale.tent = [x, z, turn]; stones.clear(); floors.clear(); logs.clear(); fallen.clear(); me.near = tread_at = null; }
// Somewhere level, dry and open enough, under trees rather than on rock or bog, and two to four kilometres from the one
// road there is; where there are more, as far from all of them as can be, up to 650 m.
function camp() {
    const told = told_tent(); if (told) return told;
    const one = W.roads.length === 1 ? W.roads[0] : null, most = 2 * (HALF - Math.min(420, HALF / 6)), inside = W.from !== undefined && W.roads.length !== 1 ? 0.55 : 1; for (let k = 0; k < 9000; k++) { const ease = k / 9000, x = (Math.random() - 0.5) * most, z = (Math.random() - 0.5) * most * inside; if (one && Math.abs(Math.hypot(x - one.x, z - one.z) - 3100) > 1100 + 3000 * ease) continue; const y = land_at(x, z), wood = wood_at(x, z); if (y - reads(Q, x, z) < 0.7 || y > W.tree_line - 15 || wood < 0.14 - 0.1 * ease || wood > 0.85 || rock_at(x, z) > 0.3 || soil_at(x, z)[1] > 0.68 + 0.08 * ease) continue;
        let high = 0; for (let a = 0; a < 8; a++) for (const r of [1.5, 3.5]) high = Math.max(high, Math.abs(land_at(x + r * Math.cos(a * 0.785), z + r * Math.sin(a * 0.785)) - y) / r); if (high > 0.055 + 0.10 * ease || near_people(x, z) < 9 || !one && W.roads.length && to_road(x, z) < 650 * (1 - ease) || room(x, z, 3) < 2.3 - 0.5 * ease) continue;
        // (the door looks where there is most room)
        let turn = 0, best = -1; for (let a = 0; a < 12; a++) { const t = a * 0.5236 + Math.random() * 0.3, far = room(x + 4 * Math.sin(t), z + 4 * Math.cos(t), 3.5) - 3 * Math.max(0, land_at(x + 4 * Math.sin(t), z + 4 * Math.cos(t)) - y); if (far > best) { best = far; turn = t; } } return [x, z, turn]; }
    return null;
}
// Who begins on foot wakes up.
function wake_up() {
    const at = camp(); if (!at) return false; set_mode(false); pitch_tent(at); const [x, z, turn] = at, c = Math.cos(turn), s = Math.sin(turn), u = -0.22, v = -0.35; eye = [x + u * c + v * s, land_at(x, z) + EYES, z - u * s + v * c]; yaw = Math.PI - turn; pitch = 1.05; set_mode(true); me.p = [eye[0], footing(eye[0], eye[2])[0], eye[2]]; me.on = true; me.bent = 1.2;
    Object.assign(tale, { wake: 0, done: false, time: 0 }); me.steps = me.far = 0; held_dial(0); if (!ask.get('sun')) { sun_h = 0.40; sun_moved = true; } return true;
}
// Eyes open, once and again; one sits up, and sees the door.
function waking(dt) {
    if (tale.wake < 0) return; if ($('sheet').hidden === false) { eye[1] = me.p[1] + 0.30; me.roll = 0.35; return; } const t = tale.wake += dt, up = step(2.9, WAKES, t), w = wish(); fade = t < 0.8 ? 0 : t < 1.5 ? 0.55 * step(0.8, 1.5, t) : t < 2.0 ? 0.55 - 0.45 * step(1.5, 2.0, t) : 0.10 + 0.90 * step(2.0, 3.0, t); eye[1] = me.p[1] + 0.30 + (eye[1] - me.p[1] - 0.30) * up; me.roll = 0.35 * (1 - up); if (t < WAKES && t > 2.9) pitch += (-0.04 - pitch) * (1 - Math.exp(-dt * 3.2));
    if (t > 3.3 && t - dt <= 3.3) tell('You wake in your tent. The night is over, and so is the food.' + String.fromCharCode(10) + (W.roads.length > 1 ? 'The roads on the map lead out of these woods. Find one.' : W.roads.length ? 'One road leads out of these woods. It comes in over an edge of the map, goes a few hundred metres and ends where a lorry can turn. Find it.' : 'No road leads here. Find the nearest shore.') + String.fromCharCode(10) + (TOUCH ? 'Map and compass are at the top of the glass.' : 'M is the map, K the compass.') + ' The map does not say where you are.', 17);
    if (t >= WAKES) { tale.wake = -1; me.roll = 0; fade = 1; }
}
// How far the road is from a place, from its middle; the place to turn on counts as road.
function to_road(x, z) { let far = 1e9; for (const r of W.roads) { if (r.round) far = Math.min(far, Math.max(0, Math.hypot(x - r.x, z - r.z) - r.round + 1)); const l = r.line; for (let k = 0; k + 3 < l.length; k += 2) { const a = l[k] / 10, b = l[k + 1] / 10, u = l[k + 2] / 10 - a, v = l[k + 3] / 10 - b, t = clamp(((x - a) * u + (z - b) * v) / (u * u + v * v || 1), 0, 1); far = Math.min(far, Math.hypot(x - a - u * t, z - b - v * t)); } } return far; }
function go_on_telling(dt) {
    if (!walking || !tale.tent || tale.done || tale.wake >= 0) return; tale.time += dt; if ((tale.look -= dt) > 0) return; tale.look = 0.4; if (!me.on || to_road(me.p[0], me.p[2]) > 2.2) return;
    tale.done = true; const all = Math.round(tale.time / 60), h = Math.floor(all / 60), m = all % 60, km = v => (v / 1000).toFixed(1) + ' km'; tell('Gravel under your boots: a road. From here it leads home.' + String.fromCharCode(10) + 'You walked ' + km(me.far) + ' in ' + (h ? h + ' h ' : '') + m + ' min and ' + me.steps.toLocaleString('en') + ' steps. Your tent is ' + km(Math.hypot(tale.tent[0] - me.p[0], tale.tent[1] - me.p[2])) + ' away as the crow flies.', 24); keep_game();
}
</script>
`
}
