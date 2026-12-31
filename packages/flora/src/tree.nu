// worldgen/tree.nu — spruce, pine and birch, grown whorl by whorl.
//
// A tree is a trunk and limbs. Near the eye each limb is a mesh of its own, needles and
// all, put where it grows, so that a tree of a million needles costs no more than its
// few kinds of limb. Further off the whole tree is one mesh, its needles and leaves
// gathered into fewer, broader ones that cover as much.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`

: | Species { Spruce Pine Birch }

// Which limb grows where: `kind` counts the limb meshes of the species.
: Limb { i kind Aff at f len }

// How a tree of some age stands: its trunk as a line with thickness, and its limbs.
: Growth { Species species f height f reach ( Vec V3 ) line ( Vec f ) thick ( Vec Limb ) limbs ( Vec f ) dead }

: f _DEG 0.017453292519943295

// ── limbs, along +x, their upper side +y ──

// Needles all round a twig from a to b, most of them to its sides and above.
@ __needles inout Part p inout Luck l V3 a V3 b V3 up f step f len f wid → v {
    : f d ( v3_dist a b )
    : Arm r ( arm_of a ( v3_sub b a ) up )
    : i n # i / d step
    : ~ i k 0
    ~ < k n {
        : V3 at ( v3_mad a . r along * d / + # f k 0.5 # f n )
        : V3 dir ( arm_dir r ( luck l 38.0 62.0 ) ( luck l -35.0 215.0 ) )
        ( needle p at dir ( v3_unit_or ( v3_cross dir . r along ) . r side ) * len ( luck l 0.75 1.15 ) wid )
        = k + k 1
    }
    ( needle p b . r along . r side len wid )
}

// The middle line of a spruce limb of length 1 … : out, down, and up again at its tip.
@ __spruce_axis f len f sag f t → V3 {
    ^ @ V3 { * len - t * 0.10 * t t * len - * * 0.34 sag * * t t t * * 0.42 sag t 0.0 }
}

// `fine`: 0 every needle, 1 a blade for each side twig, 2 a few broad ones.
@ limb_spruce inout Part wood inout Part green Aff m f len f sag i fine i seed → v {
    : ~ Luck l ( luck_new seed )
    : i segs ? == fine 0 14 ? == fine 1 3 1
    : f thick * 0.010 ( float_sqrt len )
    : ~ i k 0
    ? < fine 2 {
        ~ < k segs {
            : f a / # f k # f segs
            : f b / # f + k 1 # f segs
            ( stick wood ( aff_point m ( __spruce_axis len sag a ) ) ( aff_point m ( __spruce_axis len sag b ) ) * thick - 1.05 a * thick - 1.05 b ? == fine 0 5 3 )
            = k + k 1
        }
    } {}
    : f step ? == fine 0 0.034 ? == fine 1 ( f_max 0.055 / len 34.0 ) ( f_max 0.16 / len 8.0 )
    : ~ f t ( f_min 0.12 / 0.10 len )
    : ~ f side 1.0
    ~ < t 1.0 {
        : V3 at ( __spruce_axis len sag t )
        : V3 to ( v3_unit ( v3_sub ( __spruce_axis len sag + t 0.02 ) at ) )
        : Arm r ( arm_of at to ( v3 0.0 1.0 0.0 ) )
        // side twigs: longest a third of the way out, shorter towards the tip
        : f shape * ( f_smoothstep 0.0 0.3 t ) ( float_pow ( f_max 0.0 - 1.02 t ) 0.62 )
        : f l2 * + 0.035 * * 0.40 ( f_min len 2.2 ) shape ( luck l 0.75 1.2 )
        : f hang * * sag ( luck l 6.0 34.0 ) - 1.0 * 0.6 t
        : V3 d2 ( arm_dir r ( luck l 46.0 62.0 ) ? > side 0.0 - 0.0 hang + 180.0 hang )
        ? == fine 0 {
            : ~ V3 p at
            : ~ V3 dir d2
            : f seg 0.05
            : ~ f u 0.0
            : ~ f s3 1.0
            ~ < u l2 {
                : V3 q ( v3_mad p dir seg )
                ( stick wood ( aff_point m p ) ( aff_point m q ) 0.0022 0.0018 3 )
                ( __needles green l ( aff_point m p ) ( aff_point m q ) ( v3 0.0 1.0 0.0 ) 0.0056 0.019 0.0034 )
                // the third order: small shoots in the same plane
                : f l3 * + 0.035 * 0.40 * l2 - 1.0 / u l2 ( luck l 0.6 1.15 )
                ? & > u 0.02 > l2 0.07 {
                    : Arm r3 ( arm_of p dir ( v3 0.0 1.0 0.0 ) )
                    : ~ i two 0
                    ~ < two 2 {
                        = s3 - 0.0 s3
                        : V3 d3 ( v3_unit ( v3_add ( arm_dir r3 ( luck l 40.0 58.0 ) ? > s3 0.0 0.0 180.0 ) ( v3 0.0 * sag ( luck l -0.40 0.02 ) 0.0 ) ) )
                        : V3 p3 ( v3_mad p dir * seg ( luck l 0.0 0.6 ) )
                        ( __needles green l ( aff_point m p3 ) ( aff_point m ( v3_mad p3 d3 l3 ) ) ( v3 0.0 1.0 0.0 ) 0.0058 0.018 0.0034 )
                        = two + two 1
                    }
                } {}
                = p q
                = dir ( v3_unit ( v3_add dir ( v3 0.012 * sag -0.045 0.0 ) ) )
                = u + u seg
            }
        } {
            : V3 tip ( v3_add ( v3_mad at d2 l2 ) ( v3 0.0 * * sag -0.22 l2 0.0 ) )
            : f wide ? == fine 1 ( f_max 0.045 ( f_min * 1.3 step * 0.24 l2 ) ) ( f_max 0.08 ( f_min * 1.2 step * 0.5 l2 ) )
            : V3 across ( v3_unit_or ( v3_cross ( v3_sub tip at ) ( v3 0.0 1.0 0.0 ) ) ( v3 1.0 0.0 0.0 ) )
            : V3 sd ( v3_unit ( v3_add across ( v3 0.0 ( luck l -0.8 0.8 ) 0.0 ) ) )
            ( blade green ( aff_point m at ) ( aff_point m tip ) ( v3_unit ( aff_dir m sd ) ) ( v3 0.0 1.0 0.0 ) wide 0.42 0.0 )
        }
        = side - 0.0 side
        = t + t / * step ( luck l 0.35 0.65 ) len
    }
    : V3 e0 ( __spruce_axis len sag 0.80 )
    : V3 e1 ( __spruce_axis len sag 1.03 )
    ? == fine 0 { ( __needles green l ( aff_point m e0 ) ( aff_point m e1 ) ( v3 0.0 1.0 0.0 ) 0.004 0.019 0.0034 ) }
    { ( blade green ( aff_point m e0 ) ( aff_point m e1 ) ( v3_unit ( aff_dir m ( v3 0.0 0.0 1.0 ) ) ) ( v3 0.0 1.0 0.0 ) 0.06 0.4 0.0 ) }
}

// A brush of long needles in pairs around the end of a shoot.
@ __tuft inout Part green inout Luck l V3 at V3 dir f big i fine → v {
    : Arm r ( arm_of at dir ( v3 0.0 1.0 0.0 ) )
    : i n ? == fine 0 110 ? == fine 1 7 3
    : f len ? == fine 0 0.058 ? == fine 1 0.085 0.17
    : f wid ? == fine 0 0.0036 ? == fine 1 0.036 0.11
    : f shoot * 0.13 big
    : ~ i k 0
    ~ < k n {
        : f u / # f k # f n
        : V3 d ( arm_dir r + 18.0 * 50.0 - 1.0 * u ( luck l 0.5 1.0 ) + * 137.5 # f k ( luck l -20.0 20.0 ) )
        : V3 side ( v3_unit_or ( v3_cross d . r along ) . r side )
        : V3 a ( v3_mad at . r along * shoot - u 0.35 )
        ? == fine 0 { ( needle green a d side * len ( luck l 0.8 1.2 ) wid ) } { ( blade green a ( v3_mad a d * len ( luck l 0.9 1.5 ) ) side ( v3 0.0 1.0 0.0 ) wid 0.5 0.0 ) }
        = k + k 1
    }
}

// A pine's limb: bare and crooked, forked towards its end, each shoot turned up with a
// brush on it.
@ limb_pine inout Part wood inout Part green Aff m f len i fine i seed → v {
    : ~ Luck l ( luck_new seed )
    ( __pine_fork wood green l m ( v3_zero ) ( v3 1.0 0.18 0.0 ) len * 0.021 ( float_sqrt len ) 0 fine )
}

@ __pine_fork inout Part wood inout Part green inout Luck l Aff m V3 from V3 dir0 f len f thick i order i fine → v {
    : i segs ? == order 0 7 ? == order 1 4 3
    : f seg / len # f segs
    : ~ V3 p from
    : ~ V3 dir ( v3_unit dir0 )
    : ~ i k 0
    ~ < k segs {
        : f t / # f + k 1 # f segs
        : V3 q ( v3_mad p dir seg )
        : f r0 * thick - 1.0 * 0.62 / # f k # f segs
        : f r1 * thick - 1.0 * 0.62 t
        ? | | == fine 0 & == fine 1 < order 2 & == order 0 < k 4 { ( stick wood ( aff_point m p ) ( aff_point m q ) r0 r1 ? & == fine 0 < order 2 6 3 ) } {}
        : b last == k - segs 1
        ? & < order 2 | > t ? == order 0 0.30 0.2 last {
            : i forks ? last 2 ? & == order 0 < t 0.5 1 2
            : ~ i j 0
            ~ < j forks {
                : Arm r ( arm_of q dir ( v3 0.0 1.0 0.0 ) )
                : f l2 * * len ? == order 0 0.40 0.48 ( luck l 0.6 1.1 )
                : V3 d2 ( v3_add ( arm_dir r ( luck l 30.0 62.0 ) ? == & + k j 1 0 ( luck l -10.0 45.0 ) ( luck l 135.0 190.0 ) ) ( v3 0.0 ( luck l 0.0 0.30 ) 0.0 ) )
                ( __pine_fork wood green l m q d2 ( f_max 0.10 l2 ) * r1 0.62 + order 1 fine )
                = j + j 1
            }
        } {}
        ? & & == order 1 < fine 2 > t 0.4 { ( __tuft green l ( aff_point m q ) ( aff_dir m ( v3_unit ( v3_add dir ( v3 0.0 0.4 0.0 ) ) ) ) 1.0 fine ) } {}
        ? == order 2 {
            ? & < fine 2 > k ? == fine 0 -1 1 { ( __tuft green l ( aff_point m q ) ( aff_dir m ( v3_unit ( v3_add dir ( v3 0.0 0.5 0.0 ) ) ) ) 1.0 fine ) } {}
            ? & == fine 2 last { ( __tuft green l ( aff_point m q ) ( aff_dir m ( v3_unit ( v3_add dir ( v3 0.0 0.5 0.0 ) ) ) ) 1.0 fine ) } {}
        } {}
        = p q
        = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.14 0.14 ) ( luck l -0.10 0.20 ) ( luck l -0.22 0.22 ) ) ) )
        = k + k 1
    }
}

