// flora/floor.nu — what grows under the trees: dwarf shrubs, ferns, grasses, herbs and
// horsetails, and where each of them stands.
//
//   : FloorKind bilberry ( floor_kind BILBERRY )
//   : f share ( floor_suits bilberry here )
//   : Mesh m ( floor_mesh bilberry ( floor_paint scene bilberry ) 0.0 7 )
//
// A plant here is a patch of it: some stems of a dwarf shrub, one fern, one tussock.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`
$ `species.nu`

// How it is built. Shrub: stems that fork with leaves on them. Scale: a shrub with needles
// or scales. Trail: threads on the ground with leaves in pairs. Trefoil: three leaflets on a
// stalk. Broad: some whole leaves from the ground. Tuft: blades of grass from one foot.
// Reedy: a straw with long leaves on it. Frond: a fern. Whorled: a horsetail.
: | Build { Shrub Scale Trail Trefoil Broad Tuft Reedy Frond Whorled }

: FloorKind {
    String name  // in Finnish
    String latin
    Build build
    f high  // m
    f wide  // of a patch, m
    i stems  // …and how many stand in it; of a fern, its fronds
    f leaf  // the length of a leaf, a needle or a blade, m; of a fern, its frond's
    f slim  // how wide that is to its length
    V3 green
    V3 autumn
    V3 bloom  // of flowers or berries
    i blooms  // how many of them on a patch
    f rich0
    f rich1
    f wet0
    f wet1
    f shade  // 0: wants the open, 1: a closed wood
    f often  // how much of the ground it takes where it does well
}

: i FLOOR_KINDS 22

: i BILBERRY 0

: i LINGONBERRY 1

: i CROWBERRY 2

: i BOG_BILBERRY 3

: i LING 4

: i LABRADOR_TEA 5

: i TWINFLOWER 6

: i WOOD_SORREL 7

: i MAY_LILY 8

: i LILY_OF_THE_VALLEY 9

: i WOOD_ANEMONE 10

: i CLOUDBERRY 11

: i HAIR_GRASS 12

: i WOOD_REED 13

: i COTTON_GRASS 14

: i BOTTLE_SEDGE 15

: i BUCKLER_FERN 16

: i LADY_FERN 17

: i OSTRICH_FERN 18

: i BRACKEN 19

: i OAK_FERN 20

: i WOOD_HORSETAIL 21

