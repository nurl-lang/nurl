// physics3d/query.nu — asking a world what is where: rays, moved shapes, places.
//
//   ( phys_ray w from way mask )             → ?Hit   the first thing on the way
//   ( phys_cast w solid turn from way mask )  → ?Hit   …for a solid that moves
//   ( phys_overlap w solid at turn mask out )  all shapes a solid would touch
//
// `way` is the whole way, not a direction: a hit's `t` is the share of it that is
// free, 0 … 1. `mask`: which categories count, -1 for all; sensors never do. What
// starts inside something hits it at 0, with a normal against the way.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rwlock.nu`
$ `num.nu`
$ `solid.nu`
$ `tree.nu`
$ `convex.nu`
$ `core.nu`
$ `batch.nu`
$ `sweep.nu`
$ `step.nu`
$ `world.nu`

: Hit { i body i shape f t V3 at V3 normal i triangle }

: _Ray { f t V3 n }

inline @ __miss → _Ray { ^ @ _Ray { 2.0 ( v3_zero ) } }

inline @ __begins_in V3 d → _Ray { ^ @ _Ray { 0.0 ( v3_neg ( v3_unit d ) ) } }

@ __ray_ball V3 o V3 d f r → _Ray {
    : f c - ( v3_dot o o ) * r r
    ? <= c 0.0 { ^ ( __begins_in d ) } {}
    : f a ( v3_dot d d )
    : f b ( v3_dot o d )
    : f q - * b b * a c
    ? | > b 0.0 < q 0.0 { ^ ( __miss ) } {}
    : f t / c + ( float_sqrt q ) - 0.0 b
    ? <= t 1.0 {} { ^ ( __miss ) }
    ^ @ _Ray { t ( v3_unit ( v3_mad o d t ) ) }
}

@ __ray_box V3 o V3 d V3 h → _Ray {
    : ~ f lo -1.0
    : ~ f hi 1.0
    : ~ V3 n ( v3_zero )
    : ~ i k 0
    ~ < k 3 {
        : f p ? == k 0 . o x ? == k 1 . o y . o z
        : f v ? == k 0 . d x ? == k 1 . d y . d z
        : f e ? == k 0 . h x ? == k 1 . h y . h z
        ? == v 0.0 { ? > ( float_abs p ) e { ^ ( __miss ) } {} } {
            : f s ? < v 0.0 1.0 -1.0
            : f a / - * s e p v
            : f b / - * - 0.0 s e p v
            ? > a lo { = lo a = n ? == k 0 @ V3 { s 0.0 0.0 } ? == k 1 @ V3 { 0.0 s 0.0 } @ V3 { 0.0 0.0 s } } {}
            = hi ( f_min hi b )
        }
        = k + k 1
    }
    ? | > lo hi < hi 0.0 { ^ ( __miss ) } {}
    ^ ? < lo 0.0 ( __begins_in d ) @ _Ray { lo n }
}

// A round wall about +Y from -h to h, and what closes it: flat ends or balls.
@ __ray_round V3 o V3 d f r f h b balls → _Ray {
    : f a + * . d x . d x * . d z . d z
    : f b + * . o x . d x * . o z . d z
    : f c - + * . o x . o x * . o z . o z * r r
    ? balls {
        : f y ( f_clamp . o y - 0.0 h h )
        : V3 near @ V3 { . o x - . o y y . o z }
        ? <= ( v3_dot near near ) * r r { ^ ( __begins_in d ) } {}
    } { ? & <= c 0.0 <= ( float_abs . o y ) h { ^ ( __begins_in d ) } {} }
    : ~ _Ray best ( __miss )
    : f q - * b b * a c
    ? & & > a 0.0 > c 0.0 & > q 0.0 < b 0.0 {
        : f t / c + ( float_sqrt q ) - 0.0 b
        : V3 p ( v3_mad o d t )
        ? & <= t 1.0 <= ( float_abs . p y ) h { ^ @ _Ray { t ( v3_unit @ V3 { . p x 0.0 . p z } ) } } {}
    } {}
    ? balls {
        : _Ray x ( __ray_ball @ V3 { . o x - . o y h . o z } d r )
        : _Ray y ( __ray_ball @ V3 { . o x + . o y h . o z } d r )
        ^ ? < . x t . y t x y
    } {}
    ? != . d y 0.0 {
        : f s ? < . d y 0.0 1.0 -1.0
        : f t / - * s h . o y . d y
        : V3 p ( v3_mad o d t )
        ? & & >= t 0.0 <= t 1.0 <= + * . p x . p x * . p z . p z * r r { = best @ _Ray { t @ V3 { 0.0 s 0.0 } } } {}
    } {}
    ^ best
}

