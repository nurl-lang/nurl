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
$ `stdlib/std/cmp.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`
$ `species.nu`
$ `floor_kind.nu`
$ `herbs.nu`

: i FLOOR_OWN 22

// All of them: those named here, then those of herbs.nu.
@ floor_kinds → i { ^ + FLOOR_OWN HERBS }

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
    ? >= k FLOOR_OWN { ^ ( herb_kind - k FLOOR_OWN ) } {}
    : V3 none ( v3_zero )
    : V3 white ( v3 0.72 0.72 0.66 )
    : V3 straw ( v3 0.34 0.25 0.09 )
    ^ ?? k {
        1 → @ FloorKind { ( string_from `puolukka` ) ( string_from `Vaccinium vitis-idaea` ) @ Build { Shrub } 0.14 0.42 15 0.020 0.55 ( v3 0.034 0.075 0.020 ) ( v3 0.040 0.074 0.021 ) ( v3 0.38 0.018 0.014 ) 5 0.12 0.62 0.05 0.55 0.6 0.95 @ Bloom { Bells } 0.008 0.0 1.0 0.0 }
        2 → @ FloorKind { ( string_from `variksenmarja` ) ( string_from `Empetrum nigrum` ) @ Build { Scale } 0.16 0.50 16 0.006 0.30 ( v3 0.040 0.070 0.022 ) ( v3 0.050 0.066 0.024 ) ( v3 0.012 0.010 0.014 ) 5 0.0 0.45 0.10 0.95 0.3 0.40 @ Bloom { Lone } 0.006 0.0 1.0 0.0 }
        3 → @ FloorKind { ( string_from `juolukka` ) ( string_from `Vaccinium uliginosum` ) @ Build { Shrub } 0.40 0.50 9 0.022 0.62 ( v3 0.058 0.098 0.060 ) ( v3 0.30 0.075 0.030 ) ( v3 0.035 0.045 0.10 ) 4 0.10 0.50 0.62 0.98 0.4 0.55 @ Bloom { Lone } 0.009 0.0 1.0 0.0 }
        4 → @ FloorKind { ( string_from `kanerva` ) ( string_from `Calluna vulgaris` ) @ Build { Scale } 0.30 0.45 20 0.003 0.45 ( v3 0.058 0.072 0.026 ) ( v3 0.080 0.062 0.028 ) ( v3 0.30 0.12 0.24 ) 34 0.0 0.30 0.0 0.45 0.15 0.90 @ Bloom { Lone } 0.009 0.0 1.0 0.0 }
        5 → @ FloorKind { ( string_from `suopursu` ) ( string_from `Rhododendron tomentosum` ) @ Build { Shrub } 0.65 0.50 9 0.030 0.27 ( v3 0.050 0.078 0.030 ) ( v3 0.062 0.076 0.030 ) white 4 0.10 0.52 0.72 0.98 0.5 0.75 @ Bloom { Umbel } 0.03 0.0 1.0 0.0 }
        6 → @ FloorKind { ( string_from `vanamo` ) ( string_from `Linnaea borealis` ) @ Build { Twin } 0.10 0.50 14 0.0135 0.90 ( v3 0.050 0.090 0.024 ) ( v3 0.056 0.088 0.025 ) ( v3 0.62 0.36 0.42 ) 18 0.26 0.70 0.20 0.66 0.9 0.62 @ Bloom { Bells } 0.0125 0.0 1.0 0.0 }
        7 → @ FloorKind { ( string_from `käenkaali` ) ( string_from `Oxalis acetosella` ) @ Build { Trefoil } 0.08 0.36 26 0.017 1.15 ( v3 0.075 0.150 0.028 ) ( v3 0.095 0.135 0.028 ) white 4 0.66 1.0 0.30 0.78 1.0 0.95 @ Bloom { Lone } 0.022 0.0 1.0 0.0 }
        8 → @ FloorKind { ( string_from `oravanmarja` ) ( string_from `Maianthemum bifolium` ) @ Build { Broad } 0.13 0.36 12 0.050 0.68 ( v3 0.062 0.125 0.026 ) ( v3 0.30 0.23 0.030 ) white 6 0.42 0.92 0.25 0.70 0.9 0.42 @ Bloom { Spike } 0.005 0.0 1.0 0.0 }
        9 → @ FloorKind { ( string_from `kielo` ) ( string_from `Convallaria majalis` ) @ Build { Broad } 0.24 0.42 9 0.17 0.34 ( v3 0.052 0.112 0.026 ) ( v3 0.38 0.29 0.040 ) white 8 0.48 1.0 0.18 0.52 0.7 0.30 @ Bloom { Bells } 0.008 0.0 1.0 0.0 }
        10 → @ FloorKind { ( string_from `valkovuokko` ) ( string_from `Anemone nemorosa` ) @ Build { Trefoil } 0.15 0.40 11 0.040 0.55 ( v3 0.055 0.110 0.026 ) ( v3 0.20 0.17 0.040 ) white 7 0.80 1.0 0.35 0.70 0.8 0.40 @ Bloom { Lone } 0.034 0.0 1.0 0.0 }
        11 → @ FloorKind { ( string_from `hilla` ) ( string_from `Rubus chamaemorus` ) @ Build { Broad } 0.15 0.45 9 0.060 1.05 ( v3 0.066 0.112 0.030 ) ( v3 0.34 0.11 0.030 ) ( v3 0.72 0.28 0.045 ) 3 0.06 0.45 0.80 1.0 0.3 0.60 @ Bloom { Lone } 0.018 0.0 1.0 0.0 }
        12 → @ FloorKind { ( string_from `metsälauha` ) ( string_from `Avenella flexuosa` ) @ Build { Tuft } 0.42 0.34 46 0.26 0.008 ( v3 0.074 0.118 0.030 ) straw ( v3 0.22 0.13 0.09 ) 5 0.30 0.80 0.12 0.62 0.45 0.50 @ Bloom { Panicle } 0.004 0.0 1.0 0.0 }
        13 → @ FloorKind { ( string_from `metsäkastikka` ) ( string_from `Calamagrostis arundinacea` ) @ Build { Tuft } 0.95 0.40 40 0.55 0.011 ( v3 0.080 0.132 0.030 ) straw ( v3 0.25 0.17 0.10 ) 5 0.52 0.96 0.25 0.62 0.5 0.30 @ Bloom { Panicle } 0.005 0.0 1.0 0.0 }
        14 → @ FloorKind { ( string_from `tupasvilla` ) ( string_from `Eriophorum vaginatum` ) @ Build { Tuft } 0.45 0.30 62 0.30 0.005 ( v3 0.070 0.095 0.034 ) ( v3 0.24 0.14 0.055 ) white 6 0.0 0.42 0.80 1.0 0.1 0.65 @ Bloom { Knob } 0.026 0.0 1.0 0.0 }
        15 → @ FloorKind { ( string_from `pullosara` ) ( string_from `Carex rostrata` ) @ Build { Reedy } 0.70 0.45 12 0.45 0.011 ( v3 0.085 0.122 0.048 ) straw ( v3 0.20 0.13 0.05 ) 4 0.30 0.95 0.88 1.0 0.1 0.80 @ Bloom { Club } 0.007 0.0 1.0 0.0 }
        16 → @ FloorKind { ( string_from `metsäalvejuuri` ) ( string_from `Dryopteris carthusiana` ) @ Build { Frond } 0.45 0.20 7 0.50 0.42 ( v3 0.055 0.112 0.024 ) ( v3 0.33 0.23 0.050 ) none 0 0.52 1.0 0.42 0.85 1.0 0.32 @ Bloom { Lone } 0.0 0.0 1.0 0.0 }
        17 → @ FloorKind { ( string_from `hiirenporras` ) ( string_from `Athyrium filix-femina` ) @ Build { Frond } 0.75 0.20 9 0.85 0.34 ( v3 0.066 0.138 0.026 ) ( v3 0.36 0.27 0.060 ) none 0 0.76 1.0 0.50 0.92 0.8 0.65 @ Bloom { Lone } 0.0 0.0 1.0 0.0 }
        18 → @ FloorKind { ( string_from `kotkansiipi` ) ( string_from `Matteuccia struthiopteris` ) @ Build { Frond } 1.05 0.25 11 1.10 0.24 ( v3 0.070 0.145 0.026 ) ( v3 0.34 0.24 0.055 ) none 0 0.86 1.0 0.58 0.95 0.7 0.85 @ Bloom { Lone } 0.0 0.0 1.0 0.0 }
        19 → @ FloorKind { ( string_from `sananjalka` ) ( string_from `Pteridium aquilinum` ) @ Build { Frond } 0.90 0.45 4 0.95 0.75 ( v3 0.066 0.122 0.026 ) ( v3 0.36 0.18 0.050 ) none 0 0.44 0.80 0.14 0.46 0.4 0.10 @ Bloom { Lone } 0.0 0.0 1.0 0.0 }
        20 → @ FloorKind { ( string_from `metsäimarre` ) ( string_from `Gymnocarpium dryopteris` ) @ Build { Frond } 0.20 0.40 7 0.22 0.95 ( v3 0.082 0.158 0.030 ) ( v3 0.40 0.31 0.060 ) none 0 0.60 1.0 0.36 0.75 1.0 0.50 @ Bloom { Lone } 0.0 0.0 1.0 0.0 }
        21 → @ FloorKind { ( string_from `metsäkorte` ) ( string_from `Equisetum sylvaticum` ) @ Build { Whorled } 0.36 0.36 7 0.080 0.012 ( v3 0.075 0.140 0.032 ) ( v3 0.22 0.18 0.050 ) none 0 0.42 0.95 0.66 1.0 0.9 0.70 @ Bloom { Lone } 0.0 0.0 1.0 0.0 }
        _ → @ FloorKind { ( string_from `mustikka` ) ( string_from `Vaccinium myrtillus` ) @ Build { Shrub } 0.26 0.48 13 0.022 0.62 ( v3 0.070 0.128 0.024 ) ( v3 0.36 0.055 0.022 ) ( v3 0.022 0.026 0.075 ) 4 0.30 0.76 0.20 0.78 0.8 1.0 @ Bloom { Lone } 0.0085 0.0 1.0 0.0 }
    }
}

