// tests/check.nu — identities, and known values that every machine must give.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `src/vmath.nu`

: ~ i g_fail 0

@ ok s what b good → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println what )
}

@ near f a f b f eps → b { ^ < ( float_abs - a b ) eps }

@ near3 V3 a V3 b f eps → b { ^ & & ( near . a x . b x eps ) ( near . a y . b y eps ) ( near . a z . b z eps ) }

@ rnd3 i k → V3 { ^ @ V3 { ( rand_between 7 * 3 k -2.0 2.0 ) ( rand_between 7 + 1 * 3 k -2.0 2.0 ) ( rand_between 7 + 2 * 3 k -2.0 2.0 ) } }

@ transforms → v {
    : ~ b inv T
    : ~ b rot T
    : ~ b split T
    : ~ b nrm T
    : ~ b boxes T
    : ~ b basis T
    : ~ b look T
    : ~ i k 0
    ~ < k 500 {
        : Quat q ( quat_axis ( rnd3 k ) ( rand_between 9 k -7.0 7.0 ) )
        : V3 s0 ( rnd3 + k 900 )
        : V3 s @ V3 { + 0.1 ( float_abs . s0 x ) + 0.1 ( float_abs . s0 y ) + 0.1 ( float_abs . s0 z ) }
        : Aff m ( aff_trs ( rnd3 + k 1000 ) q ( v3_mul s @ V3 { ? == % k 2 0 1.0 -1.0 1.0 1.0 } ) )
        : V3 p ( rnd3 + k 2000 )
        : V3 p2 ( rnd3 + k 3000 )
        ?? ( aff_inverse m ) { T w → { ? ( near3 ( aff_point w ( aff_point m p ) ) p 1.0e-9 ) {} { = inv F } } F → { = inv F } }
        : Aff r ( aff_trs ( v3_zero ) q ( v3_all 1.0 ) )
        ? & ( near3 ( quat_rotate q p ) ( aff_point r p ) 1.0e-12 ) ( near3 ( quat_rotate ( quat_mul q ( quat_axis p2 0.7 ) ) p ) ( quat_rotate q ( quat_rotate ( quat_axis p2 0.7 ) p ) ) 1.0e-12 ) {} { = rot F }
        : Trs t ( aff_split m )
        ? ( near3 ( aff_point ( aff_trs . t t . t r . t s ) p ) ( aff_point m p ) 1.0e-9 ) {} { = split F }
        // a normal stays across the surface, and on its side
        : V3 e1 ( v3_cross p p2 )
        : V3 n ( v3_unit e1 )
        : V3 mn ( aff_normal m n )
        ? & & < ( float_abs ( v3_dot mn ( aff_dir m p ) ) ) 1.0e-9 < ( float_abs ( v3_dot mn ( aff_dir m p2 ) ) ) 1.0e-9 > ( v3_dot mn ( aff_dir m n ) ) 0.0 {} { = nrm F }
        : Box3 b ( box3_grow ( box3_grow ( box3_none ) p ) p2 )
        : Box3 mb ( box3_moved b m )
        : V3 c ( aff_point m ( v3 . . b lo x . . b hi y . . b lo z ) )
        : Box3 mb2 ( box3_grow mb c )
        ? & ( near3 . mb2 lo . mb lo 1.0e-9 ) ( near3 . mb2 hi . mb hi 1.0e-9 ) {} { = boxes F }
        ? ( near3 ( v3_cross ( v3_basis_x n ) ( v3_basis_y n ) ) n 1.0e-12 ) {} { = basis F }
        : Aff l ( aff_look p p2 ( v3 0.0 1.0 0.0 ) )
        ? & ( near3 ( v3_neg . l z ) ( v3_unit ( v3_sub p2 p ) ) 1.0e-12 ) ( near ( aff_det l ) 1.0 1.0e-12 ) {} { = look F }
        = k + k 1
    }
    ( ok `inverse undoes` inv )
    ( ok `quaternions rotate as matrices, and compose` rot )
    ( ok `split and put together, mirrored too` split )
    ( ok `normals stay across and on their side` nrm )
    ( ok `a moved box holds the moved corners` boxes )
    ( ok `a frame around a normal is right-handed` basis )
    ( ok `a camera looks along -Z` look )
    ( ok `a flat transform has no inverse` ?? ( aff_inverse ( aff_trs ( v3_zero ) ( quat_one ) ( v3 1.0 0.0 1.0 ) ) ) { T _ → F F → T } )
    ( ok `opposite vectors: half a turn` ( near3 ( quat_rotate ( quat_between ( v3 0.0 0.0 1.0 ) ( v3 0.0 0.0 -1.0 ) ) ( v3 0.0 0.0 1.0 ) ) ( v3 0.0 0.0 -1.0 ) 1.0e-9 ) )
    : Quat h ( quat_slerp ( quat_one ) ( quat_axis ( v3 0.0 1.0 0.0 ) 2.0 ) 0.25 )
    ( ok `slerp keeps an even speed` ( near3 ( quat_rotate h ( v3 1.0 0.0 0.0 ) ) ( quat_rotate ( quat_axis ( v3 0.0 1.0 0.0 ) 0.5 ) ( v3 1.0 0.0 0.0 ) ) 1.0e-12 ) )
    ( ok `no direction: the other vector` ( near3 ( v3_unit_or ( v3_zero ) ( v3 1.0 0.0 0.0 ) ) ( v3 1.0 0.0 0.0 ) 0.0000001 ) )
    ( ok `a tiny and a huge vector keep their direction` & ( near3 ( v3_unit ( v3 3.0e-200 4.0e-200 0.0 ) ) ( v3 0.6 0.8 0.0 ) 1.0e-12 ) ( near3 ( v3_unit ( v3 3.0e200 4.0e200 0.0 ) ) ( v3 0.6 0.8 0.0 ) 1.0e-12 ) )
}