// A birch's limb: slim, rising, its thin twigs hanging, a leaf at every bend.
@ limb_birch inout Part wood inout Part green Aff m f len i fine i seed → v {
    : ~ Luck l ( luck_new seed )
    : i segs ? == fine 0 14 ? == fine 1 5 2
    : f seg / len # f segs
    : ~ V3 p ( v3_zero )
    : ~ V3 dir ( v3_unit ( v3 1.0 0.30 0.0 ) )
    : f thick * 0.0105 ( float_sqrt len )
    // twigs a metre, of the whole limb: each hangs its own length
    : i twigs # i * len ? == fine 0 52.0 ? == fine 1 24.0 9.0
    : ~ i done 0
    : ~ i k 0
    ~ < k segs {
        : f t0 / # f k # f segs
        : f t / # f + k 1 # f segs
        : V3 q ( v3_mad p dir seg )
        ? < fine 2 { ( stick wood ( aff_point m p ) ( aff_point m q ) * thick - 1.06 t0 * thick - 1.06 t ? == fine 0 5 3 ) } {}
        ~ < # f done * # f twigs t {
            : f u ( luck l 0.0 1.0 )
            = done + done 1
            ? < + t0 * u - t t0 0.10 { continue } {}
            : V3 at ( v3_lerp p q u )
            : Arm r ( arm_of at dir ( v3 0.0 1.0 0.0 ) )
            : f l1 * * ( luck l 0.35 1.1 ) 0.34 * len - 1.10 * 0.55 t
            ( __birch_twig wood green l m at ( arm_dir r ( luck l 25.0 70.0 ) ( luck l 0.0 360.0 ) ) ( f_max 0.12 l1 ) fine )
        }
        = p q
        = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.03 0.05 ) - * -0.10 t ( luck l -0.03 0.04 ) ( luck l -0.10 0.10 ) ) ) )
        = k + k 1
    }
    ( __birch_twig wood green l m p dir * 0.25 len fine )
}