@ floor_kind i k → FloorKind {
    : V3 none ( v3_zero )
    : V3 white ( v3 0.72 0.72 0.66 )
    : V3 straw ( v3 0.34 0.25 0.09 )
    ^ ?? k {
        1 → @ FloorKind { ( string_from `puolukka` ) ( string_from `Vaccinium vitis-idaea` ) @ Build { Shrub } 0.14 0.42 15 0.020 0.55 ( v3 0.034 0.075 0.020 ) ( v3 0.040 0.074 0.021 ) ( v3 0.38 0.018 0.014 ) 5 0.12 0.62 0.05 0.55 0.6 0.95 }
        2 → @ FloorKind { ( string_from `variksenmarja` ) ( string_from `Empetrum nigrum` ) @ Build { Scale } 0.16 0.50 16 0.006 0.30 ( v3 0.040 0.070 0.022 ) ( v3 0.050 0.066 0.024 ) ( v3 0.012 0.010 0.014 ) 5 0.0 0.45 0.10 0.95 0.3 0.40 }
        3 → @ FloorKind { ( string_from `juolukka` ) ( string_from `Vaccinium uliginosum` ) @ Build { Shrub } 0.40 0.50 9 0.022 0.62 ( v3 0.058 0.098 0.060 ) ( v3 0.30 0.075 0.030 ) ( v3 0.035 0.045 0.10 ) 4 0.10 0.50 0.62 0.98 0.4 0.55 }
        4 → @ FloorKind { ( string_from `kanerva` ) ( string_from `Calluna vulgaris` ) @ Build { Scale } 0.30 0.45 20 0.003 0.45 ( v3 0.058 0.072 0.026 ) ( v3 0.080 0.062 0.028 ) ( v3 0.30 0.12 0.24 ) 34 0.0 0.30 0.0 0.45 0.15 0.90 }
        5 → @ FloorKind { ( string_from `suopursu` ) ( string_from `Rhododendron tomentosum` ) @ Build { Shrub } 0.65 0.50 9 0.030 0.27 ( v3 0.050 0.078 0.030 ) ( v3 0.062 0.076 0.030 ) white 4 0.10 0.52 0.72 0.98 0.5 0.75 }
        6 → @ FloorKind { ( string_from `vanamo` ) ( string_from `Linnaea borealis` ) @ Build { Trail } 0.07 0.40 6 0.011 0.85 ( v3 0.050 0.090 0.024 ) ( v3 0.056 0.088 0.025 ) ( v3 0.62 0.36 0.42 ) 6 0.36 0.68 0.25 0.60 0.9 0.20 }
        7 → @ FloorKind { ( string_from `käenkaali` ) ( string_from `Oxalis acetosella` ) @ Build { Trefoil } 0.08 0.36 26 0.017 1.15 ( v3 0.075 0.150 0.028 ) ( v3 0.095 0.135 0.028 ) white 4 0.66 1.0 0.30 0.78 1.0 0.95 }
        8 → @ FloorKind { ( string_from `oravanmarja` ) ( string_from `Maianthemum bifolium` ) @ Build { Broad } 0.13 0.36 12 0.050 0.68 ( v3 0.062 0.125 0.026 ) ( v3 0.30 0.23 0.030 ) white 6 0.42 0.92 0.25 0.70 0.9 0.42 }
        9 → @ FloorKind { ( string_from `kielo` ) ( string_from `Convallaria majalis` ) @ Build { Broad } 0.24 0.42 9 0.17 0.34 ( v3 0.052 0.112 0.026 ) ( v3 0.38 0.29 0.040 ) white 8 0.48 1.0 0.18 0.52 0.7 0.30 }
        10 → @ FloorKind { ( string_from `valkovuokko` ) ( string_from `Anemone nemorosa` ) @ Build { Trefoil } 0.15 0.40 11 0.040 0.55 ( v3 0.055 0.110 0.026 ) ( v3 0.20 0.17 0.040 ) white 7 0.80 1.0 0.35 0.70 0.8 0.40 }
        11 → @ FloorKind { ( string_from `hilla` ) ( string_from `Rubus chamaemorus` ) @ Build { Broad } 0.15 0.45 9 0.060 1.05 ( v3 0.066 0.112 0.030 ) ( v3 0.34 0.11 0.030 ) ( v3 0.72 0.28 0.045 ) 3 0.06 0.45 0.80 1.0 0.3 0.60 }
        12 → @ FloorKind { ( string_from `metsälauha` ) ( string_from `Avenella flexuosa` ) @ Build { Tuft } 0.42 0.34 46 0.26 0.008 ( v3 0.074 0.118 0.030 ) straw ( v3 0.22 0.13 0.09 ) 5 0.30 0.80 0.12 0.62 0.45 0.50 }
        13 → @ FloorKind { ( string_from `metsäkastikka` ) ( string_from `Calamagrostis arundinacea` ) @ Build { Tuft } 0.95 0.40 40 0.55 0.011 ( v3 0.080 0.132 0.030 ) straw ( v3 0.25 0.17 0.10 ) 5 0.52 0.96 0.25 0.62 0.5 0.30 }
        14 → @ FloorKind { ( string_from `tupasvilla` ) ( string_from `Eriophorum vaginatum` ) @ Build { Tuft } 0.45 0.30 62 0.30 0.005 ( v3 0.070 0.095 0.034 ) ( v3 0.24 0.14 0.055 ) white 6 0.0 0.42 0.80 1.0 0.1 0.65 }
        15 → @ FloorKind { ( string_from `pullosara` ) ( string_from `Carex rostrata` ) @ Build { Reedy } 0.70 0.45 12 0.45 0.011 ( v3 0.085 0.122 0.048 ) straw ( v3 0.20 0.13 0.05 ) 4 0.30 0.95 0.88 1.0 0.1 0.80 }
        16 → @ FloorKind { ( string_from `metsäalvejuuri` ) ( string_from `Dryopteris carthusiana` ) @ Build { Frond } 0.45 0.20 7 0.50 0.42 ( v3 0.055 0.112 0.024 ) ( v3 0.33 0.23 0.050 ) none 0 0.52 1.0 0.42 0.85 1.0 0.32 }
        17 → @ FloorKind { ( string_from `hiirenporras` ) ( string_from `Athyrium filix-femina` ) @ Build { Frond } 0.75 0.20 9 0.85 0.34 ( v3 0.066 0.138 0.026 ) ( v3 0.36 0.27 0.060 ) none 0 0.76 1.0 0.50 0.92 0.8 0.65 }
        18 → @ FloorKind { ( string_from `kotkansiipi` ) ( string_from `Matteuccia struthiopteris` ) @ Build { Frond } 1.05 0.25 11 1.10 0.24 ( v3 0.070 0.145 0.026 ) ( v3 0.34 0.24 0.055 ) none 0 0.86 1.0 0.58 0.95 0.7 0.85 }
        19 → @ FloorKind { ( string_from `sananjalka` ) ( string_from `Pteridium aquilinum` ) @ Build { Frond } 0.90 0.45 4 0.95 0.75 ( v3 0.066 0.122 0.026 ) ( v3 0.36 0.18 0.050 ) none 0 0.44 0.80 0.14 0.46 0.4 0.10 }
        20 → @ FloorKind { ( string_from `metsäimarre` ) ( string_from `Gymnocarpium dryopteris` ) @ Build { Frond } 0.20 0.40 7 0.22 0.95 ( v3 0.082 0.158 0.030 ) ( v3 0.40 0.31 0.060 ) none 0 0.60 1.0 0.36 0.75 1.0 0.50 }
        21 → @ FloorKind { ( string_from `metsäkorte` ) ( string_from `Equisetum sylvaticum` ) @ Build { Whorled } 0.36 0.36 7 0.080 0.012 ( v3 0.075 0.140 0.032 ) ( v3 0.22 0.18 0.050 ) none 0 0.42 0.95 0.66 1.0 0.9 0.70 }
        _ → @ FloorKind { ( string_from `mustikka` ) ( string_from `Vaccinium myrtillus` ) @ Build { Shrub } 0.26 0.48 13 0.022 0.62 ( v3 0.070 0.128 0.024 ) ( v3 0.36 0.055 0.022 ) ( v3 0.022 0.026 0.075 ) 4 0.30 0.76 0.20 0.78 0.8 1.0 }
    }
}

