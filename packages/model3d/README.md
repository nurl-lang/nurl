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
the file holds is refused (glTF) or left without pixels (OBJ).

Whatever a file decides the size of is asked for in one place, `src/budget.nu`: 16 MB, and 64
bytes for each byte of the file. A line in a reader that makes a vector or a copy by itself says
what bounds it, and `tests/bounded.sh` finds one that does not.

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