@ __ray_hull Cvx c V3 o V3 d → _Ray {
    : i n / ( slice_len [f] . c plane ) 4
    : ~ f lo -1.0
    : ~ f hi 1.0
    : ~ V3 nn ( v3_zero )
    : ~ i k 0
    ~ < k n {
        : V3 m ( get3 . c plane * 4 k )
        : f out - ( v3_dot m o ) ( slice_at [f] . c plane + 3 * 4 k )
        : f v ( v3_dot m d )
        ? == v 0.0 { ? > out 0.0 { ^ ( __miss ) } {} } {
            : f t / - 0.0 out v
            ? < v 0.0 { ? > t lo { = lo t = nn m } {} } { = hi ( f_min hi t ) }
        }
        = k + k 1
    }
    ? | > lo hi < hi 0.0 { ^ ( __miss ) } {}
    ^ ? < lo 0.0 ( __begins_in d ) @ _Ray { lo nn }
}

@ __ray_triangle Tri3 t V3 o V3 d → _Ray {
    : V3 e ( v3_sub . t b . t a )
    : V3 g ( v3_sub . t c . t a )
    : V3 n ( v3_cross e g )
    : f v ( v3_dot n d )
    ? == v 0.0 { ^ ( __miss ) } {}
    : V3 s ( v3_sub o . t a )
    : f x / - 0.0 ( v3_dot n s ) v
    ? & >= x 0.0 <= x 1.0 {} { ^ ( __miss ) }
    : V3 q ( v3_cross s d )
    : f k / 1.0 v
    : f u * k - 0.0 ( v3_dot q g )
    : f w * k ( v3_dot q e )
    // (a hair wide, so that nothing slips between two triangles)
    ? & & >= u -1.0e-9 >= w -1.0e-9 <= + u w 1.000000001 {} { ^ ( __miss ) }
    ^ @ _Ray { x ( v3_scale ( v3_unit n ) ? > v 0.0 -1.0 1.0 ) }
}

: _Aim { f t V3 n i tri }

@ __ray_shape Core c i s V3 from V3 way f far Work w → _Aim {
    : Placing at ( shape_now c s )
    : Rot r ( rot_of . at q )
    : V3 o ( rot_tmul r ( v3_sub from . at p ) )
    : V3 d ( rot_tmul r way )
    : i k ( _si c s S_KIND )
    : f a ( _sn c s 0 )
    : f b ( _sn c s 1 )
    ? < k K_MESH {
        : _Ray h ? == k K_BALL ( __ray_ball o d a ) ? == k K_BOX ( __ray_box o d @ V3 { a b ( _sn c s 2 ) } )
        ? == k K_CAPSULE ( __ray_round o d a b T ) ? == k K_CYLINDER ( __ray_round o d a b F ) ( __ray_hull ( cvx_at c s ) o d )
        ^ @ _Aim { . h t ( rot_mul r . h n ) -1 }
    } {}
    : i g ( _si c s S_GEO )
    : ~ f best far
    : ~ _Aim out @ _Aim { 2.0 ( v3_zero ) -1 }
    : i at0 ( vec_len [i] . w found )
    : V3 inv ( v3_over d )
    ? == k K_MESH { ( __tree_ray ( vec_at [Tree] . . c geo trees ( _gi . c geo g 5 ) ) o inv far . w found . w stack ) } {
        // a field: cell by cell along the ray
        ( __field_ray . c geo g o d far . w found )
    }
    : ~ i j at0
    ~ < j ( vec_len [i] . w found ) {
        : i t ( vec_at [i] . w found j )
        : _Ray h ( __ray_triangle ( geo_triangle . c geo g t ) o d )
        ? < . h t best { = best . h t = out @ _Aim { . h t ( rot_mul r . h n ) t } } {}
        = j + j 1
    }
    : b _t ( vec_truncate [i] . w found at0 )
    ^ out
}

