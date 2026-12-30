// tests/fuzz.nu — worlds of the worst that is let in: sizes from millimetres to
// hundreds of metres, any density, blows, forces, joints between anything, bodies
// inside each other, added and taken away all the time. Nothing may panic, and
// every place stays a number.
//
//   fuzz [worlds] [seed]
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `deps/vmath/src/noise.nu`
$ `src/physics3d.nu`

: ~ i g_n 0

: ~ i g_seed 1

@ any → f { = g_n + g_n 1 ^ ( rand_u01 g_seed g_n ) }

@ between f a f b → f { ^ + a * ( any ) - b a }

@ pick i n → i { ^ % # i * ( any ) 1.0e9 n }

// 10^a … 10^b
@ sized f a f b → f { ^ ( float_exp * 2.302585092994046 ( between a b ) ) }

@ where f r → V3 { : f x ( between - 0.0 r r ) : f y ( between - 0.0 r r ) ^ @ V3 { x y ( between - 0.0 r r ) } }

@ turned → Quat { ^ ( quat_about ( where 1.0 ) ( between -4.0 4.0 ) ) }

@ handle ! i String r → i { ^ ?? r { T h → h F _ → -1 } }

@ world i steps → b {
    : ~ PhysicsOpts o ( phys_opts )
    = . o threads + 1 ( pick 3 )
    = . o substeps + 1 ( pick 6 )
    = . o gravity ? == 0 ( pick 4 ) ( where 100.0 ) @ V3 { 0.0 -9.81 0.0 }
    = . o still_for ? == 0 ( pick 3 ) 0.0 0.3
    : ~ Physics w ( phys_new o )
    : f lo ( between -3.0 0.0 )
    : f hi + lo ( between 0.0 3.0 )
    : ( Vec i ) hulls ( vec_new [i] )
    : ( Vec V3 ) p ( vec_new [V3] )
    : ~ i k 0
    ~ < k 5 {
        ( vec_clear [V3] p )
        : f r ( sized lo hi )
        : V3 flat ( v3 1.0 ( sized -4.0 0.0 ) ( between 0.1 1.0 ) )
        : ~ i j 0
        ~ < j + 4 ( pick 60 ) { ( vec_push [V3] p ( v3_mul ( where r ) flat ) ) = j + j 1 }
        ?? ( phys_hull w p ) { T h → { ( vec_push [i] hulls h ) } F _ → {} }
        = k + k 1
    }
    ( vec_clear [V3] p )
    : ( Vec i ) x ( vec_new [i] )
    = k 0
    ~ < k 60 { ( vec_push [V3] p ( where 10.0 ) ) ( vec_push [i] x ( pick 60 ) ) = k + k 1 }
    : i mesh ( handle ( phys_mesh w p x == 0 ( pick 2 ) ) )
    : ( Vec f ) h ( vec_new [f] )
    = k 0
    ~ < k 64 { ( vec_push [f] h ( between -2.0 2.0 ) ) = k + k 1 }
    : i field ( handle ( phys_field w 8 8 ( v2 ( sized -1.0 1.0 ) ( sized -1.0 1.0 ) ) h ) )
    : ( Vec i ) bodies ( vec_new [i] )
    : ( Vec i ) joints ( vec_new [i] )
    : ( Vec Touching ) ev ( vec_new [Touching] )
    : ( Vec i ) over ( vec_new [i] )
    : ~ b fine T
    = k 0
    ~ & fine < k steps {
        : ~ i j 0
        : i more ? == k 0 40 ( pick 3 )
        ~ < j more {
            : i t ( pick 8 )
            : Solid fo ? == t 0 ( solid_ball ( sized lo hi ) ) ? == t 1 ( solid_box ( v3 ( sized lo hi ) ( sized lo hi ) ( sized lo hi ) ) )
            ? == t 2 ( solid_capsule ( sized lo hi ) ( sized lo hi ) ) ? == t 3 ( solid_cylinder ( sized lo hi ) ( sized lo hi ) )
            ? == t 4 ( solid_mesh mesh ) ? == t 5 ( solid_field field ) ? == ( vec_len [i] hulls ) 0 ( solid_ball 1.0 ) ( solid_hull ( vec_at [i] hulls ( pick ( vec_len [i] hulls ) ) ) )
            : i motion ? | == t 4 == t 5 ( pick 2 ) ? < ( pick 6 ) 5 DYNAMIC ( pick 2 )
            : ~ BodySpec s ( body_spec motion ( where 8.0 ) )
            = . s turn ( turned )
            = . s speed ( where ? == 0 ( pick 5 ) 1.0e5 5.0 )
            = . s spin ( where ? == 0 ( pick 5 ) 1.0e4 5.0 )
            = . s bullet == 0 ( pick 4 )
            = . s mass ? == 0 ( pick 5 ) ( sized -3.0 6.0 ) 0.0
            : i b ( handle ( phys_put w s fo ( matter ( sized -3.0 5.0 ) ( between 0.0 2.0 ) ( any ) ) ) )
            ? >= b 0 { ( vec_push [i] bodies b ) } {}
            ? & >= b 0 == 0 ( pick 5 ) { : i _s ( handle ( body_add_at w b ( solid_ball ( sized lo hi ) ) ( matter 100.0 0.5 0.0 ) ( where 2.0 ) ( turned ) @ Touches { 1 -1 0 == 0 ( pick 3 ) } ) ) } {}
            = j + j 1
        }
        : i n ( vec_len [i] bodies )
        : i a ( vec_at [i] bodies ( pick n ) )
        : i c ( vec_at [i] bodies ( pick n ) )
        : i act ( pick 14 )
        ? == act 0 { ( body_remove w a ) } {}
        ? == act 1 { : b _k ( body_kick w a ( where ( sized -2.0 12.0 ) ) ( where 10.0 ) ) } {}
        ? == act 2 { : b _k ( body_push w a ( where ( sized -2.0 15.0 ) ) ( where 10.0 ) ) } {}
        ? == act 3 { : b _k ( body_set_pose w a ( where 10.0 ) ( turned ) ) } {}
        ? == act 4 { : b _k ( body_move_to w a ( where 10.0 ) ( turned ) 0.016 ) } {}
        ? & >= act 5 <= act 9 {
            : V3 at ( where 8.0 )
            : !i String r ? == act 5 ( joint_ball w a c at ) ? == act 6 ( joint_hinge w a c at ( where 1.0 ) ) ? == act 7 ( joint_slider w a c at ( where 1.0 ) )
            ? == act 8 ( joint_cone w a c at ( where 1.0 ) ( between 0.0 3.0 ) ) ( joint_wheel w a c at ( where 1.0 ) ( where 1.0 ) ( sized -1.0 2.0 ) 0.5 )
            ?? r {
                T q → {
                    ( vec_push [i] joints q )
                    ? == 0 ( pick 2 ) { : b _l ( joint_limits w q ( between -2.0 0.0 ) ( between 0.0 2.0 ) ) } {}
                    ? == 0 ( pick 2 ) { : b _m ( joint_motor w q ( between -100.0 100.0 ) ( sized -2.0 10.0 ) ) } {}
                    ? == 0 ( pick 3 ) { : b _d ( joint_dry w q ( sized -2.0 6.0 ) ) } {}
                    ? == 0 ( pick 3 ) { ( joint_touch w q T ) } {}
                }
                F _ → {}
            }
        } {}
        ? & == act 10 > ( vec_len [i] joints ) 0 { ( joint_remove w ( vec_at [i] joints ( pick ( vec_len [i] joints ) ) ) ) } {}
        ? == act 11 { : ?Hit _h ( phys_ray w ( where 20.0 ) ( where 40.0 ) -1 ) } {}
        ? == act 12 { : ?Hit _h ( phys_cast w ( solid_box ( v3 ( sized lo hi ) 0.1 0.2 ) ) ( turned ) ( where 20.0 ) ( where 40.0 ) -1 ) } {}
        ? == act 13 { ( phys_overlap w ( solid_capsule 0.5 ( sized lo hi ) ) ( where 8.0 ) ( turned ) -1 over ) } {}
        ( phys_step w ( sized -3.0 -1.0 ) )
        ( phys_events w ev )
        ? == 0 & k 7 {
            ( phys_points w ev )
            : PhysicsSums e ( phys_sums w )
            ? ( is_real . e kinetic ) {} { = fine F }
            ~ b bodies {
                : Placing at ( body_pose w b )
                ? & ( v3_real . at p ) < ( float_abs - ( quat_dot . at q . at q ) 1.0 ) 1.0e-6 {} { = fine F }
            }
        } {}
        = k + k 1
    }
    ^ fine
}

@ main → i {
    : i n ? > ( nurl_argv_count ) 1 ( nurl_str_to_int ( nurl_argv_get 1 ) ) 40
    : i s0 ? > ( nurl_argv_count ) 2 ( nurl_str_to_int ( nurl_argv_get 2 ) ) 1
    : ~ i bad 0
    : ~ i k 0
    ~ < k n {
        = g_seed + s0 k
        = g_n 0
        ? ( world 60 ) {} { = bad + bad 1 ( nurl_print `FAIL no number any more, seed ` ) ( nurl_println ( nurl_str_int g_seed ) ) }
        = k + k 1
    }
    ( nurl_print ? == bad 0 `ok   ` `FAIL ` )
    ( nurl_print ( nurl_str_int n ) )
    ( nurl_println ` worlds of the worst that is let in` )
    ^ ? == bad 0 0 1
}
