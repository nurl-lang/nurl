# physics3d

Rigid bodies in pure NURL: they fall, slide, roll, bounce, stack, hang on joints
and come to rest. No `unsafe` code. A run gives the same bits every time, on
every machine and for every number of threads.

**Requires:** NURL 0.107.0 or later.

```toml
[dependencies]
physics3d = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `deps/physics3d/src/physics3d.nu`

@ main → i {
    : ~ PhysicsOpts o ( phys_opts )
    = . o threads 8
    : ~ Physics w ( phys_new o )
    : Matter wood ( matter 500.0 0.5 0.1 )
    : !i String floor ( phys_put w ( body_spec STATIC ( v3 0.0 -0.5 0.0 ) ) ( solid_box ( v3 50.0 0.5 50.0 ) ) wood )
    ?? ( phys_put w ( body_spec DYNAMIC ( v3 0.0 3.0 0.0 ) ) ( solid_box ( v3_all 0.5 ) ) wood ) {
        T crate → {
            : ~ i k 0
            ~ < k 120 { ( phys_step w / 1.0 60.0 ) = k + k 1 }
            ( nurl_println ( nurl_str_float . . ( body_pose w crate ) p y ) )
        }
        F why → ( nurl_println ( string_data why ) )
    }
    ^ 0
}
```

Metres, kilograms, seconds, radians; +Y up. Bodies, shapes and joints are named
by handles (`i`); the handle of something that was removed names nothing any more.
What cannot be — a hull without a volume, a size of zero, a number that is none —
is refused when it is put in, with the reason, and nothing given to a running
world makes it stop.

## Bodies

`( body_spec motion at )` is `STATIC` (never moves), `KINEMATIC` (moves as it is
told and gives way to nothing) or `DYNAMIC`; its fields say the rest: `turn`,
`speed`, `spin`, `drag`, `spin_drag`, `gravity` (a share), `mass` (0: by density),
`bullet`, `sleeps`, `tag`.

| | |
|---|---|
| `solid_ball` `solid_box` `solid_capsule` `solid_cylinder` | by their sizes; upright along +Y |
| `phys_hull` → `solid_hull` | the convex hull of any points, at most 128 corners |
| `phys_mesh` → `solid_mesh` | triangles, for bodies that are not `DYNAMIC` |
| `phys_field` → `solid_field` | a grid of heights, the same |
| `phys_put` | a body and its solid at once |
| `phys_body`, `body_add`, `body_add_at` | a body of several solids, each in its place |
| `matter density friction bounce` | and `roll`, a little resistance to rolling |
| `Touches` | category, mask and group; `sensor`: only told of what comes in |

`body_pose`, `body_middle`, `body_speed`, `body_mass`, `body_sleeps` ask;
`body_push`, `body_force`, `body_kick`, `body_set_speed`, `body_set_pose`,
`body_move_to` (for kinematic ones) and `body_remove` change.

A body whose middle goes, or whose tips turn, further in a step than half of the
way from its middle to its nearest side is swept, all of it and turning, along its
way against what stands; against everything if it is a `bullet` or its middle goes
more than four times that way. It stops where it meets something and goes on from
there in the next step, with the energy it had.

## Joints

`joint_ball`, `joint_fixed`, `joint_hinge`, `joint_slider`, `joint_distance`,
`joint_cone` (a shoulder: swing and twist) and `joint_wheel` (a sprung wheel that
is driven, braked and steered) join two bodies at places given in the world.
`joint_limits`, `joint_motor`, `joint_spring`, `joint_dry` (friction),
`joint_steer` and `joint_touch` set them up, `joint_state` tells how far one has
turned or moved, `joint_remove` takes one away.

## Asking

| | |
|---|---|
| `phys_ray w from way mask` | the first thing on the way, `?Hit` |
| `phys_cast w solid turn from way mask` | the same for a solid that moves |
| `phys_overlap w solid at turn mask out` | all shapes it would touch there |
| `phys_events w out` | what began to touch and what ended in the last step, where, and how hard |
| `phys_points w out` | every point that touches now, and its push |
| `phys_state` `phys_sums` `phys_hash` | counts; energy and momentum; one number of all bits |

## Drawing a run

`src/bridge.nu`, imported by itself, needs `scene3d`: `part_of_solid` makes a mesh
of a solid, and a `Take` writes down where bodies are after each step and becomes
an `Anim` with only the keys it needs.

## How it works

A step is cut into sub-steps (4). In each, speeds change by gravity and by the
pushes of the one before, contacts and joints correct them in turn, bodies move,
and another round takes back what was only put in to part bodies that were inside
each other (temporal Gauss-Seidel; Catto's small steps). Contacts are found with
GJK between shapes that are a little smaller, EPA where these meet, and faces cut
against each other for up to four points that keep their names, and so their
pushes, from step to step.

The awake bodies are cut into parts of about 160 by where they are. A task has
the bodies of one part, or of two, for itself; tasks that need the same part are
in different colors. So threads never touch the same body at once, nothing is
copied, and the order of all sums is the same for one thread and for many. Only
+ - * / and square roots are used.

## Limits

- Numbers are fine enough up to some 10 km from the origin; bodies stop 10⁹ m out.
- A million shapes, eight million triangles a mesh, 2999 × 2999 heights.
- Solids from a millimetre to 200 km. Contacts hold what is thinner than a
  centimetre less stiffly.
- The sweep knows where a body is at the two ends of a step, and leads it from one
  to the other by the shorter turn. What turns by more than half a turn in a step
  meets things later than it should; it does not pass them.
- A body loses the rest of a step in which it meets something new. One that reels
  on its edge at some hundred radians a second, like a coin that comes to rest,
  runs slower than it should for that long, up to a second or so.
- A body that is put into another, or pressed into it by a pile until their middles
  meet, may come out on either side.
- Nothing turns faster than 2 radians in a sub-step. What is long and thin and
  tumbles fast keeps the energy of its spin, but the axis of it only nearly.
- Stacks of up to 25 boxes stand still with 4 sub-steps; higher ones want more of
  them (`substeps`) or more `rounds`.
- A chain that carries a hundred times its links' weight opens by a few per cent
  while it swings.
- A mesh and a field stop what comes from their front only, unless `both` is set
  for the mesh. They cannot be `DYNAMIC`.
- Hulls, meshes and fields stay in a world as long as it lives.
- A world is one owner's: one thread steps it and asks it.

`./tests/physics3d_test.sh` runs the checks; `tests/bowl.nu` times bodies dropped
into a bowl: `bowl <bodies> <threads> <steps>`.
