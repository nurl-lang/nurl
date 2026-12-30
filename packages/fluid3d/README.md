# fluid3d

Smoke, fire, liquid, foam and weather for 3-D films. Each is stepped on the graphics
card and handed to a renderer as `scene3d` data: smoke and fire as a `Volume`, a liquid's
skin as a `Part`, spray, snow and leaves as a `Scatter`.

**Requires:** NURL 0.107.0 or later, and an NVIDIA graphics card. Without one the same
kernels run on the CPU through a host C++ compiler, for small scenes.

```toml
[dependencies]
fluid3d = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `deps/fluid3d/src/fluid3d.nu`

@ main → i {
    : GpuKit kit ( gk_open_best )
    : ~ Smoke s ( smoke_new kit ( v3 -1.0 0.0 -1.0 ) ( v3 2.0 3.0 2.0 ) 0.0625 )
    : i _p ( smoke_puff s ( puff_new ( v3 0.0 0.2 0.0 ) 0.2 ) )
    : ~ i k 0
    ~ < k 24 { ? ( smoke_step s / 1.0 24.0 ) {} { ^ 1 } = k + k 1 }
    : Volume v ( smoke_volume s `smoke` )      // put it at . s from
    ?? ( volume_save v `smoke_0024.f3d` ) { T _ok → {} F why → { ( nurl_eprintln ( string_data why ) ) } }
    ^ 0
}
```

| file | what is in it |
|---|---|
| `src/smoke.nu` | `Smoke`: smoke and fire on a grid |
| `src/liquid.nu` | `Liquid`: a liquid as particles |
| `src/surface.nu` | `liquid_surface`: its skin as a mesh; `field_mesh`: the mesh of any field on a grid |
| `src/foam.nu` | `Foam`: spray, foam and bubbles of a liquid |
| `src/particles.nu` | `Drift`: rain, snow, dust, pollen, leaves, embers |
| `src/solid.nu` | `Obstacles`: balls, boxes, pills, meshes and land, which all of them meet |
| `src/state.nu`, `src/cache.nu` | frames and states in files |
| `src/pressure.nu`, `src/flow.nu`, `src/noise.nu`, `src/kit.nu` | what they are made of: the pressure solver, velocities on a grid, noise, sums and sorting for kernels |

Lengths are metres, times seconds, +Y is up. A step answers F when the device failed.
Every setting is a field that may be changed between steps.

What cannot be stops nothing: a box with cells of nothing or a size that is no number,
more cells or particles than a kernel can count (two thousand million), or than the
device has room for, makes a `Smoke`, `Liquid`, `Foam` or `Drift` whose `smoke_ok`,
`liquid_ok`, `foam_ok` or `drift_ok` is F, and so is each of its steps. So is a step of a
time that is no number, or one that the settings cut into more than a million.
`obstacles_mesh` answers -1 for a mesh it cannot measure.

## Smoke and fire

`smoke_new kit from size cell` makes a box of still air. `smoke_step s dt` goes `dt` further,
in as many steps as `. s cfl` (cells a step) asks for; `smoke_once` takes one.

- **Sources**: `smoke_puff` adds a `Puff`, a ball, block or pill that is kept at a smoke, heat,
  fuel and velocity of its own, eaten away by moving noise. They stay in `. s puffs`.
- **Fire**: `smoke_burns` sets the numbers of a wood fire, `puff_fire` is a burning bed. Fuel
  burns where it is hot, gives heat and soot, and swells; heat is lost to mixing and, by its
  fourth power, as light. `smoke_volume` has temperatures in kelvin, and `. s flame` says how
  dense the glowing soot of a flame is beside the smoke.
- **Air**: `. s sides` says which sides are open. `. s wind` with `. s gust` blows in through the
  open sides it comes from. `. s curl` spins up small eddies, `. s stir` adds turbulence.
- **A box that follows**: `smoke_fit s margin room`, before each step, moves and resizes the
  box to what it holds. Put the volume at `. s from` each frame.

```nurl
$ `deps/fluid3d/src/fluid3d.nu`

@ campfire GpuKit kit → Smoke {
    : ~ Smoke s ( smoke_new kit ( v3 -0.64 0.0 -0.64 ) ( v3 1.28 2.4 1.28 ) 0.01 )
    ( smoke_burns s )
    : i _p ( smoke_puff s ( puff_fire ( v3 0.0 0.1 0.0 ) 0.2 0.1 ) )
    ^ s
}
```

## Liquid

`liquid_new kit from size cell most` makes a tank for up to `most` particles, eight a cell.
`liquid_fill` turns what a shape holds into liquid once, `liquid_spout` keeps a shape full of
liquid that moves. The shapes are `Obstacles`. The tank has walls on every side; `. l x0`
and its like open one, and what leaves is gone.

`liquid_surface l per` is the skin with `per` grid places along a cell: closed, with normals,
flat along walls and solids. `. l blob` and `. l smooth` make it smoother. `foam_step`, once a
frame after the liquid, makes spray, foam and bubbles; `foam_scatter` hands out each kind.

