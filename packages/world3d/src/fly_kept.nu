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
    if (!W || !went || bench || fit.busy || stopped) return; const k = kept_games(), n = (v, d) => +v.toFixed(d); k.last = W.seed; k.worlds[W.seed] = { at: eye.map(v => n(v, 2)), feet: walking ? me.p.map(v => n(v, 2)) : null, yaw: n(Math.atan2(Math.sin(yaw), Math.cos(yaw)), 3), pitch: n(pitch, 3), sun: n(sun_h, 3), steps: me.steps, far: n(me.far, 0), tent: tale.tent ? tale.tent.map(v => n(v, 3)) : null, time: n(tale.time, 0), done: tale.done, when: Date.now() };
    const old = Object.entries(k.worlds).sort((a, b) => b[1].when - a[1].when); k.worlds = Object.fromEntries(old.slice(0, 12)); try { localStorage.setItem(KEEP, JSON.stringify(k)); } catch (e) { }
}
// One is put back where one was; whether there was anything to go back to. What the address asks for goes first.
function go_on() {
    const g = kept_games().worlds[W.seed]; if (!g || ask.get('at') || told_tent() || ask.get('bench')) return false;
    set_mode(false); eye = g.at.slice(); yaw = g.yaw; pitch = g.pitch; if (g.sun !== null && !ask.get('sun')) { sun_h = clamp(g.sun, -0.12, 1.15); sun_moved = true; } me.steps = g.steps; me.far = g.far; tale.wake = -1; if (g.tent) pitch_tent(g.tent); else untold(); tale.time = g.time; tale.done = g.done;
    // (who flew and comes back on foot stands below where they were)
    if (g.feet || ask.get('mode') === 'run') { const [x, , z] = g.feet || g.at; set_mode(true); me.p = [clamp(x, 30 - HALF, HALF - 30), 0, clamp(z, 30 - HALF, HALF - 30)]; me.p[1] = g.feet ? Math.max(g.feet[1], land_at(me.p[0], me.p[2])) : surface_at(me.p[0], me.p[2]); eye = [me.p[0], me.p[1] + EYES, me.p[2]]; }
    went = true; $('again').hidden = false; return true;
}
$('again').onclick = () => { const k = kept_games(); delete k.worlds[W.seed]; try { localStorage.setItem(KEEP, JSON.stringify(k)); } catch (e) { } went = false; untold(); me.steps = me.far = 0; $('again').hidden = true; sun_h = 0.62; sun_moved = true; if (walking) { set_mode(false); place(); at_home(); } else place(); say('At the beginning'); };
setInterval(() => { if (alive && $('sheet').hidden) keep_game(); }, 4000); addEventListener('pagehide', keep_game); document.addEventListener('visibilitychange', () => { if (document.hidden) keep_game(); });
</script>
`
}
