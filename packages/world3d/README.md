# world3d

Worlds, and films of them: from a script of a few lines, from a NURL program, or by
an agent over MCP. Land, woods, water, weather, fire, things that fall, and the
sound of it all come from numbers; models come from files. Light is followed path by
path, and the film is written as H.264 with AAC sound in MP4.

**Requires:** NURL 0.109.0 or later. An NVIDIA card draws; without one the CPU does,
much slower, and needs a C++ compiler.

## From a script

```toml
[film]
seconds = 6

[sky]
sun = [28.0, -50.0]             # height and direction, degrees
clouds = { cover = 0.3 }

[materials.brass]
base = [0.9, 0.68, 0.32]
metallic = 1.0
rough = 0.22

[[things]]
shape = "box"
size = [40.0, 0.2, 40.0]
at = [0.0, -0.1, 0.0]
stands = true

[[things]]
shape = "sphere"
at = [0.0, 3.0, 0.0]
material = "brass"
falls = true

[camera]
from = [3.5, 1.7, 7.5]
to = [0.0, 0.7, 0.0]
```

```
world3d still  film.toml look.png --at 2 --quick    one picture, small and fast
world3d view   film.toml                            go through it in the browser
world3d check  film.toml                            what is wrong with it, and where
world3d render film.toml film.mp4                   the film (a directory: one PNG a picture)
world3d fly    --seed 7                             fly through a made world, in real time
world3d guide                                       everything a script may say
world3d convert in.fbx out.glb                      one model format into another
world3d mcp                                         serve agents over stdin and stdout
```

`world3d guide` is the whole language on one page. A key that is not known is an
error that says where it stands and what could stand there. JSON of the same shape
works too. With `[world]` a script has a land of its own:

```toml
[world]
seed = 7
view = "lake"
autumn = 0.8

[[fires]]
at = [0.0, 0.0, -1.2]
```

`examples/` has more: [lamps.toml](examples/lamps.toml),
[skittles.toml](examples/skittles.toml), [camp.toml](examples/camp.toml).

## In real time

`world3d fly` makes a world of its own from a seed (any, without one) and opens it in the
browser as a game would: eight kilometres by eight of mountains, rivers, lakes and well
over a million trees, with more mountains beyond.

| | |
|---|---|
| mouse | looks |
| W A S D, arrows | fly |
| Space, C; Page Up, Page Down | up, down |
| Shift | fast |
| wheel | sets the speed |
| `[`, `]` | the time of day |
| R | goes on foot, and back to flying |
| M | the map |
| P | saves what is seen as a PNG, as sharp as the screen, with nothing over it |
| F | shows and hides the numbers: what a picture takes, how long the way to the server and back is, how the world came |

Flying, one goes through trees but not through the ground. On foot (`R`, or Run on the page;
`?mode=run`; who begins so wakes in a tent) one is 1.70 m tall and has weight: W A S D walk, Shift runs, the right mouse button
or Space jumps: 60 cm up from standing, and some four metres on from a run, a tenth more than somebody fit does.
Feet hold on slopes up to some 43 degrees. Slowly, on hands and feet, one gets up earth of 69 degrees and rock of 51,
and over what is as high as one's breast; who comes down such places at a run slides, and off a cliff one falls.
Nobody dies of it: after more than some four metres, or a fast slide, one lies where the ground has
taken the speed, and gets up after a while, later the harder it was. Trunks and stones are in the way; what has
fallen is stepped over, and what hangs in a neighbour gone under. C, held, sneaks: animals hear steps, from two
metres off when one sneaks and from over twenty at a run. N turns the sound off. In water one wades, then swims; C, or swimming
where one looks, dives.

Who begins on foot wakes in a tent. One road leads out of these woods; it comes in over an edge of the land and ends where
lorries turn, two to four kilometres away. M is the map (wheel, + and − or two fingers make it larger), K the compass
(wheel or a finger turn its dial), and the map does not say where one is. `?seed=…&mode=run&tent=x,z,90` puts the tent at a place, its door to the east.

"From a map" makes a land of the picture of a topographic map with contours every five metres, drawn like the Finnish
Maastokartta, 0.7 to 8.2 km across. Large stones lie where it has marks for them, and nobody gets up what it draws as a
cliff. The picture is kept by the server, in the folder that `--maps` names, and its world
has a link that can be given on. What lies beyond the picture, where it is not square, is its mirror image.


The map is a topographic one at 1:25 000 (four centimetres of the screen are a kilometre): contours
every 5 m, a thick one every 20, water, woods, mires, cliffs, large stones and stony ground, and names for the larger
hills and lakes. A land out of somebody's map has the heights of that. Where one
stands is not on it.

A phone has a stick on the glass for the left thumb: it flies where one looks, back and sideways, the faster
the further it is pushed. The right thumb looks around, drawn over the picture from anywhere, and from
the buttons for up and down too. On a game pad the left stick flies and the right one looks, with R2
and L2 to go up and down and L1 or R1 fast.

The name of a saved picture has the seed and the place; `?seed=…&at=…` in the address goes back
there. Who comes again goes on where they were: that is kept in their own browser alone. "Distances" on the page sets how far trees are drawn in full, how far woods are whole, how far
there is grass, and how sharp the picture is.

