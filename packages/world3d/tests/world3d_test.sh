#!/bin/sh
# packages/world3d — tests/check.nu, then the command: a small film made twice, a still,
# a script that is wrong, and the tools an agent sees.
# Run from the package dir:  ./tests/world3d_test.sh
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t world3d.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
no() { echo "FAIL $1"; exit 1; }
$NURL tests/check.nu "$WORK/check" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
"$WORK/check" 2>"$WORK/log" || { tail -5 "$WORK/log"; exit 1; }
$NURL src/main.nu "$WORK/world3d" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
$NURL examples/north/north.nu "$WORK/north" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
echo "ok   the command and the film's program are built"
for f in examples/*.toml; do "$WORK/world3d" check "$f" || no "$f"; done
echo "ok   the examples say nothing wrong"
cat >"$WORK/a.toml" <<'EOF'
[film]
size = [96, 64]
seconds = 0.5
paths = 4
[[things]]
shape = "box"
at = [0, 1, 0]
moves = [{ t = 0, turn = [0, 0, 0] }, { t = 0.5, turn = [0, 90, 0] }]
[sound]
wind = 1.0
EOF
"$WORK/world3d" render "$WORK/a.toml" "$WORK/a.mp4" >"$WORK/out" 2>"$WORK/log"
if grep -q 'no graphics card' "$WORK/log"; then echo "skip the film: no device"; exit 0; fi
grep -q ': 12 pictures$' "$WORK/out" || { cat "$WORK/out" "$WORK/log"; no "a film of half a second"; }
"$WORK/world3d" render "$WORK/a.toml" "$WORK/b.mp4" >/dev/null 2>&1
cmp -s "$WORK/a.mp4" "$WORK/b.mp4" || no "the same script gives the same film"
echo "ok   a film, and the same film again"
mkdir "$WORK/many"
"$WORK/world3d" render "$WORK/a.toml" "$WORK/many" >/dev/null 2>&1
[ "$(ls "$WORK/many" | wc -l)" -eq 12 ] || no "one picture a file"
"$WORK/world3d" still "$WORK/a.toml" "$WORK/a.png" --at 0.2 >/dev/null 2>&1 && [ -s "$WORK/a.png" ] || no "a still"
echo "ok   pictures as files, and a still"
printf '[film]\nsice = 3\n' >"$WORK/bad.toml"
"$WORK/world3d" check "$WORK/bad.toml" 2>"$WORK/out" && no "a script that is wrong is accepted"
grep -q "no 'sice' here" "$WORK/out" || no "a script that is wrong, without a reason"
echo "ok   a script that is wrong has a reason and an exit code"
cd "$WORK" || exit 1
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' \
    '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"world_check","arguments":{"script":{"film":{"fps":0}}}}}' \
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"world_still","arguments":{"script":"[film]\nsize = [96, 64]","paths":2,"width":96}}}' \
    '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"world_render","arguments":{"script":"[film]\nsize = [96, 64]","out":"../out.mp4"}}}' |
    ./world3d mcp >mcp.out 2>/dev/null
mkdir -p away; ln -sfn away escape.mp4
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' \
    '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
    '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"world_render","arguments":{"script":"[film]\nsize = [96, 64]\nseconds = 0.1","out":"escape.mp4"}}}' |
    ./world3d mcp >link.out 2>/dev/null
grep '"id":5' link.out | grep -q 'is a directory' && [ -z "$(ls -A away)" ] || no "a link leads an agent's pictures elsewhere"
for k in 0 9 8.5 x; do "$WORK/north" shot $k none.mp4 2>/dev/null && no "shot $k, which is not there"; done
[ ! -e none.mp4 ] || no "a file for a shot that is not there"
grep '"id":2' mcp.out | grep -q 'film.fps' || no "an agent is told what is wrong"
grep '"id":3' mcp.out | grep -q '"image/png"' || no "an agent gets a picture"
grep '"id":4' mcp.out | grep -q 'own directory' || no "an agent writes outside the directory"
echo "ok   what an agent sees"
# the viewer: a picture for us, none for a page of somebody else's
if command -v curl >/dev/null 2>&1; then
    port=$((20000 + $$ % 20000))
    ./world3d view a.toml --port "$port" >view.out 2>&1 &
    viewer=$!
    trap 'kill $viewer 2>/dev/null; rm -rf "$WORK"' EXIT
    for _ in $(seq 100); do curl -s -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.2; done
    ask() { curl -s -o /dev/null -m 60 -w '%{http_code}' "$@"; }
    [ "$(ask "http://127.0.0.1:$port/picture?q=0")" = 200 ] || no "the viewer's picture"
    [ "$(ask "http://127.0.0.1:$port/picture?q=86400")" = 200 ] || no "a moment after the film"
    [ "$(ask -H 'Sec-Fetch-Site: cross-site' "http://127.0.0.1:$port/picture?q=0")" = 403 ] || no "a page of another site gets a picture"
    [ "$(ask -H 'Host: other.example' "http://127.0.0.1:$port/picture?q=0")" = 403 ] || no "another name that leads here gets a picture"
    kill $viewer; wait $viewer 2>/dev/null
    echo "ok   the viewer, and who may look"
    # the page that flies (a world for it takes long without a graphics card: tests/check.nu packs a small one)
    ./world3d fly --port "$port" --seed 7 --name "worlds.example,b.example" >fly.out 2>&1 &
    viewer=$!
    for _ in $(seq 100); do curl -s -o fly.html "http://127.0.0.1:$port/" && break; sleep 0.2; done
    grep -q 'const SEED = 7;' fly.html || no "the page that flies"
    [ "$(ask "http://127.0.0.1:$port/world?seed=0")" = 400 ] || no "a world of no seed"
    [ "$(ask -H 'Sec-Fetch-Site: cross-site' "http://127.0.0.1:$port/world?seed=7")" = 403 ] || no "a page of another site gets a world"
    [ "$(curl -s -m 5 -w ' %{http_code}' "http://127.0.0.1:$port/world?seed=7")" = "none 202" ] || no "a world that nobody makes is said to be none"
    [ "$(ask -H 'Sec-Fetch-Site: cross-site' "http://127.0.0.1:$port/make?seed=7")" = 403 ] || no "a page of another site has a world made"
    # worlds are made one after the other, and the server answers meanwhile
    [ "$(ask -m 5 "http://127.0.0.1:$port/make?seed=7")" = 202 ] || no "a world is asked for"
    for k in 1 2 3 4 5 6 7 8 9 10; do last=$(ask -m 5 "http://127.0.0.1:$port/make?seed=10$k"); done
    [ "$last" = 503 ] || no "more worlds wait than there is room for"
    [ "$(ask -m 5 "http://127.0.0.1:$port/make?seed=7")" = 200 ] || no "a world that is being made is known"
    curl -s -m 5 "http://127.0.0.1:$port/world?seed=7" | grep -q '^making ' || no "which world is being made"
    [ "$(ask -m 5 "http://127.0.0.1:$port/")" = 200 ] || no "the page while a world is made"
    [ "$(ask "http://127.0.0.1:$port/ping")" = 200 ] || no "the way there and back"
    [ "$(ask -H 'Host: b.example' "http://127.0.0.1:$port/")" = 200 ] || no "a name that is told is not known"
    [ "$(ask -H 'Host: example' "http://127.0.0.1:$port/")" = 403 ] || no "a name that is not told is known"
    if command -v node >/dev/null 2>&1; then
        sed -n '/^<script>$/,/^<\/script>/p' fly.html | sed 's/^<\/*script>.*//' >fly.js
        node --check fly.js || no "the page's script does not parse"
        # (the page's scripts share their names, and of two functions of one name the later one takes the place of the other)
        twice=$(sed -n 's/^\(async \)\{0,1\}function \([A-Za-z_0-9]*\).*/\2/p' fly.js | sort | uniq -d)
        [ -z "$twice" ] || no "two functions of one name: $twice"
        # what the optimal settings take away first is what is far, and the sharpness last
        { echo "const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), devicePixelRatio = 3;"; sed -n '/^function levels(q) {/,/^}/p' fly.js; cat <<'JS'
const names = ['wood', 'trees', 'water', 'grass', 'floor', 'dots', 'scale'], half = {}, all = levels(1), none = levels(0); let was = all;
for (let k = 1000; k >= 0; k--) { const v = levels(k / 1000); for (const n of names) { if (!(v[n] > 0) || v[n] > was[n] + 1e-9) throw new Error(n + ' does not fall with the rest at ' + k); if (!(n in half) && v[n] < all[n] * 0.999) half[n] = k; } was = v; }
if (!(half.wood > Math.max(half.trees, half.water) && Math.min(half.trees, half.water) > Math.max(half.grass, half.floor) && Math.min(half.grass, half.floor) > half.dots && half.dots > half.scale)) throw new Error('the order in which things fall: ' + JSON.stringify(half));
if (levels(0.25).scale !== 1 || names.some(n => n !== 'scale' && levels(0.25)[n] > none[n])) throw new Error('the picture is blurred while there is something far to take away');
if (all.trees < 2 * levels(0.55).trees || none.trees > 30) throw new Error('not much between all and nothing');
JS
        } >levels.js
        node levels.js || no "the optimal settings"
        # the screen's pace, where the browser tells the time in coarse steps, or gives two pictures one time
        { echo 'let times = [], at = 0; const next_picture = async () => times[at++ % times.length] + 1e5 * Math.floor((at - 1) / times.length);'; grep '^async function screen_pace' fly.js; cat <<'JS'
(async () => { for (const [name, step, real, least, most] of [['a fine clock', 0.01, 1000 / 60, 16, 17.4], ['120 Hz', 0.01, 1000 / 120, 8, 8.7], ['steps of 16.7 ms', 16.667, 1000 / 60, 16, 17.4], ['two at one time', 16.667, 1000 / 120, 8, 17.4], ['a clock that stands', 1e9, 1000 / 60, 16, 17.4]]) { times = Array.from({ length: 400 }, (_, k) => Math.floor(k * real / step + 1e-6) * step); at = 0; for (let k = 0; k < 20; k++) { const p = await screen_pace(); if (!(p >= least && p <= most)) { console.error('Error: ' + name + ': a pace of ' + p); process.exit(1); } } } })();
JS
        } >pace.js
        node pace.js 2>pace.err || { grep '^Error' pace.err; no "the screen's pace"; }
        # what the land is said to hide has no free way to the eye, from where it was asked nor a little beside it
        { cat <<'JS'
const N = 1025, SIZE = 4096, HALF = SIZE / 2, H = new Float32Array(N * N); let luck = 3; const rnd = () => { luck = (Math.imul(luck, 1664525) + 1013904223) >>> 0; return luck / 4294967296; }; const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const waves = Array.from({ length: 24 }, (_, k) => { const l = 2200 / (1 + k * 0.9), a = rnd() * 6.28; return [Math.cos(a) / l * 6.28, Math.sin(a) / l * 6.28, rnd() * 6.28, l * 0.045]; }); for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) { const x = (i / (N - 1) - 0.5) * SIZE, z = (j / (N - 1) - 0.5) * SIZE; let h = 0; for (const [a, b, c, d] of waves) h += d * Math.sin(a * x + b * z + c); H[j * N + i] = h; } let eye = [0, 0, 0];
JS
          grep '^const reads = \|^const long = ' fly.js; sed -n '/^const LOWS = /,/^function cut(/p' fly.js | sed '$d'; echo 'lay();'; cat <<'JS'
