// worldgen/plants.nu — what grows between the trees: blueberry, heather, juniper, dwarf
// birch and willow, flowers, and wood that has fallen.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/flora/src/sprig.nu`
$ `deps/flora/src/tree.nu`

// Low shrubs over a patch `wide` across: stems that fork, a leaf at every step. The
// leaves come back in `green`, the stems in `wood`.
@ shrub_patch inout Part wood inout Part green i seed f wide f high i stems f leaf → v {
    : ~ Luck l ( luck_new + seed 7000 )
    : ~ i k 0
    ~ < k stems {
        : f a ( luck l 0.0 6.283185 )
        : f r * * 0.5 wide ( float_sqrt ( luck l 0.0 1.0 ) )
        : V3 from @ V3 { * r ( float_cos a ) -0.02 * r ( float_sin a ) }
        // lower towards the rim of the patch
        : f h * * high ( luck l 0.55 1.0 ) - 1.0 * 0.5 ( float_pow / r * 0.5 wide 2.0 )
        : ~ V3 p from
        : ~ V3 dir ( v3_unit ( v3 ( luck l -0.6 0.6 ) 1.0 ( luck l -0.6 0.6 ) ) )
        : f step * 1.3 leaf
        : ~ f u 0.0
        ~ < u h {
            : V3 q ( v3_mad p dir step )
            ( stick wood p q 0.0016 0.0013 3 )
            : ~ i j 0
            ~ < j 3 {
                : V3 d ( v3_unit ( v3 ( luck l -1.0 1.0 ) ( luck l -0.1 0.8 ) ( luck l -1.0 1.0 ) ) )
                : V3 at ( v3_mad q d * leaf ( luck l 0.1 1.6 ) )
                : V3 sd ( v3_unit_or ( v3_cross d ( v3 ( luck l -0.5 0.5 ) 1.0 ( luck l -0.5 0.5 ) ) ) ( v3 1.0 0.0 0.0 ) )
                : f s * leaf ( luck l 0.7 1.2 )
                ( blade green at ( v3_mad at d s ) sd ( v3 0.0 1.0 0.0 ) * 0.62 s 0.45 * 0.08 s )
                = j + j 1
            }
            = p q
            = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.30 0.30 ) 0.05 ( luck l -0.30 0.30 ) ) ) )
            = u + u step
        }
        = k + k 1
    }
}

// Heather: upright twigs set all round with tiny leaves, bells towards the tips.
@ heather_patch inout Part green inout Part bells i seed f wide f high i stems → v {
    : ~ Luck l ( luck_new + seed 7300 )
    : ~ i k 0
    ~ < k stems {
        : f a ( luck l 0.0 6.283185 )
        : f r * * 0.5 wide ( float_sqrt ( luck l 0.0 1.0 ) )
        : f h * * high ( luck l 0.6 1.05 ) - 1.0 * 0.45 ( float_pow / r * 0.5 wide 2.0 )
        : V3 at @ V3 { * r ( float_cos a ) -0.02 * r ( float_sin a ) }
        : V3 dir ( v3_unit ( v3 + ( luck l -0.3 0.3 ) * 0.5 / . at x wide 1.0 + ( luck l -0.3 0.3 ) * 0.5 / . at z wide ) )
        : ~ f u * 0.25 h
        ~ < u h {
            : V3 q ( v3_mad at dir u )
            : f t / u h
            : V3 d ( v3_unit ( v3 ( luck l -1.0 1.0 ) ( luck l 0.0 1.2 ) ( luck l -1.0 1.0 ) ) )
            ? & > t 0.6 < ( luck l 0.0 1.0 ) 0.35 {
                ( blade bells q ( v3_mad q d 0.009 ) ( v3_basis_x d ) d 0.0075 0.5 0.0 )
            } { ( needle green q d ( v3_basis_x d ) 0.013 0.0042 ) }
            = u + u 0.0045
        }
        = k + k 1
    }
}

// Juniper: a dense, prickly bush, pointed upwards.
@ juniper_part inout Part wood inout Part green i seed f high → v {
    : ~ Luck l ( luck_new + seed 7600 )
    : i stems 70
    : ~ i k 0
    ~ < k stems {
        : f a ( luck l 0.0 6.283185 )
        : f lean ( float_sqrt ( luck l 0.0 1.0 ) )
        : V3 dir0 ( v3_unit @ V3 { * lean ( float_cos a ) 1.25 * lean ( float_sin a ) } )
        : f len * high * ( luck l 0.65 1.0 ) - 1.0 * 0.35 lean
        : ~ V3 p ( v3 0.0 -0.05 0.0 )
        : ~ V3 dir dir0
        : ~ f u 0.0
        ~ < u len {
            : V3 q ( v3_mad p dir 0.08 )
            ( stick wood p q 0.004 0.0035 3 )
            ? > u * 0.12 len {
                : ~ i j 0
                ~ < j 3 {
                    : Arm r ( arm_of p dir ( v3 0.0 1.0 0.0 ) )
                    ( __needles_round green l p ( v3_mad p ( arm_dir r ( luck l 20.0 60.0 ) ( luck l 0.0 360.0 ) ) ( luck l 0.05 0.15 ) ) )
                    = j + j 1
                }
            } {}
            = p q
            = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.12 0.12 ) 0.07 ( luck l -0.12 0.12 ) ) ) )
            = u + u 0.08
        }
        = k + k 1
    }
}