// How much of the ground it takes there, 0 … about 1.
@ floor_suits FloorKind t Habitat s → f {
    : f range ( habitat_within . s north . t north0 . t north1 0.16 )
    : f lit ( f_lerp ( f_lerp 1.0 0.25 . t shade ) 1.0 ( f_smoothstep 0.75 0.35 . s light ) )
    : f dark ( f_lerp ( f_lerp 0.25 1.0 . t shade ) 1.0 ( f_smoothstep 0.05 0.45 . s light ) )
    ^ * * * range . t often ( habitat_within . s rich . t rich0 . t rich1 0.10 ) * ( habitat_within ( habitat_wet s ) . t wet0 . t wet1 0.10 ) * lit dark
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

// A flower that faces `up`: petals around a small heart; from afar and when small a bead.
@ __flower inout Part p inout Luck l V3 at V3 up f wide V3 c → v {
    ? < wide 0.009 { ( __bead p at * 0.5 wide c ) ^ } {}
    : i from ( part_vertices p )
    : V3 x ( v3_basis_x up )
    : V3 z ( v3_cross up x )
    : f a0 ( luck l 0.0 6.28 )
    : ~ i k 0
    ~ < k 5 {
        : f a + a0 * 1.2566 # f k
        : V3 d ( v3_unit ( v3_add ( v3_add ( v3_scale x ( float_cos a ) ) ( v3_scale z ( float_sin a ) ) ) ( v3_scale up 0.25 ) ) )
        ( blade p at ( v3_mad at d * 0.5 wide ) ( v3_unit_or ( v3_cross d up ) x ) up * 0.36 wide 0.62 0.0 )
        = k + k 1
    }
    ( paint_from p from ( v3_scale c ( luck l 0.88 1.1 ) ) )
}

// The flowers of one stem whose end is `top`; `high` is how high the stem is.
@ __blossom inout Part stem inout Part p inout Luck l V3 top f high FloorKind t → v {
    : V3 up ( v3 0.0 1.0 0.0 )
    : V3 c . t bloom
    : i wood ( part_vertices stem )
    ?? . t stand {
        Lone → ( __flower p l ( v3_mad top up 0.004 ) ( v3_unit ( v3 ( luck l -0.5 0.5 ) 1.0 ( luck l -0.5 0.5 ) ) ) . t petal c )
        Spike → {
            : i n 12
            : ~ i k 0
            ~ < k n {
                : f u / # f k # f n
                : f a * 2.4 # f k
                : V3 o @ V3 { ( float_cos a ) 0.25 ( float_sin a ) }
                : V3 q ( v3_mad ( v3_mad top up * * -0.30 high u ) o * 0.55 . t petal )
                ( __flower p l q ( v3_unit o ) * . t petal ( f_lerp 0.55 1.0 u ) c )
                = k + k 1
            }
        }
        Umbel → {
            : i n 11
            : f r ( f_max * 1.4 . t petal * 0.10 high )
            : ~ i k 0
            ~ < k n {
                : f a * 2.4 # f k
                : f s * r ( float_sqrt / # f k # f n )
                : V3 q ( v3_add top @ V3 { * s ( float_cos a ) * 0.25 r * s ( float_sin a ) } )
                ( stick stem ( v3_mad top up * -0.5 r ) q 0.0007 0.0005 3 )
                ( __flower p l q up ( f_max . t petal * 0.42 r ) c )
                = k + k 1
            }
        }
        Panicle → {
            : i n 16
            : ~ i k 0
            ~ < k n {
                : f u ( luck l 0.0 1.0 )
                : f a ( luck l 0.0 6.28 )
                : f s * * 0.10 high ( float_pow u 0.7 )
                : V3 q ( v3_add ( v3_mad top up * * -0.26 high u ) @ V3 { * s ( float_cos a ) * 0.4 s * s ( float_sin a ) } )
                ( __flower p l q up ( f_max . t petal 0.0045 ) c )
                = k + k 1
            }
        }
        Knob → {
            // (a head, or a tuft of cotton: small petals set all round it)
            : i from ( part_vertices p )
            : ~ i k 0
            ~ < k 14 {
                : f y ( f_lerp -0.35 1.0 / # f k 13.0 )
                : f a * 2.4 # f k
                : f s ( float_sqrt ( f_max 0.02 - 1.0 * y y ) )
                : V3 d @ V3 { * s ( float_cos a ) y * s ( float_sin a ) }
                ( blade p top ( v3_mad top d * 0.5 . t petal ) ( v3_basis_x d ) d * 0.30 . t petal 0.7 0.0 )
                = k + k 1
            }
            ( paint_from p from ( v3_scale c ( luck l 0.88 1.1 ) ) )
        }
        Bells → {
            : ~ i k 0
            ~ < k 5 {
                : f a * 2.4 # f k
                : V3 q ( v3_add top @ V3 { * 0.9 * . t petal ( float_cos a ) * -0.055 * high # f k * 0.9 * . t petal ( float_sin a ) } )
                : i from ( part_vertices p )
                ( stick p q ( v3_mad q up * -0.9 . t petal ) * 0.18 . t petal * 0.48 . t petal 5 )
                ( paint_from p from c )
                = k + k 1
            }
        }
        Club → {
            : i from ( part_vertices p )
            ( stick p ( v3_mad top up - 0.0 ( f_min * 0.16 high * 9.0 . t petal ) ) top . t petal * 0.8 . t petal 6 )
            ( paint_from p from c )
        }
    }
    ( paint_from stem wood ( v3_scale . t green 0.9 ) )
}

// A leaf cut into leaflets, `pairs` to both sides and one at the end.
@ __feather inout Part p inout Luck l V3 at V3 dir f long f wide i pairs → v {
    : V3 side ( v3_unit_or ( v3_cross dir ( v3 ( luck l -0.25 0.25 ) 1.0 ( luck l -0.25 0.25 ) ) ) ( v3 1.0 0.0 0.0 ) )
    : ~ i k 0
    ~ < k pairs {
        : f u ( f_lerp 0.28 0.86 / # f k ( f_max 1.0 # f - pairs 1 ) )
        : V3 q ( v3_mad at dir * long u )
        : f s * * * 0.5 long wide - 1.25 * 0.6 u
        : ~ f h -1.0
        ~ < h 2.0 {
            : V3 d ( v3_unit ( v3_add ( v3_scale side h ) ( v3_scale dir 0.55 ) ) )
            ( blade p q ( v3_mad q d s ) ( v3_unit_or ( v3_cross d ( v3 0.0 1.0 0.0 ) ) dir ) ( v3 0.0 1.0 0.0 ) * 0.42 s 0.45 0.0 )
            = h + h 2.0
        }
        = k + k 1
    }
    : V3 e ( v3_mad at dir * 0.86 long )
    ( blade p e ( v3_mad e dir * * 0.45 long ( f_max 0.4 wide ) ) side ( v3 0.0 1.0 0.0 ) * * 0.22 long ( f_max 0.4 wide ) 0.45 0.0 )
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
            Leaved → {
                : V3 lean ( v3_mul ( __away l 0.0 0.1 ) ( v3 0.10 0.0 0.10 ) )
                = top ( v3_add at ( v3_scale ( v3_add lean ( v3 0.0 1.0 0.0 ) ) high ) )
                ( stick stem at top ( f_max 0.0008 * 0.0042 . t high ) 0.0007 4 )
                : i n ( max_i 5 ( min_i 16 # i / * 1.6 high ( f_max 0.01 . t leaf ) ) )
                : ~ i j 0
                ~ < j n {
                    : f u ( f_lerp 0.10 0.90 / # f j # f n )
                    : f a * 2.4 # f j
                    : V3 d ( v3_unit @ V3 { ( float_cos a ) ( luck l 0.1 0.7 ) ( float_sin a ) } )
                    ( __flat leaf l ( v3_lerp at top u ) d * . t leaf - 1.15 * 0.62 u . t slim )
                    = j + j 1
                }
            }
            Rosette → {
                : i n 6
                : f a0 ( luck l 0.0 6.28 )
                : ~ i j 0
                ~ < j n {
                    : f a + a0 * 1.0472 # f j
                    : V3 d ( v3_unit @ V3 { ( float_cos a ) ( luck l 0.15 0.75 ) ( float_sin a ) } )
                    ( __flat leaf l ( v3_mad at d 0.004 ) d * . t leaf ( luck l 0.75 1.1 ) . t slim )
                    = j + j 1
                }
                ? > left 0 { ( stick stem at top ( f_max 0.0007 * 0.0035 . t high ) 0.0006 3 ) } {}
            }
            Feathery → {
                = top ( v3_add at ( v3_mad ( v3 0.0 high 0.0 ) ( __away l 0.0 0.1 ) * 0.08 high ) )
                : i n 5
                : ~ i j 0
                ~ < j n {
                    : f u ( f_lerp 0.02 0.72 / # f j # f n )
                    : f a * 2.4 # f j
                    : V3 d ( v3_unit @ V3 { ( float_cos a ) ( luck l 0.3 0.9 ) ( float_sin a ) } )
                    ( __feather leaf l ( v3_lerp at top u ) d * . t leaf - 1.1 * 0.6 u . t slim 4 )
                    = j + j 1
                }
                ( stick stem at top ( f_max 0.0008 * 0.0040 . t high ) 0.0007 4 )
            }
            Bushy → {
                : ~ V3 p at
                : ~ V3 dir ( v3_unit ( v3 ( luck l -0.45 0.45 ) 1.0 ( luck l -0.45 0.45 ) ) )
                : i steps 5
                : ~ i j 0
                ~ < j steps {
                    : V3 q ( v3_mad p dir / high # f steps )
                    ( stick stem p q * 0.0055 - . t high * 0.17 * . t high # f j * 0.0055 - . t high * 0.17 * . t high # f + j 1 4 )
                    ? > j 0 {
                        : ~ i w 0
                        ~ < w 3 {
                            : V3 d ( __away l 0.3 1.4 )
                            : V3 foot ( v3_lerp p q ( luck l 0.0 1.0 ) )
                            : f long * high ( luck l 0.16 0.34 )
                            ( stick stem foot ( v3_mad foot d long ) 0.0022 0.0010 3 )
                            : ~ i e 0
                            ~ < e 7 {
                                : V3 o ( v3_unit ( v3_add d ( __away l -0.5 0.6 ) ) )
                                ( __flat leaf l ( v3_mad foot d * long ( luck l 0.25 1.05 ) ) o * . t leaf ( luck l 0.95 1.5 ) . t slim )
                                = e + e 1
                            }
                            = w + w 1
                        }
                    } {}
                    = p q
                    = dir ( v3_unit ( v3_add dir ( v3 ( luck l -0.35 0.35 ) 0.05 ( luck l -0.35 0.35 ) ) ) )
                    = j + j 1
                }
                = top p
            }
            Pad → {
                // eight sectors around a slit, flat on the water
                : V3 mid @ V3 { . at x 0.002 . at z }
                : i v ( part_vertices leaf )
                : f a0 ( luck l 0.0 6.28 )
                : f r * * 0.5 . t leaf ( luck l 0.7 1.1 )
                : ~ i j 0
                ~ < j 8 {
                    : f a + a0 * 0.755 # f j
                    : f b2 + a 0.755
                    : V3 e @ V3 { * r ( float_cos a ) 0.004 * * r . t slim ( float_sin a ) }
                    : V3 g @ V3 { * r ( float_cos b2 ) 0.004 * * r . t slim ( float_sin b2 ) }
                    // (a blade's four corners, so that every leaf is made of them)
                    ( push3 . leaf pos ( v3_add mid ( v3 0.0 0.004 0.0 ) ) ) ( push3 . leaf pos ( v3_add mid g ) ) ( push3 . leaf pos ( v3_add mid ( v3_scale ( v3_add e g ) 0.53 ) ) ) ( push3 . leaf pos ( v3_add mid e ) )
                    : ~ i q 0
                    ~ < q 4 { ( push3 . leaf nrm ( v3 0.0 1.0 0.0 ) ) = q + q 1 }
                    : i f0 + v * 4 j
                    ( part_tri leaf f0 + f0 1 + f0 2 ) ( part_tri leaf f0 + f0 2 + f0 3 )
                    = j + j 1
                }
                = top ( v3_add mid ( v3 * 0.8 r 0.05 0.0 ) )
            }
            Cushion → {
                : V3 d ( __away l 0.8 3.0 )
                = top ( v3_mad at d high )
                : V3 x ( v3_basis_x d )
                : f w ( f_max 0.006 * . t leaf . t slim )
                ( blade leaf at top x ( v3_cross d x ) w 0.55 0.0 )
                ( blade leaf at top ( v3_cross d x ) x w 0.55 0.0 )
            }
            Twin → {
                : V3 d ( __away l 0.0 0.05 )
                : V3 x ( v3_cross d ( v3 0.0 1.0 0.0 ) )
                : ~ i j 0
                ~ < j 7 {
                    : V3 q ( v3_add ( v3_mad at d * 0.034 # f j ) ( v3 0.0 ( luck l 0.010 0.020 ) 0.0 ) )
                    ( __flat leaf l q ( v3_unit ( v3_add x ( v3 0.0 0.30 0.0 ) ) ) * ( luck l 1.0 1.35 ) . t leaf . t slim )
                    ( __flat leaf l q ( v3_unit ( v3_sub ( v3 0.0 0.30 0.0 ) x ) ) * ( luck l 1.0 1.35 ) . t leaf . t slim )
                    = j + j 1
                }
                ( stick stem ( v3_add at ( v3 0.0 0.008 0.0 ) ) ( v3_add ( v3_mad at d 0.21 ) ( v3 0.0 0.010 0.0 ) ) 0.0008 0.0005 3 )
                // the stalk, its fork, and a bell nodding at each end: pale without, a deeper pink at the mouth
                ? & > left 1 < ( luck l 0.0 1.0 ) 0.75 {
                    = left - left 2
                    : V3 foot ( v3_mad at d ( luck l 0.04 0.16 ) )
                    : V3 fork ( v3_add foot ( v3 ( luck l -0.012 0.012 ) high ( luck l -0.012 0.012 ) ) )
                    ( stick stem foot fork 0.0007 0.0005 3 )
                    : f turn ( luck l 0.0 6.28 )
                    : ~ f s -1.0
                    ~ < s 2.0 {
                        : V3 o @ V3 { * s ( float_cos turn ) 0.0 * s ( float_sin turn ) }
                        : V3 knee ( v3_add ( v3_mad fork o 0.010 ) ( v3 0.0 0.012 0.0 ) )
                        : V3 tip ( v3_add ( v3_mad fork o 0.016 ) ( v3 0.0 0.007 0.0 ) )
                        ( stick stem fork knee 0.0005 0.0004 3 )
                        ( stick stem knee tip 0.0004 0.0004 3 )
                        : V3 mouth ( v3_add ( v3_mad tip o 0.004 ) ( v3 0.0 * -1.25 . t petal 0.0 ) )
                        : V3 waist ( v3_lerp tip mouth 0.55 )
                        : i v ( part_vertices bloom )
                        ( stick bloom tip waist * 0.10 . t petal * 0.30 . t petal 6 )
                        ( paint_from bloom v ( v3_lerp . t bloom ( v3 0.72 0.60 0.62 ) 0.45 ) )
                        : i v2 ( part_vertices bloom )
                        ( stick bloom waist mouth * 0.30 . t petal * 0.56 . t petal 6 )
                        ( paint_from bloom v2 . t bloom )
                        = s + s 2.0
                    }
                } {}
            }
            Polypody → {
                // each leaf by itself, arching over to one side, on a bare stalk a third of its length
                : f turn ( luck l 0.0 6.28 )
                : V3 o @ V3 { ( float_cos turn ) 0.0 ( float_sin turn ) }
                : V3 sd @ V3 { - 0.0 ( float_sin turn ) 0.0 ( float_cos turn ) }
                : f len * . t leaf ( luck l 0.65 1.15 )
                : f rise ( luck l 0.55 1.0 )
                : i pairs 11
                : ~ V3 was at
                : ~ V3 joint at
                : ~ i j 0
                ~ <= j pairs {
                    : f u / # f j # f pairs
                    : f s ( f_lerp 0.30 1.0 u )
                    : V3 q ( v3_add ( v3_mad at o * * 0.62 len ( float_pow s 1.35 ) ) ( v3 0.0 * * rise . t high ( float_sin * 2.05 * s ( f_lerp 1.0 0.90 s ) ) 0.0 ) )
                    ? == % j 3 0 { ( stick stem joint q 0.0013 0.0010 3 ) = joint q } {}
                    : V3 along ( v3_unit ( v3_sub q was ) )
                    : f w * * * 0.5 . t slim len * ( f_smoothstep -0.35 0.22 u ) ( float_pow ( f_max 0.0 - 1.02 u ) 0.55 )
                    ? & > j 0 > w 0.002 {
                        : ~ f g -1.0
                        ~ < g 2.0 {
                            : V3 d ( v3_unit ( v3_add ( v3_scale sd g ) ( v3_add ( v3_scale along 0.22 ) ( v3 0.0 ( luck l -0.16 0.06 ) 0.0 ) ) ) )
                            ( blade leaf ( v3_mad q along -0.002 ) ( v3_mad q d w ) along ( v3_cross along d ) * 1.02 / * 0.72 len # f pairs 0.45 0.0 )
                            = g + g 2.0
                        }
                    } {}
                    = was q
                    = j + j 1
                }
                = top was
            }
            Feather → {
                // a small frond that lies nearly level, its branches in one plane; the next one grows out of its back
                : f turn ( luck l 0.0 6.28 )
                : V3 o @ V3 { ( float_cos turn ) 0.0 ( float_sin turn ) }
                : V3 sd @ V3 { - 0.0 ( float_sin turn ) 0.0 ( float_cos turn ) }
                : f len * . t leaf ( luck l 0.75 1.25 )
                : f up * . t high ( luck l 0.25 1.0 )
                : f tilt ( luck l 0.08 0.42 )
                : i pairs 5
                : V3 foot ( v3_add at ( v3 0.0 up 0.0 ) )
                ( stick stem ( v3_add at ( v3 0.0 * 0.3 up 0.0 ) ) ( v3_add ( v3_mad foot o len ) ( v3 0.0 * tilt len 0.0 ) ) 0.0011 0.0006 3 )
                : ~ i j 0
                ~ < j pairs {
                    : f u / + # f j 0.5 # f pairs
                    : V3 q ( v3_add ( v3_mad foot o * u len ) ( v3 0.0 * * tilt u len 0.0 ) )
                    : f w * * . t slim len * ( f_smoothstep -0.25 0.30 u ) ( float_pow ( f_max 0.0 - 1.06 u ) 0.7 )
                    : ~ f g -1.0
                    ~ < g 2.0 {
                        : V3 d ( v3_unit ( v3_add ( v3_scale sd g ) ( v3_add ( v3_scale o 0.65 ) ( v3 0.0 ( luck l -0.10 0.16 ) 0.0 ) ) ) )
                        ( blade leaf q ( v3_mad q d w ) o ( v3_cross o d ) * 0.26 w 0.45 0.0 )
                        = g + g 2.0
                    }
                    = j + j 1
                }
                ( blade leaf foot ( v3_add ( v3_mad foot o * 1.12 len ) ( v3 0.0 * tilt len 0.0 ) ) sd ( v3 0.0 1.0 0.0 ) * 0.085 len 0.6 0.0 )
            }
            Star → {
                : V3 lean ( v3_unit ( v3_add ( v3 0.0 1.0 0.0 ) ( v3_scale ( __away l 0.0 0.1 ) 0.16 ) ) )
                = top ( v3_mad at lean high )
                ( stick stem at top 0.0009 0.0006 3 )
                : ~ i j 0
                ~ < j 9 {
                    : f a + * 2.4 # f j ( luck l -0.2 0.2 )
                    : f s ( f_lerp 0.55 1.0 / # f j 8.0 )
                    : V3 d ( v3_unit @ V3 { ( float_cos a ) ( f_lerp 0.25 0.85 / # f j 8.0 ) ( float_sin a ) } )
                    : V3 q ( v3_mad at lean * s high )
                    ( blade leaf q ( v3_mad q d . t leaf ) ( v3_unit ( v3_cross d lean ) ) lean * . t slim . t leaf 0.35 0.0 )
                    = j + j 1
                }
            }
            Cup → {
                // a stalk that widens into a goblet; its rim in the colour of its fruits
                : V3 lean ( v3_unit ( v3_add ( v3 0.0 1.0 0.0 ) ( v3_scale ( __away l 0.0 0.1 ) 0.30 ) ) )
                : V3 mid ( v3_mad at lean * 0.62 high )
                = top ( v3_mad at lean high )
                : f w * . t leaf ( luck l 0.6 1.2 )
                ( stick leaf at mid * 0.16 w * 0.20 w 5 )
                ( stick leaf mid top * 0.20 w * 0.62 w 7 )
                : i v ( part_vertices bloom )
                ( stick bloom ( v3_mad top lean * -0.10 w ) ( v3_mad top lean * 0.02 w ) * 0.64 w * 0.68 w 7 )
                ( paint_from bloom v ( v3_lerp . t green . t bloom ( luck l 0.25 1.0 ) ) )
            }
            Coral → {
                // (highest in the middle; each stem forks twice, and what is inside lies in the shade of the rest)
                : f out / ( float_sqrt + * . at x . at x * . at z . at z ) ( f_max 0.01 * 0.5 . t wide )
                : f up * . t high * ( f_max 0.25 - 1.0 * 0.75 * out out ) ( luck l 0.8 1.1 )
                : V3 lean ( v3_unit @ V3 { * 1.6 . at x * 0.5 . t wide * 1.6 . at z } )
                : V3 fork ( v3_mad at lean * 0.45 up )
                : V3 x ( v3_basis_x lean )
                ( blade leaf at fork x ( v3_cross lean x ) 0.0045 0.6 0.0 )
                : ~ i j 0
                ~ < j 3 {
                    : V3 d ( v3_unit ( v3_add lean ( v3_scale ( __away l -0.1 0.5 ) 0.9 ) ) )
                    : V3 q ( v3_mad fork d * up ( luck l 0.28 0.38 ) )
                    : V3 y ( v3_basis_x d )
                    ( blade leaf fork q y ( v3_cross d y ) 0.0055 0.7 0.0 )
                    : ~ i w 0
                    ~ < w 2 {
                        : V3 e ( v3_unit ( v3_add d ( v3_scale ( __away l -0.2 0.5 ) 1.1 ) ) )
                        : V3 z ( v3_basis_x e )
                        ( blade leaf q ( v3_mad q e * up ( luck l 0.18 0.30 ) ) z ( v3_cross e z ) 0.0075 0.55 0.0 )
                        = w + w 1
                    }
                    = j + j 1
                }
                = top ( v3_mad fork lean * 0.5 up )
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
        // (a heather's bells are on its twigs already)
        : b bare ?? . t build { Scale → T Frond → T Whorled → T Twin → T Polypody → T Feather → T Star → T Cup → T _ → F }
        ? & ! bare > left 0 {
            ?? . t build {
                Tuft → { : i w ( part_vertices stem ) = top ( v3_add at ( v3 0.0 high 0.0 ) ) ( stick stem at top 0.0009 0.0006 3 ) ( paint_from stem w . t autumn ) }
                _ → {}
            }
            ( __blossom stem bloom l top high t )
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