let asked = 0, hid = 0; for (let k = 0; k < 400; k++) { const x = (rnd() - 0.5) * 3600, z = (rnd() - 0.5) * 3600; eye = [x, reads(H, x, z) + [1.7, 8, 40][k % 3], z];
    for (let b = 0; b < 30; b++) { const s = [64, 128, 256][b % 3], x0 = Math.floor(rnd() * SIZE / s) * s - HALF, z0 = Math.floor(rnd() * SIZE / s) * s - HALF; let y1 = -1e9; for (let j = 0; j <= 16; j++) for (let i = 0; i <= 16; i++) y1 = Math.max(y1, reads(H, x0 + s * i / 16, z0 + s * j / 16)); y1 += 1; asked++; if (!hidden('boxes', 30 * k + b, x0, z0, x0 + s, z0 + s, y1)) continue; hid++;
        const from = [eye[0] + (rnd() - 0.5) * 0.6, eye[1] + rnd() * 0.3, eye[2] + (rnd() - 0.5) * 0.6]; for (let j = 0; j <= 8; j++) for (let i = 0; i <= 8; i++) { const X = x0 + s * i / 8, Z = z0 + s * j / 8, Y = reads(H, X, Z), d = Math.hypot(X - from[0], Z - from[2]); let free = true; for (let t = 4; t < d - 4 && free; t += 4) { const f = t / d; if (reads(H, from[0] + (X - from[0]) * f, from[2] + (Z - from[2]) * f) > from[1] + (Y - from[1]) * f) free = false; } if (free) throw new Error('hidden, and to be seen: ' + JSON.stringify([from, X, Y, Z])); } } }