@ noises → v {
    : ~ f lo 9.0
    : ~ f hi -9.0
    : ~ f sum 0.0
    : ~ f jump 0.0
    : ~ f div 0.0
    : ~ i bits 0
    : ~ b cells T
    : i n 20000
    : ~ i k 0
    ~ < k n {
        : V3 p ( v3_scale ( rnd3 k ) 40.0 )
        : f a ( noise3 5 p )
        = lo ( f_min lo a )
        = hi ( f_max hi a )
        = sum + sum a
        = jump ( f_max jump ( float_abs - a ( noise3 5 ( v3_add p ( v3_all 1.0e-6 ) ) ) ) )
        = bits ( hash_mix ^^ bits ( f64_bits_of a ) )
        ? < k 500 {
            : f e 0.05
            : f d + + - . ( curl3 5 ( v3_add p ( v3 e 0.0 0.0 ) ) ) x . ( curl3 5 ( v3_sub p ( v3 e 0.0 0.0 ) ) ) x
            - . ( curl3 5 ( v3_add p ( v3 0.0 e 0.0 ) ) ) y . ( curl3 5 ( v3_sub p ( v3 0.0 e 0.0 ) ) ) y
            - . ( curl3 5 ( v3_add p ( v3 0.0 0.0 e ) ) ) z . ( curl3 5 ( v3_sub p ( v3 0.0 0.0 e ) ) ) z
            = div ( f_max div ( float_abs d ) )
            : Worley c ( cell3 5 p )
            ? & <= . c d1 . c d2 < . c d1 1.7320508 {} { = cells F }
        } {}
        = k + k 1
    }
    ( ok `noise stays in its range and fills it` & & >= lo -1.1 <= hi 1.1 & < lo -0.6 > hi 0.6 )
    ( ok `noise has no bias` < ( float_abs / sum # f n ) 0.01 )
    ( ok `noise is continuous` < jump 1.0e-4 )
    ( ok `the flow of curl3 has no source` < div 0.12 )
    ( ok `cell distances in order` cells )
    ( ok `noise at the lattice is 0` == 0.0 ( noise3 5 ( v3 3.0 -4.0 7.0 ) ) )
    ( ok `noise of a point that is no number` == 0.0 ( noise3 5 ( v3 ( float_nan ) 0.0 0.0 ) ) )
    ( nurl_print `noise bits ` ) ( nurl_println ( nurl_str_int bits ) )
}

@ f64_bits_of f x → i { ^ # i * x 1.0e15 }

@ colours_and_curves → v {
    : ~ b rt T
    : ~ i k 0
    ~ < k 256 { : f c / # f k 255.0 ? ( near ( linear_to_srgb ( srgb_to_linear c ) ) c 1.0e-9 ) {} { = rt F } = k + k 1 }
    ( ok `sRGB there and back` rt )
    : V3 d65 ( blackbody 6504.0 )
    : V3 warm ( blackbody 2700.0 )
    ( ok `6500 K is about white, 2700 K orange` & & < ( float_abs - . d65 x 1.0 ) 0.06 < ( float_abs - . d65 z 1.0 ) 0.09 & > . warm x 1.5 < . warm z 0.35 )
    : ~ Track3 t ( track3_new )
    ( track3_key t 4.0 ( v3 6.0 3.0 2.0 ) )
    ( track3_key t 0.0 ( v3 0.0 2.0 9.0 ) )
    ( track3_key t 1.0 ( v3 9.0 9.0 9.0 ) )
    ( track3_key t 1.0 ( v3 1.0 1.0 1.0 ) )
    ( ok `a track goes through its keys, whatever their order` & & ( near3 ( track3_at t 0.0 ) ( v3 0.0 2.0 9.0 ) 1.0e-12 ) ( near3 ( track3_at t 1.0 ) ( v3 1.0 1.0 1.0 ) 1.0e-12 ) & ( near3 ( track3_at t 4.0 ) ( v3 6.0 3.0 2.0 ) 1.0e-12 ) ( near3 ( track3_at t 99.0 ) ( v3 6.0 3.0 2.0 ) 1.0e-12 ) )
    ( ok `and smoothly` < ( v3_dist ( track3_at t 0.9999 ) ( track3_at t 1.0001 ) ) 0.002 )
    ( ok `an empty track` ( near3 ( track3_at ( track3_new ) 1.0 ) ( v3_zero ) 1.0e-12 ) )
}

@ main → i {
    ( transforms )
    ( noises )
    ( colours_and_curves )
    ( nurl_println ? == g_fail 0 `vmath: all passed` `vmath: FAILURES` )
    ^ ? == g_fail 0 0 1
}
