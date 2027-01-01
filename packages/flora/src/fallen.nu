// flora/src/fallen.nu — what lies in a wood: trunks at every age, what a tree tears up when
// it goes over, and stumps that stay when one breaks.
//
// A tree that fell this year is the tree itself, laid down. These are the parts it has not
// while it stands, and what is left of it after twenty, fifty and a hundred years. Colours
// are in the corners, all of one material.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`

@ __bark → V3 { ^ ( v3 0.105 0.082 0.064 ) }

@ __bare_wood → V3 { ^ ( v3 0.158 0.142 0.122 ) }

@ __rot → V3 { ^ ( v3 0.098 0.052 0.026 ) }

@ __mosses → V3 { ^ ( v3 0.058 0.084 0.018 ) }

@ __earth → V3 { ^ ( v3 0.062 0.044 0.030 ) }

// How far to the side of x the middle of a fallen trunk is, at `t` of its length: 0 its foot, 1 its top. What is met
// with has to bend as what is seen does.
@ log_bend i seed f len f t → f {
    : ~ Luck l ( luck_new + seed 9150 )
    ^ * * 0.05 len ( float_sin + ( luck l 0.0 6.283 ) * 2.6 t )
}

// A trunk that lies along x, its middle at 0, `len` long and `thick` in radius at its foot. `age` 0: in its bark; about
// 0.35: bare and grey, splinters of bark on it; 0.7: moss over its back, its wood gone soft; 1: sunk into a low ridge under
// the moss. `around` corners a ring, 5 or more, and `rows` rings a metre.
@ fallen_log i seed f len f thick f age i around f rows → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9100 )
    : i up ? > # i * len rows 2 # i * len rows 2
    : i n ? > around 5 around 5
    // (an old one has come apart where it lay over a stone or another trunk)
    : f gap ( luck l 0.3 0.7 )
    : f broken ( f_smoothstep 0.45 0.75 age )
    : ~ i j 0
    ~ <= j up {
        : f t / # f j # f up
        : f near / ( float_abs - t gap ) 0.030
        : f open * broken ( f_max 0.0 - 1.0 near )
        : f bend ( log_bend seed len t )
        : ~ f first 0.0
        : ~ i k 0
        ~ <= k n {
            : f a * 6.283185307179586 / # f % k n # f n
            : V3 o @ V3 { 0.0 ( float_cos a ) ( float_sin a ) }
            : V3 at ( v3_mad ( v3 * len - t 0.5 0.0 0.0 ) o thick )
            : f grain ( fbm3 seed ( v3_mul at ( v3 2.4 13.0 13.0 ) ) 4 2.1 0.6 )
            : f lump ( fbm3 + seed 9 ( v3_scale at 1.7 ) 3 2.0 0.5 )
            // it sinks as it rots: the underside is in the ground, the back flattens
            : f flat - 1.0 * 0.50 ( f_smoothstep 0.55 1.0 age )
            : f r * * * thick - 1.0 * 0.42 t + 1.0 + * 0.13 grain * * 0.50 age lump - 1.0 * 0.85 open
            // (the last corner of a ring is the first one again)
            : f torn ? | == j 0 == j up ? == k n first ( luck l -0.30 0.10 ) 0.0
            ? == k 0 { = first torn } {}
            ( push3 . p pos ( v3 + * len - t 0.5 * thick torn * r * flat . o y + * r . o z bend ) )
            : f moss * ( f_smoothstep 0.10 0.75 + . o y + * 1.5 - age 0.52 * 1.3 ( fbm3 + seed 4 ( v3_scale at 3.1 ) 3 2.0 0.5 ) ) ( f_smoothstep 0.25 0.60 age )
            : f peeled ( f_smoothstep -0.10 0.15 + - * 2.6 age 0.55 ( fbm3 + seed 5 ( v3_mul at ( v3 0.9 3.0 3.0 ) ) 3 2.0 0.5 ) )
            : V3 wood ( v3_lerp ( __bare_wood ) ( __rot ) ( f_smoothstep 0.45 0.85 + age * 0.3 lump ) )
            : V3 skin ( v3_lerp ( __bark ) wood peeled )
            ( push3 . p col ( v3_scale ( v3_lerp skin ( __mosses ) moss ) * + 1.0 * 0.95 grain - 1.0 * 0.6 open ) )
            ( vec_push [f32] . p col # f32 1.0 )
            ? & < j up < k n { : i s + * j + n 1 k ( part_quad p s + s 1 + + s n 2 + + s n 1 ) } {}
            = k + k 1
        }
        = j + j 1
    }
    ( part_make_normals p )
    // the ends: heartwood, pale on a young one and dark on an old
    : ~ i e 0
    ~ < e 2 {
        : i v ( part_vertices p )
        : i row ? == e 0 0 * up + n 1
        : f s ? == e 0 -1.0 1.0
        ( push3 . p pos ( v3 * s * 0.5 - len thick 0.0 ( log_bend seed len # f e ) ) )
        ( push3 . p nrm ( v3 s 0.0 0.0 ) )
        : ~ i k 0
        ~ <= k n { : V3 q ( at3 . p pos + row k ) ( push3 . p pos q ) ( push3 . p nrm ( v3 s 0.0 0.0 ) ) ? > k 0 { ? == e 0 { ( part_tri p v + + v k 1 + v k ) } { ( part_tri p v + v k + + v k 1 ) } } {} = k + k 1 }
        ( paint_from p v ( v3_lerp ( v3 0.24 0.165 0.095 ) ( v3_scale ( __rot ) 0.8 ) ( f_smoothstep 0.05 0.5 age ) ) )
        = e + e 1
    }
    // stubs of limbs, fewer and shorter the older it is
    : ~ i s 0
    : i stubs # i * * 3.2 len ( f_max 0.0 - 1.0 * 1.25 age )
    ~ < s stubs {
        : i v ( part_vertices p )
        : f t ( luck l 0.25 0.97 )
        : f a ( luck l -0.9 4.0 )
        : V3 c ( v3 * len - t 0.5 0.0 ( log_bend seed len t ) )
        : V3 d ( v3_unit @ V3 { ( luck l 0.1 0.8 ) ( float_sin a ) ( float_cos a ) } )
        ( stick p c ( v3_mad c d + thick ( luck l 0.05 * 1.1 - 1.0 age ) ) * 0.10 thick 0.005 5 )
        ( paint_from p v ( v3_scale ( __bare_wood ) ( luck l 0.55 0.95 ) ) )
        = s + s 1
    }
    ^ p
}

// What a tree tears out of the ground when the wind lays it down: a plate of earth and roots, `wide` across, as it is under
// the tree while that stands, its middle at 0. Laid down with the tree it stands on its edge.
@ root_plate i seed f wide → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9200 )
    : f r * 0.5 wide
    : i rings 4
    : i n 15
    // two faces, the upper with what grew there and the lower of bare earth
    : ~ i side 0
    ~ < side 2 {
        : i v ( part_vertices p )
        : ~ i j 0
        ~ <= j rings {
            : f t / # f j # f rings
            : ~ i k 0
            ~ <= k n {
                : f a * 6.283185307179586 / # f % k n # f n
                : V3 at ( v3 * t ( float_cos a ) 0.0 * t ( float_sin a ) )
                : f rough ( fbm3 + seed 2 ( v3_scale at 2.3 ) 4 2.0 0.55 )
                : f rim * r + 1.0 * 0.42 ( fbm3 + seed 3 ( v3 * 1.6 ( float_cos a ) 0.0 * 1.6 ( float_sin a ) ) 3 2.0 0.6 )
                : f deep * * wide 0.22 * - 1.0 * t t + 1.0 * 0.9 rough
                : f y ? == side 0 * * 0.07 wide - 1.0 t - 0.0 + deep * 0.05 wide
                ( push3 . p pos @ V3 { * rim . at x y * rim . at z } )
                : V3 c ? == side 0 ( v3_lerp ( __mosses ) ( __earth ) ( f_smoothstep 0.35 0.75 + t * 0.5 rough ) ) ( v3_lerp ( __earth ) ( v3 0.118 0.084 0.056 ) ( f_smoothstep 0.0 0.5 rough ) )
                ( push3 . p col ( v3_scale c + 1.0 * 0.8 rough ) )
                ( vec_push [f32] . p col # f32 1.0 )
                ? & < j rings < k n {
                    : i s + v + * j + n 1 k
                    ? == side 0 { ( part_quad p s + s 1 + + s n 2 + + s n 1 ) } { ( part_quad p s + + s n 1 + + s n 2 + s 1 ) }
                } {}
                = k + k 1
            }
            = j + j 1
        }
        = side + side 1
    }
    ( part_make_normals p )
    // roots: thick ones out of the middle, torn at their ends, and what hangs from them
    : ~ i k 0
    ~ < k 17 {
        : f a + * 0.36960 # f k ( luck l -0.15 0.15 )
        : f out * r ( luck l 0.85 1.55 )
        : ~ V3 q @ V3 { 0.0 * -0.06 wide 0.0 }
        : ~ f thick * wide ( luck l 0.016 0.042 )
        : ~ i j 0
        ~ < j 3 {
            : f t / # f + j 1 3.0
            : V3 to @ V3 { * * out t ( float_cos + a * 0.4 - t 0.5 ) * wide + ( luck l -0.20 0.02 ) * -0.10 t * * out t ( float_sin + a * 0.4 - t 0.5 ) }
            : i v ( part_vertices p )
            ( stick p q to thick * 0.55 thick 5 )
            ( paint_from p v ( v3_scale ( v3 0.135 0.092 0.058 ) ( luck l 0.7 1.15 ) ) )
            ? > j 0 {
                : i v2 ( part_vertices p )
                ( stick p to ( v3_add to ( v3 ( luck l -0.16 0.16 ) ( luck l -0.34 -0.06 ) ( luck l -0.16 0.16 ) ) ) * 0.28 thick 0.002 3 )
                ( paint_from p v2 ( v3 0.085 0.058 0.038 ) )
            } {}
            = thick * 0.55 thick
            = q to
            = j + j 1
        }
        = k + k 1
    }
    ^ p
}

// What stays when a dead tree breaks: a stump `high` and `thick` in radius, hollow and splintered above, moss at its foot and
// brackets of a fungus up one side.
@ broken_stump i seed f high f thick → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9300 )
    : i n 12
    : i up 9
    : ~ i j 0
    ~ <= j up {
        : f t / # f j # f up
        : ~ i k 0
        ~ <= k n {
            : f a * 6.283185307179586 / # f % k n # f n
            : V3 o @ V3 { ( float_cos a ) 0.0 ( float_sin a ) }
            : V3 at ( v3_add ( v3_scale o thick ) ( v3 0.0 * high t 0.0 ) )
            : f grain ( fbm3 seed ( v3_mul at ( v3 12.0 2.2 12.0 ) ) 4 2.1 0.6 )
            : f foot * 0.55 ( float_pow ( f_max 0.0 - 1.0 * 3.2 t ) 2.0 )
            : f r * thick + - 1.0 * 0.20 t + foot * 0.14 grain
            // (its rim: long splinters on one side, low on the other)
            : f top ? == j up * * high 0.34 * + ( float_cos - a 1.1 ) * 0.9 ( noise3 + seed 6 ( v3 * 3.0 ( float_cos a ) 7.0 * 3.0 ( float_sin a ) ) ) 0.6 0.0
            ( push3 . p pos @ V3 { * r . o x + * high t top * r . o z } )
            : f moss ( f_smoothstep 0.55 -0.05 + t * 0.35 grain )
            : V3 skin ( v3_lerp ( __bark ) ( __bare_wood ) ( f_smoothstep 0.2 0.7 + t * 0.8 grain ) )
            ( push3 . p col ( v3_scale ( v3_lerp skin ( __mosses ) * 0.85 moss ) + 1.0 * 0.5 grain ) )
            ( vec_push [f32] . p col # f32 1.0 )
            ? & < j up < k n { : i s + * j + n 1 k ( part_quad p s + + s n 1 + + s n 2 + s 1 ) } {}
            = k + k 1
        }
        = j + j 1
    }
    ( part_make_normals p )
    : i v ( part_vertices p )
    // inside it is rotten, a hand below the rim
    : i rim * up + n 1
    ( push3 . p pos ( v3 0.0 * 0.80 high 0.0 ) ) ( push3 . p nrm ( v3 0.0 1.0 0.0 ) )
    : ~ i k 0
    ~ <= k n { ( push3 . p pos ( v3_mul ( at3 . p pos + rim k ) ( v3 0.97 1.0 0.97 ) ) ) ( push3 . p nrm ( v3 0.0 1.0 0.0 ) ) ? > k 0 { ( part_tri p v + + v k 1 + v k ) } {} = k + k 1 }
    ( paint_from p v ( v3_scale ( __rot ) 0.8 ) )
    : ~ i b 0
    ~ < b 5 {
        : f a + 2.4 ( luck l -0.5 0.5 )
        : f y * high + 0.18 * 0.13 # f b
        : f w * thick ( luck l 0.45 0.85 )
        : V3 o @ V3 { ( float_cos a ) 0.0 ( float_sin a ) }
        : V3 side @ V3 { - 0.0 . o z 0.0 . o x }
        : V3 c ( v3_add ( v3_scale o * 0.86 thick ) ( v3 0.0 y 0.0 ) )
        : i v2 ( part_vertices p )
        : ~ i q 0
        ~ <= q 6 {
            : f s - / # f q 3.0 1.0
            : V3 e ( v3_mad ( v3_mad c side * s w ) o * w ( float_sqrt ( f_max 0.0 - 1.0 * s s ) ) )
            ( push3 . p pos e ) ( push3 . p nrm ( v3_unit ( v3_add o ( v3 0.0 0.8 0.0 ) ) ) )
            ( push3 . p pos ( v3_add e ( v3 0.0 * -0.30 w 0.0 ) ) ) ( push3 . p nrm ( v3_unit ( v3_add o ( v3 0.0 -0.8 0.0 ) ) ) )
            ? > q 0 { : i s0 + v2 * 2 - q 1 ( part_quad p s0 + s0 2 + s0 3 + s0 1 ) } {}
            = q + q 1
        }
        : i m ( part_vertices p )
        ( push3 . p pos ( v3_add c ( v3 0.0 * 0.12 w 0.0 ) ) ) ( push3 . p nrm ( v3 0.0 1.0 0.0 ) )
        ( push3 . p pos ( v3_add c ( v3 0.0 * -0.36 w 0.0 ) ) ) ( push3 . p nrm ( v3 0.0 -1.0 0.0 ) )
        = q 1
        ~ <= q 6 { : i s0 + v2 * 2 - q 1 ( part_tri p m + s0 2 s0 ) ( part_tri p + m 1 + s0 1 + s0 3 ) = q + q 1 }
        ( paint_from p v2 ( v3_scale ( v3 0.165 0.130 0.095 ) ( luck l 0.8 1.2 ) ) )
        = b + b 1
    }
    ^ p
}