if (hid < asked * 0.1) throw new Error('hardly anything is hidden: ' + hid + ' of ' + asked);
// a ridge all round with openings of twelve metres: whoever looks through one sees what is behind it
for (const turn of [0, 0.012, 0.3, 0.78, 1.9]) { const s = Math.sin(turn), c = Math.cos(turn); for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) { const x = (i / (N - 1) - 0.5) * SIZE, z = (j / (N - 1) - 0.5) * SIZE, r = Math.hypot(x, z), beside = Math.abs(x * c - z * s); H[j * N + i] = Math.min(100, Math.max(0, Math.min(100 - Math.max(0, 1100 - r, r - 1500), (beside - 6) * 6))); }
    lay(); eye = [0, 1.7, 0]; kept.clear(); gone.fill(1e9); const X = s * 1800, Z = c * 1800; for (const w of [64, 128, 256]) { const x0 = Math.floor(X / w) * w, z0 = Math.floor(Z / w) * w; if (hidden('gap', w, x0, z0, x0 + w, z0 + w, 0)) throw new Error('an opening in a ridge is not seen, at ' + turn + ', ' + w + ' m'); }
    let behind = 0; for (let k = 0; k < 64; k++) { const a = turn + 0.15 + k * 0.045, x = Math.sin(a) * 1800, z = Math.cos(a) * 1800; if (hidden('ridge', k, x - 32, z - 32, x + 32, z + 32, 0)) behind++; } if (behind < 50) throw new Error('a ridge hides only ' + behind + ' of 64'); }
