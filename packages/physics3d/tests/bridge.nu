// tests/bridge.nu — solids become closed parts of the right volume, and the
// animation of a run is the run.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `src/physics3d.nu`
$ `src/bridge.nu`

: ~ i g_fail 0

@ ok s what b good f x → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print what )
    ( nurl_print `  ` )
    ( nurl_println ( nurl_str_float x ) )
}

@ must ! i String r → i { ?? r { T h → { ^ h } F e → { ( nurl_println ( string_data e ) ) = g_fail + g_fail 1 ^ -1 } } }

@ volume Part p → f {
    : ~ f v 0.0
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) )
        : V3 b ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) )
        : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) )
        = v + v ( v3_dot a ( v3_cross b c ) )
        = t + t 1
    }
    ^ / v 6.0
}

@ main → i {
    : ~ Physics w ( phys_new ( phys_opts ) )
    : ( Vec V3 ) p ( vec_new [V3] )
    : ~ i k 0
    ~ < k 60 { ( vec_push [V3] p ( v3_scale ( v3_unit ( v3 ( rand_between 7 * 3 k -1.0 1.0 ) ( rand_between 7 + 1 * 3 k -1.0 1.0 ) ( rand_between 7 + 2 * 3 k -1.0 1.0 ) ) ) 0.5 ) ) = k + k 1 }
    : i hull ( must ( phys_hull w p ) )
    : ~ Scene sc ( scene_new `run` )
    : ~ Take t ( take_new )
    : ( Vec i ) bodies ( vec_new [i] )
    : ( Vec i ) nodes ( vec_new [i] )
    : i floor ( must ( phys_put w ( body_spec STATIC ( v3 0.0 -0.5 0.0 ) ) ( solid_box ( v3 20.0 0.5 20.0 ) ) ( matter 1000.0 0.5 0.2 ) ) )
    = k 0
    ~ < k 5 {
        : Solid fo ? == k 0 ( solid_box ( v3 0.4 0.3 0.5 ) ) ? == k 1 ( solid_ball 0.5 ) ? == k 2 ( solid_capsule 0.3 0.4 ) ? == k 3 ( solid_cylinder 0.4 0.3 ) ( solid_hull hull )
        : Matter m ( matter 1000.0 0.5 0.3 )
        : ~ BodySpec s ( body_spec DYNAMIC ( v3 * 0.6 # f k + 2.0 # f k 0.0 ) )
        = . s spin ( v3 3.0 # f k 1.0 )
        : i b ( must ( phys_put w s fo m ) )
        : Part part ( part_of_solid w fo 96 )
        : f v / ( body_mass w b ) 1000.0
        ( ok `the volume of a solid and of its part, share off` < ( float_abs - / ( volume part ) v 1.0 ) 0.003 - / ( volume part ) v 1.0 )
        : i mat ( scene_material sc ( material_new `m` ( v3_all 0.5 ) 0.0 0.5 ) )
        : i mesh ( scene_mesh sc ( mesh_of_part `solid` part mat ) )
        : i node ( scene_put sc `body` ( mesh_at mesh ) ( v3_zero ) )
        ( vec_push [i] bodies b )
        ( vec_push [i] nodes node )
        ( take_follow t b node )
        = k + k 1
    }
    ( take_frame t w 0.0 )
    : ( Vec V3 ) was ( vec_new [V3] )
    = k 1
    ~ <= k 300 {
        ( phys_step w 0.016666666666666666 )
        ( take_frame t w / # f k 60.0 )
        ? == 0 % k 25 { ~ b bodies { ( vec_push [V3] was ( v3_add . ( body_pose w b ) p ( quat_turned . ( body_pose w b ) q ( v3 0.0 1.0 0.0 ) ) ) ) } } {}
        = k + k 1
    }
    : Anim a ( take_anim t `run` 0.001 0.002 )
    : ~ i keys 0
    ~ m . a motions { = keys + keys ( vec_len [f] . m times ) }
    : i an ( scene_anim sc a )
    ( ok `the scene is whole` == 0 ( string_len ( scene_problem sc ) ) 0.0 )
    ( ok `keys kept, of 3010` < keys 1800 # f keys )
    : ~ f off 0.0
    : ~ i at 0
    = k 25
    ~ <= k 300 {
        : Pose ps ( pose_at sc an / # f k 60.0 )
        ~ n nodes {
            = off ( f_max off ( v3_dist ( aff_point ( vec_at [Aff] . ps world n ) ( v3 0.0 1.0 0.0 ) ) ( vec_at [V3] was at ) ) )
            = at + at 1
        }
        = k + k 25
    }
    ( ok `the animation and the run apart at most, m` < off 0.004 off )
    ^ ? == g_fail 0 0 1
}