// The items whose boxes a ray meets, at the end of `out`.
@ __tree_ray Tree t V3 o V3 inv f far ( Vec i ) out ( Vec i ) stack → v {
    ? == ( tree_len t ) 0 { ^ } {}
    : ( Slice f ) nb ( slice_from_vec [f] . t box )
    : ( Slice i ) link ( slice_from_vec [i] . t link )
    : ( Slice i ) st ( slice_from_vec [i] stack )
    : ~ i n 1
    ( slice_put [i] st 0 0 )
    ~ > n 0 {
        = n - n 1
        : i k ( slice_at [i] st n )
        : Box3 b ( getbox nb * 6 k )
        ? & <= . . b lo x . . b hi x < ( ray_box ( box3_wide b 1.0e-9 ) o inv far ) 1.0e300 {
            : i l ( slice_at [i] link k )
            ? < l 0 { ( vec_push [i] out - -1 l ) } {
                ( slice_put [i] st n l ) ( slice_put [i] st + n 1 + l 1 )
                = n + n 2
            }
        } {}
    }
}

@ __field_ray SolidGeo g i id V3 o V3 d f far ( Vec i ) out → v {
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . g num ) * GEO_NUMS id GEO_NUMS )
    : Box3 b ( box3_wide ( getbox w 0 ) 1.0e-6 )
    : f t0 ( ray_box b o ( v3_over d ) far )
    ? < t0 1.0e300 {} { ^ }
    : f sx ( slice_at [f] w 16 )
    : f sz ( slice_at [f] w 17 )
    : i nx - ( _gi g id 2 ) 1
    : i nz - ( _gi g id 3 ) 1
    : V3 p ( v3_mad o d t0 )
    : ~ i x # i ( f_clamp / . p x sx 0.0 # f - nx 1 )
    : ~ i z # i ( f_clamp / . p z sz 0.0 # f - nz 1 )
    : i dx ? < . d x 0.0 -1 1
    : i dz ? < . d z 0.0 -1 1
    // when the ray leaves this cell, each way
    : f ix ( float_abs ( one_over . d x ) )
    : f iz ( float_abs ( one_over . d z ) )
    ~ & & >= x 0 < x nx & >= z 0 < z nz {
        : i t * 2 + * z nx x
        ( vec_push [i] out t ) ( vec_push [i] out + t 1 )
        : f ex - * sx # f ? > dx 0 + x 1 x . o x
        : f ez - * sz # f ? > dz 0 + z 1 z . o z
        : f tx ? == . d x 0.0 1.0e300 * ix ? > dx 0 ex - 0.0 ex
        : f tz ? == . d z 0.0 1.0e300 * iz ? > dz 0 ez - 0.0 ez
        ? > ( f_min tx tz ) far { ^ } {}
        ? < tx tz { = x + x dx } { = z + z dz }
    }
}

@ __counts Core c i s i mask → b {
    ^ & & >= ( _si c s S_BODY ) 0 == 0 & SENSOR ( _si c s S_FLAGS ) != 0 & mask ( _si c s S_CAT )
}

@ __hit Core c i s f t V3 at V3 n i tri → Hit {
    : i b ( _si c s S_BODY )
    ^ @ Hit { ( handle_of b ( _bi c b B_GEN ) ) ( handle_of s ( _si c s S_GEN ) ) t at n tri }
}

