# scene3d

A 3-D scene as data: meshes, materials, textures, a tree of nodes, cameras,
lights, skins, morph targets, animations, Gaussian splats, volumes and scattered
instances. File formats read into it and write from it, generators and
simulations build it, a renderer draws it.

**Requires:** NURL 0.107.0 or later.

```toml
[dependencies]
scene3d = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `deps/scene3d/src/scene3d.nu`

@ main → i {
    : ~ Scene sc ( scene_new `yard` )
    : i red ( scene_material sc ( material_new `red` ( rgb_hex 0xC03020 ) 0.0 0.4 ) )
    : i ball ( scene_mesh sc ( mesh_of_part `ball` ( shape_sphere 1.0 48 ) red ) )
    : i _n ( scene_put sc `ball` ( mesh_at ball ) ( v3 0.0 1.0 0.0 ) )
    = . sc sky ( sky_physical ( v3 1.0 0.6 0.3 ) 2.0 )
    ( nurl_println ? == 0 ( string_len ( scene_problem sc ) ) `ready` `not ready` )
    ^ 0
}
```

Everything names other things by their index in the scene's lists, -1 for none.
Lengths are metres, angles radians, colours linear light with Rec. 709 primaries.
The frame is glTF's: right-handed, +Y up; cameras and lights look along -Z.

| file | what is in it |
|---|---|
| `src/scene.nu` | the model: `Scene`, `Mesh`, `Part`, `Material`, `Texture`, `SceneNode`, `Scatter`, `Camera`, `Light`, `Skin`, `Anim`, `Splats`, `Volume`, `Ground` (land as heights, with water), `Sky` (with clouds and mist), and what makes and adds them |
| `src/pose.nu` | a scene at a moment: `pose_at` gives every node's place, `pose_part` a mesh bent by its morph targets and skin; the scene itself is not changed |
| `src/shapes.nu` | `shape_box`, `shape_sphere`, `shape_ico`, `shape_cylinder`, `shape_cone`, `shape_torus`, `shape_plane`, `shape_grid`, `shape_tube`, `shape_lathe` |
| `src/field.nu` | `shape_field`: the surface round what a function says is inside |
| `src/tools.nu` | `part_make_normals`, `part_make_tangents`, `part_flat`, `part_split4`, `part_join`, `polygon_triangles`, `scene_merge`, which puts one scene into another, and `scene_problem`, which says what is wrong with a scene |

`Material` is glTF 2.0's metallic-roughness material with its extensions for
glass, coats, sheen, anisotropy and light through leaves.

`./tests/scene3d_test.sh` runs the checks.