@ __birch_twig inout Part wood inout Part green inout Luck l Aff m V3 from V3 dir0 f len i fine → v {
    : f step ? == fine 0 0.030 ? == fine 1 0.075 0.24
    : f size ? == fine 0 0.043 ? == fine 1 0.085 0.27
    : ~ V3 p from
    : ~ V3 dir dir0
    : ~ f u 0.0
    ~ < u len {
        : V3 q ( v3_mad p dir step )
        ? == fine 0 { ( stick wood ( aff_point m p ) ( aff_point m q ) 0.0017 0.0014 3 ) } {}
        : i leaves ? == fine 0 2 1
        : ~ i j 0
        ~ < j leaves {
            : V3 ld ( v3_unit ( v3 ( luck l -1.0 1.0 ) ( luck l -1.5 0.25 ) ( luck l -1.0 1.0 ) ) )
            : V3 at ( v3_mad q ld * 0.3 size )
            : V3 sd ( v3_unit_or ( v3_cross ld ( v3 ( luck l -1.0 1.0 ) ( luck l -1.0 1.0 ) ( luck l -1.0 1.0 ) ) ) ( v3 1.0 0.0 0.0 ) )
            : f s * size ( luck l 0.7 1.15 )
            ( blade green ( aff_point m at ) ( aff_point m ( v3_mad at ld s ) ) ( v3_unit ( aff_dir m sd ) ) ( v3_unit ( v3_cross sd ld ) ) * s 0.78 0.36 * s 0.07 )
            = j + j 1
        }
        = p q
        // twigs hang more, the further they are from the limb
        = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.10 0.10 ) * step -4.2 ( luck l -0.10 0.10 ) ) ) )
        = u + u step
    }
}

