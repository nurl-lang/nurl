// worldgen/world.nu — the front door: a world from a seed, and into a scene.
//
//   : GpuKit kit ( gk_open_best )
//   : World w ( world_new kit ( plan_new 7 ) )
//   : ~ Scene sc ( scene_new `north` )
//   : View v ( world_find_lake w 0 )
//   ( world_into sc w … )

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `grid.nu`
$ `terrain.nu`
$ `water.nu`
$ `mires.nu`
$ `cover.nu`

// All grids are n × n places of the plan's square, whose middle is the origin.
: World { Plan plan ( Vec f32 ) land ( Vec f32 ) water ( Vec f32 ) moist ( Vec f32 ) near ( Vec u ) kinds ( Vec i32 ) lake ( Vec f ) lake_levels ( Vec f ) lake_sizes Lines rivers }

@ world_new GpuKit kit Plan p → World {
    : GkBuf h ( land_make kit p )
    : ~ Waters w ( water_make kit h . p n ( plan_cell p ) . p rivers )
    ? > . p mires 0.0 { = w ( mires_into kit p w ) } {}
    : ( Vec u ) kinds ( cover_make kit p w )
    ^ @ World { p . w land . w water . w moist . w near kinds . w lake . w levels . w sizes . w rivers }
}

@ __grid_of World w ( Vec f32 ) v f x f z → f {
    : f c ( plan_cell . w plan )
    : f half * 0.5 . . w plan size
    ^ ( grid_at ( slice_from_vec [f32] v ) . . w plan n / + x half c / + z half c )
}

@ world_height World w f x f z → f { ^ ( __grid_of w . w land x z ) }

// The height of what one sees from above: water where there is some, else land.
@ world_surface World w f x f z → f { ^ ( f_max ( __grid_of w . w land x z ) ( __grid_of w . w water x z ) ) }

// How deep the water is; 0 on land.
@ world_depth World w f x f z → f { ^ ( f_max 0.0 - ( __grid_of w . w water x z ) ( __grid_of w . w land x z ) ) }

@ world_wetness World w f x f z → f { ^ ( __grid_of w . w moist x z ) }

@ world_to_water World w f x f z → f { ^ ( __grid_of w . w near x z ) }

@ world_normal World w f x f z → V3 {
    : f e ( f_max 2.0 ( plan_cell . w plan ) )
    ^ ( v3_unit @ V3 { - ( world_height w - x e z ) ( world_height w + x e z ) * 2.0 e - ( world_height w x - z e ) ( world_height w x + z e ) } )
}

// ── the land beyond ──