@ phys_ray Physics w V3 from V3 way i mask → ?Hit {
    ? & & ( v3_within from 1.0e8 ) ( v3_within way 1.0e8 ) > ( v3_dot way way ) 0.0 {} { ^ @ ?Hit { F } }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    ( new_boxes c )
    : Work wk . w work
    : V3 inv ( v3_over way )
    : ~ _Aim best @ _Aim { 2.0 ( v3_zero ) -1 }
    : ~ i who -1
    : ~ i k 0
    ~ < k 3 {
        ( vec_clear [i] . wk found )
        ( __tree_ray ( vec_at [Tree] . c trees k ) from inv ( f_min 1.0 . best t ) . wk found . wk stack )
        : i n ( vec_len [i] . wk found )
        : ~ i j 0
        ~ < j n {
            : i s ( vec_at [i] . wk found j )
            = j + j 1
            ? ( __counts c s mask ) {} { continue }
            ? < ( ray_box ( box3_wide ( getbox ( slice_from_vec [f] . c sw ) + 7 * SWN s ) 1.0e-9 ) from inv ( f_min 1.0 . best t ) ) 1.0e300 {} { continue }
            : _Aim a ( __ray_shape c s from way ( f_min 1.0 . best t ) wk )
            ? | < . a t . best t & == . a t . best t < s who { = best a = who s } {}
        }
        = k + k 1
    }
    ? | < who 0 > . best t 1.0 { ^ @ ?Hit { F } } {}
    ^ @ ?Hit { T ( __hit c who . best t ( v3_mad from way . best t ) . best n . best tri ) }
}

// The solid itself as its core: exact edges, for questions and not for piles.
@ __sharp Cvx a → Cvx {
    : ~ Cvx c a
    = . c m 0.0
    = . c slack 0.0
    = . c core . a full
    ^ c
}

@ __asked Physics w Solid fo V3 at Quat turn → b {
    : f qq ( quat_dot turn turn )
    ^ & & ( v3_within at 1.0e8 ) & > qq 0.5 < qq 2.0 ! ( solid_flat fo )
}

// (`way` may be nothing: then only what is there from the start is hit.)
@ phys_cast Physics w Solid fo Quat turn V3 from V3 way i mask → ?Hit {
    ? & ( v3_within way 1.0e8 ) ( __asked w fo from turn ) {} { ^ @ ?Hit { F } }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    ? == 0 ( nurl_str_len ( solid_problem . c geo fo ) ) {} { ^ @ ?Hit { F } }
    ( new_boxes c )
    : Work wk . w work
    : Quat q ( quat_unit turn )
    : Cvx me ( __sharp ( cvx_of . c geo . fo kind . fo a . fo b . fo c . fo geo ) )
    : Box3 b0 ( box_seen_from_out ( solid_box3 . c geo fo ) @ Placing { from q } )
    : Box3 all ( box3_wide ( box3_join b0 @ Box3 { ( v3_add . b0 lo way ) ( v3_add . b0 hi way ) } ) 0.001 )
    : Way go @ Way { from ( v3_add from way ) q q ( v3_zero ) }
    : ~ f best 2.0
    : ~ i who -1
    : ~ i tri -1
    ( vec_clear [i] . wk found )
    : ~ i k 0
    ~ < k 3 { ( tree_meets ( vec_at [Tree] . c trees k ) all . wk found . wk stack ) = k + k 1 }
    : i n ( vec_len [i] . wk found )
    = k 0
    ~ < k n {
        : i s ( vec_at [i] . wk found k )
        = k + k 1
        ? ( __counts c s mask ) {} { continue }
        : Placing at ( shape_now c s )
        ? >= ( _si c s S_KIND ) K_MESH {
            : i gm ( _si c s S_GEO )
            ( geo_near . c geo gm ( box_seen_from all at ) . wk found . wk stack )
            : ~ i j n
            ~ < j ( vec_len [i] . wk found ) {
                : i x ( vec_at [i] . wk found j )
                : f t ( __cast_at ( cvx_triangle . c geo ( geo_triangle . c geo gm x ) ) at me go ( f_min 1.0 + best 1.0e-9 ) wk )
                ? < t best { = best t = who s = tri x } {}
                = j + j 1
            }
            : b _t ( vec_truncate [i] . wk found n )
        } {
            : f t ( __cast_at ( __sharp ( cvx_at c s ) ) at me go ( f_min 1.0 + best 1.0e-9 ) wk )
            ? | < t best & == t best < s who { = best t = who s = tri -1 } {}
        }
    }
    ? | < who 0 > best 1.0 { ^ @ ?Hit { F } } {}
    // where, and which way out
    : Placing at ( shape_now c who )
    : Cvx a ? >= tri 0 ( cvx_triangle . c geo ( geo_triangle . c geo ( _si c who S_GEO ) tri ) ) ( __sharp ( cvx_at c who ) )
    : Rot ra ( rot_of . at q )
    : V3 there ( v3_mad from way best )
    : Gap gp ( gap_between a me ( rot_tmul ra ( v3_sub there . at p ) ) ( rot_tmul_rot ra ( rot_of q ) ) ( v3_zero ) 1.0e30 wk )
    ? != . gp state 1 { ^ @ ?Hit { T ( __hit c who best there ( v3_neg ( v3_unit way ) ) tri ) } } {}
    ^ @ ?Hit { T ( __hit c who best ( v3_add . at p ( rot_mul ra ( v3_mad . gp pa . gp n . a r ) ) ) ( rot_mul ra . gp n ) tri ) }
}

