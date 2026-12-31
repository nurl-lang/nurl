# pathtrace

Draws a `scene3d` scene by following light: on an NVIDIA card, or on the CPU where
there is none. The same scene gives the same picture, bit for bit, on one device.

**Requires:** NURL 0.107.0 or later. On a machine without CUDA, a C++ compiler
(the `gpu` package's CPU backend).

```toml
[dependencies]
pathtrace = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `deps/image/src/image.nu`
$ `deps/pathtrace/src/pathtrace.nu`

@ main → i {
    : ~ Scene sc ( scene_new `ball` )
    : i gold ( scene_material sc ( material_new `gold` ( v3 1.0 0.71 0.29 ) 1.0 0.2 ) )
    : i ball ( scene_mesh sc ( mesh_of_part `ball` ( shape_sphere 1.0 96 ) gold ) )
    : i _n ( scene_put sc `ball` ( mesh_at ball ) ( v3_zero ) )
    = . sc sky ( sky_physical ( v3 1.0 0.5 0.6 ) 2.0 )
    : i cam ( scene_camera sc ( camera_new `cam` 0.6 ) )
    : i cn ( scene_put sc `cam` ( camera_at cam ) ( v3 0.0 0.0 5.0 ) )

    : ~ Render r ?? ( render_new ( gk_open_best ) sc 960 540 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 128 ) {} { ^ 1 }
    : ~ Look look ( look_new )
    = . look exposure ( film_exposure r )
    ^ ?? ( write_file_bytes `ball.png` ( png_encode ( film_image r look ) ) ) { T _ → 0 F _ → 1 }
}
```

## What it draws

- Triangle meshes, instanced: millions of scattered copies cost 64 bytes each.
  Skins and morph targets are bent for every picture.
- glTF's metallic-roughness material with clear coat, sheen, anisotropy, glass with
  absorption, thin panes, and light through leaves. Rough surfaces keep the light that
  goes between their facets more than once: a white one gives back all of it, to 0.3 %.
- Lamps: shining meshes, points, spots, panels, a sun; all with soft shadows. Lights are
  picked by their power, and what a lamp and a bounce both find is weighed.
- The sky: a colour, a picture, or Earth's air with the sun anywhere (Rayleigh, Mie,
  ozone, many scatterings), a layer of clouds that throw shadows, mist, stars and
  northern lights.
- Land and water as heights over a grid, with four materials on the land, waves, foam
  and the light under water.
- Boxes of smoke and fire, and 3-D Gaussian splats, in the same light as the rest.
- Lens blur with a round or bladed aperture. Motion blur comes of adding paths of
  several moments to one film.

## Interface

| call | |
|---|---|
| `( render_new kit sc w h )` → `!Render String` | the scene's meshes, materials, pictures and land on the device; the reason when it cannot be drawn |
| `( render_begin r )` → `b` | an empty film; volumes are read again |
| `( render_add r sc pose cam paths )` → `b` | more paths a pixel, of the scene as `pose` has it, from the camera of node `cam` |
| `. r max_depth` | how often a path may turn (8) |
| `( film_exposure r )` → `f` | the exposure that makes the middle brightness a grey card's, in stops |
| `( film_image r look )` → `Image` | the picture |
| `( finish_new r )`, `( finish_image f r look k )` | pictures of a film: what is left of the noise is smoothed over time, too |
| `( film_numbers r )` → `( Vec f )` | the film itself, 16 numbers a pixel: light and paths, colour, normal and distance |

A `Look` has the exposure, contrast, saturation, warmth, the lens' glow and dark
corners, grain, and how strongly noise is smoothed (0: not at all). The curve from
light to screen is AgX's. The last bits are dithered, so that a sky has no bands.

The scene's nodes, lights, sky, water time and volumes may differ from picture to
picture. Meshes, materials, textures and land are read by `render_new`.

## Limits

- One sun; one land; one set of texture coordinates a material (its colour's).
- Light that glass or water bends onto something is found by chance only: sharp
  caustics need many paths. Water lets the sun's light through unbent.
- A volume's fire lights what is around it as up to 96 lamps, one for each part of it.
- A camera inside glass: what else is inside with it is seen as through clear glass.
- Splats shine by themselves and take no light from the scene.

## Tests

`./tests/pathtrace_test.sh`, on the card and on the CPU: the energy of every kind of
surface in an even light (`tests/furnace.nu`), and scenes whose light is known by
formula (`tests/scenes.nu`).