// …and from high up, straight down on flat land
H.fill(0); lay(); for (const high of [300, 1000, 3500]) for (const x of [0, 123, 400, 1500]) { eye = [0, high, 0]; kept.clear(); gone.fill(1e9); if (hidden('down', 0, x, -5, x + 138, 133, 26)) throw new Error('flat land is hidden from ' + high + ' m up, ' + x + ' m off'); }
// …and out of the corner of an eye that stands near a large square: a ridge close round it, open towards one place in the square
for (const [ex, ez, size] of [[200, -260, 1024], [-300, 180, 1024], [-230, 300, 1024], [700, -250, 1024]]) for (const [gx, gz] of [[1, 1], [size - 1, 1], [1, size - 1], [size / 2, 3]]) { const r1 = Math.hypot(gx - ex, gz - ez); if (r1 < 230) continue; const s = (gx - ex) / r1, c = (gz - ez) / r1;
    for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) { const x = (i / (N - 1) - 0.5) * SIZE - ex, z = (j / (N - 1) - 0.5) * SIZE - ez, r = Math.hypot(x, z), beside = x * s + z * c > 0 ? Math.abs(x * c - z * s) : 1e9; H[j * N + i] = Math.min(60, Math.max(0, Math.min(60 - 2 * Math.max(0, 100 - r, r - 180), (beside - 6) * 6))); }
    lay(); eye = [ex, 1.7, ez]; kept.clear(); gone.fill(1e9); if (hidden('near', 0, 0, 0, size, size, 0)) throw new Error('a place at the rim of a large square is not seen: ' + [ex, ez, size, gx, gz]); }
