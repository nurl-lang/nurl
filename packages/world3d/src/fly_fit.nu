// world3d/fly_fit.nu — the page that flies through a made world: how much of it a machine can draw.
//
// One number from 0 to 1 stands for all that can be had for more work. What goes first when it
// falls is what is far: woods on the hills, then trees and water plants, then grass and the
// forest's floor, and the sharpness of the picture last of all. The page finds the largest that
// leaves sixty pictures a second, by drawing where there is most to draw.

@ fly_fitting → s {
    ^ `
<script>
'use strict';
// ── the best that this machine can draw ──
// q: the number asked for; at: where it is on its way there; best: what was found to fit; goal: how long a picture may
// take, ms; every: how many of the screen's own pictures one of ours lasts; fine: with the large pictures of twigs,
// the sharp shadows and the dense floor, or with those a small card has room for
const fit = { on: true, q: 0.6, at: 0.6, best: 0.6, known: false, busy: false, goal: 16.7, every: 1, n: 0, late: 0, sum: 0, raw: [], period: 16.7, still: 0, look: 0, from: -1, fails: 0, ms: 0, calm: 0, rose: -1e9, lid: 1, lid_to: 0 };
const MAYBE = ['trees', 'wood', 'grass', 'sharp', 'scale', 'bench', 'full'];
// From nothing to all: each thing grows from its first to its last number while q goes from a to b.
function levels(q) {
    const grows = (a, b, from, to) => from * Math.pow(to / from, clamp((q - a) / (b - a), 0, 1)), dots = Math.max(1, Math.min(3, devicePixelRatio)), plain = Math.min(1.5, dots);
    return { scale: Math.round(20 * grows(0, 0.25, 0.35, 1)) / 20, dots: dots > plain ? plain + Math.round(4 * (dots - plain) * clamp((q - 0.62) / 0.08, 0, 1)) / 4 : dots,
        grass: q < 0.66 ? grows(0.25, 0.42, 14, 72) : grows(0.70, 0.85, 72, 160), floor: q < 0.66 ? grows(0.25, 0.42, 9, 34) : grows(0.70, 0.85, 34, 52),
        trees: q < 0.66 ? grows(0.35, 0.52, 22, 58) : grows(0.76, 0.93, 58, 150), water: q < 0.66 ? grows(0.35, 0.52, 45, 190) : grows(0.76, 0.93, 190, 300),
        wood: q < 0.66 ? grows(0.45, 0.62, 120, 650) : grows(0.84, 1, 650, 6000), steady: q > 0.9 };
}
function fit_to(q) { fit.at = q; const v = levels(q); scale = v.scale; measured(v); }

// Where there is most to draw near by: the middle of the thickest wood, and a look over it from above.
function hard_views() {
    let best = null; for (let k = 0; k < 900; k++) { const a = k * 2.39996, r = 24 * Math.sqrt(k), x = eye[0] + Math.cos(a) * r, z = eye[2] + Math.sin(a) * r; if (Math.abs(x) > HALF - 300 || Math.abs(z) > HALF - 300 || land_at(x, z) < reads(Q, x, z) + 0.3) continue; const s = wood_at(x, z) + 0.4 * soil_at(x, z)[0] + 0.3 * level(x, z)[1] - r / 4000; if (!best || s > best[0]) best = [s, x, z]; }
    if (!best) return [{ eye: eye.slice(), yaw, pitch }]; const [, x, z] = best; let to = 0, most = -1; for (let k = 0; k < 12; k++) { const a = k * 0.5236; let s = 0; for (let d = 15; d < 240; d += 15) s += wood_at(x + Math.sin(a) * d, z - Math.cos(a) * d); if (s > most) { most = s; to = a; } }
    const y = land_at(x, z); return [{ eye: [x, y + 1.7, z], yaw: to, pitch: -0.03 }, { eye: [x, y + 34, z], yaw: to, pitch: -0.12 }];
}
// (the card is done when a pixel of it can be read)
const done_drawing = () => { const p = new Uint8Array(4); gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, p); return performance.now(); };
// How long a picture takes there with so much in it, ms, script and card side by side as they work. Where it is clear
// that it takes more than enough, one is enough to know.
function time_there(view, q, enough) {
    eye = view.eye.slice(); yaw = view.yaw; pitch = view.pitch; fit_to(q); wide_map = near_map = false; coming = null; for (let k = 0; k < 2; k++) draw(0);
    let t0 = done_drawing(); draw(0); let t1 = done_drawing(); if (t1 - t0 > 2.5 * enough) return t1 - t0; let n = 0; t0 = t1; do { for (let k = 0; k < 4; k++) draw(0); n += 4; t1 = done_drawing(); } while (t1 - t0 < 70 && n < 24); return (t1 - t0) / n;
}
const next_picture = () => new Promise(y => requestAnimationFrame(y));
// The screen's own pace with nothing to do, ms. (Some browsers tell the time in coarse steps, and two pictures at one.)
async function screen_pace() { const gaps = []; let t = await next_picture(); for (let k = 0; k < 14; k++) { const u = await next_picture(); gaps.push(u - t); t = u; } const real = gaps.filter(g => g > 2).sort((a, b) => a - b); return real.length ? real[real.length >> 1] : 16.7; }
// How many of the screen's pictures one of ours lasts, so that there are sixty a second and they come evenly. Where
// all there is fits into one of the screen's, there is one for each.
const ROOM = 0.8; function set_pace(period) {
    fit.period = clamp(period, 3, 50); fit.every = Math.max(1, Math.floor(17.2 / fit.period)); fit.goal = Math.max(Math.min(16.7, fit.every * fit.period), fit.period);
    if (fit.best === 1) { if (fit.ms > 0 && fit.ms <= ROOM * fit.period) { fit.every = 1; fit.goal = fit.period; } else fit.goal = Math.max(16.7, fit.period); }
}
// Some of the screen's pictures go by with nothing drawn, and tell its pace.
function stood_still() { if (--fit.still) return; const raw = fit.raw.sort((a, b) => a - b); if (raw.length) set_pace(raw[raw.length >> 1]); fit.raw = []; fit.n = fit.late = fit.sum = 0; }
async function fit_now() {
    if (fit.busy) return; fit.busy = true; const was = { eye: eye.slice(), yaw, pitch, fade, under, title: $('title').textContent, note: $('note').textContent, sheet: $('sheet').className, bar: $('bar').hidden, shown: ['modes', 'keys', 'touch', 'more'].filter(k => !$(k).hidden) }; for (const k of was.shown) $(k).hidden = true; under = 0; fade = 1; eager = true;
    $('sheet').hidden = false; $('sheet').className = 'wait'; $('title').textContent = 'Optimal settings'; $('bar').hidden = false; const show = part => { if (!stopped) far(part, 'Trying how much this machine can draw at 60 pictures a second'); }; show(0.05);
    try {
        const period = await screen_pace(), even = Math.max(1, Math.floor(17.2 / period)) * period, views = hard_views();
        // (one slow moment says nothing: what is too much has to be so twice, and where much hangs on it, half a second apart)
        const most = async (q, enough) => { const ms = await once(q, enough); if (ms <= enough || stopped) return ms; await new Promise(r => setTimeout(r, q === 0.55 || q === 1 ? 500 : 60)); return Math.min(ms, await once(q, enough)); };
        const once = async (q, enough) => { let ms = 0; for (const v of views) { if (stopped) return Infinity; ms = Math.max(ms, time_there(v, q, enough)); await next_picture(); if (ms > 1.6 * enough) break; } return ms; };
        const search = async (lo, hi, room) => { for (let k = 0; k < 6; k++) { const q = (lo + hi) / 2; if (await most(q, room) <= room) lo = q; else hi = q; show(0.3 + 0.1 * k); } return lo; };
        // (a fifth is left over, for what moves and for what else the machine does)
        const all = ROOM * 16.7, room = ROOM * Math.min(16.7, even); let q = 0, ms = await most(0.55, room); show(0.2);
        if (ms <= room) {
            if (!fine && (navigator.deviceMemory || 8) >= 4) { refine(true); if (await most(0.55, room) > room) refine(false); }
            ms = await most(1, all); q = ms <= all ? 1 : await search(0.55, 1, room);
        } else { q = await search(0, 0.55, room); if (q < 0.42 && fine) { refine(false); q = await search(q, 0.55, room); } }
        fit.best = fit.q = q; fit.ms = q === 1 ? ms : 0; set_pace(period); fit.known = true; fit.from = -1; fit.fails = 0; fit.lid = 1; fit.n = fit.late = fit.calm = fit.sum = 0; fit.raw.length = 0; gpu = cpu = 0;
    } finally {
        eager = false; fit.busy = false; if (stopped) return; eye = was.eye; yaw = was.yaw; pitch = was.pitch; fade = was.fade; under = was.under; wide_map = near_map = false; coming = null; $('sheet').className = was.sheet; $('title').textContent = was.title; $('note').textContent = was.note; $('bar').hidden = was.bar; for (const k of was.shown) $(k).hidden = false; fit_to(fit.q); keep_fit();
    }
}
const card_name = () => { const w = gl.getExtension('WEBGL_debug_renderer_info'); return w ? gl.getParameter(w.UNMASKED_RENDERER_WEBGL) : ''; }, screen_size = () => [screen.width, screen.height, devicePixelRatio].join(' ');
// (TRIAL goes up by one when the trial, or what a picture takes, has changed so much that what was found before is stale)
const TRIAL = 2; function keep_fit() { try { localStorage.setItem('world3d fit', JSON.stringify({ by: TRIAL, on: fit.on, best: fit.best, ms: fit.ms, period: fit.period, fine, card: card_name(), size: screen_size() })); } catch (e) { } }
// What was found here before; where it was another card or another screen, it has to be found anew.
function had_fit() {
    let had = null, far_set = null; try { had = JSON.parse(localStorage.getItem('world3d fit')); far_set = localStorage.getItem('world3d far'); } catch (e) { } if (MAYBE.some(k => ask.has(k))) { fit.on = false; return; } if (!had) { fit.on = !far_set; return; } fit.on = had.on !== false; if (had.by !== TRIAL || had.card !== card_name() || had.size !== screen_size() || !(had.best >= 0 && had.best <= 1)) return;
    fit.best = fit.q = had.best; fit.ms = +had.ms || 0; set_pace(+had.period || 16.7); fit.known = true; if (typeof had.fine === 'boolean') fine = had.fine;
}

// (before anything is taken away, a quick screen gives up some of its pictures: all there is at sixty a second comes
// before more of them)
// Every picture: nothing jumps, and what is too much for a while (a hot phone, a crowd of trees that the trial did not
// find) is taken back, from afar first. It comes again after a calm time, and not where it was too much just now.
function fit_step(ms) {
    const d = fit.q - fit.at; if (d) fit_to(Math.abs(d) < 0.003 ? fit.q : fit.at + Math.sign(d) * Math.min(Math.abs(d), 0.0001 * Math.min(ms, 100)));
    if (ms > 250 || document.hidden || map_open()) { fit.n = fit.late = fit.sum = 0; fit.raw.length = 0; return; } if (ms > 1.4 * fit.goal) fit.late++; fit.sum += ms; if (++fit.n < 90) return;
    // (the page may have been moved to another screen: its quickest pictures tell its pace. Where even those are slow,
    // it is the machine that cannot keep up, or a screen that is slow itself, as to save power: without a clock on the
    // card that is seen by drawing nothing for a moment, twice a minute at most)
    const raw = fit.raw.sort((a, b) => a - b)[fit.raw.length >> 3] || fit.period; fit.raw = []; const other = raw < 17.5 && (raw > 1.4 * fit.period || raw < fit.period / 1.4); if (other) set_pace(raw);
    const late = fit.late / fit.n, mean = fit.sum / fit.n / fit.goal, now = performance.now(), full = Math.max(gpu, cpu) / fit.goal; fit.n = fit.late = fit.sum = 0; if (other) return;
    if (!clock && raw >= 17.5 && raw > 1.15 * fit.period && now > fit.look) { fit.look = now + 30000; fit.still = 9; return; }
    if ((late > 0.12 || mean > 1.1) && (!clock || full > 0.8) || clock && full > 0.98) { if (fit.goal < 15 && fit.every === 1 && fit.period < 15) { fit.ms = Math.max(fit.ms, gpu, cpu, fit.period); set_pace(fit.period); if (fit.every > 1) { fit.calm = 0; keep_fit(); return; } } if (fit.from >= 0) { fit.best = fit.from; fit.from = -1; fit.fails = Math.min(4, fit.fails + 1); } if (now - fit.rose < 9000) { fit.lid = fit.q - 0.04; fit.lid_to = now + 120000; } fit.q = Math.max(0, fit.q - (late > 0.5 || full > 1.3 ? 0.12 : 0.05)); fit.calm = 0; return; }
    // (and where the card has long had a good deal of time left over, the trial met it at a bad moment)
    if (clock && fit.q >= fit.best && fit.best < 1 && full < 0.62 && fit.calm >= 24) { fit.best = Math.min(1, fit.best + 0.03); fit.ms = 0; fit.calm = 12; keep_fit(); }
    // (without a clock only trying tells: a little more after a calm minute, soon
    // again where that went well, and after four minutes, sixteen … where it was too much)
    if (!clock && fit.q >= fit.best) { if (fit.from >= 0 && fit.calm >= 8) { fit.from = -1; fit.fails = -1; fit.calm = 0; keep_fit(); } if (fit.from < 0 && fit.best < 1 && fit.calm >= 40 * Math.pow(4, fit.fails)) { fit.from = fit.best; fit.best = Math.min(1, fit.best + 0.05); fit.calm = 5; } }
    // (all of it is there now: what it takes is known, and with it how many pictures the screen can have)
    if (clock && fit.best === 1 && fit.at === 1 && !fit.ms && fit.calm >= 6) { fit.ms = Math.max(gpu, cpu); set_pace(fit.period); keep_fit(); }
    if (now > fit.lid_to) fit.lid = 1; if (late < 0.03 && mean < 1.05 && (!clock || full < 0.8)) fit.calm++; else fit.calm = 0; if (fit.calm >= 6 && fit.q < Math.min(fit.best, fit.lid)) { fit.q = Math.min(fit.best, fit.lid, fit.q + 0.03); fit.rose = now; fit.calm = 3; }
}
const fit_words = () => { const v = levels(fit.q); return fit.q >= 1 ? 'Full graphics, ' + (fit.every === 1 && fit.goal < 15 ? Math.round(1000 / fit.goal) : 60) + ' pictures a second' : 'Trees in full to ' + Math.round(v.trees) + ' m, whole woods to ' + Math.round(v.wood / 10) * 10 + ' m, grass to ' + Math.round(v.grass) + ' m, ' + Math.round(v.scale * 100) + ' % sharp'; };
$('fit').onclick = async () => { if (fit.busy || !alive) return; fit.on = true; $('fit').disabled = true; await fit_now(); $('fit').disabled = false; shown_set(); say(fit_words()); };
had_fit(); suited(); if (fit.on) fit_to(fit.q); else measured();
</script>
`
}
