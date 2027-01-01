// flora/spruce.nu — a Norway spruce, limb by limb and twig by twig, each as old as it is.
//
//   : SpruceTree t ( spruce_grow ( spruce_ways here 60.0 0.8 7 ) )    60 years, in a wood that is 0.8 closed
//   : Mesh m ( spruce_mesh t ( spruce_paint sc ) ( spruce_look_game ) )
//
// What is measured of spruces is kept to:
//   Kantola 2008 (The structure of Norway spruce stems in relation to wood properties of sawn
//   timber, Dissertationes Forestales 70), from stands in southern Finland: the mean length of
//   a crown's branches is γ Hc^0.5198 of its length Hc (eq. 4), γ growing with the stand's age
//   (Table 3); how much of a tree is crown, and how thick it is for its height (Fig. 7, Table 1).
//   Kurth (an empirical growth grammar of spruces of 3 to 20 years, wkurth.grogra.de): four to
//   six limbs in a whorl, some 54° from the stem, more limbs between whorls the longer the
//   year's shoot is, side shoots 54° from their mother.
// Heights by age and site are those of species.nu. The rest is set by eye beside spruces: how
// limbs sink and turn up at their ends, how twigs hang, how long dead limbs stay, and how
// much longer limbs grow towards the light than into the shade, where they also die sooner.
// A tree that stands alone keeps its limbs down to the ground until it is very old.
//
// The stem rises a shoot a year and puts out limbs; each limb is lengthened every year as much
// as the crown at its height grows wider, and every shoot of it puts out twigs to both sides.
// Limbs, their yearly shoots and twigs are structures of arrays.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/cmp.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`
$ `species.nu`

// Table 3 of Kantola: the exponent, and γ in stands of 25, 67 and 86 years.
: f SPRUCE_B 0.5198

@ spruce_gamma f years → f { ^ ? < years 67.0 ( f_lerp 0.3502 0.4614 ( f_clamp / - years 25.0 42.0 0.0 1.0 ) ) ( f_lerp 0.4614 0.5243 ( f_clamp / - years 67.0 19.0 0.0 1.0 ) ) }

// Degrees between a new limb and the stem (Kurth).
: f SPRUCE_LEANS 54.0

// Years a needle stays; in the north longer.
@ __spruce_keeps Habitat h → f { ^ + 6.0 * 4.0 . h north }

// Where and how it grows. `closed`: 0 alone, 1 in a dense wood. `comb`: how its twigs hang,
// 0 level like a plate, 1 straight down like a comb; spruces differ in that from birth. The
// light is from +x, by `lit`: 0 the same from all sides, 1 all of it from there.
: SpruceWays { Habitat site f years f closed f comb f lit f beard i seed }

@ spruce_ways Habitat site f years f closed i seed → SpruceWays { ^ @ SpruceWays { site years closed ( rand_between seed 61 0.35 1.0 ) + 0.22 * 0.45 closed * ( f_smoothstep 40.0 130.0 years ) + 0.35 * 0.65 closed seed } }

: SpruceTree {
    SpruceWays ways
    ( Vec f ) highs  // the tree's height after each year
    // limbs, from the oldest up
    ( Vec i ) born
    ( Vec f ) at  // how high on the stem
    ( Vec f ) round  // which way, radians
    ( Vec f ) long
    ( Vec b ) alive
    ( Vec i ) first  // its shoots are first[k] … first[k + 1] - 1
    // shoots of limbs, a year each, from the stem outwards
    ( Vec i ) limb
    ( Vec i ) year
    ( Vec V3 ) from
    ( Vec V3 ) dir
    ( Vec f ) len
    // twigs
    ( Vec i ) shoot  // the one it stands on
    ( Vec V3 ) foot
    ( Vec V3 ) way  // as it leaves the limb
    ( Vec f ) reach
    ( Vec f ) hangs  // how far its end has turned down, 0 … 1
    ( Vec f ) age
}

@ spruce_height SpruceTree t → f { ^ ( vec_at [f] . t highs - ( vec_len [f] . t highs ) 1 ) }

@ spruce_limbs SpruceTree t → i { ^ ( vec_len [i] . t born ) }

@ spruce_twigs SpruceTree t → i { ^ ( vec_len [i] . t shoot ) }