// How much of the ground it takes there, 0 … about 1.
@ floor_suits FloorKind t Habitat s → f {
    : f lit ( f_lerp ( f_lerp 1.0 0.25 . t shade ) 1.0 ( f_smoothstep 0.75 0.35 . s light ) )
    : f dark ( f_lerp ( f_lerp 0.25 1.0 . t shade ) 1.0 ( f_smoothstep 0.05 0.45 . s light ) )
    ^ * * . t often ( habitat_within . s rich . t rich0 . t rich1 0.10 ) * ( habitat_within ( habitat_wet s ) . t wet0 . t wet1 0.10 ) * lit dark
}

// ── how it looks ──

: FloorPaint { i stem i leaf i bloom }

@ floor_paint inout Scene sc FloorKind t → FloorPaint {
    : i s ( scene_material sc ( material_new `stem` ( v3_all 1.0 ) 0.0 0.8 ) )
    : i l ( scene_material sc ( leaf_material `leaf` ( v3_all 1.0 ) 0.40 ( v3 1.2 1.3 0.6 ) 0.5 ) )
    : i b2 ( scene_material sc ( material_new `bloom` ( v3_all 1.0 ) 0.0 0.5 ) )
    ^ @ FloorPaint { s l b2 }
}

// Where a stem stands in a patch.
@ __foot inout Luck l f wide → V3 {
    : f a ( luck l 0.0 6.283185307 )
    : f r * * 0.5 wide ( float_sqrt ( luck l 0.0 1.0 ) )
    ^ @ V3 { * r ( float_cos a ) -0.01 * r ( float_sin a ) }
}

@ __away inout Luck l f up0 f up1 → V3 { : f a ( luck l 0.0 6.283185307 ) ^ ( v3_unit @ V3 { ( float_cos a ) ( luck l up0 up1 ) ( float_sin a ) } ) }

// A berry or a small flower: eight faces.
@ __bead inout Part p V3 at f r V3 c → v {
    : i from ( part_vertices p )
    ( stick p ( v3_mad at ( v3 0.0 1.0 0.0 ) * -0.8 r ) ( v3_mad at ( v3 0.0 1.0 0.0 ) * 0.8 r ) r * 0.7 r 4 )
    ( _tri3 p ( v3_add at ( v3 r * 0.8 r 0.0 ) ) ( v3_add at ( v3 0.0 * 0.8 r - 0.0 r ) ) ( v3_add at ( v3 - 0.0 r * 0.9 r 0.0 ) ) )
    ( paint_from p from c )
}