// ── limb meshes ──

// The lengths limbs are made in; one that grows is the next longer of them, made smaller.
@ limb_lengths Species sp → ( Vec f ) {
    : ( Vec f ) v ( vec_new [f] )
    ?? sp {
        Spruce → { ( vec_push [f] v 0.45 ) ( vec_push [f] v 0.9 ) ( vec_push [f] v 1.5 ) ( vec_push [f] v 2.3 ) ( vec_push [f] v 3.3 ) }
        Pine → { ( vec_push [f] v 1.1 ) ( vec_push [f] v 1.9 ) ( vec_push [f] v 3.0 ) }
        Birch → { ( vec_push [f] v 0.8 ) ( vec_push [f] v 1.6 ) ( vec_push [f] v 2.6 ) ( vec_push [f] v 4.0 ) }
    }
    ^ v
}

: i LIMB_TWINS 2

@ limb_make Species sp inout Part wood inout Part green Aff m f len i fine i seed → v {
    ?? sp {
        Spruce → ( limb_spruce wood green m len 1.0 fine seed )
        Pine → ( limb_pine wood green m len fine seed )
        Birch → ( limb_birch wood green m len fine seed )
    }
}

// ── growth ──

@ __kind_for ( Vec f ) lens f len i twin → i {
    : ~ i k 0
    ~ & < k - ( vec_len [f] lens ) 1 > len * 1.12 ( vec_at [f] lens k ) { = k + k 1 }
    ^ + * k LIMB_TWINS twin
}