JS
        } >hides.js
        node hides.js 2>hides.err || { grep '^[A-Za-z]*Error' hides.err; no "what hills hide"; }
        # a game that was kept: one is where one was, and nothing that somebody wrote there instead does harm
        { cat <<'JS'
const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), HALF = 4096, EYES = 1.6, W = { seed: 7 }, made = {}, $ = id => made[id] = made[id] || { hidden: true }, land_at = () => 5, say = () => {}, place = () => { eye = [1, 2, 3]; }, at_home = () => {}, setInterval = () => {}, addEventListener = () => {}, document = { addEventListener: () => {} }, ask = new Map(), fit = { busy: false }, surface_at = () => 5; let store = {}, went = true, bench = null, stopped = false, alive = true, walking = false, eye = [10.123, 20, 30], yaw = 7, pitch = 0.2, sun_h = 0.3, sun_moved = false; const me = { p: [10, 5, 30], steps: 12, far: 99.6 }, set_mode = on => { if (on !== walking) { walking = on; if (on) me.p = [eye[0], eye[1] - EYES, eye[2]]; else eye[1] = 99; } }, localStorage = { getItem: k => store[k] ?? null, setItem: (k, v) => { store[k] = v; } };
JS
          grep "^const KEEP = " fly.js; sed -n '/^function keep_game/,/^}/p; /^function go_on/,/^}/p' fly.js; cat <<'JS'
