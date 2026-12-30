// world3d/living.nu — things that go on by themselves while a film runs: a camp fire
// with its sparks, snow and rain, and bodies that fall.
//
//   : ~ Hearth h ( hearth_new kit sc ( v3 2.0 0.0 1.0 ) 1.0 7 )
//   ( hearth_at h sc t )            before each picture: the fire as it is at t
//
// A fire and what falls are followed step by step: a later t costs the time between, an
// earlier one begins again. A fire burns by itself for some seconds before the film's 0.

$ `stdlib/core/vec.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/fluid3d/src/smoke.nu`
$ `deps/fluid3d/src/particles.nu`

// ── a fire ──

: Hearth {
    GpuKit kit
    i seed
    i cells  // of the air, from side to side
    Smoke smoke
    Drift sparks
    f time  // of the simulation
    f before  // how long it burned before the film's 0
    f from  // the film's time at which it was begun
    b loose  // begun anew where time jumps, not followed there from the film's start
    i volume  // in the scene
    i crowd  // the scatter of the sparks
    i node  // that everything hangs on; its place and size may change
    f glow
}

// The k-th log: the middle of it, and how it leans on the others.
: _Log { V3 mid Quat turn }

@ __log_of i seed i k → _Log {
    : f a + * 0.8975979 # f k ( rand_between seed k -0.18 0.18 )
    : V3 dir ( v3_unit ( v3 * 0.75 ( float_cos a ) ( rand_between seed + 20 k 0.5 0.72 ) * 0.75 ( float_sin a ) ) )
    ^ @ _Log { ( v3 * 0.2 ( float_cos a ) 0.13 * 0.2 ( float_sin a ) ) ( quat_between ( v3 0.0 1.0 0.0 ) ( v3 - 0.0 . dir x . dir y - 0.0 . dir z ) ) }
}

