// flora/grow.nu — a tree of a species, grown at a site for so many years.
//
//   : Grown g ( tree_raised ( tree_species ROWAN ) site 25.0 seed )
//   : Mesh m ( tree_mesh_of g tm 4000 seed )      leaves in 4,000 triangles at most
//
// The trunk is a line with thickness, limbs are lines too, and twigs are where leaves
// sit. How many leaves are made is asked for; fewer are larger, so that the crown covers
// as much.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`
$ `species.nu`

// A line of a tree that tapers: `thick` is its radius at each point.
: Stem { ( Vec V3 ) line ( Vec f ) thick }

// A twig that carries leaves, from a to b.
: Twig { V3 a V3 b f hang }

: Grown {
    TreeKind kind
    f high
    f years
    ( Vec Stem ) trunks
    ( Vec Stem ) limbs
    ( Vec Twig ) twigs
    f reach  // the crown's radius
    f turned  // 0: summer's colours, 1: autumn's
}

@ __along Stem s f t → V3 {
    : i n ( vec_len [V3] . s line )
    : f q ( f_clamp * t # f - n 1 0.0 - # f - n 1 0.0001 )
    : i k # i q
    ^ ( v3_lerp ( vec_at [V3] . s line k ) ( vec_at [V3] . s line + k 1 ) - q # f k )
}

@ __thick_at Stem s f t → f {
    : i n ( vec_len [f] . s thick )
    : f q ( f_clamp * t # f - n 1 0.0 - # f - n 1 0.0001 )
    : i k # i q
    ^ ( f_lerp ( vec_at [f] . s thick k ) ( vec_at [f] . s thick + k 1 ) - q # f k )
}

// How wide a crown is at the height t of it (0 its foot, 1 the top) as a share of its
// widest: a slender flame when young, broad and rounded when old.
@ __crown_at f t f old → f {
    : f young * ( f_smoothstep -0.08 0.35 t ) ( float_pow ( f_max 0.0 - 1.04 t ) 0.75 )
    : f aged ( float_sqrt ( f_max 0.0 - 1.0 ( float_pow ( float_abs / - t 0.42 ? < t 0.42 0.56 0.62 ) 2.2 ) ) )
    ^ ( f_lerp * 1.25 young aged old )
}

// A trunk of height h from `foot`, leaning out by `out` (rise over run) and up again.
@ __trunk inout Luck l V3 foot V3 out f h f r f crook → Stem {
    : Stem s @ Stem { ( vec_new [V3] ) ( vec_new [f] ) }
    : i seed ( luck_i l 100000 )
    : i n 17
    : ~ i k 0
    ~ < k n {
        : f t / # f k # f - n 1
        : f w * * crook h ( f_smoothstep 0.0 0.6 t )
        : V3 sway @ V3 { * w ( noise2 seed * 2.6 t 0.3 ) 0.0 * w ( noise2 + seed 1 * 2.6 t 0.7 ) }
        : V3 lean ( v3_scale out * h - t * * 0.45 t t )
        ( vec_push [V3] . s line ( v3_add ( v3_add foot ( v3 0.0 * h t 0.0 ) ) ( v3_add lean sway ) ) )
        // broad where the roots begin, then even, thin at the top
        ( vec_push [f] . s thick * r + * 0.45 ( float_exp * -1.1 * h t ) ( f_max 0.05 ( float_pow - 1.0 t 0.85 ) ) )
        = k + k 1
    }
    ^ s
}

// A limb from p: it rises, spreads, bends up again at its end or hangs, forks, and its
// last forks carry leaves.
@ __limb inout Grown g inout Luck l V3 p V3 dir0 f len f r i order → v {
    : TreeKind sp . g kind
    : i n ? == order 0 5 3
    : Stem s @ Stem { ( vec_new [V3] ) ( vec_new [f] ) }
    : ~ V3 at p
    : ~ V3 dir dir0
    : f seg / len # f n
    ( vec_push [V3] . s line at )
    ( vec_push [f] . s thick r )
    : ~ i k 0
    ~ < k n {
        : f t / # f + k 1 # f n
        : f down * * . sp hang t 0.30
        = dir ( v3_unit ( v3_add dir @ V3 { ( luck l -0.16 0.16 ) - ( f_lerp 0.02 0.12 t ) down ( luck l -0.16 0.16 ) } ) )
        = at ( v3_mad at dir seg )
        ( vec_push [V3] . s line at )
        ( vec_push [f] . s thick * r ( f_max 0.12 - 1.0 * 0.9 t ) )
        = k + k 1
    }
    // forks, more of them the longer it is; the shortest carry the leaves themselves
    : f fork ? == order 0 0.62 0.55
    : i forks ? | > order 1 < len 0.45 0 + 3 # i * ? == order 0 3.4 2.6 ( float_sqrt len )
    = k 0
    ~ < k forks {
        : f t ( f_lerp ? == order 0 0.22 0.15 0.95 / + # f k ( luck l 0.0 1.0 ) # f forks )
        : V3 q ( __along s t )
        : Arm a ( arm_of q ( v3_sub ( __along s ( f_min 1.0 + t 0.1 ) ) q ) ( v3 0.0 1.0 0.0 ) )
        : f round ? == & k 1 0 ( luck l -35.0 40.0 ) ( luck l 140.0 215.0 )
        ( __limb g l q ( arm_dir a ( luck l 32.0 58.0 ) round ) * * len fork ( f_lerp 1.05 0.45 t ) * 0.5 ( __thick_at s t ) + order 1 )
        = k + k 1
    }
    ? | > order 0 < len 0.9 {
        : i last ( vec_len [V3] . s line )
        = k ? > last 3 1 0
        ~ < k - last 1 { ( vec_push [Twig] . g twigs @ Twig { ( vec_at [V3] . s line k ) ( vec_at [V3] . s line + k 1 ) . sp hang } ) = k + k 1 }
        // (a silver birch's last twigs hang by themselves)
        ? > . sp hang 0.5 {
            : V3 tip ( vec_at [V3] . s line - last 1 )
            : f down * * len . sp hang ( luck l 0.35 0.9 )
            ( vec_push [Twig] . g twigs @ Twig { tip ( v3_add tip @ V3 { ( luck l -0.12 0.12 ) - 0.0 down ( luck l -0.12 0.12 ) } ) 1.0 } )
        } {}
    } {}
    ( vec_push [Stem] . g limbs s )
}

@ tree_raised TreeKind sp Habitat site f years i seed → Grown {
    : ~ Luck l ( luck_new + seed 7000 )
    : f high * ( tree_high sp site years ) ( luck l 0.90 1.10 )
    ^ ( tree_grown sp site years high seed )
}

// …of a height that is told.
@ tree_grown TreeKind sp Habitat site f years f high i seed → Grown {
    : ~ Luck l ( luck_new + seed 7100 )
    : f old ( f_smoothstep 0.35 1.0 / years . sp life )
    : f open . site light
    // among others a tree goes up and loses its lower limbs; alone it goes out
    : f reach * * high . sp crown * ( f_lerp 0.62 1.25 open ) ( f_lerp 1.0 1.2 old )
    : ~ Grown g @ Grown { sp high years ( vec_new [Stem] ) ( vec_new [Stem] ) ( vec_new [Twig] ) reach . site year }
    : f grown ( f_smoothstep 0.10 0.65 / high ( f_max 1.0 . sp high ) )
    : f bare * * . sp bare grown ( f_lerp 1.25 0.45 open )
    : i stems ? <= . sp stems 1 1 + 1 ( luck_i l ? > open 0.5 . sp stems - . sp stems 1 )
    : ~ i j 0
    ~ < j stems {
        : f a + ( luck l -0.6 0.6 ) * 6.283185307 / # f j # f stems
        : V3 away @ V3 { ( float_cos a ) 0.0 ( float_sin a ) }
        : f h * high ? == j 0 1.0 ( luck l 0.62 0.95 )
        : f lean ? == stems 1 ( luck l 0.0 0.012 ) ( luck l 0.08 0.20 )
        : Stem t0 ( __trunk l ( v3_scale away ? == stems 1 0.0 * 0.018 high ) ( v3_scale away lean ) h * * h . sp girth ( f_lerp 0.9 1.45 old ) 0.010 )
        // limbs, turning about the trunk by the golden angle
        : f y0 ( f_max 0.03 * bare ( luck l 0.85 1.15 ) )
        : ~ f y y0
        : ~ f turn ( luck l 0.0 6.28 )
        : f gap ( f_max 0.013 / 0.20 h )
        ~ < y 0.965 {
            : f t / - y y0 - 1.0 y0
            : f len * / reach ? == stems 1 1.0 1.35 * ( __crown_at t old ) ( luck l 0.75 1.15 )
            = turn + turn ( luck l 2.0 2.8 )
            : f rise * 0.0174533 + ( f_lerp . sp rise0 . sp rise1 t ) ( luck l -9.0 9.0 )
            : V3 dir @ V3 { * ( float_cos rise ) ( float_cos turn ) ( float_sin rise ) * ( float_cos rise ) ( float_sin turn ) }
            ? > len 0.12 { ( __limb g l ( __along t0 y ) dir len ( f_min * 0.55 ( __thick_at t0 y ) * 0.016 ( float_sqrt len ) ) 0 ) } {}
            = y + y * gap ( luck l 0.7 1.5 )
        }
        ( vec_push [Stem] . g trunks t0 )
        = j + j 1
    }
    ^ g
}

// The same tree bent for good, by snow or by a slope that crept: `by` is how far, as a share
// of its height.
@ tree_bent Grown g0 f by i seed → Grown {
    : ~ Grown g ( mem_dup g0 )
    ~ s . g trunks { ( __bend . s line . g high by seed ) }
    ~ s . g limbs { ( __bend . s line . g high by seed ) }
    : ~ i k 0
    ~ < k ( vec_len [Twig] . g twigs ) {
        : Twig t ( vec_at [Twig] . g twigs k )
        ( vec_put [Twig] . g twigs k @ Twig { ( __bent_at . t a . g high by seed ) ( __bent_at . t b . g high by seed ) . t hang } )
        = k + k 1
    }
    ^ g
}

@ __bent_at V3 p f high f by i seed → V3 {
    ? <= high 0.0 { ^ p } {}
    : f t ( f_clamp / . p y high 0.0 1.1 )
    : f a * 6.28 ( rand_u01 seed 41 )
    : f w * * high by * ( f_smoothstep 0.0 0.5 t ) ( float_sin + * 4.2 t ( rand_u01 seed 42 ) )
    ^ ( v3_add p @ V3 { * w ( float_cos a ) 0.0 * w ( float_sin a ) } )
}

@ __bend ( Vec V3 ) line f high f by i seed → v {
    : ~ i k 0
    ~ < k ( vec_len [V3] line ) { ( vec_put [V3] line k ( __bent_at ( vec_at [V3] line k ) high by seed ) ) = k + k 1 }
}

// ── how it looks ──

// The bark's colour at a place `at` of the trunk, `y` m above the ground.
@ bark_color TreeKind sp i seed V3 at f y f high f years → V3 {
    // how far cork has come up the trunk
    : f up * * high 0.75 ( f_smoothstep 0.15 0.9 / years . sp life )
    : f cork ( f_smoothstep up * 0.35 up + y * * 0.15 high ( fbm3 seed ( v3_scale at 3.0 ) 2 2.0 0.5 ) )
    : f plate + 0.42 * 0.95 ( f_smoothstep 0.02 0.30 ( float_abs ( fbm3 + seed 3 ( v3_mul at ( v3 16.0 3.6 16.0 ) ) 3 2.2 0.55 ) ) )
    : f grain + 1.0 * 0.45 ( fbm3 seed ( v3_mul at ( v3 14.0 6.0 14.0 ) ) 3 2.1 0.6 )
    ^ ?? . sp bark {
        White → {
            : f n ( fbm3 seed ( v3_mul at ( v3 5.0 26.0 5.0 ) ) 3 2.1 0.6 )
            : f big ( fbm3 + seed 5 ( v3_mul at ( v3 5.0 2.6 5.0 ) ) 3 2.1 0.5 )
            : f dark ( f_max * 0.85 ( f_smoothstep 0.24 0.42 n ) ( f_smoothstep 0.12 0.32 + * big 0.45 * 0.62 - cork 0.45 ) )
            ( v3_lerp . sp rind ( v3_scale . sp cork plate ) ( f_clamp dark 0.0 1.0 ) )
        }
        Bands → {
            : f band ( f_smoothstep 0.20 0.42 ( fbm3 + seed 7 ( v3_mul at ( v3 3.0 34.0 3.0 ) ) 2 2.0 0.5 ) )
            ( v3_scale ( v3_lerp ( v3_scale . sp rind + 1.0 * 0.35 band ) ( v3_scale . sp cork plate ) * 0.8 cork ) grain )
        }
        Olive → ( v3_scale ( v3_lerp . sp rind ( v3_scale . sp cork plate ) cork ) grain )
        _ → ( v3_scale ( v3_lerp . sp rind . sp cork cork ) * ( f_lerp 1.0 plate ( f_max 0.35 cork ) ) grain )
    }
}

@ __tube inout Part p Stem s i sides i steps TreeKind sp i seed f high f years b trunk → v {
    : i v0 ( part_vertices p )
    : ~ i j 0
    ~ <= j steps {
        : f t0 / # f j # f steps
        : f t ? trunk * t0 ( f_lerp t0 1.0 0.4 ) t0
        : V3 c ( __along s t )
        : V3 d ( v3_unit_or ( v3_sub ( __along s ( f_min 1.0 + t 0.03 ) ) ( __along s ( f_max 0.0 - t 0.03 ) ) ) ( v3 0.0 1.0 0.0 ) )
        : V3 x ( v3_basis_x d )
        : V3 z ( v3_cross d x )
        : f r ( __thick_at s t )
        : ~ i k 0
        ~ <= k sides {
            : f a * 6.283185307 / # f % k sides # f sides
            : V3 o ( v3_add ( v3_scale x ( float_cos a ) ) ( v3_scale z ( float_sin a ) ) )
            // (roots spread at the foot)
            : f foot ? trunk * 0.5 * ( float_exp * -3.0 . c y ) ( f_max 0.0 ( noise3 + seed 9 ( v3_scale o 1.7 ) ) ) 0.0
            : V3 at ( v3_mad c o * r + 1.0 foot )
            ( push3 . p pos ? & trunk == j 0 ( v3_sub at ( v3 0.0 0.4 0.0 ) ) at )
            ( push3 . p nrm o )
            ( push3 . p col ? trunk ( bark_color sp seed at . c y high years ) ( v3_scale . sp rind ?? . sp bark { White → 0.32 _ → 0.6 } ) )
            ( vec_push [f32] . p col # f32 1.0 )
            ? & < j steps < k sides {
                : i q + v0 + * j + sides 1 k
                ( part_quad p q + + q sides 1 + + q sides 2 + q 1 )
            } {}
            = k + k 1
        }
        = j + j 1
    }
}

// The leaves, `most` triangles of them at most, each a blade of two; bent forms (a rowan's
// leaf with its leaflets) are as many blades as there is room for.
@ __leaves Grown g inout Part p i most b sprays i seed → v {
    : ~ Luck l ( luck_new + seed 7300 )
    : Leaf lf . . g kind leaf
    : ~ f all 0.0
    ~ t . g twigs { = all + all ( v3_dist . t a . t b ) }
    // leaves of a crown together are some four times the ground under it
    : b spire ?? . . g kind habit { Spire → T _ → F }
    // (a spray is a short twig with its leaves, drawn as one blade that is cut out)
    : f long ? spire 0.13 ? sprays * 4.0 ( f_min 0.085 . lf long ) . lf long
    : f broad ? spire 0.36 ? sprays 0.80 . lf wide
    : f where ? & sprays ! spire 0.42 . lf broad
    : f under * 3.14159 * . g reach . g reach
    : i each ? & > . lf leaflets 1 ! sprays ? > most 3000 7 1 1
    : f want ( f_max 1.0 / * ? spire 9.0 ? sprays 8.0 4.4 * under # f each ( f_max 1.0e-5 * * 0.55 * long long broad ) )
    : f have ( f_min want / # f most 2.0 )
    // fewer, larger: they cover as much
    : f grow ( f_min ? sprays 3.0 5.0 ( float_sqrt / want have ) )
    : f a_metre / / have # f each ( f_max 0.01 all )
    : ~ f owed 0.0
    ~ t . g twigs {
        : f len ( v3_dist . t a . t b )
        : V3 d ( v3_unit_or ( v3_sub . t b . t a ) ( v3 0.0 -1.0 0.0 ) )
        : Arm arm ( arm_of . t a d ( v3 0.0 1.0 0.0 ) )
        = owed + owed * len a_metre
        ~ >= owed 1.0 {
            = owed - owed 1.0
            : V3 out ( arm_dir arm ( luck l 35.0 85.0 ) ( luck l 0.0 360.0 ) )
            // (short shoots, too thin to be drawn, hold them off the twig)
            : V3 at ( v3_mad ( v3_lerp . t a . t b ( luck l 0.0 1.0 ) ) out * ( luck l 0.0 1.0 ) ? spire 0.05 * 0.22 - 1.0 * 0.8 . t hang )
            // leaves hang from their stalks and turn their faces up
            : V3 dir ( v3_unit ( v3_add out ( v3 0.0 ? spire ( luck l 0.5 1.4 ) ( luck l -0.95 -0.15 ) 0.0 ) ) )
            : V3 side ( v3_unit_or ( v3_cross dir ( v3 ( luck l -0.5 0.5 ) 1.0 ( luck l -0.5 0.5 ) ) ) ( v3 1.0 0.0 0.0 ) )
            : V3 up ( v3_unit ( v3_cross side dir ) )
            : f s * * long ( luck l 0.72 1.12 ) grow
            : i from ( part_vertices p )
            ? == each 1 { ( blade p at ( v3_mad at dir s ) side up * s broad where * 0.07 s ) } {
                // a stalk with leaflets on both sides and one at its end
                : ~ i k 0
                ~ < k each {
                    : f along * s ( f_lerp 0.30 0.78 / # f / k 2 # f / each 2 )
                    : V3 q ( v3_mad at dir ? == k - each 1 * s 0.72 along )
                    : V3 w ? == k - each 1 dir ( v3_unit ( v3_add ( v3_scale side ? == & k 1 0 1.0 -1.0 ) ( v3_scale dir 0.45 ) ) )
                    : V3 across ( v3_unit_or ( v3_cross w up ) side )
                    ( blade p q ( v3_mad q w * s 0.36 ) across up * s 0.125 0.45 * 0.02 s )
                    = k + k 1
                }
            }
            // autumn comes to some leaves sooner
            : f gone ( f_clamp + . g turned * . g turned ( luck l -0.55 0.35 ) 0.0 1.0 )
            ( paint_from p from ( v3_scale ( v3_lerp . lf green . lf autumn gone ) ( luck l 0.80 1.18 ) ) )
        }
    }
}

: TreePaint { i bark i twig i leaf }

// The three materials of a grown tree; their colours are on the vertices.
@ tree_paint inout Scene sc TreeKind sp → TreePaint {
    : i b ( scene_material sc ( material_new `bark` ( v3_all 1.0 ) 0.0 0.85 ) )
    : i t ( scene_material sc ( material_new `twig` ( v3_all 1.0 ) 0.0 0.8 ) )
    : i g ( scene_material sc ( leaf_material `leaf` ( v3_all 1.0 ) . . sp leaf through ( v3 1.2 1.3 0.6 ) 0.5 ) )
    ^ @ TreePaint { b t g }
}

// The whole tree as one mesh: leaves in `most` triangles, limbs thicker than `least` m.
@ tree_mesh_of Grown g TreePaint c i most f least i seed → Mesh { ^ ( __tree_mesh g c most least F seed ) }

// …its leaves as sprays, for a renderer that cuts the leaves out of them.
@ tree_sprays Grown g TreePaint c i most f least i seed → Mesh { ^ ( __tree_mesh g c most least T seed ) }

@ __tree_mesh Grown g TreePaint c i most f least b sprays i seed → Mesh {
    : ~ Part bark ( part_new . c bark )
    : ~ Part wood ( part_new . c twig )
    : ~ Part leaf ( part_new . c leaf )
    : b near > most 5000
    ~ s . g trunks { ( __tube bark s ? near 9 5 ? near 16 6 . g kind seed . g high . g years T ) }
    ~ s . g limbs { ? >= ( vec_at [f] . s thick 0 ) least { ( __tube wood s ? near 4 3 ? near 3 2 . g kind seed . g high . g years F ) } {} }
    ( __leaves g leaf most sprays seed )
    : ~ Mesh m ( mesh_new ( string_data . . g kind latin ) )
    ? > ( part_triangles bark ) 0 { ( vec_push [Part] . m parts bark ) } {}
    ? > ( part_triangles wood ) 0 { ( vec_push [Part] . m parts wood ) } {}
    ? > ( part_triangles leaf ) 0 { ( vec_push [Part] . m parts leaf ) } {}
    ^ m
}