@ __trunk_at Growth g f y → V3 {
    : i n ( vec_len [V3] . g line )
    : f t ( f_clamp * / y . g height # f - n 1 0.0 - # f - n 1 0.0001 )
    : i k # i t
    ^ ( v3_lerp ( vec_at [V3] . g line k ) ( vec_at [V3] . g line + k 1 ) - t # f k )
}

// A limb from the trunk at height y, `turn` about it, rising by `pitch` degrees.
@ __grow_limb inout Growth g ( Vec f ) lens f y f turn f pitch f len i twin → v {
    : i kind ( __kind_for lens len twin )
    : f s / len ( vec_at [f] lens / kind LIMB_TWINS )
    : f p * _DEG pitch
    : V3 x @ V3 { * ( float_cos p ) ( float_cos turn ) ( float_sin p ) - 0.0 * ( float_cos p ) ( float_sin turn ) }
    : V3 z @ V3 { ( float_sin turn ) 0.0 ( float_cos turn ) }
    : V3 yy ( v3_cross z x )
    ( vec_push [Limb] . g limbs @ Limb { kind @ Aff { ( v3_scale x s ) ( v3_scale yy s ) ( v3_scale z s ) ( __trunk_at g y ) } len } )
}

// A tree as most are: its trunk straight but for a hand's breadth.
@ growth_new Species sp f height i seed → Growth { ^ ( growth_bent sp height seed 1.0 ) }

// How many trees of a wood are bent for good, by snow, wind or a slope that crept.
: f BENT_SHARE 0.005

// …and what they look like: `crook` times as far from straight as others.
: f BENT_CROOK 9.0

@ growth_bent Species sp f height i seed f crook → Growth {
    : ~ Luck l ( luck_new + seed 5000 )
    : ~ Growth g @ Growth { sp height 0.0 ( vec_new [V3] ) ( vec_new [f] ) ( vec_new [Limb] ) ( vec_new [f] ) }
    : f bend * crook ?? sp { Spruce → 0.0006 Pine → 0.0018 Birch → 0.0026 }
    : f girth * height ?? sp { Spruce → 0.0105 Pine → 0.0105 Birch → 0.0082 }
    : i n 25
    : ~ i k 0
    ~ < k n {
        : f t / # f k # f - n 1
        : V3 b @ V3 { ( noise2 seed * t 3.0 0.3 ) 0.0 ( noise2 + seed 1 * t 3.0 0.7 ) }
        : f w * * bend height * 2.4 ( f_smoothstep 0.0 0.7 t )
        ( vec_push [V3] . g line @ V3 { * w . b x * height t * w . b z } )
        // thick at the root, then even, thin at the top
        ( vec_push [f] . g thick * girth + * 0.55 ( float_exp * -28.0 t ) ( f_max 0.03 ( float_pow ( f_max 0.0 - 1.0 t ) ?? sp { Spruce → 0.9 Pine → 0.62 Birch → 0.85 } ) ) )
        = k + k 1
    }
    : ( Vec f ) lens ( limb_lengths sp )
    ?? sp {
        Spruce → {
            : f wide * ( luck l 0.135 0.185 ) + height 1.5
            = . g reach wide
            : ~ f y * height ( luck l 0.05 0.14 )
            ~ < y - height 0.12 {
                : f t / y height
                // the crown is a slender cone, broadest a fifth of the way up
                : f r * * wide ( float_pow - 1.0 t 0.80 ) + 0.55 * 0.45 ( f_smoothstep 0.02 0.22 t )
                : i count + 5 ( luck_i l 3 )
                : f turn0 ( luck l 0.0 6.28 )
                : ~ i j 0
                ~ < j count {
                    : f turn + turn0 + * 6.283185307179586 / # f j # f count ( luck l -0.25 0.25 )
                    : f len * r ( luck l 0.72 1.14 )
                    ( __grow_limb g lens + y ( luck l -0.12 0.12 ) turn + ( f_lerp -14.0 48.0 ( float_pow t 1.9 ) ) ( luck l -6.0 6.0 ) ( f_max 0.16 len ) ( luck_i l LIMB_TWINS ) )
                    = j + j 1
                }
                = y + y * ( f_lerp 0.34 0.20 t ) ( luck l 0.8 1.2 )
            }
        }
        Pine → {
            : f wide * ( luck l 0.15 0.20 ) height
            = . g reach wide
            : f low ( luck l 0.50 0.66 )
            : ~ f y * height low
            : ~ f turn ( luck l 0.0 6.28 )
            ~ < y * height 0.985 {
                : f t / - y * height low * height - 1.0 low
                // a crown like a cloud: broad in its middle, rounded above
                : f r * wide ( float_sqrt ( f_max 0.03 - 1.0 * * 1.35 - t 0.32 * 1.35 - t 0.32 ) )
                : i count + 2 ( luck_i l 3 )
                : ~ i j 0
                ~ < j count {
                    = turn + turn ( luck l 1.5 2.7 )
                    ( __grow_limb g lens + y ( luck l -0.1 0.1 ) turn + ( f_lerp 4.0 52.0 * t t ) ( luck l -14.0 14.0 ) ( f_max 0.5 * r ( luck l 0.6 1.15 ) ) ( luck_i l LIMB_TWINS ) )
                    = j + j 1
                }
                = y + y * * height 0.022 ( luck l 0.7 1.4 )
            }
            // dead stubs under the crown
            = y * height ( luck l 0.2 0.3 )
            ~ < y * height low { ( vec_push [f] . g dead y ) = y + y ( luck l 0.5 1.8 ) }
        }
        Birch → {
            : f wide * ( luck l 0.18 0.25 ) height
            = . g reach wide
            : ~ f y * height ( luck l 0.12 0.28 )
            : ~ f turn ( luck l 0.0 6.28 )
            ~ < y * height 0.985 {
                : f t / y height
                : f r * * wide 1.5 * ( f_smoothstep 0.08 0.45 t ) ( float_pow ( f_max 0.0 - 1.03 t ) 0.55 )
                = turn + turn + 2.4 ( luck l -0.5 0.5 )
                ( __grow_limb g lens y turn + ( f_lerp 32.0 62.0 t ) ( luck l -10.0 10.0 ) ( f_max 0.35 * r ( luck l 0.7 1.15 ) ) ( luck_i l LIMB_TWINS ) )
                = y + y * ( f_max 0.10 * height 0.0145 ) ( luck l 0.6 1.4 )
            }
        }
    }
    ^ g
}

// ── the trunk ──

// The bark's colour at a height (0 … 1) and a place on it.
@ __bark Species sp i seed V3 at f t → V3 {
    // plates with dark cracks between them
    : f plate + 0.38 * 1.05 ( f_smoothstep 0.02 0.30 ( float_abs ( fbm3 + seed 3 ( v3_mul at ( v3 16.0 3.6 16.0 ) ) 3 2.2 0.55 ) ) )
    ?? sp {
        Spruce → { : f n ( fbm3 seed ( v3_mul at ( v3 14.0 6.0 14.0 ) ) 3 2.1 0.6 ) ^ ( v3_scale ( v3 0.135 0.108 0.086 ) * plate + 1.0 * 0.6 n ) }
        Pine → {
            : f n ( fbm3 seed ( v3_mul at ( v3 11.0 3.0 11.0 ) ) 3 2.1 0.6 )
            : V3 c ( v3_lerp ( v3 0.135 0.105 0.085 ) ( v3 0.29 0.135 0.062 ) ( f_smoothstep 0.35 0.75 + t * 0.2 n ) )
            ^ ( v3_scale c * ( f_lerp plate 1.0 * 0.7 ( f_smoothstep 0.3 0.7 t ) ) + 1.0 * 0.6 n )
        }
        Birch → {
            // white, dark scars across it, black and cracked at the foot
            : f n ( fbm3 seed ( v3_mul at ( v3 5.0 26.0 5.0 ) ) 3 2.1 0.6 )
            : f big ( fbm3 + seed 5 ( v3_mul at ( v3 5.0 2.6 5.0 ) ) 3 2.1 0.5 )
            : f dark ( f_max ( f_smoothstep 0.22 0.40 n ) * 1.1 ( f_smoothstep 0.12 0.32 + big * 0.45 - 0.16 ( f_min 0.6 * t 2.2 ) ) )
            ^ ( v3_lerp ( v3 0.60 0.57 0.52 ) ( v3 0.055 0.048 0.042 ) ( f_clamp dark 0.0 1.0 ) )
        }
    }
}

// `fine` 0: rough bark in full; 1: a plain tube; 2: a thin one.
@ trunk_make Growth g inout Part p i fine i seed → v {
    : i around ? == fine 0 40 ? == fine 1 8 4
    : f h . g height
    : i up ? == fine 0 # i ( f_min 900.0 * h 42.0 ) ? == fine 1 22 6
    : i n ( vec_len [V3] . g line )
    : i v0 ( part_vertices p )
    : f rough ?? . g species { Spruce → 0.10 Pine → 0.17 Birch → 0.035 }
    : ~ i j 0
    ~ <= j up {
        : f t / # f j # f up
        // (rings lie closer at the foot)
        : f y ? == fine 0 * h t * h t
        : V3 c ( __trunk_at g y )
        : f q ( f_clamp * t # f - n 1 0.0 - # f - n 1 0.0001 )
        : f r ( f_lerp ( vec_at [f] . g thick # i q ) ( vec_at [f] . g thick + # i q 1 ) - q # f # i q )
        : ~ i k 0
        ~ <= k around {
            : f a * 6.283185307179586 / # f % k around # f around
            : V3 o @ V3 { ( float_cos a ) 0.0 - 0.0 ( float_sin a ) }
            : V3 at ( v3_mad ( v3 0.0 y 0.0 ) o r )
            // roots spread at the foot, plates and cracks in the bark
            : f foot * 0.55 * ( float_exp * -3.2 y ) ( f_max 0.0 ( noise3 + seed 9 ( v3_mul o ( v3_all 1.7 ) ) ) )
            : f crack ? == fine 0 - 0.5 ( float_abs ( fbm3 + seed 3 ( v3_mul at ( v3 16.0 3.6 16.0 ) ) 3 2.2 0.55 ) ) 0.0
            : f rr * r + 1.0 + foot * * rough 2.0 crack
            ( push3 . p pos ( v3_add c @ V3 { * . o x rr ? & == j 0 T -0.35 0.0 * . o z rr } ) )
            ( push3 . p nrm o )
            ( push3 . p col ( __bark . g species seed at t ) )
            ( vec_push [f32] . p col # f32 1.0 )
            ? & < j up < k around {
                : i s + v0 + * j + around 1 k
                ( part_quad p s + s 1 + + s around 2 + + s around 1 )
            } {}
            = k + k 1
        }
        = j + j 1
    }
    : ~ Luck l ( luck_new + seed 77 )
    ~ y . g dead {
        : i at ( part_vertices p )
        : f an ( luck l 0.0 6.28 )
        : V3 c ( __trunk_at g y )
        : V3 d ( v3_unit @ V3 { ( float_cos an ) ( luck l -0.25 0.2 ) ( float_sin an ) } )
        : V3 e ( v3_mad c d ( luck l 0.35 1.3 ) )
        ? < fine 2 { ( stick p c e 0.014 0.005 4 ) } {}
        ( paint_from p at ( v3 0.14 0.12 0.105 ) )
    }
}

// ── whole trees ──

: TreeMats { i bark i twig i green }

@ species_name Species sp → s { ^ ?? sp { Spruce → `spruce` Pine → `pine` Birch → `birch` } }

@ tree_materials inout Scene sc Species sp f autumn i shade → TreeMats {
    : ~ Material bark ( material_new `bark` ( v3_all 1.0 ) 0.0 ?? sp { Birch → 0.6 _ → 0.9 } )
    : i b ( scene_material sc bark )
    : i t ( scene_material sc ( material_new `twig` ?? sp { Spruce → ( v3 0.06 0.05 0.028 ) Pine → ( v3 0.16 0.09 0.05 ) Birch → ( v3 0.10 0.055 0.045 ) } 0.0 0.8 ) )
    : f sh * 0.16 # f - shade 1
    : V3 c ?? sp {
        Spruce → ( v3_scale ( v3 0.036 0.062 0.021 ) + 1.0 sh )
        Pine → ( v3_scale ( v3 0.047 0.080 0.036 ) + 1.0 sh )
        Birch → ( v3_lerp ( v3_scale ( v3 0.085 0.145 0.026 ) + 1.0 sh ) ? == shade 0 ( v3 0.46 0.19 0.02 ) ? == shade 1 ( v3 0.50 0.33 0.025 ) ( v3 0.36 0.31 0.035 ) autumn )
    }
    : i g ( scene_material sc ( leaf_material `green` c ?? sp { Birch → 0.42 _ → 0.22 } ?? sp { Birch → ( v3 1.25 1.35 0.55 ) _ → ( v3 1.2 1.3 0.7 ) } ?? sp { Birch → 0.5 _ → 0.55 } ) )
    ^ @ TreeMats { b t g }
}

@ __mesh3 s name TreeMats tm sink Part bark sink Part wood sink Part green → Mesh {
    : ~ Mesh m ( mesh_new name )
    : ~ Part b bark
    : ~ Part w wood
    : ~ Part g green
    = . b material . tm bark
    = . w material . tm twig
    = . g material . tm green
    ? > ( part_triangles b ) 0 { ( vec_push [Part] . m parts b ) } {}
    ? > ( part_triangles w ) 0 { ( vec_push [Part] . m parts w ) } {}
    ? > ( part_triangles g ) 0 { ( vec_push [Part] . m parts g ) } {}
    ^ m
}

// The meshes of a species' limbs with every needle: the number of the first in the
// scene; a limb of kind k is that plus k.
@ limb_meshes inout Scene sc Species sp TreeMats tm i seed → i {
    : ( Vec f ) lens ( limb_lengths sp )
    : i first ( vec_len [Mesh] . sc meshes )
    : ~ i k 0
    ~ < k * LIMB_TWINS ( vec_len [f] lens ) {
        : ~ Part wood ( part_new 0 )
        : ~ Part green ( part_new 0 )
        ( limb_make sp wood green ( aff_one ) ( vec_at [f] lens / k LIMB_TWINS ) 0 + seed * 31 k )
        : i _m ( scene_mesh sc ( __mesh3 `limb` tm ( part_new 0 ) wood green ) )
        = k + k 1
    }
    ^ first
}

// A whole tree in one mesh, for the middle distance (1) and the far one (2).
@ tree_mesh Growth g TreeMats tm i fine i seed → Mesh {
    : ~ Part bark ( part_new 0 )
    : ~ Part wood ( part_new 0 )
    : ~ Part green ( part_new 0 )
    ( trunk_make g bark fine seed )
    : ( Vec f ) lens ( limb_lengths . g species )
    : i skip ? == fine 1 1 ?? . g species { Spruce → 2 _ → 1 }
    : f fatter ? == fine 1 1.0 ?? . g species { Spruce → 1.2 _ → 1.0 }
    : ~ i k 0
    ~ < k ( vec_len [Limb] . g limbs ) {
        : Limb b ( vec_at [Limb] . g limbs k )
        : ~ Aff m . b at
        : f s / 1.0 ( v3_len . m x )
        : f z * s fatter
        = . m x ( v3_scale . m x s )
        = . m y ( v3_scale . m y s )
        = . m z ( v3_scale . m z z )
        ( limb_make . g species wood green m . b len fine + seed k )
        = k + k skip
    }
    ^ ( __mesh3 ( species_name . g species ) tm bark wood green )
}

// The trunk alone, its bark in full.
@ trunk_mesh Growth g TreeMats tm i seed → Mesh {
    : ~ Part bark ( part_new 0 )
    ( trunk_make g bark 0 seed )
    ( part_make_normals bark )
    ^ ( __mesh3 `trunk` tm bark ( part_new 0 ) ( part_new 0 ) )
}
