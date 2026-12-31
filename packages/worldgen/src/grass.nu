// worldgen/grass.nu — grass, sedge, reeds, cotton grass and ferns, blade by blade.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/flora/src/sprig.nu`

// A blade of grass from the ground up, in `segs` pieces, bending over towards `lean`.
@ grass_blade inout Part p V3 at V3 lean f high f wid f bend i segs → v {
    : V3 side ( v3_unit_or ( v3_cross ( v3 0.0 1.0 0.0 ) lean ) ( v3 1.0 0.0 0.0 ) )
    : i v ( part_vertices p )
    : ~ i k 0
    ~ <= k segs {
        : f t / # f k # f segs
        : f out * * bend high * t t
        : V3 q ( v3_add ( v3_mad at lean out ) ( v3 0.0 * high - t * * 0.45 bend * t t 0.0 ) )
        : V3 nr ( v3_unit ( v3_add ( v3_scale lean -1.0 ) ( v3 0.0 * * 1.6 bend t 0.0 ) ) )
        : f w * wid ( float_sqrt ( f_max 0.0 - 1.0 * t t ) )
        ? == k segs { ( push3 . p pos q ) ( push3 . p nrm nr ) } {
            ( push3 . p pos ( v3_mad q side * -0.5 w ) ) ( push3 . p pos ( v3_mad q side * 0.5 w ) )
            ( push3 . p nrm nr ) ( push3 . p nrm nr )
        }
        ? & > k 0 < k segs { : i a + v * 2 - k 1 ( part_quad p a + a 1 + a 3 + a 2 ) } {}
        ? == k segs { : i a + v * 2 - k 1 ( part_tri p a + a 1 + a 2 ) } {}
        = k + k 1
    }
}

@ __round inout Luck l → V3 { : f a ( luck l 0.0 6.283185307 ) ^ @ V3 { ( float_cos a ) 0.0 ( float_sin a ) } }

// A patch about `wide` across of `n` blades in tufts, each of a height up to `high`.
@ grass_patch i seed f wide i n i tufts f high f wid f bend → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 6000 )
    : ~ V3 mid ( v3_zero )
    : ~ f grow 1.0
    : i each ( _max_i 1 / n tufts )
    : ~ i k 0
    ~ < k n {
        ? == % k each 0 { : f r * * 0.5 wide ( float_sqrt ( luck l 0.0 1.0 ) ) = mid ( v3_scale ( __round l ) r ) = grow ( luck l 0.55 1.0 ) } {}
        : V3 d ( __round l )
        : V3 at ( v3_add ( v3_mad mid d * ( luck l 0.0 1.0 ) 0.07 ) ( v3 0.0 -0.03 0.0 ) )
        ( grass_blade p at ( v3_unit ( v3_add d ( v3 0.35 0.0 0.12 ) ) ) * * high grow ( luck l 0.45 1.05 ) * wid ( luck l 0.7 1.2 ) * bend ( luck l 0.3 1.4 ) 4 )
        = k + k 1
    }
    ^ p
}

// White tufts on thin stalks: what a bog looks like in July.
@ cotton_heads i seed f wide i n f high → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 6500 )
    : ~ i k 0
    ~ < k n {
        : V3 at ( v3_scale ( __round l ) * * 0.5 wide ( float_sqrt ( luck l 0.0 1.0 ) ) )
        : V3 top ( v3_add at ( v3 ( luck l -0.05 0.05 ) * high ( luck l 0.75 1.1 ) ( luck l -0.05 0.05 ) ) )
        : ~ i j 0
        ~ < j 60 {
            : V3 d ( v3_unit ( v3 ( luck l -1.0 1.0 ) ( luck l -1.3 0.7 ) ( luck l -1.0 1.0 ) ) )
            ( needle p top d ( v3_basis_x d ) ( luck l 0.012 0.026 ) 0.006 )
            = j + j 1
        }
        ( stick p at top 0.0012 0.001 3 )
        = k + k 1
    }
    ^ p
}

// Fronds in a ring, each with leaflets to both sides that have teeth of their own.
@ fern_part i seed f high → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 6900 )
    : i fronds + 7 ( luck_i l 4 )
    : ~ i k 0
    ~ < k fronds {
        : f a + * 6.283185 / # f k # f fronds ( luck l -0.25 0.25 )
        : V3 o @ V3 { ( float_cos a ) 0.0 ( float_sin a ) }
        : V3 sd @ V3 { - 0.0 ( float_sin a ) 0.0 ( float_cos a ) }
        : f len * high ( luck l 0.8 1.2 )
        : ~ i j 1
        ~ < j 26 {
            : f t / # f j 26.0
            : V3 at ( v3_add ( v3_scale o * * 0.85 len ( float_pow t 1.35 ) ) ( v3 0.0 * len - * 1.15 t * 0.62 * t t 0.0 ) )
            : V3 along ( v3_unit ( v3_add ( v3_scale o 1.0 ) ( v3 0.0 - 1.0 * 1.4 t 0.0 ) ) )
            : f lw * * 0.30 len * ( f_smoothstep 0.0 0.3 t ) ( float_pow ( f_max 0.0 - 1.04 t ) 0.8 )
            : V3 up ( v3_unit ( v3_cross sd along ) )
            : ~ f s -1.0
            ~ < s 2.0 {
                : V3 d ( v3_unit ( v3_add ( v3_scale sd s ) ( v3_scale along 0.32 ) ) )
                : V3 tip ( v3_add ( v3_mad at d lw ) ( v3 0.0 * lw -0.18 0.0 ) )
                : ~ i q 0
                ~ < q 6 {
                    : f u / + # f q 0.5 6.0
                    : V3 b ( v3_lerp at tip u )
                    : f tl * * 0.030 ( float_sqrt / len 0.5 ) - 1.05 u
                    ( blade p ( v3_mad b along - 0.0 tl ) ( v3_mad b along tl ) d up * 0.19 lw 0.5 0.0 )
                    = q + q 1
                }
                = s + s 2.0
            }
            = j + j 1
        }
        = k + k 1
    }
    ^ p
}

@ _max_i i a i b → i { ^ ? > a b a b }