// How much of the tree is crown: all of it where it stands alone, and in a wood less and less
// from the time its limbs meet those of others.
@ spruce_crown SpruceWays w → f {
    : f among * * 0.62 ( f_smoothstep 0.08 0.85 . w closed ) ( f_smoothstep 14.0 75.0 . w years )
    : f grown * 0.12 ( f_smoothstep 110.0 220.0 . w years )
    ^ - 1.0 ( f_max among grown )
}

// How a limb that points `round` fares: 1 on the mean of all sides, more towards the light.
@ spruce_favour SpruceWays w f round → f { ^ + 1.0 * * 0.42 . w lit ( float_cos round ) }

// How long strong limbs are at `deep` metres under the top. In a wood that makes eq. 4 true of
// the mean of all, weak ones too, longer limbs counted for more; alone a tree is half as wide as it is high.
@ spruce_wide SpruceWays w f deep → f {
    : f alone * 0.36 ( float_pow deep 0.92 )
    : f among * * 1.74 ( spruce_gamma . w years ) ( float_pow deep SPRUCE_B )
    ^ ( float_exp ( f_lerp ( float_log ( f_max 1.0e-4 alone ) ) ( float_log ( f_max 1.0e-4 among ) ) ( f_smoothstep 0.0 0.6 . w closed ) ) )
}

// The stem's radius at a height: as thick as spruces of that height are, more alone.
@ spruce_radius SpruceTree t f y → f {
    : f high ( spruce_height t )
    : f at13 * 0.005 / high ( f_lerp 0.62 0.98 . . t ways closed )
    : f foot ? > high 2.5 / at13 ( float_pow - 1.0 / 1.3 high 0.74 ) * 1.25 at13
    ^ ( f_max 0.002 * foot ( float_pow ( f_max 0.0 - 1.0 / y high ) 0.74 ) )
}

// A limb's, by its length.
@ spruce_limb_radius f long → f { ^ + 0.0018 * 0.0052 ( float_pow long 0.92 ) }

@ __spruce_dir f round f up → V3 { : f c ( float_cos up ) ^ @ V3 { * c ( float_cos round ) ( float_sin up ) * c ( float_sin round ) } }