"Optimal settings" sets all of that, and more, by the machine: on the first visit, and whenever the
button is pressed, the page spends some seconds drawing where there is most to draw, and keeps the
most that leaves 60 pictures a second. What it takes away on a weaker machine is what is far: first the
woods on the hills, then trees and water plants, then grass and the forest's floor, and only when
nothing of that is left the sharpness of the picture. What is near stays as it is. Where all of it
fits, on a strong phone as on a strong card, there is all of it, and as many pictures as the screen
shows if it can keep up with that. While one is there, a machine that grows hot loses some of what is
far and gets it back once it has cooled. A slider moved by hand turns it off.

The page needs WebGL 2 and draws all of it itself. The server makes a world once, sends it in one
piece of some 22 MB and keeps the last three. A world takes some 18 s to make on an RTX 4090.

On a GeForce GTX 970 at 1920 × 1080 the optimal settings keep 60 pictures a second with trees in full to
some 125 m and whole woods to a kilometre and a half; an RTX 4090 shows all there is at 3840 × 2160. What hills
hide is not drawn, nor what lies behind one's back. A card with time to spare lays each
picture over the last ones, which takes the flicker out of thin twigs.

`fly_pack` in `src/fly.nu` gives the same world as bytes to a game with a page of its own,
and `fly_wire` what this page is sent; in the page `land_at(x, z)` and `surface_at(x, z)` are the
heights to stand on.

## From NURL

```toml
[dependencies]
world3d = "^0.6"
scene3d = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `deps/world3d/src/studio.nu`

@ main → i {
    : ~ Scene sc ( scene_new `ball` )
    : i gold ( scene_material sc ( material_new `gold` ( v3 1.0 0.71 0.29 ) 1.0 0.2 ) )
    : i ball ( scene_put sc `ball` ( mesh_at ( scene_mesh sc ( mesh_of_part `ball` ( shape_sphere 1.0 96 ) gold ) ) ) ( v3_zero ) )
    : i cam ( scene_put sc `camera` ( camera_at ( scene_camera sc ( camera_new `camera` 0.7 ) ) ) ( v3 0.0 0.0 6.0 ) )
    = . sc sky ( sky_physical ( v3 1.0 0.5 0.6 ) 2.0 )
    : ~ Studio st ?? ( studio_open `ball.mp4` ( shot_new ) 0 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    : !v String done ( studio_shot st sc 4.0 \ inout Scene s inout Look l f t → i {
        ( scene_place s ball ( aff_move ( v3 0.0 ( float_abs ( float_sin * 3.0 t ) ) 0.0 ) ) )
        ^ cam
    } )
    ?? done { T _ → {} F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ^ ?? ( studio_close st ) { T _ → 0 F _ → 1 }
}
```

| | |
|---|---|
| `src/studio.nu` | a film shot by shot: the scene is asked for anew at every moment the shutter is open |
| `src/land.nu` | a place in a made world: lake, ridge, river or clearing |
| `src/living.nu` | a camp fire with sparks; snow, rain and leaves |
| `src/falls.nu` | things of a scene that fall, roll and knock each other over |
| `src/sound.nu` | wind, leaves, streams, fire, birds, notes, a room's echo |
| `src/script.nu` | scripts |
| `src/fly.nu` | a made world as lists of numbers for a graphics card |
| `src/fly_wire.nu` | the same, made small for a network |
| `src/fly_page.nu`, `src/fly_light.nu` | the page that draws it, and its shaders |
| `src/built.nu` | the hut, the lean-to, the boat, the boards |
| `src/fly_walk.nu` | going there on foot |
| `src/fly_map.nu` | its map |
| `src/fly_fit.nu` | how much of it a machine can draw |
| `src/fly_fallen.nu` | what has fallen in its woods |
| `src/fly_beasts.nu` | who lives there |
| `src/fly_sound.nu` | what one hears there |
| `src/fly_kept.nu` | going on where one was, kept in the browser |
| `src/fly_tale.nu` | the tent one wakes in, and the road to be found |
| `src/fly_hold.nu`, `src/hand.nu` | the compass, and the hand that holds it |
| `src/mapped.nu` | lands out of maps that people bring, and where those are kept |

The packages under it stand on their own: `scene3d` (the scene), `pathtrace` (light),
`model3d` (files), `worldgen` (land and plants), `physics3d`, `fluid3d`, `video`,
`audio`.

[examples/north](examples/north/north.nu) is a film of 68 seconds in one file: a day in
the north, from northern lights to northern lights.

## For agents

`world3d mcp` has four tools: `world_guide`, `world_check`, `world_still` (the picture
comes back in the answer) and `world_render`. Films are written, and pictures, models
and sounds that a script names are read, only in the directory the server runs in and
below it.

`world3d view` answers pages of its own alone: a page of another site gets no picture.
It serves this machine unless `--host` says otherwise, and asks nobody for a password;
from another machine it is opened by its address in numbers, or by a name that
`--name` tells it (as behind a proxy).

## The same again

One script gives one film, byte for byte, on one kind of device. Another device gives
the same film to the eye, not to the bit.

## Limits

- A film with sound is at most half an hour long; its sound is made in memory.
- At most two million flakes, drops and leaves in one film.
- Land stops things that fall within 50 m of the place `[world]` found.
- Things fall for the first hour of a film.
- The view is for one page at a time: two that look at different places or moments take
  the picture from each other before it is fine.
- The view begins a fire anew where time jumps: its flames there are not the film's.
- `fly` has no weather, fire, or things of a script; without a graphics card a world
  takes much longer to make.
- Every place, size and time is at most 10,000,000.

## Tests

`./tests/world3d_test.sh`
