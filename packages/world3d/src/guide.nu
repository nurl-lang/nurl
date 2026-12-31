// world3d/guide.nu — what a script may say, for people and for agents.

@ script_guide → s {
    ^ `A script is TOML (or the same as JSON). Every key may be left out. Unknown keys are errors.
Places are [x, y, z] in metres: +X right, +Y up, -Z away from a camera that looks ahead.
Angles are degrees. Colours are "#rrggbb" (as on a screen) or [r, g, b] in linear light.

[film]     size = [1920, 1080]  fps = 24  seconds = 5  paths = 128 (a pixel; 32 to look, 256 to keep)
           quality = 17 (1 best … 51)  shutter = 0.5 (0: no motion blur)  moments = 4  depth = 8
[look]     exposure = 0 (stops, on top of what is measured)  auto = true  contrast  saturation  warmth (-1 … 1)
           bloom = 0.035  vignette  grain  smooth = 4 (0: leave the noise)
[sky]      color = "#…", or a real sky: sun = [height, direction] (direction 0 is ahead, 90 right)
           haze = 2 (1 clear … 10 thick)  clouds = { cover = 0.4, base = 1200, top = 3000, wind = [8, 0, 3], seed, density, size }
           mist = { density = 0.002, base = 0, depth = 30 }  stars = 1  aurora = 0 (1 strong; the sun below -6)
           moves = [{ t = 0, sun = [10, 0] }, { t = 5, sun = [-4, 5] }]   also haze, cover, mist, aurora
[world]    a land with water, woods and all that grows, made from numbers. Then [0, 0, 0] is the ground at the view that
           was found, -Z is where it looks, and the sun's direction is told from there.
           seed = 1  view = "lake" | "ridge" | "river" | "clearing"  nth = 0 (the best of its kind)  autumn = 0 … 1
           snow = 760 (lies above this height; -1000: everywhere)  trees = 420 (the tree line)  relief = 900  peaks  hills  rivers
           wind = [2, 0, 0.7] (plants sway)  wave = 0.006 (0.002 a mirror, 0.02 rough)  clear = 9 (m without trees round the camera)
           Without [camera] from, the picture is the view itself. A world takes half a minute to make.
[materials.NAME]
           base  metallic (0 or 1)  rough (0 mirror … 1 dull)  picture = "x.png"  normals = "n.png"  tile
           glass = colour at a metre's depth, ior = 1.5, thin = true for a pane;  emit = [r, g, b] shines (1 … 100)
           coat = 1 lacquer (coat_rough = 0.03)  sheen = cloth  aniso = brushed metal  leaf = 0.4 lets light through  two_sided  spec = 1
[[things]] name  shape = "box" | "sphere" | "plane" | "cylinder" | "cone" | "torus"  size (one number or three; across)
           or model = "file" (glb, gltf, obj, fbx, usd, stl, ply, 3mf, dae, splat), its animations run by themselves
           material = NAME  at  turn = [x, y, z]  scale  detail = 64  of = NAME (moves along with that thing)  hidden
           moves = [{ t = 0, at = […], turn = […], scale = […] }, …]     smooth between the moments
           falls = true: a shape or a model that falls, rolls and knocks others over, for the length of the film;
           speed = [x, y, z] m/s  spin (degrees a second)  density = 700 (kg/m³)  friction = 0.6  bounce = 0.25
           stands = true: it stops what falls (a floor, a wall); land does so by itself.  on_land = true: at's height is over the land
           A cylinder and a cone stand on their place; a box, a ball and a ring are around it. A torus lies flat.
[[lights]] kind = "point" | "spot" | "panel" | "sun"  at  to  color  power (point, spot: candela; panel: radiance;
           sun: 20 is noon)  size (radius, m: soft shadows)  angle (spot)  w  h (panel)
[camera]   from  to  fov = 40  lens = 0 (aperture radius in m; 0.02 blurs what is far from the focus)
           focus (m; without it what the camera looks at is sharp)  blades  moves = [{ t, from, to, fov, focus, lens }, …]
           on_land = true: heights are over the land below the camera, so 1.6 walks through a world
[[fires]]  a camp fire with stones, logs, smoke and sparks (eight at most): at (it stands on the land)  size = 1 (flames a metre high)  seed
[[falling]] kind = "snow" | "rain" | "leaves"  count  box = [16, 8, 16] (round the camera, m)  wind = [1, 0, 0.3]
[sound]    wind  leaves  stream  fire  birds: how loud, 0 … 1  file = "x.wav" laid under them  room = 0.15 (echo)  fade = [in, out]
           notes = [{ at, long = 3, hz, loud = 0.1, pan = -1 … 1, pad = true for strings }, …]

A picture that works has one strong light (a low sun, a lamp), something near and something far, and materials that
differ in roughness. Look at a still first (few paths, small), change the script, look again; then render the film.
`
}
