// flora/species.nu — trees and tall shrubs of Finland: what they are like, and where.
//
// Heights, ages and the size of leaves are those of the guides named in README.md. What a
// species needs is told on two scales: `rich`, how much the soil feeds it (0 the lichen
// heath, 0.15 heather, 0.35 lingonberry, 0.55 bilberry, 0.75 wood sorrel, 1 the herb-rich
// grove), and `wet` (0 dry, 0.4 fresh, 0.65 moist, 1 a mire or a shore).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `deps/vmath/src/vmath.nu`

// Spruces and pines grow by whorls, junipers as a dense spire; all others are `Leafy`.
: | Habit { Firs Pines Spire Leafy }

// How bark breaks: plates (pine), scales (spruce), white with scars (birch), smooth above and
// furrowed below (aspen), smooth with bands (alder, rowan), furrowed all along (oak).
: | Bark { Plates Scales White Olive Bands Furrows }

: Leaf {
    f long  // m
    f wide  // as a share of its length
    f broad  // where it is broadest, from its foot
    i leaflets  // 1: undivided
    f each  // leaves on a metre of twig
    V3 green
    V3 autumn
    f through  // how much light comes through
}

: TreeKind {
    String name  // in Finnish
    String latin
    Habit habit
    f low  // grown, on the poorest site it stands on, m
    f high  // …and on the best
    f slow  // years to nine tenths of that
    f life  // years it lives, mostly
    f girth  // the trunk's radius to its height
    i stems  // up to so many from one root
    f crown  // the crown's radius to the height, in the open
    f bare  // the share of the trunk without limbs, grown up among others
    f rise0  // how steeply limbs rise, degrees: the lowest
    f rise1  // …and the highest
    f hang  // how twigs hang: 0 not at all, 1 like a silver birch's
    Leaf leaf
    Bark bark
    V3 rind  // young and smooth
    V3 cork  // old, at the foot
    f rich0
    f rich1
    f wet0
    f wet1
    f shade  // 0: wants the open, 1: grows up under others
    f often  // how much there is of it where it can grow
    f north  // how far north it goes: 1 all the way, 0 the south coast
}

@ __leaf f long f wide f broad i leaflets f each V3 green V3 autumn f through → Leaf { ^ @ Leaf { long wide broad leaflets each green autumn through } }

: i TREES 16

: i PINE 0

: i SPRUCE 1

: i SILVER_BIRCH 2

: i DOWNY_BIRCH 3

: i ASPEN 4

: i GREY_ALDER 5

: i BLACK_ALDER 6

: i GOAT_WILLOW 7

: i ROWAN 8

: i BIRD_CHERRY 9

: i JUNIPER_TREE 10

: i LINDEN 11

: i MAPLE 12

: i OAK 13

: i WYCH_ELM 14

: i ASH 15

