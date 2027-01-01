// world3d/fly_sound.nu — the page that flies through a made world: what one hears there.
//
// Nothing is fetched: every sound is made of noise and a few tones when it is wanted. Steps sound
// of what is trodden on, breath of how hard one has run, and who hits a tree or the ground says so.

@ fly_sounding → s {
    ^ `
<script>
'use strict';
// ── what is heard ──
// (a browser lets a page sound only after a click or a touch: begin() calls listen())
const ear = { on: true, a: null, out: null, hiss: null, wind: null, leaves: null, last: 0, next: 4 }; try { ear.on = localStorage.getItem('world3d sound') !== 'off'; } catch (e) { }
function listen() {
    if (ear.a || !ear.on) { if (ear.a && ear.a.state === 'suspended' && ear.on) ear.a.resume(); return; } const A = window.AudioContext || window.webkitAudioContext; if (!A) return; const a = ear.a = new A(), n = a.sampleRate * 3;
    ear.out = a.createDynamicsCompressor(); ear.out.threshold.value = -16; ear.out.ratio.value = 4; const all = ear.all = a.createGain(); all.gain.value = 0.9; ear.out.connect(all); all.connect(a.destination);
    ear.hiss = a.createBuffer(1, n, a.sampleRate); const d = ear.hiss.getChannelData(0); for (let i = 0; i < n; i++) d[i] = 2 * Math.random() - 1;
    // wind: a low one in the open, a high one in the leaves
    const steady = (kind, f, q) => { const s = a.createBufferSource(), b = a.createBiquadFilter(), g = a.createGain(); s.buffer = ear.hiss; s.loop = true; b.type = kind; b.frequency.value = f; b.Q.value = q; g.gain.value = 0; s.connect(b); b.connect(g); g.connect(ear.out); s.start(0, Math.random() * 2); return { b, g }; }; ear.wind = steady('lowpass', 260, 0.4); ear.leaves = steady('bandpass', 2600, 0.35);
}
function hush(on) { ear.on = on; try { localStorage.setItem('world3d sound', on ? 'on' : 'off'); } catch (e) { } if (on) listen(); else if (ear.a) ear.a.suspend(); $('hear').setAttribute('aria-pressed', on); }
// where in the ears: -1 left … 1 right, for what is at a place; and how loud from that far
const beside_ear = (x, z) => { const u = x - eye[0], v = z - eye[2], l = Math.hypot(u, v) || 1; return 0.85 * (u * Math.cos(yaw) + v * Math.sin(yaw)) / l; }, from_afar = (d, near) => 1 / (1 + (d / near) * (d / near));
// A breath of noise: through a filter that goes from one pitch to another, up in so long and down in so long, s.
function puff(kind, f0, f1, q, loud, up, down, pan = 0, after = 0) { const a = ear.a; if (!a || a.state !== 'running' || loud < 0.0004) return; const t = a.currentTime + after, s = a.createBufferSource(), b = a.createBiquadFilter(), g = a.createGain(); s.buffer = ear.hiss; b.type = kind; b.Q.value = q; b.frequency.setValueAtTime(f0, t); b.frequency.exponentialRampToValueAtTime(f1, t + up + down); g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(loud, t + up); g.gain.exponentialRampToValueAtTime(0.0001, t + up + down); s.connect(b); b.connect(g); through(g, pan); s.start(t, Math.random() * 2.4); s.stop(t + up + down + 0.02); }
function tone(kind, f0, f1, loud, up, down, pan = 0, after = 0) { const a = ear.a; if (!a || a.state !== 'running' || loud < 0.0004) return; const t = a.currentTime + after, o = a.createOscillator(), g = a.createGain(); o.type = kind; o.frequency.setValueAtTime(f0, t); o.frequency.exponentialRampToValueAtTime(f1, t + up + down); g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(loud, t + up); g.gain.exponentialRampToValueAtTime(0.0001, t + up + down); o.connect(g); through(g, pan); o.start(t); o.stop(t + up + down + 0.02); }
function through(g, pan) { if (pan && ear.a.createStereoPanner) { const p = ear.a.createStereoPanner(); p.pan.value = clamp(pan, -1, 1); g.connect(p); p.connect(ear.out); } else g.connect(ear.out); }
// What is under the feet, as they hear it.
function underfoot() {
    const [x, y, z] = me.p, water = reads(Q, x, z), deep = water - y; if (deep > 0.04) return deep > 0.5 ? 'deep' : 'water'; const [, on] = footing(x, z); if (on) { for (const [sx, , sz, s] of around(x, z).rocks) if (Math.hypot(sx - x, sz - z) < s) return 'rock'; return 'wood'; }
    const q = 4 * (Math.round((z / SIZE + 0.5) * (N - 1)) * N + Math.round((x / SIZE + 0.5) * (N - 1))); if (K[q + 3] > 120) return 'snow'; if (K[q + 1] + K[q + 2] < 90) return 'rock'; if (near_people(x, z) < 0.15) return 'path'; return soil_at(x, z)[1] > 0.80 ? 'bog' : wood_at(x, z) > 0.25 ? 'moss' : 'grass';
}
function step_sound(what, loud, side) {
    const r = 0.85 + 0.3 * Math.random(), p = side * 0.18; loud *= 0.8 + 0.4 * Math.random();
    if (what === 'path') { tone('sine', 82 * r, 48, 0.20 * loud, 0.006, 0.07, p); for (let k = 0; k < 4; k++) puff('bandpass', 1500 * r + 900 * Math.random(), 900, 1.1, 0.085 * loud * (1 - 0.18 * k), 0.003, 0.022 + 0.02 * Math.random(), p, 0.012 * k + 0.008 * Math.random()); }
    else if (what === 'rock') { tone('sine', 150 * r, 80, 0.16 * loud, 0.002, 0.045, p); puff('bandpass', 2600 * r, 1500, 1.4, 0.11 * loud, 0.002, 0.03, p); puff('highpass', 4200, 3600, 0.7, 0.025 * loud, 0.004, 0.06, p, 0.02); }
    else if (what === 'wood') { tone('triangle', 210 * r, 150, 0.22 * loud, 0.002, 0.10, p); tone('sine', 96 * r, 70, 0.24 * loud, 0.002, 0.13, p); puff('bandpass', 900 * r, 500, 3, 0.12 * loud, 0.002, 0.05, p); }
    else if (what === 'water' || what === 'deep') { const d = what === 'deep' ? 1.5 : 1; puff('bandpass', 1300 * r, 480, 0.8, 0.20 * loud * d, 0.012, 0.22 * d, p); puff('highpass', 3200, 2400, 0.6, 0.05 * loud, 0.02, 0.16, p, 0.03); for (let k = 0; k < 3; k++) tone('sine', 380 + 500 * Math.random(), 900 + 700 * Math.random(), 0.022 * loud, 0.01, 0.05, p, 0.06 + 0.07 * k); }
    else if (what === 'bog') { puff('lowpass', 420 * r, 240, 1.4, 0.34 * loud, 0.04, 0.16, p); puff('bandpass', 760 * r, 1250, 2.4, 0.07 * loud, 0.05, 0.10, p, 0.15); tone('sine', 70, 52, 0.16 * loud, 0.01, 0.09, p); }
    else if (what === 'snow') { puff('bandpass', 1900 * r, 1100, 0.9, 0.14 * loud, 0.03, 0.12, p); puff('bandpass', 2600, 1800, 2, 0.05 * loud, 0.03, 0.08, p, 0.05); }
    else { // moss gives, and a twig or a cone under it now and then does not
        tone('sine', 74 * r, 44, 0.24 * loud, 0.008, 0.085, p); puff('lowpass', 720 * r, 300, 0.5, 0.17 * loud, 0.010, 0.09, p); puff('bandpass', (what === 'grass' ? 3400 : 2500) * r, 1900, 0.7, (what === 'grass' ? 0.050 : 0.022) * loud, 0.02, 0.11, p, 0.01); if (loud > 0.25 && Math.random() < 0.13) { puff('bandpass', 2300 * r, 1700, 5, 0.13 * loud, 0.001, 0.018, p, 0.02); puff('bandpass', 3100 * r, 2500, 6, 0.08 * loud, 0.001, 0.012, p, 0.034); } }
}
// In and out, as hard as one has run (0 … 1). At rest it is hardly there.
function breath_sound(out, hard) { const l = 0.011 + 0.060 * hard * hard; if (out) puff('bandpass', 950 + 250 * hard, 520, 0.9, l * 1.25, 0.10, 0.75 - 0.42 * hard); else puff('bandpass', 1250, 1900 + 300 * hard, 1.1, l * 0.8, 0.30 - 0.12 * hard, 0.34 - 0.16 * hard); }
// Who runs into a trunk or comes down hard: the breath is knocked out, with some voice in it.
function grunt(hard) {
    const a = ear.a, now = performance.now(); if (now - ear.last < 650) return; ear.last = now; puff('lowpass', 300, 120, 0.7, 0.30 * hard, 0.004, 0.14); if (!a || a.state !== 'running') return; const t = a.currentTime + 0.03, long_ = 0.16 + 0.16 * hard, f = 128 + 22 * Math.random(), o = a.createOscillator(), g = a.createGain(), v = 0.30 * (0.35 + 0.65 * hard);
    o.type = 'sawtooth'; o.frequency.setValueAtTime(f * 1.12, t); o.frequency.exponentialRampToValueAtTime(f * 1.25, t + 0.05); o.frequency.exponentialRampToValueAtTime(f * 0.72, t + long_); g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(v, t + 0.02); g.gain.setValueAtTime(v, t + long_ * 0.45); g.gain.exponentialRampToValueAtTime(0.0001, t + long_);
    for (const [c, q, l] of [[560, 7, 1], [1320, 9, 0.42], [2450, 10, 0.16]]) { const b = a.createBiquadFilter(), k = a.createGain(); b.type = 'bandpass'; b.frequency.value = c * (0.95 + 0.1 * Math.random()); b.Q.value = q; k.gain.value = l * 2.2; o.connect(b); b.connect(k); k.connect(g); } g.connect(ear.out); o.start(t); o.stop(t + long_ + 0.02); puff('bandpass', 1100, 620, 0.8, 0.10 * hard, 0.03, 0.30, 0, 0.05 + long_ * 0.6);
}
// Songs of four birds of the woods, each a few notes: from, to (Hz), how long, and the pause after it, s.
const SONGS = [
    () => { const o = []; for (let k = 0; k < 13; k++) { const f = 5200 - 165 * k + 120 * Math.sin(k); o.push([f, f * 0.86, 0.085 + 0.004 * k, 0.045]); } return o; },
    () => { const o = []; for (let k = 0; k < 5 + Math.random() * 4; k++) o.push([4350, 4300, 0.10, 0.03], [3350, 3300, 0.13, 0.07]); return o; },
    () => { const o = []; for (let k = 0; k < 9; k++) o.push([3600 - 90 * k, 2900 - 80 * k, 0.05, 0.035]); o.push([2500, 3800, 0.10, 0.02], [3900, 2300, 0.16, 0]); return o; },
    () => [[2850, 2500, 0.22, 0.10], [3150, 2250, 0.16, 0.05], [2300, 2950, 0.20, 0.28], [2700, 2100, 0.26, 0.06], [3900, 3300, 0.07, 0.03], [3700, 3100, 0.07, 0]]];
function sing(x, y, z, which) { const d = long(x - eye[0], y - eye[1], z - eye[2]), l = 0.055 * from_afar(d, 34), p = beside_ear(x, z); let t = 0; for (const [a, b, n, rest] of SONGS[which]()) { tone('sine', a, b, l, 0.012, n, p, t); tone('sine', a * 2, b * 2, l * 0.10, 0.012, n * 0.8, p, t); t += n + rest; } }
// Each picture: the wind as it is here, and a song from a tree now and then while the sun is up.
function sounds(dt) {
    const a = ear.a; if (!a || a.state !== 'running') return; const high = Math.max(0, eye[1] - surface_at(eye[0], eye[2])), wood = Math.abs(eye[0]) < HALF && Math.abs(eye[2]) < HALF ? wood_at(eye[0], eye[2]) : 0, gust = 0.55 + 0.45 * Math.sin(time * 0.6 + eye[0] * 0.021 + eye[2] * 0.017) * Math.sin(time * 0.23), go = walking ? 0 : Math.hypot(moved[0] + stick.go[0], moved[1] + stick.go[1], moved[2] + stick.go[2]), deaf = under > 0 ? 0.08 : 1;
    ear.wind.g.gain.setTargetAtTime(deaf * (0.010 + 0.030 * step(5, 120, high) + 0.05 * Math.min(1, go / 90)) * gust, a.currentTime, 0.3); ear.wind.b.frequency.setTargetAtTime(under > 0 ? 140 : 240 + 3 * go, a.currentTime, 0.3); ear.leaves.g.gain.setTargetAtTime(deaf * 0.016 * wood * gust * step(60, 15, high), a.currentTime, 0.4);
    ear.next -= dt; if (ear.next > 0) return; ear.next = 3 + 9 * Math.random(); if (sun[1] < 0.02 || high > 60 || wood < 0.08) return; const r = 14 + 60 * Math.random(), t = Math.random() * 6.28, x = eye[0] + Math.cos(t) * r, z = eye[2] + Math.sin(t) * r; if (wood_at(x, z) > 0.1) sing(x, land_at(x, z) + 9, z, Math.floor(Math.random() * SONGS.length));
}
document.addEventListener('visibilitychange', () => { if (!ear.a) return; if (document.hidden) ear.a.suspend(); else if (ear.on) ear.a.resume(); });
$('hear').setAttribute('aria-pressed', ear.on); $('hear').onclick = () => hush(!ear.on);
addEventListener('keydown', e => { if (e.code === 'KeyN' && !typed(e) && !e.repeat && !e.ctrlKey && !e.metaKey && !e.altKey && alive) { hush(!ear.on); say(ear.on ? 'Sound on' : 'Sound off'); } });
</script>
`
}
