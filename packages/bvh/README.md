# bvh

Bounding volume hierarchies over boxes: what a ray tracer, a collision search or
a "what is near here" question needs to look at a few things instead of all.

**Requires:** NURL 0.107.0 or later. The kernel helpers need `gpukit` 0.13.14 or
later in the program that uses them; the package itself does not.

```nurl
$ `stdlib/core/io.nu`
$ `deps/vmath/src/vec.nu`
$ `deps/bvh/src/bvh.nu`

@ main → i {
    : ~ Boxes b ( boxes_new 2 )
    ( boxes_push b ( v3 0.0 0.0 0.0 ) ( v3 1.0 1.0 1.0 ) )
    ( boxes_push b ( v3 5.0 0.0 0.0 ) ( v3 6.0 1.0 1.0 ) )
    : Bvh2 t ( bvh2_build b 3 12 )
    : Bvh8 w ( bvh8_from t )
    ( nurl_println ( nurl_str_int ( bvh8_len w ) ) )   // 1
    ^ 0
}
```

| file | what is in it |
|---|---|
| `src/build.nu` | `Boxes`, and `bvh2_build boxes leaf threads`: a binary tree by the surface area heuristic. The tree is the same for any number of threads. `bvh2_cost` says how good it is |
| `src/wide.nu` | `bvh8_from`: the tree with up to eight children a node in 80 bytes a node, its boxes rounded outwards to a grid of 8 bits, its children placed so that a ray meets the near ones first |
| `src/kernel.nu` | `bvh_walk_src`: `walk(from, dir, tmin, tmax, any, top)` for a checked kernel: a ray through a tree of instances of trees of triangles, on CUDA or the CPU backend; `bvh_walk_lean_src` bends the ray as it goes into an instance, which makes a forest sway without a new tree |

One million boxes take 1.5 s on one thread and 0.7 s on twelve (Core i7-5930K).

`./tests/bvh_test.sh` checks the trees, and, where `gpukit` is beside the package,
262 144 rays through 40 moved, stretched and mirrored instances against trying
every triangle.
