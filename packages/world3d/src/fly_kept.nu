// world3d/fly_kept.nu — the page that flies through a made world: going on where one was.
//
// A game is a seed and where one is in it, so it fits into a line of text, and that stays in the
// visitor's own browser: nothing of it is sent to the server.

@ fly_keeping → s {
    ^ `
<script>
'use strict';
// ── what is kept ──
// (the twelve worlds one was in last, each by its seed)
function keep_game() {
    if (!W || !went || bench || fit.busy || stopped) return; const k = kept_games(), n = (v, d) => +v.toFixed(d); k.last = W.seed; k.worlds[W.seed] = { at: eye.map(v => n(v, 2)), feet: walking ? me.p.map(v => n(v, 2)) : null, yaw: n(Math.atan2(Math.sin(yaw), Math.cos(yaw)), 3), pitch: n(pitch, 3), sun: n(sun_h, 3), steps: me.steps, far: n(me.far, 0), when: Date.now() };
    const old = Object.entries(k.worlds).sort((a, b) => b[1].when - a[1].when); k.worlds = Object.fromEntries(old.slice(0, 12)); try { localStorage.setItem(KEEP, JSON.stringify(k)); } catch (e) { }
}
// One is put back where one was; whether there was anything to go back to.
function go_on() {
    const g = kept_games().worlds[W.seed], fine_ = (v, most) => Number.isFinite(v) && Math.abs(v) <= most; if (!g || ask.get('at') || ask.get('bench') || !Array.isArray(g.at) || g.at.length !== 3 || !g.at.every(v => fine_(v, 1e4)) || !fine_(g.yaw, 10) || !fine_(g.pitch, 1.56)) return false;
    eye = g.at.slice(0, 3); yaw = g.yaw; pitch = g.pitch; if (fine_(g.sun, 1.2)) { sun_h = clamp(g.sun, -0.12, 1.15); sun_moved = true; } me.steps = g.steps | 0; me.far = +g.far || 0;
    if (Array.isArray(g.feet) && g.feet.length === 3 && g.feet.every(v => fine_(v, 1e4))) { set_mode(true); const [x, , z] = g.feet.map(v => v); me.p = [clamp(x, 30 - HALF, HALF - 30), 0, clamp(z, 30 - HALF, HALF - 30)]; me.near = null; me.p[1] = Math.max(land_at(me.p[0], me.p[2]), Math.min(g.feet[1], land_at(me.p[0], me.p[2]) + 2.5)); me.on = false; eye = [me.p[0], me.p[1] + EYES, me.p[2]]; } $('again').hidden = false; return true;
}
$('again').onclick = () => { const k = kept_games(); delete k.worlds[W.seed]; try { localStorage.setItem(KEEP, JSON.stringify(k)); } catch (e) { } went = false; me.steps = me.far = 0; $('again').hidden = true; if (walking) { set_mode(false); place(); at_home(); } else place(); sun_h = 0.62; sun_moved = true; say('At the beginning'); };
setInterval(() => { if (alive && $('sheet').hidden) keep_game(); }, 4000); addEventListener('pagehide', keep_game); document.addEventListener('visibilitychange', () => { if (document.hidden) keep_game(); });
</script>
`
}