@ __fire_new GpuKit kit i seed i cells → Smoke {
    : ~ Smoke s ( smoke_new kit ( v3 -0.72 0.0 -0.72 ) ( v3 1.44 2.72 1.44 ) / 1.44 # f cells )
    ( smoke_burns s )
    = . s seed seed
    : i _p ( smoke_puff s ( puff_fire ( v3 0.0 0.1 0.0 ) 0.2 0.1 ) )
    : ~ Obstacles o ( obstacles_new )
    : ~ i k 0
    ~ < k 7 {
        : _Log g ( __log_of seed k )
        : i _l ( obstacles_pill o 0.032 0.2 ( aff_trs . g mid . g turn ( v3_all 1.0 ) ) )
        = k + k 1
    }
    : b _o ( smoke_obstacles s o )
    ^ s
}

@ __sparks_new GpuKit kit → Drift { ^ ( drift_embers kit 3000 ( v3 0.0 0.18 0.0 ) 0.14 46.0 ) }

// A ring of stones, seven logs and the fire in them; `size` 1 has flames a metre high.
// What is drawn hangs on one node at `at`. Seeds make other fires.
@ hearth_new GpuKit kit inout Scene sc V3 at f size i seed → Hearth { ^ ( hearth_fine kit sc at size seed 128 ) }

// The same with the air in `cells` cells from side to side, 16 to 512: half as many take
// an eighth of the time and memory, which is what a machine without a card wants.
@ hearth_fine GpuKit kit inout Scene sc V3 at f size i seed i cells0 → Hearth {
    : i cells ? < cells0 16 16 ? > cells0 512 512 cells0
    : ~ SceneNode hub ( scene_node_new `hearth` -1 ( nothing ) )
    = . hub t at
    = . hub s ( v3_all size )
    : i node ( scene_node sc hub )
    : Smoke s ( __fire_new kit seed cells )
    : i wood ( scene_material sc ( material_new `charred wood` ( v3 0.075 0.052 0.036 ) 0.0 0.85 ) )
    : i log ( scene_mesh sc ( mesh_of_part `log` ( shape_cylinder 0.034 0.46 32 ) wood ) )
    : i stone ( scene_material sc ( material_new `hearth stone` ( v3 0.24 0.23 0.21 ) 0.0 0.85 ) )
    : ~ i k 0
    ~ < k 7 {
        : _Log g ( __log_of seed k )
        : ~ SceneNode n ( scene_node_new `log` node ( mesh_at log ) )
        = . n t ( v3_add . g mid ( quat_rotate . g turn ( v3 0.0 -0.23 0.0 ) ) )
        = . n r . g turn
        : i _n ( scene_node sc n )
        = k + k 1
    }
    = k 0
    ~ < k 13 {
        : f a + * 0.483321947 # f k ( rand_between seed + 40 k -0.08 0.08 )
        : f r ( rand_between seed + 60 k 0.065 0.1 )
        : ~ Part p ( shape_ico 1.0 3 )
        : ~ i j 0
        ~ < j ( part_vertices p ) {
            : V3 v ( at3 . p pos j )
            ( put3 . p pos j ( v3_scale v + 1.0 * 0.32 ( fbm3 + seed k ( v3_scale v 1.3 ) 4 2.0 0.5 ) ) )
            = j + j 1
        }
        ( part_make_normals p )
        : ~ SceneNode n ( scene_node_new `stone` node ( mesh_at ( scene_mesh sc ( mesh_of_part `stone` p stone ) ) ) )
        = . n t ( v3 * 0.44 ( float_cos a ) 0.025 * 0.44 ( float_sin a ) )
        = . n s ( v3 r * 0.72 r * 0.86 r )
        : i _n ( scene_node sc n )
        = k + k 1
    }
    : Drift d ( __sparks_new kit )
    : i em ( scene_material sc ( material_light `ember` ( v3 5.0 1.25 0.16 ) ) )
    : i me ( scene_mesh sc ( mesh_of_part `ember` ( drift_shape d ) em ) )
    : ~ Scatter sp ( scatter_new `sparks` me )
    = . sp parent node
    = . sp moves T
    : i crowd ( scene_scatter sc sp )
    : i volume ( scene_volume sc ( smoke_volume s `fire` ) )
    : ~ SceneNode vn ( scene_node_new `fire` node ( volume_at volume ) )
    = . vn t . s from
    : i _v ( scene_node sc vn )
    ^ @ Hearth { ( GpuKit_share kit ) seed cells s d 0.0 3.0 0.0 F volume crowd node 0.2 }
}

// The scene's fire as it is at t. F when the device failed.
@ hearth_at inout Hearth h inout Scene sc f t → b {
    : f jump - + - t . h from . h before . h time
    ? & . h loose | < jump -0.05 > jump 3.0 { = . h from t = . h time 1.0e9 } {}
    : f want + - t . h from . h before
    : f dt 0.0208333333
    ? < want - . h time * 2.0 dt { = . h smoke ( __fire_new . h kit . h seed . h cells ) = . h sparks ( __sparks_new . h kit ) = . h time 0.0 } {}
    ~ <= + . h time * 0.5 dt want {
        ? & ( smoke_step . h smoke dt ) ( drift_step_in . h sparks . h smoke dt ) {} { ^ F }
        = . h time + . h time dt
    }
    : ~ Volume v ( smoke_volume . h smoke `fire` )
    = . v glow . h glow
    = . v scatter ( v3_all 2.6 )
    = . v absorb ( v3 4.6 5.4 6.2 )
    ( vec_put [Volume] . sc volumes . h volume v )
    : ~ Scatter s ( drift_scatter . h sparks . ( vec_at [Scatter] . sc scatters . h crowd ) mesh 0.0068 0.0 1.4 )
    = . s parent . h node
    = . s moves T
    ( vec_put [Scatter] . sc scatters . h crowd s )
    ^ T
}

// ── what falls from the sky ──

: Shower { GpuKit kit Falling what i n V3 size V3 wind Drift drift f time f from b loose i crowd }

: | Falling { Snow Rain Leaves }

@ __drift_new GpuKit kit Falling what i n V3 size V3 wind → Drift {
    : V3 from ( v3_scale size -0.5 )
    : ~ Drift d ?? what { Snow → ( drift_snow kit n from size ) Rain → ( drift_rain kit n from size ) Leaves → ( drift_leaves kit n from size ) }
    = . d wind wind
    ^ d
}

// `n` flakes (drops, leaves) in a box of `size` metres that goes along with the eye.
@ shower_new GpuKit kit inout Scene sc Falling what i n V3 size V3 wind → Shower {
    : Drift d ( __drift_new kit what n size wind )
    : ~ Material m ?? what {
        Snow → ( material_new `snow` ( v3 0.88 0.9 0.94 ) 0.0 0.7 )
        Rain → ( material_glass `rain` ( v3_all 1.0 ) 0.05 )
        Leaves → ( material_new `leaf` ( v3 0.5 0.24 0.03 ) 0.0 0.6 )
    }
    ?? what { Rain → { = . m thin T } _ → { = . m two_sided T = . m through 0.4 } }
    : i mk ( scene_material sc m )
    : ~ Scatter s ( scatter_new `falling` ( scene_mesh sc ( mesh_of_part `falling` ( drift_shape d ) mk ) ) )
    = . s moves T
    ^ @ Shower { ( GpuKit_share kit ) what n size wind d 0.0 0.0 F ( scene_scatter sc s ) }
}

// What falls at t, round `eye`. F when the device failed.
@ shower_at inout Shower w inout Scene sc V3 eye f t0 → b {
    : f dt 0.0416666667
    : f jump - - t0 . w from . w time
    ? & . w loose | < jump -0.05 > jump 3.0 { = . w from t0 = . w time 1.0e9 } {}
    : f t - t0 . w from
    ? < t - . w time * 2.0 dt {
        // (what the caller changed of it stays)
        : ~ Drift d ( __drift_new . w kit . w what . w n . w size . w wind )
        = . d small . . w drift small
        = . d large . . w drift large
        = . w drift d
        = . w time 0.0
    } {}
    = . . w drift from ( v3_mad eye . . w drift size -0.5 )
    ~ | == . . w drift steps 0 <= + . w time * 0.5 dt t {
        ? ( drift_step . w drift dt ) {} { ^ F }
        = . w time + . w time dt
    }
    : ~ Scatter s ( drift_scatter . w drift . ( vec_at [Scatter] . sc scatters . w crowd ) mesh 0.0208 0.0 1.0e9 )
    = . s moves T
    ( vec_put [Scatter] . sc scatters . w crowd s )
    ^ T
}