@ __needles_round inout Part p inout Luck l V3 a V3 b → v {
    : Arm r ( arm_of a ( v3_sub b a ) ( v3 0.0 1.0 0.0 ) )
    : i n # i / ( v3_dist a b ) 0.0045
    : ~ i k 0
    ~ < k n {
        : V3 d ( arm_dir r ( luck l 45.0 75.0 ) ( luck l 0.0 360.0 ) )
        ( needle p ( v3_lerp a b / # f k # f n ) d ( v3_basis_x d ) 0.015 0.0030 )
        = k + k 1
    }
}

// A bush of dwarf birch or willow.
@ bush_part inout Part wood inout Part green i seed f high f leaf → v {
    : ~ Luck l ( luck_new + seed 7800 )
    : i limbs 26
    : ~ i k 0
    ~ < k limbs {
        : f a ( luck l 0.0 6.283185 )
        : f lean ( luck l 0.15 1.3 )
        : V3 x ( v3_unit @ V3 { * lean ( float_cos a ) 1.0 * lean ( float_sin a ) } )
        : ~ V3 p ( v3 * 0.12 ( float_cos a ) -0.04 * 0.12 ( float_sin a ) )
        : ~ V3 dir x
        : f len * high ( luck l 0.7 1.1 )
        : ~ f u 0.0
        ~ < u len {
            : V3 q ( v3_mad p dir 0.05 )
            ( stick wood p q 0.0045 0.004 3 )
            ? > u * 0.2 len {
                : ~ i j 0
                ~ < j 9 {
                    : V3 d ( v3_unit ( v3 ( luck l -1.0 1.0 ) ( luck l -0.4 1.0 ) ( luck l -1.0 1.0 ) ) )
                    : V3 at ( v3_mad q d ( luck l 0.01 0.13 ) )
                    : V3 e ( v3_unit ( v3_add d ( v3 ( luck l -0.6 0.6 ) ( luck l -0.6 0.6 ) ( luck l -0.6 0.6 ) ) ) )
                    ( blade green at ( v3_mad at e * leaf ( luck l 0.7 1.2 ) ) ( v3_basis_x e ) ( v3_basis_y e ) * 0.7 leaf 0.5 * 0.08 leaf )
                    = j + j 1
                }
            } {}
            = p q
            = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.2 0.2 ) 0.05 ( luck l -0.2 0.2 ) ) ) )
            = u + u 0.05
        }
        = k + k 1
    }
}

// Fireweed: a stalk with narrow leaves and a spire of blossom.
@ fireweed_part inout Part green inout Part bloom i seed f high i stalks → v {
    : ~ Luck l ( luck_new + seed 8100 )
    : ~ i k 0
    ~ < k stalks {
        : V3 at @ V3 { ( luck l -0.4 0.4 ) -0.02 ( luck l -0.4 0.4 ) }
        : f h * high ( luck l 0.7 1.1 )
        : V3 top ( v3_add at ( v3 ( luck l -0.08 0.08 ) h ( luck l -0.08 0.08 ) ) )
        ( stick green at top 0.0035 0.0015 4 )
        : ~ f t 0.12
        ~ < t 1.0 {
            : V3 q ( v3_lerp at top t )
            : f a ( luck l 0.0 6.283185 )
            : V3 d @ V3 { ( float_cos a ) ? < t 0.62 0.15 0.25 ( float_sin a ) }
            ? < t 0.62 { ( blade green q ( v3_mad q ( v3_unit d ) 0.11 ) ( v3_basis_y ( v3_unit d ) ) ( v3 0.0 1.0 0.0 ) 0.018 0.4 0.004 ) = t + t 0.011 } {
                : V3 u ( v3_unit d )
                : V3 c ( v3_mad q u * 0.030 - 1.35 t )
                : ~ i j 0
                ~ < j 4 { : V3 e ( v3_unit ( v3_add u ( v3 ( luck l -1.0 1.0 ) ( luck l -1.0 1.0 ) ( luck l -1.0 1.0 ) ) ) ) ( blade bloom c ( v3_mad c e 0.015 ) ( v3_basis_x e ) e 0.012 0.6 0.0 ) = j + j 1 }
                = t + t 0.007
            }
        }
        = k + k 1
    }
}