```nurl
$ `deps/fluid3d/src/fluid3d.nu`

@ splash GpuKit kit → Part {
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 2.0 1.0 1.0 ) 0.02 1000000 )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 0.25 0.4 0.5 ) ( aff_move ( v3 0.25 0.4 0.5 ) ) )
    : b _f ( liquid_fill l pool ( v3_zero ) )
    : ~ i k 0
    ~ < k 12 { : b _s ( liquid_step l / 1.0 24.0 ) = k + k 1 }
    ^ ( liquid_surface l 2 )
}
```

## Rain, snow and the rest

`drift_rain`, `drift_snow`, `drift_dust`, `drift_pollen` and `drift_leaves` fill a box: what
leaves it on one side comes in on the other, as far from it, so the box may move with
the camera, up and down too, and what is in it stays spread out evenly. After a jump
further than the box is long all of it is spread anew, by the same seed. `drift_embers` sends sparks from a ball. All follow the wind, its gusts and eddies
that travel with it; `drift_step_in` adds the air of a `Smoke`. Drops break on the ground,
flakes and leaves lie there until a gust takes them up again.

`drift_scatter d mesh shutter age0 age1` places a mesh at each: rain and sparks drawn as long
as they move in `shutter` seconds, flakes and leaves turning over. `drift_shape` is a mesh for
the kind. The ages let embers of different age have different materials.

## Obstacles

`obstacles_ball`, `obstacles_box`, `obstacles_pill`, `obstacles_mesh` (a closed mesh) and
`obstacles_land` (a `Ground`) go into one `Obstacles`; `smoke_obstacles`, `liquid_obstacles` and
`drift_obstacles` take it as it stands. `obstacles_move o k at dt` says where a body is now and,
from where it was `dt` ago, how fast it goes: hand the obstacles over again after it.

## Files

`volume_save`, `part_save` and `scatter_save` keep every field of a frame, and
`volume_load` and the others give it back bit for bit. A file that is not whole, that has
sizes that cannot be, or that another version wrote is an error that says so. `smoke_save`, `liquid_save`, `foam_save`
and `drift_save` keep a whole state: loaded into a simulation made the same way, it goes on
to the same frames. Files are compressed with zstd.

The same program with the same seeds gives the same bits on one backend. The graphics
card and the CPU round differently, so their frames differ.

## How it works

Velocities stand on the faces of the grid's cells, and faces that a solid covers in part
count in part. Smoke is carried by MacCormack steps. The pressure comes from conjugate
gradients helped by a multigrid cycle, three to six rounds a step. A liquid is FLIP with
APIC's affine part, with a pressure of 0 at the surface's own place between the cells.
Checked kernels cannot add into one place from two threads, so particles are sorted by cell
each step (a radix sort in plain kernels) and the grid gathers from them. The skin adds up
blobs flattened the way their neighbours lie (Yu and Turk).

## Numbers

On a GeForce RTX 4090, from `tests/measure.nu`:

| | a step | device memory |
|---|---|---|
| smoke, 128³ cells | 3.2 ms | 240 MB |
| smoke, 256³ cells | 29 ms | 1.8 GB |
| smoke, 384³ cells | 101 ms | 6.0 GB |
| liquid, 1.2 million particles, 256 × 128 × 128 cells | 6.4 ms | 0.6 GB |
| liquid, 4.2 million particles, 400 × 200 × 200 cells | 28 ms | 2.3 GB |

A frame of 1/24 s takes 3 to 7 steps of the smoke and 27 to 50 of the falling column of
liquid. Sorting 4 million particles takes 2.6 ms. On six threads of a Core i7-5930K, 64³ cells
of smoke take 0.31 s a step and 140 000 particles 0.18 s.

- The greatest divergence left is about 0.004 1/s at 256³ and 3 m/s.
- A standing Taylor-Green vortex of 32 cells keeps 97.7 % of its energy over 1 s and is
  1.2 % off.
- A plume of warm air rises at 0.87 times the rate known from experiments with 64 cells a
  metre, and at 1.3 times it with 32, where it is too coarse to become turbulent.
- A falling column's front is 0.2 to 0.4 column widths ahead of Martin and Moyce's
  measurements; its speed between T = 2 and 3.1 is 6 % above theirs. 98.5 % of its energy is
  left at that time.
- The skin of a settled liquid holds 1 % more than its particles.

## Limits

- The liquid has no viscosity and no surface tension.
- Smoke is not conserved exactly: a box of 32³ cells loses 5 % in half a second.
- Grids are dense: memory goes by the box. `smoke_fit` makes the box small.
- An obstacle thinner than a cell may leak.
- A `Smoke`'s cells along each side are a multiple of 16, a `Liquid`'s of 8.

## Tests

`./tests/fluid3d_test.sh` runs `tests/check.nu` on the graphics card, on the CPU and with the
sanitizers. `tests/look_*.nu` draw pictures; they need the `pathtrace` package beside this one.