// A whole leaf, folded a little along its middle, facing up.
@ __flat inout Part p inout Luck l V3 at V3 dir f long f wide → v {
    : V3 side ( v3_unit_or ( v3_cross dir ( v3 ( luck l -0.35 0.35 ) 1.0 ( luck l -0.35 0.35 ) ) ) ( v3 1.0 0.0 0.0 ) )
    ( blade p at ( v3_mad at dir long ) side ( v3 0.0 1.0 0.0 ) * long wide 0.48 * 0.07 long )
}

// The frond of a fern from `at`: a midrib that arches and leaflets to both sides, `teeth`
// blades on each. `spread`: how flat it lies.
@ __frond inout Part p inout Luck l V3 at f turn FloorKind fern f grow b flat → v {
    : V3 o @ V3 { ( float_cos turn ) 0.0 ( float_sin turn ) }
    : V3 sd @ V3 { - 0.0 ( float_sin turn ) 0.0 ( float_cos turn ) }
    : f len * . fern leaf grow
    : f high * . fern high grow
    : i pairs ? > . fern leaf 0.6 15 ? > . fern leaf 0.3 12 8
    // (a bracken's and an oak fern's blade lies level on a bare stalk)
    : f bare ? flat 0.42 0.12
    : ~ i j 0
    ~ < j pairs {
        : f u / + # f j 0.5 # f pairs
        : f t ( f_lerp bare 1.0 u )
        : f out ? flat * * 0.80 len ( float_pow ( f_max 0.0 / - t 0.25 0.75 ) 1.2 ) * * 0.72 len ( float_pow t 1.5 )
        : f y ? flat * high ( float_sin * 1.75 ( f_min 0.9 t ) ) * * high 1.18 ( float_sin * 2.15 * t ( f_lerp 1.0 0.86 t ) )
        : V3 q ( v3_add ( v3_mad at o out ) ( v3 0.0 y 0.0 ) )
        : V3 along ( v3_unit ( v3_add o ( v3 0.0 ? flat -0.10 - 0.9 * 1.9 t 0.0 ) ) )
        // widest near the foot when flat, in the middle when it stands
        : f shape ? flat ( float_pow ( f_max 0.0 - 1.04 u ) 0.85 ) * ( f_smoothstep -0.12 0.45 u ) ( float_pow ( f_max 0.0 - 1.05 u ) 0.65 )
        : f lw * * * 0.5 len . fern slim shape
        : ~ f s -1.0
        ~ < s 2.0 {
            : V3 d ( v3_unit ( v3_add ( v3_scale sd s ) ( v3_add ( v3_scale along 0.30 ) ( v3 0.0 ( luck l -0.22 0.04 ) 0.0 ) ) ) )
            : f apart / len # f pairs
            ( blade p q ( v3_mad q d lw ) along ( v3_cross along d ) * 1.25 apart 0.30 0.0 )
            = s + s 2.0
        }
        = j + j 1
    }
}