const sure = (ok, what) => { if (!ok) throw new Error(what); }; walking = true; keep_game(); const again = () => { eye = [0, 0, 0]; yaw = 0; walking = false; me.p = [0, 0, 0]; me.steps = 0; sun_h = 0.62; went = false; }; again(); sure(go_on() && walking && me.p[0] === 10 && me.p[2] === 30 && Math.abs(Math.sin(yaw) - Math.sin(7)) < 0.01 && sun_h === 0.3 && me.steps === 12, 'one is not where one was: ' + JSON.stringify([eye, yaw, me]));
sure(went, 'who goes on and chooses to run begins at the hut'); again(); ask.set('sun', '0.9'); sun_h = 0.9; sure(go_on() && sun_h === 0.9, 'the hour in the address is not heeded'); ask.delete('sun');
me.p = [10, 18.5, 30]; walking = true; keep_game(); again(); sure(go_on() && me.p[1] === 18.5, 'who swam or fell is elsewhere: ' + me.p);
walking = false; eye = [10, 40, 30]; keep_game(); again(); sure(go_on() && !walking && eye.join() === '10,40,30', 'who flew is elsewhere: ' + eye); again(); walking = true; ask.set('mode', 'run'); sure(go_on() && walking && me.p.join() === '10,5,30' && eye[0] === 10, 'who flew and comes back on foot is elsewhere: ' + [me.p, eye]); ask.delete('mode'); walking = false; went = true;
for (let k = 0; k < 40; k++) { W.seed = 100 + k; keep_game(); } sure(Object.keys(kept_games().worlds).length === 12, 'every world is kept for ever'); W.seed = 7;
for (const bad of ['', '{', 'null', '7', '[]', '{"worlds":7}', '{"worlds":{"7":null}}', '{"worlds":{"7":{}}}', '{"worlds":{"7":{"at":["a",1,2],"yaw":0,"pitch":0}}}', '{"worlds":{"7":{"at":[1e9,1,2],"yaw":0,"pitch":0}}}', '{"worlds":{"7":{"at":[1,2,3],"yaw":null,"pitch":0}}}', '{"worlds":{"7":{"at":[1,2],"yaw":0,"pitch":0}}}', '{"last":{"toString":null},"worlds":{}}']) { store = { 'world3d game': bad }; eye = [1, 1, 1]; yaw = 0; if (go_on() || eye.join() !== '1,1,1') throw new Error('a broken game is taken up: ' + bad + ' ' + eye); }
for (const odd of ['"steps":{"toString":null}', '"far":{"toString":null}', '"when":{"toString":null}', '"sun":"x"', '"feet":[1]', '"feet":{}']) { store = { 'world3d game': '{"worlds":{"7":{"at":[1,2,3],"yaw":0,"pitch":0,' + odd + '},"8":null,"9":7}}' }; again(); sure(go_on() && eye.join() === '1,2,3' && me.steps === 0 && Number.isFinite(me.far), 'a game with an odd part is not gone on with: ' + odd); went = true; keep_game(); sure(Object.keys(kept_games().worlds).join() === '7', 'what is broken is kept: ' + store['world3d game']); }
JS
        } >kept.js
        node kept.js 2>kept.err || { grep '^[A-Za-z]*Error' kept.err; no "a game that was kept"; }
        # somebody on made-up land: what falls comes to rest, and what runs can jump
        { cat <<'JS'
const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), step = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }, dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], unit = a => { const l = Math.hypot(...a); return a.map(v => v / l); };
const HALF = 5000, Q = 0, houses = [], stick = { x: 0, y: 0, rise: 0, go: [0, 0, 0] }, pads = () => {}, map_open = () => false, reads = (q, x, z) => wet(x, z), soil_at = () => [0, 0]; let wet = () => -1000, land = () => 0, land_at = (x, z) => land(x, z), eye = [0, 0, 0], yaw = Math.PI / 2, pitch = 0, keys = {}, time = 0, under = 0, walking = true; const ahead = () => [1, 0, 0]; let heard = []; const step_sound = (what, loud) => heard.push([what, loud]), underfoot = () => 'moss', breath_sound = () => {}, grunt = hard => heard.push(['grunt', hard]);
JS
          sed -n '/^const TALL = /,/^\/\/ (the right button jumps)/p' fly.js; cat <<'JS'