@ __spruce_limb inout SpruceTree t inout Luck l i year f y f round f vigour → v {
    : SpruceWays w . t ways
    : i years - ( vec_len [f] . t highs ) 1
    : i k ( vec_len [i] . t born )
    : f high ( spruce_height t )
    : i age - years year
    // (a limb that the crown has left behind is dead, and is as long as it was then)
    : f bare * high - 1.0 ( spruce_crown w )
    : f favour ( spruce_favour w round )
    : b alive >= y * * bare ( luck l 0.92 1.08 ) - 1.0 * 0.9 - favour 1.0
    ( vec_push [i] . t born year ) ( vec_push [f] . t at y ) ( vec_push [f] . t round round ) ( vec_push [b] . t alive alive )
    : f old # f age
    // old shoots have sunk, new ones turn up: together that is the bow of a spruce's limb
    : f sunk * 0.0174533 ( f_lerp 24.0 ( luck l -34.0 -14.0 ) ( f_smoothstep 1.0 34.0 old ) )
    : f rises * 0.0174533 + ( f_lerp - 90.0 SPRUCE_LEANS 13.0 ( f_smoothstep 1.0 16.0 old ) ) ( luck l -7.0 7.0 )
    : f r0 ( spruce_radius t y )
    : ~ V3 p @ V3 { * r0 ( float_cos round ) y * r0 ( float_sin round ) }
    : ~ f a round
    : ~ f was 0.0
    : ~ f all 0.0
    : ~ i g + year 1
    ~ <= g years {
        : f deep - ( vec_at [f] . t highs g ) y
        : f top * high ( spruce_crown w )
        : f wide ( spruce_wide w ( f_min deep ? alive high top ) )
        : ~ f len * * * vigour favour - wide was ( luck l 0.82 1.18 )
        // (no limb's first shoot is as long as the leader's)
        ? == g + year 1 { = len ( f_min len * 0.72 deep ) } {}
        = was wide
        ? > len 0.004 {
            : f up ( f_lerp rises sunk - 1.0 ( float_exp * -0.21 # f - years g ) )
            = a + a ( luck l -0.09 0.09 )
            : V3 d ( __spruce_dir a up )
            ( vec_push [i] . t limb k ) ( vec_push [i] . t year g ) ( vec_push [V3] . t from p ) ( vec_push [V3] . t dir d ) ( vec_push [f] . t len len )
            = p ( v3_mad p d len )
            = all + all len
        } {}
        = g + g 1
    }
    ( vec_push [f] . t long all )
    ( vec_push [i] . t first ( vec_len [i] . t limb ) )
}

@ __spruce_twig inout SpruceTree t inout Luck l i shoot f u b left f share → v {
    : i k ( vec_at [i] . t limb shoot )
    : i years - ( vec_len [f] . t highs ) 1
    : f age - # f years + # f ( vec_at [i] . t year shoot ) u
    ? < age 0.6 { ^ } {}
    : V3 d ( vec_at [V3] . t dir shoot )
    : f len ( vec_at [f] . t len shoot )
    : V3 at ( v3_mad ( vec_at [V3] . t from shoot ) d * u len )
    // each year's shoot is a little shorter than the one before
    : f grown * * * share ( f_min 0.30 + 0.02 * 0.62 len ) / - 1.0 ( float_pow 0.84 age ) 0.16 ( luck l 0.70 1.20 )
    : SpruceWays w . t ways
    : f old # f - years ( vec_at [i] . t born k )
    : f hangs * * . w comb ( f_smoothstep 5.0 26.0 old ) ( f_smoothstep 1.0 7.0 age )
    : V3 side ( v3_unit_or ( v3_cross d ( v3 0.0 1.0 0.0 ) ) ( v3 1.0 0.0 0.0 ) )
    : f out * 0.0174533 + SPRUCE_LEANS ( luck l -14.0 10.0 )
    : V3 way ( v3_unit @ V3 {
        + * . d x ( float_cos out ) * * . side x ( float_sin out ) ? left 1.0 -1.0
        + + * . d y ( float_cos out ) ( luck l -0.10 0.16 ) * -0.35 hangs
        + * . d z ( float_cos out ) * * . side z ( float_sin out ) ? left 1.0 -1.0
    } )
    ( vec_push [i] . t shoot shoot ) ( vec_push [V3] . t foot at ) ( vec_push [V3] . t way way )
    ( vec_push [f] . t reach ( f_min + 0.75 * 0.5 hangs grown ) ) ( vec_push [f] . t hangs hangs ) ( vec_push [f] . t age age )
}

@ spruce_grow SpruceWays w → SpruceTree {
    : ~ Luck l ( luck_new + . w seed 7700 )
    : ~ SpruceTree t @ SpruceTree {
        w ( vec_new [f] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [b] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [V3] ) ( vec_new [V3] ) ( vec_new [f] )
        ( vec_new [i] ) ( vec_new [V3] ) ( vec_new [V3] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] )
    }
    : TreeKind kind ( tree_species SPRUCE )
    : i years ( max_i 2 # i . w years )
    : ~ f high 0.05
    ( vec_push [f] . t highs high )
    : ~ i y 0
    ~ < y years {
        : f rise - ( tree_high kind . w site # f + y 2 ) ( tree_high kind . w site # f + y 1 )
        = high + high ( f_max 0.02 * rise ( luck l 0.72 1.28 ) )
        ( vec_push [f] . t highs high )
        = y + y 1
    }
    ( vec_push [i] . t first 0 )
    = y 1
    ~ < y years {
        : f y0 ( vec_at [f] . t highs - y 1 )
        : f y1 ( vec_at [f] . t highs y )
        // (0.3 of whorls have four limbs, 0.6 five, 0.1 six)
        : f c ( luck l 0.0 1.0 )
        : i whorl ? < c 0.3 4 ? < c 0.9 5 6
        : f turn ( luck l 0.0 6.2831853 )
        : ~ i j 0
        ~ < j whorl { ( __spruce_limb t l y - y1 ( luck l 0.0 0.025 ) + turn / * 6.2831853 + # f j ( luck l -0.16 0.16 ) # f whorl ( luck l 0.74 1.10 ) ) = j + j 1 }
        // between whorls: one for each seven centimetres, weaker
        : i between ( min_i 7 # i / - y1 y0 0.07 )
        = j 0
        ~ < j between { ( __spruce_limb t l y ( f_lerp y0 y1 ( luck l 0.12 0.90 ) ) + turn * 2.3999632 # f + j 3 * ( luck l 0.26 0.62 ) ( luck l 0.8 1.0 ) ) = j + j 1 }
        = y + y 1
    }
    // twigs: two where a year's shoot ends, others along it
    : ~ i s 0
    ~ < s ( vec_len [i] . t limb ) {
        ? ( vec_at [b] . t alive ( vec_at [i] . t limb s ) ) {
            ( __spruce_twig t l s 1.0 T 1.0 )
            ( __spruce_twig t l s 1.0 F 1.0 )
            : i more ( min_i 5 # i / ( vec_at [f] . t len s ) 0.05 )
            : ~ i j 0
            ~ < j more { ( __spruce_twig t l s / + # f j ( luck l 0.2 0.8 ) # f more == & + j s 1 0 ( luck l 0.45 0.85 ) ) = j + j 1 }
        } {}
        = s + s 1
    }
    ^ t
}

// The mean length of the limbs that live, each counted by the area of its foot: Hb of eq. 4.
@ spruce_mean_limb SpruceTree t → f {
    : ~ f all 0.0
    : ~ f many 0.0
    : ~ i k 0
    ~ < k ( spruce_limbs t ) {
        ? ( vec_at [b] . t alive k ) {
            : f long ( vec_at [f] . t long k )
            : f r ( spruce_limb_radius long )
            = all + all * * r r long
            = many + many * r r
        } {}
        = k + k 1
    }
    ^ / all ( f_max 1.0e-12 many )
}

// Where the lowest limb that lives leaves the stem.
@ spruce_crown_foot SpruceTree t → f {
    : ~ f low ( spruce_height t )
    : ~ i k 0
    ~ < k ( spruce_limbs t ) { ? ( vec_at [b] . t alive k ) { = low ( f_min low ( vec_at [f] . t at k ) ) } {} = k + k 1 }
    ^ low
}

// ── how it looks ──

// Bark: small round scales, red-brown when young, grey and coarser below when old.
@ spruce_bark i seed V3 at f y f high f years → V3 {
    : f old * ( f_smoothstep 25.0 90.0 years ) - 1.0 ( f_smoothstep * 0.15 high * 0.75 high y )
    : f fine ( fbm3 + seed 5 ( v3_mul at ( v3 46.0 30.0 46.0 ) ) 3 2.1 0.55 )
    : f gap ( f_smoothstep 0.02 0.20 ( float_abs ( fbm3 + seed 3 ( v3_mul at ( v3 21.0 13.0 21.0 ) ) 3 2.2 0.55 ) ) )
    : V3 young ( v3_scale ( v3 0.130 0.088 0.064 ) + 1.0 * 0.45 fine )
    : V3 scale ( v3_lerp ( v3 0.125 0.098 0.086 ) ( v3 0.175 0.148 0.134 ) ( f_smoothstep -0.25 0.35 fine ) )
    ^ ( v3_lerp young ( v3_lerp ( v3 0.085 0.062 0.052 ) scale gap ) old )
}

@ __spruce_trunk SpruceTree t inout Part o i around f rows b rough → v {
    : f high ( spruce_height t )
    : f years # f - ( vec_len [f] . t highs ) 1
    : i seed . . t ways seed
    : i n ( max_i 4 # i * high rows )
    : i v0 ( part_vertices o )
    : ~ i row 0
    ~ <= row n {
        // (closer rows at the foot, which spreads into the roots)
        : f s / # f row # f n
        : f y * high * s ( f_lerp 0.35 1.0 s )
        : f r ( spruce_radius t y )
        : ~ i k 0
        ~ <= k around {
            : f an * 6.283185307179586 / # f % k around # f around
            : V3 u @ V3 { ( float_cos an ) 0.0 ( float_sin an ) }
            : V3 at ( v3_mad ( v3 0.0 y 0.0 ) u r )
            : f foot * * 0.55 ( f_smoothstep 1.0 12.0 high ) * ( float_exp * -2.4 y ) + 0.40 ( f_max 0.0 ( noise3 + seed 9 ( v3_scale u 1.9 ) ) )
            : f deep ? rough * 0.05 ( fbm3 + seed 3 ( v3_mul at ( v3 21.0 13.0 21.0 ) ) 3 2.2 0.55 ) 0.0
            ( push3 . o pos ( v3_mad ( v3 0.0 ? == row 0 -0.4 y 0.0 ) u * r + 1.0 + foot deep ) )
            ( push3 . o nrm u )
            ( push3 . o col ( spruce_bark seed at y high years ) )
            ( vec_push [f32] . o col # f32 1.0 )
            ? & > row 0 < k around { : i e + v0 + * - row 1 + around 1 k ( part_quad o e + + e around 1 + + e around 2 + e 1 ) } {}
            = k + k 1
        }
        = row + row 1
    }
}

// `shoot`: single shoots, needles all round them; `green`: twigs with their side shoots.
: SprucePaint { i bark i twig i shoot i green }

@ spruce_paint inout Scene sc → SprucePaint {
    : i b2 ( scene_material sc ( material_new `bark` ( v3_all 1.0 ) 0.0 0.9 ) )
    : i t ( scene_material sc ( material_new `twig` ( v3_all 1.0 ) 0.0 0.85 ) )
    : i s ( scene_material sc ( leaf_material `shoot` ( v3_all 1.0 ) 0.20 ( v3 1.2 1.3 0.7 ) 0.5 ) )
    : i g ( scene_material sc ( leaf_material `green` ( v3_all 1.0 ) 0.20 ( v3 1.2 1.3 0.7 ) 0.5 ) )
    ^ @ SprucePaint { b2 t s g }
}

// Sides and rings (a metre) of the trunk, limbs from what radius on, needles one by one or
// blades that somebody cuts needles out of, and how many triangles those are at most.
: SpruceLook { i around f rows b rough f least b needles i most }

@ spruce_look_near → SpruceLook { ^ @ SpruceLook { 48 30.0 T 0.0 T 0 } }

@ spruce_look_game → SpruceLook { ^ @ SpruceLook { 9 1.2 F 0.0050 F 8200 } }

@ spruce_look_far → SpruceLook { ^ @ SpruceLook { 5 0.4 F 0.013 F 3800 } }

// The two halves of a twig: it leaves its limb one way and hangs another.
@ __spruce_knee V3 foot V3 way f reach f hangs → V3 { ^ ( v3_mad foot ( v3_unit ( v3_add way ( v3 0.0 * -0.5 hangs 0.0 ) ) ) * 0.42 reach ) }

@ __spruce_end V3 knee V3 way f reach f hangs → V3 {
    : V3 down ( v3_unit ( v3_lerp way ( v3 * 0.16 . way x -1.0 * 0.16 . way z ) hangs ) )
    ^ ( v3_mad knee down * 0.58 reach )
}

// Needles about a shoot from a to b, thinner beneath it.
@ __spruce_needles inout Part green inout Luck l V3 a V3 b2 → v {
    : f len ( v3_dist a b2 )
    : V3 d ( v3_unit_or ( v3_sub b2 a ) ( v3 0.0 1.0 0.0 ) )
    : Arm arm ( arm_of a d ( v3 0.0 1.0 0.0 ) )
    : i many # i * 1500.0 len
    : ~ i j 0
    ~ < j many {
        : f u / + # f j ( luck l 0.0 1.0 ) # f many
        : f q ( luck l -1.0 1.0 )
        : V3 h ( arm_dir arm ( luck l 42.0 62.0 ) + 90.0 * * 150.0 q ( f_lerp 0.75 1.0 ( float_abs q ) ) )
        : V3 x ( v3_unit_or ( v3_cross h d ) . arm side )
        ( needle green ( v3_mad a d * len u ) h x ( luck l 0.013 0.021 ) 0.0013 )
        = j + j 1
    }
}

// Is piece s of limb k a new shoot, whose needles are drawn by themselves?
@ __spruce_new SpruceTree t SpruceLook w i k i s f keeps → b {
    : i years - ( vec_len [f] . t highs ) 1
    : i age - years ( vec_at [i] . t year s )
    ^ | & . w needles < # f age keeps & < age 5 < - years ( vec_at [i] . t born k ) ? < . w least 0.006 12 7
}

@ spruce_mesh SpruceTree t SprucePaint c SpruceLook w → Mesh {
    : i seed . . t ways seed
    : ~ Luck l ( luck_new + seed 7900 )
    : ~ Part bark ( part_new . c bark )
    : ~ Part wood ( part_new . c twig )
    : ~ Part shoot ( part_new . c shoot )
    : ~ Part green ( part_new . c green )
    ( __spruce_trunk t bark . w around . w rows . w rough )
    : i years - ( vec_len [f] . t highs ) 1
    : f high ( spruce_height t )
    : f keeps ( __spruce_keeps . . t ways site )
    : V3 young ( v3 0.070 0.118 0.030 )
    : V3 full ( v3 0.030 0.058 0.022 )
    // brushes, four triangles each, have half of what may be drawn at most; twigs have the rest
    : ~ i rest 0
    : ~ i k 0
    ~ < k ( spruce_limbs t ) {
        ? ( vec_at [b] . t alive k ) {
            : ~ i s ( vec_at [i] . t first k )
            ~ < s ( vec_at [i] . t first + k 1 ) { ? ( __spruce_new t w k s keeps ) { = rest + rest 1 } {} = s + s 1 }
        } {}
        = k + k 1
    }
    : ~ i room ? . w needles rest / . w most 8
    // ── the leader: its last shoots have needles, too ──
    : i tops ? . w needles 5 ( min_i 5 room )
    : ~ i g ( max_i 1 - years - tops 1 )
    ~ <= g years {
        : V3 a ( v3 0.0 ( vec_at [f] . t highs - g 1 ) 0.0 )
        : V3 e ( v3 0.0 ( vec_at [f] . t highs g ) 0.0 )
        : i v ( part_vertices shoot )
        ? . w needles { ( __spruce_needles shoot l a e ) } { ( __spruce_brush shoot a e 0.042 ) }
        ( paint_from shoot v ? == g years young full )
        = g + g 1
    }
    ? . w needles {} { = room - room / ( part_triangles shoot ) 4 }
    // ── limbs ──
    : f thin * . w least ( f_clamp / high 10.0 1.0 2.0 )
    = k 0
    ~ < k ( spruce_limbs t ) {
        : f long ( vec_at [f] . t long k )
        : f r ( spruce_limb_radius long )
        : i s0 ( vec_at [i] . t first k )
        : i s1 ( vec_at [i] . t first + k 1 )
        : b alive ( vec_at [b] . t alive k )
        // (dead limbs lose their ends first, and stand thirty years or so)
        : f deep - high ( vec_at [f] . t at k )
        : f gone ? alive 0.0 ( f_clamp / - deep * high ( spruce_crown . t ways ) ( f_max 0.5 * 0.45 high ) 0.0 1.0 )
        : f left ? alive 1.0 * ( luck l 0.12 0.62 ) - 1.0 gone
        ? & & < s0 s1 >= r thin > left 0.06 {
            : i shoots - s1 s0
            : i pieces ? . w needles shoots ( min_i shoots ? < . w least 0.006 3 2 )
            : i v ( part_vertices wood )
            : ~ V3 a ( vec_at [V3] . t from s0 )
            // (from inside the stem)
            : V3 way ( vec_at [V3] . t dir s0 )
            = a ( v3_mad a way * -0.6 ( spruce_radius t ( vec_at [f] . t at k ) ) )
            : ~ i j 1
            ~ <= j pieces {
                : i s - + s0 / * shoots j pieces 1
                ? <= / # f - s s0 # f shoots left {
                    : V3 e ( v3_mad ( vec_at [V3] . t from s ) ( vec_at [V3] . t dir s ) ( vec_at [f] . t len s ) )
                    : f u0 / # f - j 1 # f pieces
                    ( stick wood a e * r - 1.0 * 0.80 u0 * r - 1.0 * 0.80 / # f j # f pieces ? > r 0.02 5 3 )
                    = a e
                } { = j pieces }
                = j + j 1
            }
            ( paint_from wood v ( v3_scale ? alive ( v3 0.115 0.085 0.066 ) ( v3 0.105 0.096 0.088 ) ( luck l 0.8 1.2 ) ) )
        } {}
        // what is new of a limb is a shoot with needles
        ? alive {
            : ~ i s s0
            ~ < s s1 {
                : i age - years ( vec_at [i] . t year s )
                : b new ( __spruce_new t w k s keeps )
                // (where there is no room for all, as large a share of them all the way up)
                : b drawn & new | >= room rest < * # f rest ( luck l 0.0 1.0 ) # f room
                ? new { = rest - rest 1 } {}
                ? drawn {
                    = room - room 1
                    : V3 a ( vec_at [V3] . t from s )
                    : V3 e ( v3_mad a ( vec_at [V3] . t dir s ) ( vec_at [f] . t len s ) )
                    : i v ( part_vertices shoot )
                    ? . w needles { ( __spruce_needles shoot l a e ) } { ( __spruce_brush shoot a e ? < . w least 0.006 0.040 0.055 ) }
                    ( paint_from shoot v ( v3_scale ? == age 0 ( v3_lerp young full 0.25 ) full ( luck l 0.85 1.15 ) ) )
                } {}
                = s + s 1
            }
        } {}
        = k + k 1
    }
    // ── beards of lichen, from limbs that are old or dead: grey-green ones and dark ones ──
    : i beards # i * . . t ways beard ? . w needles 260.0 # f / . w most 90
    = k 0
    ~ & < k beards > ( spruce_limbs t ) 0 {
        : i limb # i ( luck l 0.0 * 0.72 # f ( spruce_limbs t ) )
        : i s0 ( vec_at [i] . t first limb )
        : i n1 - ( vec_at [i] . t first + limb 1 ) s0
        : i s + s0 # i * # f n1 ? ( vec_at [b] . t alive limb ) ( luck l 0.10 0.85 ) ( luck l 0.0 0.14 )
        : f long ( luck l 0.10 0.42 )
        : f turn ( luck l 0.0 6.28 )
        : f dark ( luck l 0.0 1.0 )
        ? & > n1 0 >= * 2.0 ( spruce_limb_radius ( vec_at [f] . t long limb ) ) thin {
            : V3 a ( v3_mad ( vec_at [V3] . t from s ) ( vec_at [V3] . t dir s ) * ( luck l 0.0 1.0 ) ( vec_at [f] . t len s ) )
            : i v ( part_vertices shoot )
            ( blade shoot a ( v3_add a ( v3 * 0.10 * long ( float_cos turn ) - 0.0 long * 0.10 * long ( float_sin turn ) ) ) ( v3 ( float_cos turn ) 0.0 ( float_sin turn ) ) ( v3 - 0.0 ( float_sin turn ) 0.0 ( float_cos turn ) ) * long 0.30 0.35 0.0 )
            ( paint_from shoot v ? < dark 0.3 ( v3 0.060 0.048 0.032 ) ( v3_scale ( v3 0.205 0.235 0.150 ) ( luck l 0.8 1.15 ) ) )
        } {}
        = k + k 1
    }
    // ── twigs ──
    : i n ( spruce_twigs t )
    : ~ f all 0.0
    = k 0
    ~ < k n { = all + all ( __spruce_worth t k ) = k + k 1 }
    // (longer ones are likelier to be drawn; each stands for those that are not)
    : ~ f blades * 0.5 # f ( max_i 0 - . w most ( part_triangles shoot ) )
    : f each ? . w needles 1.0e9 / blades ( f_max 1.0e-6 all )
    = k 0
    ~ < k n {
        : f worth ( __spruce_worth t k )
        : f odds * each worth
        : V3 foot ( vec_at [V3] . t foot k )
        : V3 way ( vec_at [V3] . t way k )
        : f hangs ( vec_at [f] . t hangs k )
        : f age ( vec_at [f] . t age k )
        : f p ( luck l 0.0 1.0 )
        : f lit ( luck l 0.80 1.20 )
        : f skew ( luck l -0.7 0.7 )
        : b drawn & > worth 0.0 & < p odds | . w needles >= blades 1.0
        ? drawn {
            = blades - blades 1.0
            : f grow ? >= odds 1.0 1.0 ( f_min 1.7 ( float_pow / 1.0 odds 0.30 ) )
            : f reach * grow ( vec_at [f] . t reach k )
            : V3 knee ( __spruce_knee foot way reach hangs )
            : V3 end ( __spruce_end knee way reach hangs )
            : i v ( part_vertices green )
            ? . w needles { ( __spruce_twig_near green l foot knee end ) } {
                // level twigs lie flat, hanging ones stand on edge and turn as they like
                : V3 d ( v3_unit ( v3_sub end foot ) )
                : V3 flat ( v3_unit_or ( v3_cross d ( v3 0.0 1.0 0.0 ) ) ( v3 1.0 0.0 0.0 ) )
                : V3 other ( v3_unit_or ( v3_cross d flat ) ( v3 0.0 0.0 1.0 ) )
                : V3 side ( v3_unit ( v3_add ( v3_scale flat ( float_cos * skew + 0.5 * 1.5 hangs ) ) ( v3_scale other ( float_sin * skew + 0.5 * 1.5 hangs ) ) ) )
                : f wide * + 0.026 * ? < . w least 0.006 0.44 0.32 reach ( f_lerp 1.0 0.85 hangs )
                ( __spruce_bent green foot knee end side wide )
            }
            // (light finds the new shoots; the old ones within are dark)
            ( paint_from green v ( v3_scale ( v3_lerp young full ( f_smoothstep 0.5 5.0 age ) ) lit ) )
        } {}
        = k + k 1
    }
    : ~ Mesh m ( mesh_new `Picea abies` )
    ( vec_push [Part] . m parts bark )
    ? > ( part_triangles wood ) 0 { ( vec_push [Part] . m parts wood ) } {}
    ? > ( part_triangles shoot ) 0 { ( vec_push [Part] . m parts shoot ) } {}
    ? > ( part_triangles green ) 0 { ( vec_push [Part] . m parts green ) } {}
    ^ m
}

// Two blades across each other, `wide` across.
@ __spruce_brush inout Part o V3 a V3 e f wide → v {
    : Arm arm ( arm_of a ( v3_sub e a ) ( v3 0.0 1.0 0.0 ) )
    ( blade o a e . arm side . arm up wide 0.5 0.0 )
    ( blade o a e . arm up . arm side wide 0.5 0.0 )
}

// What a twig is worth being drawn: its length, less inside the crown, where it is bare.
@ __spruce_worth SpruceTree t i k → f {
    : i s ( vec_at [i] . t shoot k )
    : i limb ( vec_at [i] . t limb s )
    : i s0 ( vec_at [i] . t first limb )
    : i s1 ( vec_at [i] . t first + limb 1 )
    : f out / + 0.5 # f - s s0 # f - s1 s0
    : f old ( f_smoothstep 8.0 40.0 # f - s1 s0 )
    // (…and more at the top, whose twigs are few and stand against the sky)
    ^ * * ( vec_at [f] . t reach k ) ( f_lerp 1.0 ( f_smoothstep 0.05 0.34 out ) old ) ( f_lerp 2.6 1.0 ( f_smoothstep 3.0 14.0 # f - s1 s0 ) )
}

// One blade bent at the knee: four corners, foot, sides, tip, whose sides are at the knee.
@ __spruce_bent inout Part green V3 foot V3 knee V3 end V3 side f wide → v {
    : V3 r ( v3_mad knee side * 0.5 wide )
    : V3 l ( v3_mad knee side * -0.5 wide )
    : V3 n0 ( v3_unit_or ( v3_cross ( v3_sub r foot ) ( v3_sub end foot ) ) ( v3 0.0 1.0 0.0 ) )
    : V3 n1 ( v3_unit_or ( v3_cross ( v3_sub end foot ) ( v3_sub l foot ) ) ( v3 0.0 1.0 0.0 ) )
    : V3 mid ( v3_unit_or ( v3_add n0 n1 ) ( v3 0.0 1.0 0.0 ) )
    : i v ( part_vertices green )
    ( push3 . green pos foot ) ( push3 . green pos r ) ( push3 . green pos end ) ( push3 . green pos l )
    ( push3 . green nrm mid ) ( push3 . green nrm n0 ) ( push3 . green nrm mid ) ( push3 . green nrm n1 )
    ( part_tri green v + v 1 + v 2 ) ( part_tri green v + v 2 + v 3 )
}

@ __spruce_twig_near inout Part green inout Luck l V3 foot V3 knee V3 end → v {
    ( __spruce_needles green l foot knee )
    ( __spruce_needles green l knee end )
    : V3 d ( v3_unit_or ( v3_sub end foot ) ( v3 0.0 1.0 0.0 ) )
    : f len + ( v3_dist foot knee ) ( v3_dist knee end )
    : i many # i / len 0.045
    : ~ i j 1
    ~ < j many {
        : f u / # f j # f many
        : V3 at ? < u 0.42 ( v3_lerp foot knee / u 0.42 ) ( v3_lerp knee end / - u 0.42 0.58 )
        : Arm arm ( arm_of at d ( v3 0.0 1.0 0.0 ) )
        : V3 way ( arm_dir arm ( luck l 44.0 60.0 ) ? == & j 1 0 ( luck l -16.0 16.0 ) ( luck l 164.0 196.0 ) )
        : f reach * * 0.42 len ( f_min * 2.6 u * 1.35 - 1.05 u )
        ? > reach 0.012 { ( __spruce_needles green l at ( v3_mad at way * reach ( luck l 0.7 1.1 ) ) ) } {}
        = j + j 1
    }
}