// The plant as a mesh; `year` 0 is full summer, 1 the leaves at their colours.
@ floor_mesh FloorKind t FloorPaint c f year i seed → Mesh {
    : ~ Luck l ( luck_new + seed 8200 )
    : ~ Part stem ( part_new . c stem )
    : ~ Part leaf ( part_new . c leaf )
    : ~ Part bloom ( part_new . c bloom )
    : V3 brown ?? . t build { Shrub → ( v3 0.105 0.070 0.040 ) Scale → ( v3 0.080 0.055 0.038 ) _ → ( v3_scale . t green 0.8 ) }
    : ~ i left . t blooms
    : ~ i k 0
    ~ < k . t stems {
        : V3 at ( __foot l . t wide )
        : f high * . t high ( luck l 0.55 1.05 )
        : i from ( part_vertices leaf )
        : i wood ( part_vertices stem )
        : ~ V3 top ( v3_add at ( v3 0.0 high 0.0 ) )
        ?? . t build {
            Shrub → {
                : ~ V3 p at
                : ~ V3 dir ( v3_unit ( v3 ( luck l -0.55 0.55 ) 1.0 ( luck l -0.55 0.55 ) ) )
                : i steps 4
                : ~ i j 0
                ~ < j steps {
                    : V3 q ( v3_mad p dir / high # f steps )
                    ( stick stem p q 0.0014 0.0010 3 )
                    // twigs to the sides, leaves on them
                    : ~ i w 0
                    ~ & > j 0 < w 4 {
                        : V3 d ( __away l 0.1 1.1 )
                        : V3 foot ( v3_lerp p q ( luck l 0.0 1.0 ) )
                        ( __flat leaf l ( v3_mad foot d * . t leaf ( luck l 0.2 1.7 ) ) ( v3_unit ( v3_add d ( v3 0.0 -0.35 0.0 ) ) ) * . t leaf ( luck l 1.0 1.6 ) . t slim )
                        = w + w 1
                    }
                    = p q
                    = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.35 0.35 ) 0.05 ( luck l -0.35 0.35 ) ) ) )
                    = j + j 1
                }
                = top p
            }
            Scale → {
                // (its scales are too small to be drawn: each twig is a slim blade, two of them crossed)
                : V3 dir ( v3_unit ( v3 ( luck l -0.6 0.6 ) 1.0 ( luck l -0.6 0.6 ) ) )
                : ~ i j 0
                ~ < j 3 {
                    : V3 foot ( v3_mad at dir * high * 0.25 # f j )
                    : V3 d ( v3_unit ( v3_add dir ( v3 ( luck l -0.5 0.5 ) ( luck l 0.0 0.4 ) ( luck l -0.5 0.5 ) ) ) )
                    : V3 x ( v3_basis_x d )
                    : f long * high ( luck l 0.40 0.60 )
                    ( blade leaf foot ( v3_mad foot d long ) x ( v3_cross d x ) 0.011 0.5 0.0 )
                    ( blade leaf foot ( v3_mad foot d long ) ( v3_cross d x ) x 0.011 0.5 0.0 )
                    = top ( v3_mad foot d * long ( luck l 0.55 0.95 ) )
                    // a heather's bells sit along the ends of its twigs
                    ? > left 0 { ( __bead bloom top 0.0045 . t bloom ) = left - left 1 } {}
                    = j + j 1
                }
            }
            Trail → {
                : V3 d ( __away l 0.0 0.05 )
                : ~ i j 0
                ~ < j 6 {
                    : V3 q ( v3_add ( v3_mad at d * 0.045 # f j ) ( v3 0.0 0.022 0.0 ) )
                    : V3 x ( v3_cross d ( v3 0.0 1.0 0.0 ) )
                    ( __flat leaf l q ( v3_unit ( v3_add x ( v3 0.0 0.35 0.0 ) ) ) * 1.3 . t leaf . t slim )
                    ( __flat leaf l q ( v3_unit ( v3_sub ( v3 0.0 0.35 0.0 ) x ) ) * 1.3 . t leaf . t slim )
                    = j + j 1
                }
                ( stick stem at ( v3_add at ( v3 0.0 high 0.0 ) ) 0.0007 0.0005 3 )
            }
            Trefoil → {
                = top ( v3_add at ( v3 ( luck l -0.03 0.03 ) high ( luck l -0.03 0.03 ) ) )
                ( stick stem at top 0.0008 0.0007 3 )
                : f a ( luck l 0.0 6.28 )
                : ~ i j 0
                ~ < j 3 {
                    : f r + a * 2.0944 # f j
                    ( __flat leaf l top ( v3_unit @ V3 { ( float_cos r ) ( luck l -0.45 0.05 ) ( float_sin r ) } ) * . t leaf ( luck l 0.95 1.3 ) . t slim )
                    = j + j 1
                }
            }
            Broad → {
                : V3 d ( __away l 0.5 1.6 )
                : ~ i j 0
                ~ < j 2 {
                    : V3 q ( v3_add at ( v3 0.0 * high ? == j 0 0.35 0.7 0.0 ) )
                    : V3 e ( v3_unit ? == j 0 d @ V3 { - 0.0 . d x * 0.6 . d y - 0.0 . d z } )
                    ( __flat leaf l q ( v3_unit ( v3_mad e ( v3 0.0 1.0 0.0 ) ? > . t slim 0.9 -0.8 0.0 ) ) * . t leaf ( luck l 0.85 1.15 ) . t slim )
                    = j + j 1
                }
                ( stick stem at top 0.0010 0.0008 3 )
            }
            Tuft → {
                : V3 d ( __away l 0.0 0.1 )
                : f long * . t leaf ( luck l 0.6 1.25 )
                : f lean ( luck l 0.15 0.75 )
                : V3 mid ( v3_add ( v3_mad at d * * 0.30 lean long ) ( v3 0.0 * 0.62 long 0.0 ) )
                : V3 end ( v3_add ( v3_mad at d * * 0.95 lean long ) ( v3 0.0 * long - 1.0 * 0.42 lean 0.0 ) )
                : V3 x ( v3_cross d ( v3 0.0 1.0 0.0 ) )
                : f w * * 2.6 long . t slim
                ( blade leaf at ( v3_mad mid ( v3_unit ( v3_sub mid at ) ) * 0.10 long ) x d w 0.7 0.0 )
                ( blade leaf mid end x d w 0.15 0.0 )
            }
            Reedy → {
                ( stick stem at top 0.0018 0.0010 3 )
                : ~ i j 0
                ~ < j 3 {
                    : V3 d ( __away l 1.0 2.4 )
                    : V3 q ( v3_add at ( v3 0.0 * high * 0.22 # f j 0.0 ) )
                    ( __flat leaf l q d * . t leaf ( luck l 0.7 1.1 ) . t slim )
                    = j + j 1
                }
            }
            Frond → {
                : b flat > . t slim 0.6
                ( __frond leaf l ? flat at ( v3_scale at 0.3 ) + * 6.283185307 / # f k # f . t stems ( luck l -0.25 0.25 ) t ( luck l 0.75 1.1 ) flat )
                ? flat { ( stick stem at ( v3_add at ( v3 0.0 * high 0.8 0.0 ) ) 0.0022 0.0016 3 ) } {}
            }
            Whorled → {
                ( stick stem at top 0.0016 0.0008 3 )
                : ~ i j 2
                ~ < j 8 {
                    : V3 q ( v3_add at ( v3 0.0 * high / # f j 8.0 0.0 ) )
                    : f long * . t leaf - 1.25 / # f j 9.0
                    : ~ i w 0
                    ~ < w 7 {
                        : f a + * 0.8976 # f w * 0.4 # f j
                        : V3 d @ V3 { ( float_cos a ) 0.18 ( float_sin a ) }
                        : V3 tip ( v3_add ( v3_mad q d long ) ( v3 0.0 * -0.45 long 0.0 ) )
                        ( blade leaf q tip ( v3_cross ( v3_unit d ) ( v3 0.0 1.0 0.0 ) ) ( v3 0.0 1.0 0.0 ) 0.0035 0.4 * 0.2 long )
                        = w + w 1
                    }
                    = j + j 1
                }
            }
        }
        : f gone ( f_clamp + year * year ( luck l -0.5 0.3 ) 0.0 1.0 )
        ( paint_from leaf from ( v3_scale ( v3_lerp . t green . t autumn gone ) ( luck l 0.78 1.22 ) ) )
        ( paint_from stem wood brown )
        : b dotted ?? . t build { Scale → F Frond → F Whorled → F _ → T }
        ? & dotted > left 0 {
            : b white > . . t bloom y 0.3
            // grasses carry a loose head on a straw above their leaves
            : V3 q ?? . t build { Tuft → ( v3_add at ( v3 0.0 high 0.0 ) ) Shrub → ( v3_add top ( v3 0.0 ? white 0.01 -0.02 0.0 ) ) _ → ( v3_add top ( v3 0.0 0.012 0.0 ) ) }
            ?? . t build {
                Tuft → { : i w ( part_vertices stem ) ( stick stem at q 0.0009 0.0006 3 ) ( paint_from stem w ( v3_scale ( v3_lerp . t green . t autumn 0.5 ) 1.0 ) ) }
                _ → {}
            }
            : f r ?? . t build { Tuft → 0.012 Shrub → ? white 0.010 0.0042 Reedy → 0.006 Trefoil → 0.010 Broad → ? > . t leaf 0.1 0.005 0.006 _ → 0.005 }
            ( __bead bloom q r . t bloom )
            = left - left 1
        } {}
        = k + k 1
    }
    : ~ Mesh m ( mesh_new ( string_data . t latin ) )
    ? > ( part_triangles stem ) 0 { ( vec_push [Part] . m parts stem ) } {}
    ( vec_push [Part] . m parts leaf )
    ? > ( part_triangles bloom ) 0 { ( vec_push [Part] . m parts bloom ) } {}
    ^ m
}