@ __cast_at Cvx a Placing at Cvx b Way w f most Work wk → f {
    : f t ( way_free a at b ( v3_zero ) ( quat_one ) w + . a r . b r 0.0 most wk )
    ^ ? < t 0.0 0.0 ? >= t 1.0 2.0 t
}

// A box of its own frame, around in the world.
@ box_seen_from_out Box3 b Placing p → Box3 {
    : Rot r ( rot_of . p q )
    : V3 h ( v3_scale ( v3_sub . b hi . b lo ) 0.5 )
    : V3 m ( v3_add . p p ( rot_mul r ( v3_scale ( v3_add . b hi . b lo ) 0.5 ) ) )
    : V3 e @ V3 {
        + + * . h x ( float_abs . . r x x ) * . h y ( float_abs . . r y x ) * . h z ( float_abs . . r z x )
        + + * . h x ( float_abs . . r x y ) * . h y ( float_abs . . r y y ) * . h z ( float_abs . . r z y )
        + + * . h x ( float_abs . . r x z ) * . h y ( float_abs . . r y z ) * . h z ( float_abs . . r z z )
    }
    ^ @ Box3 { ( v3_sub m e ) ( v3_add m e ) }
}

// The shapes a solid at a place would touch, sensors left out; `out` is emptied
// first.
@ phys_overlap Physics w Solid fo V3 at Quat turn i mask ( Vec i ) out → v {
    ( vec_clear [i] out )
    ? ( __asked w fo at turn ) {} { ^ }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    ? == 0 ( nurl_str_len ( solid_problem . c geo fo ) ) {} { ^ }
    ( new_boxes c )
    : Work wk . w work
    : Quat q ( quat_unit turn )
    : Cvx me ( __sharp ( cvx_of . c geo . fo kind . fo a . fo b . fo c . fo geo ) )
    : Box3 all ( box_seen_from_out ( solid_box3 . c geo fo ) @ Placing { at q } )
    ( vec_clear [i] . wk found )
    : ~ i k 0
    ~ < k 3 { ( tree_meets ( vec_at [Tree] . c trees k ) all . wk found . wk stack ) = k + k 1 }
    : i n ( vec_len [i] . wk found )
    = k 0
    ~ < k n {
        : i s ( vec_at [i] . wk found k )
        = k + k 1
        ? ( __counts c s mask ) {} { continue }
        : Placing p ( shape_now c s )
        : ~ b in F
        ? >= ( _si c s S_KIND ) K_MESH {
            : i gm ( _si c s S_GEO )
            ( geo_near . c geo gm ( box_seen_from all p ) . wk found . wk stack )
            : ~ i j n
            ~ & ! in < j ( vec_len [i] . wk found ) {
                = in ( __over ( cvx_triangle . c geo ( geo_triangle . c geo gm ( vec_at [i] . wk found j ) ) ) p me at q wk )
                = j + j 1
            }
            : b _t ( vec_truncate [i] . wk found n )
        } { = in ( __over ( __sharp ( cvx_at c s ) ) p me at q wk ) }
        ? in { ( vec_push [i] out ( handle_of s ( _si c s S_GEN ) ) ) } {}
    }
}

@ __over Cvx a Placing p Cvx b V3 at Quat q Work wk → b {
    : Rot ra ( rot_of . p q )
    : f r + . a r . b r
    : Gap g ( gap_between a b ( rot_tmul ra ( v3_sub at . p p ) ) ( rot_tmul_rot ra ( rot_of q ) ) ( v3_zero ) + r 1.0e-6 wk )
    ^ ? == . g state 0 F ? == . g state 2 T <= . g dist r
}