// Mountains outside the square, out to where the air hides them: a sheet of loops
// around it, coarser the further out.
@ __beyond World w i mat → Part {
    : ~ Part p ( part_new mat )
    : i around 1200
    : i loops 84
    : f half - * 0.5 . . w plan size * 2.0 ( plan_cell . w plan )
    : f relief . . w plan relief
    : i s + 900 . . w plan seed
    : ~ f r half
    : ~ i j 0
    ~ < j loops {
        : ~ i k 0
        ~ < k around {
            : i side / k / around 4
            : f t - / * 2.0 # f % k / around 4 # f / around 4 1.0
            : V2 q ? == side 0 ( v2 t -1.0 ) ? == side 1 ( v2 1.0 t ) ? == side 2 ( v2 - 0.0 t 1.0 ) ( v2 -1.0 - 0.0 t )
            // from the square to a circle, further out
            : f round ( f_smoothstep 0.0 0.5 / # f j # f loops )
            : f to_round ( f_lerp 1.0 / 1.0 ( float_sqrt + * . q x . q x * . q y . q y ) round )
            : f x * r * . q x to_round
            : f z * r * . q y to_round
            : f rim ( world_height w ( f_clamp x - 0.0 half half ) ( f_clamp z - 0.0 half half ) )
            : f out - r half
            : V3 at @ V3 { * x 0.00016 0.0 * z 0.00016 }
            : V3 bend @ V3 { + . at x * 0.35 ( fbm3 s ( v3_scale at 2.0 ) 3 2.0 0.5 ) 0.0 + . at z * 0.35 ( fbm3 + s 9 ( v3_scale at 2.0 ) 3 2.0 0.5 ) }
            : f mass ( f_smoothstep -0.3 0.35 + ( fbm3 + s 20 ( v3_scale at 0.7 ) 3 2.0 0.5 ) * 0.35 ( f_smoothstep 0.0 12000.0 out ) )
            : f rg ( ridge3 + s 31 ( v3_scale bend 2.2 ) 6 2.1 0.5 )
            : f high * relief + 0.03 * * mass 1.0 rg
            : f y ( f_lerp rim high ( f_smoothstep 0.0 1600.0 out ) )
            // (the round Earth sinks away)
            : f d2 + * x x * z z
            ( push3 . p pos ( v3 x - - y / d2 12742000.0 ? == j 0 1.5 0.0 z ) )
            = k + k 1
        }
        = r * r 1.032
        = j + j 1
    }
    = j 0
    ~ < j - loops 1 {
        : ~ i k 0
        ~ < k around {
            : i a + * j around k
            : i b + * j around % + k 1 around
            ( part_quad p a b + b around + a around )
            = k + k 1
        }
        = j + j 1
    }
    ( part_make_normals p )
    : Plan pl . w plan
    : V3 wood ( _mix3 ( v3 0.028 0.04 0.02 ) ( v3 0.06 0.05 0.02 ) . pl autumn )
    : V3 heath ( _mix3 ( v3 0.075 0.08 0.035 ) ( v3 0.13 0.065 0.03 ) . pl autumn )
    : ~ i k 0
    ~ < k ( part_vertices p ) {
        : V3 q ( at3 . p pos k )
        : V3 nr ( at3 . p nrm k )
        : f wob * 90.0 ( fbm3 + s 50 ( v3_scale q 0.0012 ) 4 2.0 0.6 )
        : f y + . q y wob
        : ~ V3 c ( v3_lerp wood heath ( f_smoothstep - . pl trees 60.0 + . pl trees 120.0 y ) )
        = c ( v3_lerp c ( v3 0.15 0.147 0.14 ) ( f_max ( f_smoothstep 0.86 0.68 . nr y ) * 0.7 ( f_smoothstep + . pl trees 200.0 + . pl trees 500.0 y ) ) )
        ? ( plan_snowy pl ) { = c ( v3_lerp c ( v3 0.8 0.84 0.9 ) * ( f_smoothstep - . pl snow 30.0 + . pl snow 160.0 y ) ( f_smoothstep 0.5 0.75 . nr y ) ) } {}
        ( push3 . p col c )
        ( vec_push [f32] . p col # f32 1.0 )
        = k + k 1
    }
    ^ p
}

// The land, its water and what lies beyond into the scene.
@ world_ground_into inout Scene sc GpuKit kit World w → v {
    : Plan p . w plan
    : ~ Ground g ( ground_new `land` 2 2 ( plan_cell p ) )
    = . g nx . p n
    = . g nz . p n
    = . g x0 * -0.5 . p size
    = . g z0 * -0.5 . p size
    = . g height ( vec_clone [f32] . w land )
    = . g water ( vec_clone [f32] . w water )
    = . g kinds ( vec_clone [u] . w kinds )
    = . g layers ( cover_materials sc kit p )
    = . g bumps 0.10
    = . . g wet wave 0.035
    = . . g wet length 5.0
    // (peat colours the water of the north)
    = . . g wet absorb ( v3 0.35 0.42 0.75 )
    : i _g ( scene_ground sc g )
    : i m ( scene_material sc ( material_new `beyond` ( v3_all 1.0 ) 0.0 0.95 ) )
    : i me ( scene_mesh sc ( mesh_of_part `beyond` ( __beyond w m ) m ) )
    : i _n ( scene_put sc `beyond` ( mesh_at me ) ( v3_zero ) )
}
