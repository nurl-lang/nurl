# model3d

3-D model files, read into a [scene3d](../scene3d) scene and written from one.

**Requires:** NURL 0.109.0 or later.

```toml
[dependencies]
model3d = "^0.1"
scene3d = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/model3d/src/model3d.nu`

@ main → i {
    ?? ( model_load `chair.obj` ) {
        T sc → {
            ( nurl_println ( nurl_str_int ( vec_len [Mesh] . sc meshes ) ) )
            ?? ( model_save sc `chair.glb` ) { T _ → { ^ 0 } F why → { ( nurl_eprintln ( string_data why ) ) } }
        }
        F why → { ( nurl_eprintln ( string_data why ) ) }
    }
    ^ 1
}
```

| | |
|---|---|
| `( model_load path )` | `! Scene String`: the scene, or why not |
| `( model_read bytes ext around )` | the same from memory; `around` is an `Around` that finds the files the model names (`around_dir`, `around_none`, or one of your own) |
| `( model_save scene path )` | `! v String`, in the format of the path's extension, with the files it names beside it |
| `( model_write scene ext name )` | `! ModelFiles String`: those files in memory. What a file's name cannot say (`a:b`, a `-` in front) stands as `%XX` in the names beside it |
| `( model_kind bytes ext )` | which format it is. The bytes decide; the extension only where they say nothing |
| `( model_lost scene ext )` | what a format has no place for, as text; empty when it holds everything |

## Formats

| format | reads | writes |
|---|---|---|
| glTF 2.0, GLB | yes | yes |
| OBJ + MTL | yes | yes |
| STL, binary and text | yes | yes (`stl_write_text` for text) |
| PLY, text and both byte orders | yes | yes (`ply3_write_text` for text) |
| Gaussian splats: PLY, packed PLY, `.splat` | yes | PLY, `.splat` |
| 3MF | yes | yes |
| Collada 1.4, 1.5 | yes | no |
| FBX 7.0–7.7, binary and text | yes | no |
| USD: usda, usdc, usdz | yes | usda, usdz |

### glTF

Buffers in the binary chunk, in the text or beside it; every type of accessor,
interleaved, normalised and sparse; strips and fans as triangles; two sets of
texture coordinates; colours; skins (of eight joints a vertex the four that weigh
most); morph targets; animations in steps, straight or cubic; cameras.
A skin holds a whole mesh here: one of which joints hold only some parts is
written as two, the rest on a node of its own.

Extensions read: `KHR_lights_punctual`, `KHR_materials_transmission`, `_ior`,
`_volume`, `_clearcoat`, `_sheen`, `_specular`, `_anisotropy`,
`_emissive_strength`, `_unlit`, `_diffuse_transmission`,
`_pbrSpecularGlossiness` (turned into metal and roughness, pixel by pixel; see
"joined pictures" below),
`KHR_texture_transform`, `KHR_mesh_quantization`, `KHR_node_visibility`,
`EXT_mesh_gpu_instancing`, `EXT_meshopt_compression`,
`KHR_meshopt_compression`, `KHR_draco_mesh_compression`. A file that requires
another one is refused by its name.

Written files keep every 32-bit number of the scene. A transform with shear
becomes two nodes, a rectangular light a surface that shines. The size of a light
and the lens of a camera are kept in `extras`.

`model_save` writes all files of a model, in any format, before one of them takes the
place of an older one: a full disk or a file that may not be written to leaves the
old model whole.

Not held: lines; animations of anything but nodes and morph weights
(`KHR_animation_pointer`); textures of a coat, a sheen, a specular colour or an anisotropy
(their factors are read); iridescence and dispersion; pictures other than PNG and
JPEG. glTF 1.0 is not read.

### The others

* **OBJ**: polygons of any shape, corners that count back, colours after vertices
  (sRGB), smoothing groups (across materials, too), points with their object and
  material, UTF-16 files. MTL with `Pr Pm Pc Pcr Ps Ke aniso norm` and picture
  options; without `Pr`, roughness comes from `Ns`. Lines and curves are passed
  over. Pictures are written into the folder `<model>_textures`; an RGBA picture as
  `map_d` covers as its fourth channel says, or, if it is grey and that channel says
  nothing, as its grey does.
* **STL**: corners at the very same place are one vertex. Colours of facets as
  Magics and VisCAM mark them are read, not written; a facet without a mark is
  white.
* **PLY**: any order of elements and properties, triangle strips, texture
  coordinates of vertices or corners, `TextureFile`. Written colours are bytes
  where bytes say them, else floats.
* **Splats**: a trained scene has its y down, so the node that shows it is turned
  half round about x; the numbers stay the file's. A node's turn is put into the
  coefficients, up to the fourth degree, when splats are written.
* **3MF**: components, base materials with metal and roughness, groups of colours
  and texture coordinates, mixtures (the part that shows most), parts in files of
  their own. The unit and the z axis that points up become a node above all others.
  An empty `build` shows nothing, a file without one all of its meshes. A part
  with colours is written with its material's colour put into them; its metal and
  roughness are lost.
* **Collada**: polygons with holes, every kind of node transform, nodes that stand
  for others, skins, morph targets, cameras, lights; animations of transforms,
  worked out as keys of place, turn and size. A part has two sets of texture
  coordinates: the two that its material's textures are bound to, else those of the lowest
  numbers.

* **FBX**: geometry with every mapping, materials by face, the full chain of
  transforms with pivots, rotation orders and inherit types, skins, blend shapes
  with in-betweens, every animation stack with its layers and curve tangents,
  cameras, lights, embedded and external textures. Lambert, Phong,
  Stingray/ShaderFX, Arnold and Autodesk standard surface, OpenPBR and 3ds Max's
  physical, PBR and glTF materials are read. Lengths become metres and up becomes
  +Y; a take starts at 0. Skins blend linearly with the four strongest joints of a
  point. Not read: files older than 7.0, big-endian files, NURBS and lines,
  constraints, geometry caches; animated visibility, materials and cameras. Muted
  layers are left out; where a layer is soloed, only soloed ones count. The first
  two sets of texture coordinates are read.
* **USD**: crate files of versions 0.4 to 0.13. Sublayers, references, payloads,
  inherits, specializes, variants, instances and `PointInstancer` (as `Scatter`)
  are composed; other files are taken only from the model's own folder or archive.
  Meshes with all primvar interpolations, subsets, holes and creases, basic shapes,
  cameras, UsdLux lights, `UsdPreviewSurface`, UsdSkel with blend shapes, and
  points that move over time. The scene stands as at the start time; what moves is
  one animation. A mesh written as a Catmull-Clark surface is refined up to
  twice, whatever normals it has, unless something bends it (`usd_read_steps` sets
  how often); where all of them would grow too large for the file, each gets a step
  less. One that names no scheme is read as its polygons, not by the schema's
  fallback: exporters that leave it out mean the polygons, and viewers show them.
  Points whose number changes over time stand as
  at the start. Not read: `reorder` edits, MaterialX and other shader networks,
  the widths of points, curves and NURBS, relocates, value clips, tiles of a UDIM beyond the
  first; animated instancers, cameras and lights. Written: meshes, materials,
  textures, skins, blend shapes, the first animation, cameras, lights, crowds and
  clouds of points;
  glass becomes partial opacity, and a mesh's colours are lost where its material
  has a colour picture. A scene deeper than 300 nodes is refused. Pictures of a
  `usda` stand in a folder `<name>_textures` beside it.

Pictures of an FBX or USD file that would unfold to far more than their files hold
are left out, and `check` names them.

STL, OBJ and PLY do not say what their lengths are in: the numbers stay as they
are.

## How a scene holds it

* **Points** are a part with vertices and no triangles.
* A part with **no normals** is flat: that is what STL and a glTF without normals
  say.
* A **picture** that is not there, or cannot be read, stays as a texture of its
  name without pixels, and no material refers to it. `model3d check` names it.
* **Joined pictures**: a scene has roughness and metalness in one picture, colour
  and coverage in another. A file that has them in several (an MTL's `map_Pr` and
  `map_Pm`, `map_Kd` and `map_d`; glTF's specular glossiness) gets them joined,
  each scaled, shifted and turned as it lies. Where they cannot be one picture
  that repeats (another set of coordinates, a scale of 1.5, a slant), the joined
  one is left out, the material goes by its numbers, and a texture without pixels
  says so, so that `model3d check` does. A joined picture goes on past its edges
  as the first of its sources does.

## Damaged files

A file is not trusted. Every count, offset and index is checked before it is used,
what a file may unfold to is bounded by what it holds, names of more than 1,000 bytes are
cut there, and an answer is a scene or
a reason. An `around_dir` gives a model only files under its own directory, by
name and after links are followed; a directory that others may change while it is
read is not one to trust with that. The same picture under several names is read
once, and so is a library of materials; a picture that is asked for in so many ways that it would unfold to far more than
the file holds is refused (glTF) or left without pixels (OBJ, Collada, 3MF).

What a file decides the size of is asked for in one place, `src/budget.nu`: 16 MB (64 MB for 3MF
and 256 MB for FBX and USD, which are packed), and 64 bytes for each byte of the file. Pixels are counted
by themselves. A line in a reader that makes a vector or a copy by itself says what bounds it, and
`tests/bounded.sh` finds one that does not. How fine USD's smooth surfaces get is bounded
separately: they stay coarser where they would take more than 64 MB and 16 bytes for each byte.

## Command line

```
model3d info <file>            what is in it
model3d convert <in> <out>     into the format of <out>'s extension
model3d check <file>           is it whole? exit code 1 where it is not
```

`convert` says on standard error what the target format has no place for.

## Tests

`./tests/model3d_test.sh` runs the checks, with the sanitizers too
(`MODEL3D_SAN=0` leaves them out), and reads files damaged on purpose. `MODEL3D_SAMPLES=dir` adds every model under a
directory, `MODEL3D_ROUNDS=n` more damage.
