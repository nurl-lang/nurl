# worldgen

A northern landscape from a seed: worn mountains and fells, lakes, rivers with
rapids, bogs, heath, and a forest of spruce, pine and birch down to the single
needle. The result is a `scene3d` scene, which `pathtrace` draws.

**Requires:** NURL 0.107.0 or later. The grids are worked on by checked kernels:
on an NVIDIA card, or on the CPU where there is a C++ compiler.

```toml
[dependencies]
worldgen = "^0.3"
```

```nurl
$ `deps/worldgen/src/worldgen.nu`

@ main → i {
    : GpuKit kit ( gk_open_best )
    : ~ Plan p ( plan_new 7 )
    = . p autumn 0.9
    : World w ( world_new kit p )
    : View v ( world_find_lake w 0 )               // the best lake shore; 1 the next best, …

    : ~ Scene sc ( scene_new `north` )
    ( world_ground_into sc kit w )                 // land, water, what lies beyond
    : ( Vec V3 ) way ( vec_new [V3] )              // where the camera will be
    ( vec_push [V3] way . v eye )
    : Census c ( world_life_into sc kit w way ( wild_new ) )
    ^ 0
}
```

The sky, the camera and the light are the film's own. The same plan gives the same
world on the same device, bit for bit.

## The plan

`plan_new seed` is 8 × 8 km on 4096 × 4096 places. Its fields, in metres:

| field | what it is | as made |
|---|---|---|
| `n`, `size` | places a side (a power of two from 512 on), and the side | 4096, 8192 |
| `relief` | from the valleys to the summits | 900 |
| `peaks` | 0: worn fells, 1: sharp mountains | 0.45 |
| `ice` | how much glaciers dug, 0 … 1 | 0.75 |
| `hills` | height of the lowland's hills and hollows | 9 |
| `rivers` | width of a river that drains a square kilometre | 5 |
| `mires` | 0: none; 1: as many as in the north, where small waters grew over | 0 |
| `snow` | height above which snow stays; above `relief` there is none, and shores have sand | 760 |
| `trees` | the tree line | 420 |
| `autumn` | 0: summer, 1: yellow birches and red ground | 0 |

## How the land is made

1. An uplift of warped ridged noise, and rivers that cut against it: the stream-power
   law, solved implicitly from the mouths upwards over a flow network whose hollows are
   filled, on 512, then 1024, then 2048 places a side. Slopes slide to an angle that
   follows the uplift.
2. Glaciers along the large valleys: steep sides, broad floors, basins.
3. Small hills, rain as shallow water that cuts gullies and leaves fans, and benches,
   clefts and blocks where rock is steep.
4. Every hollow that is large enough is a lake at the height it spills over. Rivers get
   beds after what drains through them, a surface that is level from bank to bank and
   never rises along the way, and shores that flatten towards the water.

## Plants and stones

All of it is geometry; there are no pictures of leaves. A tree near the camera's way is a
trunk and some hundred limbs, each an instance of one of its species' limb meshes with
every needle on it. Further off a tree is one mesh, and still further a smaller one.
Where a tree stands follows from height, slope, wetness and neighbours: spruce where it
is damp, pine where it is dry and in bogs, birch at shores, in patches and up to the tree
line. Of two that stand too close the stronger lives. Blueberry, heather, grass, sedge,
ferns, reeds, cotton grass, stones, boulders, juniper, bushes, fireweed, logs and stumps
stand within some hundred metres of the camera's way only.

`Wild` says how far each level of detail goes.

| file | what is in it |
|---|---|
| `src/worldgen.nu` | everything below |
| `src/world.nu` | `World`, `world_new`, `world_ground_into`; `world_height`, `world_surface`, `world_depth`, `world_normal`, `world_wetness`, `world_to_water` at any place |
| `src/views.nu` | `world_find_lake`, `world_find_ridge`, `world_find_river`, `world_find_clearing`, `world_sight` |
| `src/path.nu` | `world_path`: a smooth way for a camera that keeps its height over land and water; `path_at`; `world_river_marks` |
| `src/living.nu` | `world_life_into`, `Wild`, `Census` |
| `src/birds.nu` | a flock: `flock_new`, `flock_into`, `flock_step`, `flock_pose` |
| `src/terrain.nu`, `erosion.nu`, `flow.nu`, `lines.nu`, `water.nu`, `cover.nu`, `skin.nu` | the land, its water and what covers it |
| `src/scatter.nu` | where things stand |
| `src/given.nu`, `road.nu` | a world whose land is given; a road through one |
| `src/boulders.nu` | where stones lie that are larger than a person |
| `src/tree.nu`, `grass.nu`, `plants.nu`, `rocks.nu`, `sprig.nu` | the meshes |

`./tests/worldgen_test.sh` runs the checks. `tests/look.nu` draws pictures of a world and
`tests/tree_look.nu` a tree at each level of detail; both need the `pathtrace` package.
`tests/map.nu` draws a map.

## Limits

- Water that falls does so as a sloping surface: there are no free falls.
- Plants stand still.
- What lies beyond the square is a coarse sheet without trees; keep the camera a
  kilometre or more inside.
