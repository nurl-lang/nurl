// fluid3d/tests/look_fire.nu — a camp fire with its sparks, drawn by pathtrace.
//
//   look_fire out/prefix [cell] [last frame] [glow] [paths] [exposure in stops]

$ `stdlib/std/time.nu`
$ `src/particles.nu`
$ `tests/shot.nu`

@ arg i k f d → f { ^ ?? ( float_parse ( nurl_argv_get k ) ) { T x → x F _e → d } }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : ~ Smoke s ( smoke_new kit ( v3 -0.64 0.0 -0.64 ) ( v3 1.28 2.4 1.28 ) ( arg 2 0.01 ) )
    ( smoke_burns s )
    : i _p ( smoke_puff s ( puff_fire ( v3 0.0 0.1 0.0 ) 0.2 0.1 ) )
    : ~ Obstacles o ( obstacles_new )
    : ~ ( Vec Aff ) logs ( vec_new [Aff] )
    : ~ i k 0
    ~ < k 7 {
        : f a * 0.8975979 # f k
        : V3 dir ( v3_unit ( v3 * 0.75 ( float_cos a ) 0.62 * 0.75 ( float_sin a ) ) )
        : Quat q ( quat_between ( v3 0.0 1.0 0.0 ) ( v3_neg ( v3 . dir x - 0.0 . dir y . dir z ) ) )
        : Aff m ( aff_trs ( v3 * 0.2 ( float_cos a ) 0.13 * 0.2 ( float_sin a ) ) q ( v3_all 1.0 ) )
        ( vec_push [Aff] logs m )
        : i _l ( obstacles_pill o 0.032 0.2 m )
        = k + k 1
    }
    : b _o ( smoke_obstacles s o )
    : ~ Drift d ( drift_embers kit 4000 ( v3 0.0 0.15 0.0 ) 0.15 90.0 )
    = k 1
    : i last # i ( arg 3 72.0 )
    ~ <= k last {
        ? & ( smoke_step s / 1.0 24.0 ) ( drift_step_in d s / 1.0 24.0 ) {} { ( nurl_println `failed` ) ^ 1 }
        ? == 0 % k 12 { : SmokeTotals t ( smoke_totals s ) ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` heat ` ) ( nurl_print ( nurl_str_float . t heat ) ) ( nurl_print ` fuel ` ) ( nurl_print ( nurl_str_float . t fuel ) ) ( nurl_print ` speed ` ) ( nurl_println ( nurl_str_float ( smoke_speed s ) ) ) } {}
        ? & >= k 48 == 0 % k 12 {
            : ~ Scene sc ( scene_new `camp` )
            : ~ Volume v ( smoke_volume s `fire` )
            = . v glow ( arg 4 1.0 )
            = . v scatter ( v3_all 4.0 )
            = . v absorb ( v3 5.0 6.0 7.0 )
            : i vn ( scene_volume sc v )
            : i _v ( scene_put sc `fire` ( volume_at vn ) . s from )
            : i gm ( scene_material sc ( material_new `soil` ( v3 0.13 0.1 0.075 ) 0.0 0.9 ) )
            : i mf ( scene_mesh sc ( mesh_of_part `soil` ( shape_plane 12.0 12.0 1 ) gm ) )
            : i _f ( scene_put sc `soil` ( mesh_at mf ) ( v3_zero ) )
            : i wm ( scene_material sc ( material_new `wood` ( v3 0.09 0.06 0.04 ) 0.0 0.85 ) )
            : i mw ( scene_mesh sc ( mesh_of_part `log` ( shape_cylinder 0.032 0.44 24 ) wm ) )
            : i stone ( scene_material sc ( material_new `stone` ( v3 0.3 0.29 0.27 ) 0.0 0.8 ) )
            : i ms ( scene_mesh sc ( mesh_of_part `stone` ( shape_ico 1.0 2 ) stone ) )
            : ~ i j 0
            ~ < j 7 { : i _l ( scene_put_as sc `log` ( mesh_at mw ) ( vec_at [Aff] logs j ) ) = j + j 1 }
            = j 0
            ~ < j 13 {
                : f a * 0.483321947 # f j
                : f r ( rand_between 5 j 0.06 0.09 )
                : i _t ( scene_put_as sc `stone` ( mesh_at ms ) ( aff_trs ( v3 * 0.42 ( float_cos a ) 0.03 * 0.42 ( float_sin a ) ) ( quat_axis ( v3 0.0 1.0 0.0 ) # f j ) ( v3 r * 0.7 r * 0.85 r ) ) )
                = j + j 1
            }
            : i em ( scene_material sc ( material_light `ember` ( v3 60.0 16.0 2.5 ) ) )
            : i me ( scene_mesh sc ( mesh_of_part `ember` ( drift_shape d ) em ) )
            : i _e ( scene_scatter sc ( drift_scatter d me / 1.0 96.0 0.0 1.3 ) )
            = . sc sky ( sky_color ( v3 0.004 0.006 0.012 ) )
            : b _q ( shot kit sc ( v3 0.6 0.85 2.9 ) ( v3 0.0 0.68 0.0 ) 0.62 900 1000 # i ( arg 5 192.0 ) ( arg 6 -99.0 ) ( nurl_str_cat ( nurl_str_cat ( nurl_argv_get 1 ) ( nurl_str_int k ) ) `.png` ) )
        } {}
        = k + k 1
    }
    ^ 0
}