@ tree_species i k → TreeKind {
    : V3 yellow ( v3 0.50 0.33 0.025 )
    ^ ?? k {
        1 → @ TreeKind {
            ( string_from `kuusi` ) ( string_from `Picea abies` ) @ Habit { Firs } 15.0 30.0 90.0 250.0 0.0105 1 0.16 0.10 -14.0 48.0 0.0
            ( __leaf 0.020 0.09 0.5 1 2000.0 ( v3 0.036 0.062 0.021 ) ( v3 0.036 0.062 0.021 ) 0.22 ) @ Bark { Scales } ( v3 0.20 0.125 0.085 ) ( v3 0.135 0.108 0.086 )
            0.40 1.0 0.28 0.90 0.95 1.0 0.90
        }
        2 → @ TreeKind {
            ( string_from `rauduskoivu` ) ( string_from `Betula pendula` ) @ Habit { Leafy } 8.0 25.0 55.0 110.0 0.0078 1 0.21 0.42 34.0 60.0 0.9
            ( __leaf 0.050 0.78 0.34 1 42.0 ( v3 0.085 0.145 0.026 ) yellow 0.42 ) @ Bark { White } ( v3 0.62 0.59 0.54 ) ( v3 0.060 0.052 0.046 )
            0.33 1.0 0.18 0.55 0.10 0.3 0.85
        }
        3 → @ TreeKind {
            ( string_from `hieskoivu` ) ( string_from `Betula pubescens` ) @ Habit { Leafy } 5.0 20.0 50.0 80.0 0.0075 2 0.20 0.38 38.0 62.0 0.35
            ( __leaf 0.045 0.82 0.42 1 42.0 ( v3 0.075 0.130 0.028 ) ( v3 0.46 0.29 0.030 ) 0.40 ) @ Bark { White } ( v3 0.52 0.46 0.40 ) ( v3 0.20 0.17 0.145 )
            0.25 1.0 0.45 1.0 0.25 0.48 1.0
        }
        4 → @ TreeKind {
            ( string_from `haapa` ) ( string_from `Populus tremula` ) @ Habit { Leafy } 5.0 25.0 50.0 90.0 0.0092 1 0.17 0.50 30.0 55.0 0.0
            ( __leaf 0.052 0.98 0.48 1 34.0 ( v3 0.090 0.135 0.055 ) ( v3 0.58 0.36 0.020 ) 0.38 ) @ Bark { Olive } ( v3 0.24 0.25 0.17 ) ( v3 0.10 0.095 0.085 )
            0.45 1.0 0.20 0.70 0.15 0.05 0.95
        }
        5 → @ TreeKind {
            ( string_from `harmaaleppä` ) ( string_from `Alnus incana` ) @ Habit { Leafy } 3.0 18.0 28.0 50.0 0.0080 4 0.20 0.30 32.0 58.0 0.1
            ( __leaf 0.075 0.66 0.45 1 26.0 ( v3 0.060 0.105 0.032 ) ( v3 0.070 0.095 0.030 ) 0.32 ) @ Bark { Bands } ( v3 0.25 0.24 0.22 ) ( v3 0.17 0.16 0.15 )
            0.60 1.0 0.45 0.90 0.20 0.12 0.95
        }
        6 → @ TreeKind {
            ( string_from `tervaleppä` ) ( string_from `Alnus glutinosa` ) @ Habit { Leafy } 5.0 25.0 45.0 100.0 0.0088 3 0.18 0.34 24.0 50.0 0.0
            ( __leaf 0.070 0.88 0.60 1 26.0 ( v3 0.042 0.088 0.024 ) ( v3 0.050 0.080 0.024 ) 0.30 ) @ Bark { Furrows } ( v3 0.17 0.15 0.125 ) ( v3 0.085 0.073 0.062 )
            0.70 1.0 0.78 1.0 0.25 0.7 0.45
        }
        7 → @ TreeKind {
            ( string_from `raita` ) ( string_from `Salix caprea` ) @ Habit { Leafy } 4.0 15.0 25.0 55.0 0.0110 4 0.30 0.22 36.0 62.0 0.05
            ( __leaf 0.080 0.52 0.50 1 28.0 ( v3 0.070 0.105 0.050 ) ( v3 0.36 0.29 0.045 ) 0.30 ) @ Bark { Olive } ( v3 0.22 0.23 0.18 ) ( v3 0.13 0.12 0.105 )
            0.50 1.0 0.30 0.85 0.25 0.05 1.0
        }
        8 → @ TreeKind {
            ( string_from `pihlaja` ) ( string_from `Sorbus aucuparia` ) @ Habit { Leafy } 3.0 12.0 30.0 62.0 0.0085 3 0.24 0.25 38.0 64.0 0.05
            ( __leaf 0.160 0.62 0.50 13 13.0 ( v3 0.062 0.115 0.026 ) ( v3 0.52 0.085 0.020 ) 0.40 ) @ Bark { Bands } ( v3 0.27 0.26 0.24 ) ( v3 0.19 0.18 0.165 )
            0.42 1.0 0.25 0.70 0.70 0.07 1.0
        }
        9 → @ TreeKind {
            ( string_from `tuomi` ) ( string_from `Prunus padus` ) @ Habit { Leafy } 4.0 15.0 30.0 60.0 0.0085 4 0.26 0.15 30.0 58.0 0.2
            ( __leaf 0.080 0.50 0.55 1 28.0 ( v3 0.065 0.120 0.026 ) ( v3 0.48 0.20 0.030 ) 0.38 ) @ Bark { Bands } ( v3 0.13 0.12 0.11 ) ( v3 0.095 0.088 0.080 )
            0.75 1.0 0.50 0.90 0.45 0.08 0.95
        }
        10 → @ TreeKind {
            ( string_from `kataja` ) ( string_from `Juniperus communis` ) @ Habit { Spire } 0.7 8.0 60.0 150.0 0.0130 2 0.17 0.0 55.0 78.0 0.0
            ( __leaf 0.015 0.10 0.4 1 1500.0 ( v3 0.052 0.085 0.050 ) ( v3 0.052 0.085 0.050 ) 0.15 ) @ Bark { Furrows } ( v3 0.20 0.13 0.09 ) ( v3 0.16 0.12 0.095 )
            0.10 0.90 0.05 0.60 0.35 0.03 1.0
        }
        11 → @ TreeKind {
            ( string_from `metsälehmus` ) ( string_from `Tilia cordata` ) @ Habit { Leafy } 15.0 30.0 80.0 250.0 0.0110 2 0.24 0.25 10.0 62.0 0.1
            ( __leaf 0.060 0.98 0.36 1 32.0 ( v3 0.060 0.115 0.026 ) ( v3 0.52 0.40 0.040 ) 0.42 ) @ Bark { Furrows } ( v3 0.20 0.18 0.155 ) ( v3 0.125 0.115 0.10 )
            0.90 1.0 0.30 0.65 0.75 0.12 0.35
        }
        12 → @ TreeKind {
            ( string_from `metsävaahtera` ) ( string_from `Acer platanoides` ) @ Habit { Leafy } 10.0 20.0 55.0 115.0 0.0110 1 0.28 0.25 28.0 62.0 0.0
            ( __leaf 0.130 1.05 0.45 1 15.0 ( v3 0.065 0.125 0.024 ) ( v3 0.62 0.24 0.018 ) 0.42 ) @ Bark { Furrows } ( v3 0.22 0.20 0.17 ) ( v3 0.12 0.11 0.10 )
            0.90 1.0 0.30 0.60 0.60 0.09 0.25
        }
        13 → @ TreeKind {
            ( string_from `metsätammi` ) ( string_from `Quercus robur` ) @ Habit { Leafy } 10.0 25.0 110.0 400.0 0.0150 1 0.34 0.22 14.0 58.0 0.0
            ( __leaf 0.120 0.58 0.60 1 20.0 ( v3 0.058 0.105 0.026 ) ( v3 0.30 0.17 0.045 ) 0.34 ) @ Bark { Furrows } ( v3 0.19 0.175 0.15 ) ( v3 0.105 0.096 0.084 )
            0.92 1.0 0.25 0.55 0.25 0.05 0.10
        }
        14 → @ TreeKind {
            ( string_from `vuorijalava` ) ( string_from `Ulmus glabra` ) @ Habit { Leafy } 15.0 25.0 70.0 200.0 0.0125 2 0.32 0.30 28.0 62.0 0.15
            ( __leaf 0.140 0.65 0.58 1 20.0 ( v3 0.052 0.098 0.026 ) ( v3 0.50 0.38 0.045 ) 0.34 ) @ Bark { Furrows } ( v3 0.20 0.18 0.155 ) ( v3 0.115 0.102 0.088 )
            0.88 1.0 0.40 0.80 0.75 0.05 0.24
        }
        15 → @ TreeKind {
            ( string_from `saarni` ) ( string_from `Fraxinus excelsior` ) @ Habit { Leafy } 15.0 25.0 70.0 200.0 0.0115 1 0.26 0.36 34.0 64.0 0.10
            ( __leaf 0.225 0.55 0.50 11 9.0 ( v3 0.060 0.108 0.028 ) ( v3 0.30 0.27 0.040 ) 0.36 ) @ Bark { Furrows } ( v3 0.24 0.24 0.20 ) ( v3 0.14 0.132 0.115 )
            0.88 1.0 0.50 0.90 0.50 0.05 0.24
        }
        _ → @ TreeKind {
            ( string_from `mänty` ) ( string_from `Pinus sylvestris` ) @ Habit { Pines } 15.0 30.0 80.0 250.0 0.0110 1 0.18 0.58 4.0 52.0 0.0
            ( __leaf 0.045 0.05 0.5 2 1200.0 ( v3 0.047 0.080 0.036 ) ( v3 0.047 0.080 0.036 ) 0.22 ) @ Bark { Plates } ( v3 0.29 0.135 0.062 ) ( v3 0.135 0.105 0.085 )
            0.0 0.62 0.0 1.0 0.05 0.78 1.0
        }
    }
}