// A trunk on the ground, along x, broken at one end, stubs of limbs on it.
@ log_part i seed f len f thick → Part { ^ ( log_part_in seed len thick 28 24.0 ) }

// …of `around` sides, in `rows` rings a metre.
@ log_part_in i seed f len f thick i around f rows → Part {
    : ~ Part p ( part_new 0 )
    : ~ Luck l ( luck_new + seed 8300 )
    : i rings # i * len rows
    : i up ? > rings 0 rings 1
    : ~ i j 0
    ~ <= j up {
        : f t / # f j # f up
        : ~ i k 0
        ~ <= k around {
            : f a * 6.283185307179586 / # f % k around # f around
            : V3 o @ V3 { 0.0 ( float_cos a ) ( float_sin a ) }
            : V3 at ( v3_mad ( v3 * len - t 0.5 0.0 0.0 ) o thick )
            : f nz ( fbm3 seed ( v3_mul at ( v3 3.5 15.0 15.0 ) ) 4 2.1 0.6 )
            : f end ? == j 0 ( luck l -0.25 0.05 ) 0.0
            : f r * * thick - 1.0 * 0.45 t + 1.0 * 0.22 nz
            ( push3 . p pos ( v3_add ( v3 + * len - t 0.5 end * 0.10 ( float_sin * 3.1 t ) 0.0 ) ( v3_scale o r ) ) )
            : f moss * ( f_smoothstep 0.0 0.8 + . o y * 1.2 ( fbm3 + seed 4 ( v3_scale at 4.0 ) 3 2.0 0.5 ) ) 0.9
            ( push3 . p col ( v3_lerp ( v3_scale ( v3 0.13 0.105 0.085 ) + 1.0 nz ) ( v3_scale ( v3 0.05 0.075 0.016 ) + 1.0 nz ) moss ) )
            ( vec_push [f32] . p col # f32 1.0 )
            ? & < j up < k around { : i s + * j + around 1 k ( part_quad p s + s 1 + + s around 2 + + s around 1 ) } {}
            = k + k 1
        }
        = j + j 1
    }
    ( part_make_normals p )
    : ~ i s 0
    ~ < s 16 {
        : i v ( part_vertices p )
        : f t ( luck l 0.1 0.95 )
        : f a ( luck l 0.0 6.28 )
        : V3 c ( v3 * len - t 0.5 0.0 0.0 )
        : V3 d ( v3_unit @ V3 { ( luck l 0.0 0.6 ) ( float_cos a ) ( float_sin a ) } )
        ( stick p c ( v3_mad c d + thick ( luck l 0.05 0.7 ) ) 0.017 0.006 5 )
        ( paint_from p v ( v3 0.17 0.15 0.13 ) )
        = s + s 1
    }
    ^ p
}

// A stump with its roots and a rough top.
@ stump_part i seed f thick → Part {
    : ~ Part p ( part_new 0 )
    : i around 36
    : i up 14
    : ~ i j 0
    ~ <= j + up 1 {
        : f t ( f_min 1.0 / # f j # f up )
        : ~ i k 0
        ~ <= k around {
            : f a * 6.283185307179586 / # f % k around # f around
            : V3 o @ V3 { ( float_cos a ) 0.0 - 0.0 ( float_sin a ) }
            : f y - * 0.5 t 0.1
            : f nz ( fbm3 seed ( v3 * 5.0 . o x * 2.0 y * 5.0 . o z ) 4 2.1 0.6 )
            : f foot * 1.3 * ( float_exp * -7.0 t ) ( f_max 0.0 + 0.2 ( noise3 + seed 2 ( v3_scale o 2.0 ) ) )
            : f r ? > j up 0.0 * thick + + 1.0 foot * 0.15 nz
            ( push3 . p pos ( v3 * r . o x ? > j up 0.36 + y ? == j up * 0.12 nz 0.0 * r . o z ) )
            : V3 c ? >= j up ( v3 0.24 0.18 0.12 ) ( v3_scale ( v3 0.12 0.098 0.08 ) + 1.0 nz )
            ( push3 . p col ( v3_lerp c ( v3 0.05 0.075 0.016 ) ( f_smoothstep 0.1 0.4 ( fbm3 + seed 5 ( v3 * 3.0 . o x * 4.0 y * 3.0 . o z ) 3 2.0 0.5 ) ) ) )
            ( vec_push [f32] . p col # f32 1.0 )
            ? & <= j up < k around { : i s + * j + around 1 k ( part_quad p s + s 1 + + s around 2 + + s around 1 ) } {}
            = k + k 1
        }
        = j + j 1
    }
    ( part_make_normals p )
    ^ p
}