let stems = [], beams = []; around = () => ({ x: 0, z: 0, trunks: stems, rocks: [], logs: beams, boards: [] });
const go = (x, k) => { Object.assign(me, { p: [x, land(x, 0), 0], v: [0, 0, 0], on: true, slip: false, fell: false, swim: false, leap: false, down: 0, hurt: 0, asked: 0, off: 1 }); keys = k; }, run = (s, each) => { for (let t = 0; t < s; t += 1 / 60) { walk(1 / 60); if (each && each(t)) return t; } return Infinity; }, sure = (ok, what) => { if (!ok) throw new Error(what + ': ' + JSON.stringify(me)); };
// down 170 m of 60 degrees, and out onto the flat
land = x => x < 0 ? 170 : x < 100 ? 170 - 1.7 * x : 0; go(-12, { KeyW: 1, ShiftLeft: 1 }); sure(run(60, () => me.p[1] < 1) < 60, 'nobody came down'); keys = {}; const foot = me.p[0];
const rest = run(60, () => me.on && Math.hypot(...me.v) < 0.1); sure(rest < 4 && me.p[0] - foot < 20, 'one slides on over flat land for ' + rest + ' s and ' + (me.p[0] - foot) + ' m'); sure(run(5, () => !me.slip && !me.fell && me.down === 0) < 5, 'one stays down');
// on the flat nothing goes on falling
land = () => 0; go(0, {}); me.v = [20, -40, 0]; me.slip = true; run(1); sure(Math.abs(me.v[1]) < 1e-6, 'one falls into flat land');
// with the legs still going one is up again, and can jump
go(0, { KeyW: 1, ShiftLeft: 1 }); me.v = [4, 0, 0]; me.slip = true; run(2); sure(!me.slip && me.v[0] > 5, 'running on, one never gets a hold again');
// a jump: a tenth more than somebody fit does, from standing and from a run, and asked for a moment too early
let top = 0; go(0, {}); me.leap = true; run(1, () => { top = Math.max(top, me.p[1]); }); sure(top > 0.55 && top < 0.66, 'a jump of ' + top + ' m');
go(0, { KeyW: 1, ShiftLeft: 1 }); run(2); let from = me.p[0]; me.leap = true; walk(1 / 60); run(2, () => me.on); sure(me.p[0] - from > 3.5 && me.p[0] - from < 4.6, 'a jump from a run of ' + (me.p[0] - from) + ' m');
go(0, {}); me.p[1] = 0.25; me.on = false; run(0.15); me.leap = true; walk(1 / 60); let again = false; run(0.3, () => { if (me.v[1] > 2) again = true; }); sure(again, 'a jump asked for just before landing is lost');
// four metres hurt, one does not
go(0, {}); me.p[1] = 1; me.on = false; run(1); sure(me.down === 0 && !me.fell, 'one metre throws one over'); go(0, {}); me.p[1] = 6; me.on = false; run(1.3); sure(me.down > 0 || me.fell, 'six metres are nothing');
// whom a trunk stops on a steep slope gets up there, too, and can go round it
for (const steep of [0.85, 0.9, 1.3]) { land = x => -steep * x; stems = [[10, 0, 0.3, 1e4]]; go(0, {}); me.p[1] = 6; me.on = false; me.v = [2, 0, 0]; run(30); sure(!me.fell && me.down === 0, 'one lies against a trunk for ever on a slope of ' + steep); const z = me.p[2]; keys = { KeyD: 1 }; run(10); sure(Math.abs(me.p[2] - z) > 1, 'one cannot get away from a trunk on a slope of ' + steep); } stems = [];
// nor does a stream that carries one keep one down, and who swims into a trunk does not fall over
land = x => -0.2 * x; wet = x => 1 - 0.2 * x; go(0, {}); me.p[1] = 20; me.on = false; me.v = [5.4, 0, 0]; run(20); sure(!me.fell && me.down === 0, 'one lies in a stream for ever'); keys = { KeyD: 1 }; const side = me.p[2]; run(10); sure(Math.abs(me.p[2] - side) > 2, 'one cannot get out of a stream');
stems = [[10, 0, 0.3, 1e4]]; wet = x => 1.2 - 0.2 * x; go(0, {}); me.p[1] = 20; me.on = false; me.v = [5.4, 0, 0]; run(30); sure(!me.fell && me.down === 0, 'one lies for ever where a stream holds one against a trunk'); stems = [];
land = () => -5; wet = () => 0; stems = [[3, 0, 0.3, 1e4]]; go(0, {}); me.p[1] = -1.5; me.on = false; me.swim = true; me.v = [20, 0, 0]; run(1); sure(me.swim && !me.fell, 'one lies while swimming'); stems = []; wet = () => -1000;
// over a sharp edge one goes on one's feet, and can jump until just after it
for (const k of [1.3, 3, 6]) for (const fast of [0, 1]) { land = x => x < 0 ? 0 : -k * x; go(-3, { KeyW: 1, ShiftLeft: fast }); sure(run(5, () => me.p[0] > 0) < 5 && !me.fell && !me.slip, 'one falls over before an edge of ' + k + (fast ? ', running' : ', walking')); run(0.04); me.leap = true; const y = me.p[1]; let up = false; run(0.1, () => { if (me.v[1] > 2) up = true; }); sure(up, 'no jump just after an edge of ' + k + (fast ? ', running' : ', walking')); }
// steps: long ones at a run, and quiet ones, low, when one sneaks; who runs into a trunk is heard to
land = () => 0; for (const [name, k, fast, slow, quick] of [['a walk', { KeyW: 1 }, 1.6, 1.4, 1.8], ['a run', { KeyW: 1, ShiftLeft: 1 }, 5.4, 2.0, 2.6], ['sneaking', { KeyW: 1, KeyC: 1 }, 0.8, 0.9, 1.3]]) { go(0, k); run(2); const s = me.steps, x = me.p[0]; heard = []; me.heard = 0; run(10); const rate = (me.steps - s) / 10, v = (me.p[0] - x) / 10; sure(Math.abs(v - fast) < 0.15 && rate > slow && rate < quick, name + ': ' + v + ' m/s, ' + rate + ' steps a second'); sure(heard.length === me.steps - s, name + ': steps that are not heard'); if (name === 'sneaking') sure(me.heard < 3 && eye[1] < 1.2, 'sneaking is loud, or upright'); else sure(me.heard > 8 && eye[1] > 1.5, name + ' is not heard'); }
go(0, {}); run(1); heard = []; stems = [[3, 0, 0.3, 1e4]]; go(0, { KeyW: 1, ShiftLeft: 1 }); run(2); sure(heard.some(h => h[0] === 'grunt'), 'one runs into a trunk without a sound'); stems = [];
// a trunk that hangs is gone under, and who jumps beneath it knocks against it; one that lies is stepped over
for (const over of [1.3, 1.5, 1.62, 1.9]) { beams = [[-9, over, 0, 1, 0, 18, 0, 0.13, 0.13, 1]]; go(0, {}); me.leap = true; let top = 0, jerk = 0; for (let k = 0; k < 90; k++) { const y = me.p[1]; walk(1 / 60); top = Math.max(top, me.p[1]); jerk = Math.max(jerk, Math.abs(me.p[1] - y)); } sure(top < over - 0.13 - 1.0 && jerk < 0.12 && me.p[1] < 0.01 && me.on, 'who jumps under a trunk ' + over + ' m up gets to ' + top + ' m, by ' + jerk + ' m in one picture'); }
beams = [[3, 0.15, -9, 0, 1, 18, 0, 0.2, 0.2, 1]]; go(0, { KeyW: 1 }); let step_ = 0; for (let k = 0; k < 300; k++) { walk(1 / 60); step_ = Math.max(step_, me.p[1]); } sure(me.p[0] > 4 && step_ > 0.25 && step_ < 0.45, 'a trunk that lies is not stepped over: ' + [me.p[0], step_]);
// one that is bent is met where it is seen
beams = [[-4, 0.15, 0, 1, 0, 8, 0, 0.13, 0.13, 1, [0, 0.2, 0.4, 0.2, 0]]]; go(0, {}); for (const [x, z, met] of [[0, 0.4, true], [0, 0, false], [-2, 0.2, true], [-2, 0.45, false], [-3.9, 0, true], [1, 0.3, true]]) sure(footing(x, z)[1] === met, 'a bent trunk is ' + (met ? 'not ' : '') + 'met at ' + [x, z]); beams = [];
// and rolling land is run over without falling
land = x => 1.2 * Math.sin(x / 4); go(0, { KeyW: 1, ShiftLeft: 1 }); run(40, () => { sure(!me.fell, 'one falls over on rolling land'); }); sure(me.p[0] > 120, 'rolling land holds one back');
JS
        } | sed 's/^function around(/var around = function (/' >falls.js
        node falls.js 2>falls.err || { grep '^Error' falls.err; no "going on foot"; }
    fi
    kill $viewer; wait $viewer 2>/dev/null
    echo "ok   the page that flies"
fi