// ── where it stands ──

// A place for a plant. `light`: 1 alone in the open, 0 in a closed wood. `slope` is rise
// over run and `south` how much it faces the sun: 1 due south, -1 due north. `north`: 0 the
// south coast, 1 Lapland. `year`: 0 full summer, 1 the leaves are at their colours.
: Habitat { f rich f wet f light f slope f south f north f year }

@ habitat_new → Habitat { ^ @ Habitat { 0.55 0.4 0.3 0.0 0.0 0.3 0.0 } }

// What the ground is to a plant once the sun has been at it: a slope to the south is
// drier, one to the north moister and poorer in light.
@ habitat_wet Habitat s → f { ^ ( f_clamp - . s wet * * 0.30 . s south ( f_min 1.0 * 1.6 . s slope ) 0.0 1.0 ) }

// How far x is within lo … hi: 1 well inside, 0 a while outside.
@ habitat_within f x f lo f hi f soft → f { ^ * ( f_smoothstep - lo soft + lo * 0.35 soft x ) - 1.0 ( f_smoothstep - hi * 0.35 soft + hi soft x ) }

// How well the place suits: 0 not at all, 1 as well as any.
@ tree_suits TreeKind t Habitat s → f {
    : f warm ( f_smoothstep -0.12 0.06 - + . t north * 0.10 . s south . s north )
    ^ * * ( habitat_within . s rich . t rich0 . t rich1 0.14 ) ( habitat_within ( habitat_wet s ) . t wet0 . t wet1 0.14 ) * warm ( f_lerp 1.0 ( f_max 0.03 . t shade ) - 1.0 ( f_smoothstep 0.0 0.5 . s light ) )
}

// How high it is after so many years there, m.
@ tree_high TreeKind t Habitat s f years → f {
    : f good ( f_clamp / - . s rich . t rich0 ( f_max 0.1 - . t rich1 . t rich0 ) 0.0 1.0 )
    // (the bog and Lapland keep all of them low)
    : f bog ? >= . t wet0 0.7 1.0 - 1.0 * 0.62 ( f_smoothstep 0.80 1.0 . s wet )
    : f cold - 1.0 * 0.55 ( f_smoothstep 0.55 1.0 . s north )
    : f top * * ( f_lerp . t low . t high good ) bog cold
    ^ * top ( float_pow - 1.0 ( float_exp / * -2.303 years . t slow ) 1.25 )
}
