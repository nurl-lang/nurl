// tests/check.nu — what must hold of every species.
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `src/grow.nu`
$ `src/floor.nu`
$ `src/pine.nu`
$ `src/spruce.nu`
$ `src/fallen.nu`

: Tally { i bad }

@ say inout Tally t b ok s what → v {
    ( nurl_print ? ok `ok   ` `FAIL ` )
    ( nurl_println what )
    ? ok {} { = . t bad + . t bad 1 }
}

@ place f rich f wet f light f north → Habitat {
    : ~ Habitat h ( habitat_new )
    = . h rich rich
    = . h wet wet
    = . h light light
    = . h north north
    ^ h
}

@ suits i kind Habitat h → f { ^ ( tree_suits ( tree_species kind ) h ) }

@ all_finite Mesh m → b {
    ~ p . m parts {
        ~ x . p pos { : f v # f x ? | != v v > ( float_abs v ) 100.0 { ^ F } {} }
        ~ x . p nrm { : f v # f x ? | != v v > ( float_abs v ) 1.01 { ^ F } {} }
        : i n ( part_vertices p )
        ~ k . p idx { ? >= # i k n { ^ F } {} }
    }
    ^ T
}

@ same_mesh Mesh a Mesh c → b {
    ? != ( vec_len [Part] . a parts ) ( vec_len [Part] . c parts ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [Part] . a parts ) {
        : Part p ( vec_at [Part] . a parts k )
        : Part q ( vec_at [Part] . c parts k )
        ? != ( vec_len [f32] . p pos ) ( vec_len [f32] . q pos ) { ^ F } {}
        : ~ i j 0
        ~ < j ( vec_len [f32] . p pos ) { ? != ( vec_at [f32] . p pos j ) ( vec_at [f32] . q pos j ) { ^ F } {} = j + j 1 }
        = k + k 1
    }
    ^ T
}

// How far the first trunk strays from the line between its ends, as a share of its height.
@ stray Grown g → f {
    : ( Vec V3 ) line . ( vec_at [Stem] . g trunks 0 ) line
    : V3 a ( vec_at [V3] line 0 )
    : V3 b2 ( vec_at [V3] line - ( vec_len [V3] line ) 1 )
    : ~ f most 0.0
    ~ p line { = most ( f_max most ( v3_dist p ( v3_lerp a b2 / - . p y . a y ( f_max 0.01 - . b2 y . a y ) ) ) ) }
    ^ / most . g high
}

// The floor plant that takes most of the ground there.
@ rules Habitat h → i {
    : ~ i best -1
    : ~ f most 0.0
    : ~ i k 0
    ~ < k ( floor_kinds ) { : f s ( floor_suits ( floor_kind k ) h ) ? > s most { = most s = best k } {} = k + k 1 }
    ^ best
}

// The spruce: against what was measured in stands (Kantola 2008) and what a spruce does.
@ spruce_side SpruceTree s b lit → f {
    : ~ f all 0.0
    : ~ i k 0
    ~ < k ( spruce_limbs s ) {
        ? & ( vec_at [b] . s alive k ) == lit > ( float_cos ( vec_at [f] . s round k ) ) 0.0 { = all + all ( vec_at [f] . s long k ) } {}
        = k + k 1
    }
    ^ all
}

@ spruce_foot SpruceTree s b lit → f {
    : ~ f low 1.0e9
    : ~ i k 0
    ~ < k ( spruce_limbs s ) {
        ? & ( vec_at [b] . s alive k ) == lit > ( float_cos ( vec_at [f] . s round k ) ) 0.0 { = low ( f_min low ( vec_at [f] . s at k ) ) } {}
        = k + k 1
    }
    ^ low
}

@ spruce_checks inout Tally t → v {
    : ~ Habitat rich ( habitat_new )
    = . rich rich 0.75
    // eq. 4 and Table 3, in the three stands
    : ~ b fits T
    : ~ i k 0
    ~ < k 3 {
        : f years ?? k { 0 → 25.0 1 → 67.0 _ → 86.0 }
        : SpruceTree s ( spruce_grow ( spruce_ways rich years 0.8 + 3 k ) )
        : f crown - ( spruce_height s ) ( spruce_crown_foot s )
        : f told * ( spruce_gamma years ) ( float_pow crown SPRUCE_B )
        : f has ( spruce_mean_limb s )
        ? ( between / has told 0.80 1.25 ) {} { = fits F ( nurl_print `     ` ) ( nurl_print ( nurl_str_int # i * 100.0 has ) ) ( nurl_print ` cm, ` ) ( nurl_println ( nurl_str_int # i * 100.0 told ) ) }
        = k + k 1
    }
    ( say t fits `limbs in a wood are as long as measured (Kantola, eq. 4)` )
    : SpruceTree wood ( spruce_grow ( spruce_ways rich 80.0 0.8 7 ) )
    : SpruceTree alone ( spruce_grow ( spruce_ways rich 80.0 0.0 7 ) )
    : f high ( spruce_height wood )
    ( say t ( between high 18.0 29.0 ) `eighty years: twenty-odd metres` )
    ( say t ( between * 200.0 ( spruce_radius wood 1.3 ) 17.0 33.0 ) `and as thick as such trees are` )
    ( say t ( between / - high ( spruce_crown_foot wood ) high 0.40 0.75 ) `in a wood half of it and more is crown` )
    ( say t < ( spruce_crown_foot alone ) 0.5 `alone it keeps its limbs down to the ground` )
    ( say t ( between / * 2.0 ( spruce_wide . alone ways ( spruce_height alone ) ) ( spruce_height alone ) 0.40 0.70 ) `and is half as wide as it is high` )
    : SpruceTree old ( spruce_grow ( spruce_ways rich 240.0 0.0 7 ) )
    ( say t ( between / ( spruce_crown_foot old ) ( spruce_height old ) 0.05 0.25 ) `until it is very old` )
    ( say t > ( spruce_side wood T ) * 1.25 ( spruce_side wood F ) `more limb grows towards the light` )
    ( say t < + ( spruce_foot wood T ) 1.0 ( spruce_foot wood F ) `and in the shade the low ones die first` )
    // four to six in a whorl: most limbs stand within two centimetres of others
    : ~ Scene sc ( scene_new `spruce` )
    : SprucePaint c ( spruce_paint sc )
    : Mesh game ( spruce_mesh wood c ( spruce_look_game ) )
    : Mesh afar ( spruce_mesh wood c ( spruce_look_far ) )
    : ~ i near 0
    : ~ i far 0
    ~ p . game parts { = near + near ( part_triangles p ) }
    ~ p . afar parts { = far + far ( part_triangles p ) }
    ( say t & < near 22000 & < * 2 far near > far 2000 `no more triangles than a game has room for` )
    : ~ b held T
    : ~ i m 0
    ~ < m 6 {
        : ~ SpruceLook few ( spruce_look_game )
        = . few most ?? m { 0 → 1 1 → 4 2 → 40 3 → 301 4 → 2000 _ → 8200 }
        ? > ( foliage ( spruce_mesh wood c few ) . c shoot ) . few most { = held F } {}
        = m + m 1
    }
    ( say t held `and never more needles than asked for` )
    ( say t ( same_mesh game ( spruce_mesh ( spruce_grow ( spruce_ways rich 80.0 0.8 7 ) ) c ( spruce_look_game ) ) ) `the same spruce again` )
}

// Triangles of needles and shoots: all that a look's `most` bounds.
@ foliage Mesh m i from → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [Part] . m parts ) { ? >= . ( vec_at [Part] . m parts k ) material from { = n + n ( part_triangles ( vec_at [Part] . m parts k ) ) } {} = k + k 1 }
    ^ n
}

// Does every piece of the trunk stand on the one below it, and no two on the same?
@ one_trunk PineTree p → b {
    : ( Vec b ) taken ( vec_zeroed [b] ( pine_segments p ) )
    : ~ i k 0
    ~ < k ( pine_segments p ) {
        : i up ( vec_at [i] . p parent k )
        ? & == 1 ( vec_at [i] . p order k ) >= up 0 {
            ? | ( vec_at [b] taken up ) != 1 ( vec_at [i] . p order up ) { ^ F } {}
            ( vec_put [b] taken up T )
        } {}
        = k + k 1
    }
    ^ T
}

// The highest shoot of a pine that lives, m.
@ living_top PineTree p → f {
    : ~ f top 0.0
    : ~ i k 0
    ~ < k ( pine_segments p ) { ? < ( vec_at [i] . p died k ) 0 { = top ( f_max top . ( pine_end p k ) y ) } {} = k + k 1 }
    ^ top
}

// The pine: against the figures of the paper it grows by, and against pines.
@ girth PineTree p → f {
    : ~ i k 0
    ~ < k ( pine_segments p ) {
        ? & & & == 1 ( vec_at [i] . p order k ) < ( vec_at [i] . p died k ) 0 <= . ( vec_at [V3] . p from k ) y 1.3 > . ( pine_end p k ) y 1.3 { ^ * 2.0 ( vec_at [f] . p r k ) } {}
        = k + k 1
    }
    ^ 0.0
}

// Where the living crown begins, as a share of the height.
@ crown_foot PineTree p → f {
    : ~ f low 1.0e9
    : ~ i k 0
    ~ < k ( pine_segments p ) { ? & > ( vec_at [i] . p order k ) 1 > ( pine_needles p k ) 0.0 { = low ( f_min low . ( pine_end p k ) y ) } {} = k + k 1 }
    ^ / low ( pine_height p )
}

@ pine_two PineTree a PineTree c → ( Vec PineTree ) { : ( Vec PineTree ) v ( vec_new [PineTree] ) ( vec_push [PineTree] v ( mem_dup a ) ) ( vec_push [PineTree] v ( mem_dup c ) ) ^ v }

// How large all its triangles are, m².
@ leaf_area Part p → f {
    : ~ f sum 0.0
    : ~ i k 0
    ~ < k ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 k ) )
        : V3 u ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 k 1 ) ) a )
        : V3 w ( v3_sub ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 k 2 ) ) a )
        : V3 n ( v3_cross u w )
        = sum + sum * 0.5 ( float_sqrt ( v3_dot n n ) )
        = k + k 1
    }
    ^ sum
}

@ between f x f lo f hi → b { ^ & >= x lo <= x hi }

@ pine_checks inout Tally t → v {
    ( say t & & == 0 ( pine_buds 0.4 ) == 4 ( pine_buds 4.0 ) == 7 ( pine_buds 10.0 ) `buds by the needles of their mother (Fig. 3)` )
    ( say t & & == 1.0 ( pine_kept 0 ) == 0.5 ( pine_kept 3 ) == 0.0 ( pine_kept 5 ) `needles fall within five years (Fig. 6)` )
    ( say t & == 1.0 ( pine_light 0.0 ) < ( float_abs - ( pine_light 1.0 ) / 1.0 6.43 ) 1.0e-9 `light under a kilogram of needles (5)` )
    : ~ Habitat heath ( habitat_new )
    = . heath rich 0.35
    : PineTree ten ( pine_grow ( pine_ways heath 10.0 0.0 5 ) )
    ( say t ( between ( pine_height ten ) 1.6 3.0 ) `ten years: about two metres (Fig. 9)` )
    : PineTree teen ( pine_grow ( pine_ways heath 15.0 0.0 5 ) )
    ( say t ( between ( girth teen ) 0.025 0.075 ) `fifteen years: some centimetres thick at the breast (Fig. 11)` )
    : ~ b rises T
    : ~ i k 1
    ~ < k ( vec_len [f] . teen highs ) { ? < ( vec_at [f] . teen highs k ) ( vec_at [f] . teen highs - k 1 ) { = rises F } {} = k + k 1 }
    ( say t rises `it rises every year` )
    // the pipe model: no segment is thinner than what its daughters' sapwood needs, and none than one above it on its axis
    : ~ b tapers T
    : ~ b first T
    = k 1
    ~ < k ( pine_segments teen ) {
        : i up ( vec_at [i] . teen parent k )
        ? >= up k { = first F } {}
        ? & & < ( vec_at [i] . teen died k ) 0 & == ( vec_at [i] . teen order k ) ( vec_at [i] . teen order up ) < ( vec_at [i] . teen born k ) - . teen year 1 > ( vec_at [f] . teen r k ) * 1.02 ( vec_at [f] . teen r up ) { = tapers F } {}
        = k + k 1
    }
    ( say t first `a mother stands before her daughters` )
    ( say t tapers `every axis tapers` )
    : PineTree wood ( pine_grow ( pine_ways heath 80.0 0.5 7 ) )
    : PineTree alone ( pine_grow ( pine_ways heath 80.0 0.0 7 ) )
    ( say t & ( between ( pine_height wood ) 15.0 24.0 ) ( between ( pine_height alone ) 17.0 26.0 ) `eighty years: some twenty metres` )
    ( say t & > ( crown_foot wood ) 0.35 < ( crown_foot alone ) 0.25 `a wood makes trunks bare, a field does not` )
    ( say t & > ( girth alone ) 0.18 > ( girth alone ) ( girth wood ) `who has light is thick` )
    : ~ f eaten 0.0
    : ~ f spared 0.0
    = k 0
    ~ < k 4 {
        : ~ PineWays bitten ( pine_ways heath 12.0 0.0 + 5 k )
        = spared + spared ( pine_height ( pine_grow bitten ) )
        = . bitten browsed 4
        = eaten + eaten ( pine_height ( pine_grow bitten ) )
        = k + k 1
    }
    ( say t < eaten * 0.9 spared `those that elk ate are lower` )
    : ~ Scene sc ( scene_new `p` )
    : PinePaint c ( pine_paint sc )
    : Mesh m ( pine_mesh teen c ( pine_look_game ) )
    ( say t ( all_finite m ) `its mesh is whole` )
    // (what stands in the middle distance is the far one: without needles it would be a pole)
    : ~ b green T
    : ( Vec PineTree ) two ( pine_two teen wood )
    ~ x two {
        : ~ f near 0.0
        : ~ f far 0.0
        : Mesh game ( pine_mesh x c ( pine_look_game ) )
        : Mesh afar ( pine_mesh x c ( pine_look_far ) )
        ~ q . game parts { ? == . q material . c green { = near ( leaf_area q ) } {} }
        ~ q . afar parts { ? == . q material . c green { = far ( leaf_area q ) } {} }
        ? & > far * 0.5 near < far * 2.0 near {} { = green F }
    }
    ( say t green `from afar it is as green as near by` )
    : ~ b held T
    = k 0
    ~ < k 6 {
        : ~ PineLook few ( pine_look_game )
        = . few most ?? k { 0 → 1 1 → 4 2 → 40 3 → 301 4 → 2000 _ → 18000 }
        ? | > ( foliage ( pine_mesh wood c few ) . c green ) . few most > ( foliage ( pine_mesh ( pine_grow ( pine_ways heath 0.0 0.0 5 ) ) c few ) . c green ) . few most { = held F } {}
        = k + k 1
    }
    ( say t held `never more needles than asked for` )
    : ~ b single T
    : ~ b true_top T
    = k 0
    ~ < k 60 {
        : ~ PineWays bitten ( pine_ways heath + 6.0 # f % k 9 0.0 + 500 k )
        = . bitten browsed + 1 % k 5
        : PineTree p ( pine_grow bitten )
        ? ( one_trunk p ) {} { = single F }
        ? > ( float_abs - ( pine_height p ) ( living_top p ) ) 1.0e-9 { = true_top F } {}
        = k + k 1
    }
    ( say t single `elk or none, a pine has one trunk` )
    : Mesh stood ( pine_mesh ( pine_dead ( pine_grow ( pine_ways heath 80.0 0.0 7 ) ) 30 ) c ( pine_look_game ) )
    : ~ f top 0.0
    ~ q . stood parts { : ~ i j 0 ~ < j ( part_vertices q ) { = top ( f_max top . ( at3 . q pos j ) y ) = j + j 1 } }
    : Mesh sprout ( pine_mesh ( pine_grow ( pine_ways heath 0.0 0.0 5 ) ) c ( pine_look_far ) )
    ( say t > ( part_triangles ( vec_at [Part] . sprout parts 0 ) ) 0 `a seedling has a trunk from afar, too` )
    ( say t & & > top 14.0 == 0 ( foliage stood . c green ) ( all_finite stood ) `a dead pine stands, and has no needles` )
    ( say t true_top `and is as high as its highest living shoot` )
    ( say t ( same_mesh m ( pine_mesh ( pine_grow ( pine_ways heath 15.0 0.0 5 ) ) c ( pine_look_game ) ) ) `and the same again` )
}

@ floor_checks inout Tally t → v {
    ( say t == LING ( rules ( place 0.12 0.2 0.6 0.3 ) ) `heather rules a dry heath` )
    ( say t == LINGONBERRY ( rules ( place 0.30 0.25 0.5 0.3 ) ) `lingonberry the heath that is less dry` )
    ( say t == BILBERRY ( rules ( place 0.55 0.45 0.4 0.3 ) ) `bilberry the fresh one` )
    ( say t == WOOD_SORREL ( rules ( place 0.78 0.45 0.3 0.2 ) ) `wood sorrel the herb-rich one` )
    ( say t == OSTRICH_FERN ( rules ( place 0.95 0.82 0.4 0.1 ) ) `ostrich ferns a grove by a brook` )
    ( say t > ( floor_suits ( floor_kind LABRADOR_TEA ) ( place 0.25 0.88 0.5 0.3 ) ) 0.5 `labrador tea stands in a pine mire` )
    ( say t < ( floor_suits ( floor_kind LABRADOR_TEA ) ( place 0.25 0.3 0.5 0.3 ) ) 0.01 `and on no dry heath` )
    : ~ b whole T
    : ~ b low T
    : ~ b floats T
    : ~ b again T
    : ~ i k 0
    ~ < k ( floor_kinds ) {
        : FloorKind fk ( floor_kind k )
        : ~ Scene sc ( scene_new `f` )
        : FloorPaint c ( floor_paint sc fk )
        : Mesh m ( floor_mesh fk c 0.5 7 )
        ? ( all_finite m ) {} { = whole F }
        ~ p . m parts { : ~ i j 0 ~ < j ( part_vertices p ) { ? > . ( at3 . p pos j ) y + 0.05 * 1.6 . fk high { = low F } {} = j + j 1 } }
        ? ( same_mesh m ( floor_mesh fk c 0.5 7 ) ) {} { = again F }
        ? ?? . fk build { Pad → T _ → F } {
            ~ p . m parts { ? == . p material . c leaf { : ~ i j 0 ~ < j ( part_vertices p ) { ? <= . ( at3 . p pos j ) y 0.0 { = floats F } {} = j + j 1 } } {} }
        } {}
        = k + k 1
    }
    ( say t whole `every floor plant is whole` )
    ( say t low `none is much higher than its kind` )
    ( say t floats `water lilies lie on the water` )
    ( say t again `and the same plant again` )
}

// How far a part reaches from 0, along each axis.
@ reach Part p → V3 {
    : ~ V3 far ( v3_all 0.0 )
    : ~ i j 0
    ~ < j ( part_vertices p ) { : V3 q ( at3 . p pos j ) = far @ V3 { ( f_max . far x ( float_abs . q x ) ) ( f_max . far y ( float_abs . q y ) ) ( f_max . far z ( float_abs . q z ) ) } = j + j 1 }
    ^ far
}

// What has fallen: whole at every age and with few corners, as long as it was asked for, and lower the older it is.
@ check_fallen inout Tally t → v {
    : ~ b whole T
    : ~ b fits T
    : ~ b again T
    : ~ b closed T
    : ~ b bends T
    : ~ i k 0
    ~ <= k 10 {
        : f age / # f k 10.0
        : i around ? == k 0 1 ? == k 1 5 14
        : f rows ? == k 0 0.0 5.0
        : Mesh m ( mesh_of_part `log` ( fallen_log 5 6.0 0.2 age around rows ) 0 )
        ? ( all_finite m ) {} { = whole F }
        : V3 far ( reach ( vec_at [Part] . m parts 0 ) )
        ? & > . far x 2.9 < . far x 3.4 {} { = fits F }
        ? ( same_mesh m ( mesh_of_part `log` ( fallen_log 5 6.0 0.2 age around rows ) 0 ) ) {} { = again F }
        // (round each torn end the last corner is the first one again)
        : ( Vec f32 ) pos . ( vec_at [Part] . m parts 0 ) pos
        : i n ? > around 5 around 5
        : i up ? > # i * 6.0 rows 2 # i * 6.0 rows 2
        : ~ i e 0
        ~ < e 2 {
            : i row * * e up + n 1
            ? < ( v3_len ( v3_sub ( at3 pos row ) ( at3 pos + row n ) ) ) 0.000001 {} { = closed F }
            // (and the end's middle is in the middle of its ring, where the trunk is said to be)
            : ~ f side 0.0
            : ~ i c 0
            ~ < c n { = side + side / . ( at3 pos + row c ) z # f n = c + c 1 }
            : f said ( log_bend 5 6.0 # f e )
            : V3 middle ( at3 pos + * + up 1 + n 1 * e + n 2 )
            ? & < ( float_abs - side said ) 0.05 < ( float_abs - . middle z said ) 0.00001 {} { = bends F }
            = e + e 1
        }
        = k + k 1
    }
    : Mesh plate ( mesh_of_part `plate` ( root_plate 3 2.4 ) 0 )
    : Mesh stump ( mesh_of_part `stump` ( broken_stump 3 2.0 0.17 ) 0 )
    ? & ( all_finite plate ) ( all_finite stump ) {} { = whole F }
    : V3 wide ( reach ( vec_at [Part] . plate parts 0 ) )
    ? & > . wide x 1.0 < . wide x 2.6 {} { = fits F }
    : V3 high ( reach ( vec_at [Part] . stump parts 0 ) )
    ? & > . high y 1.6 < . high y 3.4 {} { = fits F }
    ( say t whole `trunks that fell are whole at every age, and so are plates of roots and stumps` )
    ( say t fits `they are as large as they were asked for` )
    ( say t again `and the same ones again` )
    ( say t closed `and there is no crack along them` )
    ( say t bends `they bend as they are said to, and so do their ends` )
    : V3 young ( reach ( fallen_log 5 6.0 0.2 0.3 14 5.0 ) )
    : V3 old ( reach ( fallen_log 5 6.0 0.2 1.0 14 5.0 ) )
    ( say t < . old y . young y `a trunk sinks as it rots` )
}

@ main → i {
    : ~ Tally t @ Tally { 0 }
    ( check_fallen t )
    : Habitat lichen ( place 0.05 0.15 0.6 0.3 )
    : Habitat bilberry ( place 0.55 0.4 0.3 0.3 )
    : Habitat grove ( place 0.95 0.5 0.4 0.05 )
    : Habitat shore ( place 0.7 0.85 0.8 0.2 )
    ( say t & > ( suits PINE lichen ) 0.5 < ( suits SPRUCE lichen ) 0.2 `a lichen heath is the pine's, not the spruce's` )
    ( say t > ( suits SPRUCE bilberry ) 0.5 `spruces stand on bilberry ground` )
    ( say t & > ( suits BLACK_ALDER shore ) 0.5 < ( suits BLACK_ALDER lichen ) 0.01 `black alders stand on shores and on no heath` )
    ( say t & > ( suits OAK grove ) 0.3 < ( suits OAK ( place 0.95 0.5 0.4 0.8 ) ) 0.02 `oaks stand in groves of the south, none in Lapland` )
    : ~ Habitat south ( habitat_new )
    = . south slope 0.4
    = . south south 1.0
    : ~ Habitat north south
    = . north south -1.0
    ( say t < ( habitat_wet south ) ( habitat_wet north ) `a slope to the south is drier than one to the north` )
    : ~ b grows T
    : ~ b bounded T
    : ~ b whole T
    : ~ b few T
    : ~ b straight T
    : ~ b crooked T
    : ~ b again T
    : ~ b aged T
    : ~ i k 0
    ~ < k TREES {
        : TreeKind sp ( tree_species k )
        : Habitat h ( place * 0.5 + . sp rich0 . sp rich1 * 0.5 + . sp wet0 . sp wet1 0.3 0.1 )
        : ~ f was 0.0
        : ~ i y 5
        ~ < y 200 {
            : f high ( tree_high sp h # f y )
            ? <= high was { = grows F } {}
            ? > high * 1.02 . sp high { = bounded F } {}
            = was high
            = y + y 15
        }
        // (needles in millions: the limbs of spruces and pines are tree.nu's)
        ? ?? . sp habit { Firs → F Pines → F _ → T } {
            : ~ Scene sc ( scene_new `t` )
            : TreePaint c ( tree_paint sc sp )
            : Grown g ( tree_raised sp h * 0.5 . sp life + 3 k )
            : Mesh m ( tree_mesh_of g c 6000 0.004 5 )
            ? ( all_finite m ) {} { = whole F }
            : Mesh light ( tree_sprays g c 2000 0.02 5 )
            ? ( all_finite light ) {} { = whole F }
            ~ p . light parts { ? & == . p material . c leaf > ( part_triangles p ) 2100 { = few F } {} }
            ? & <= . sp stems 1 > ( stray g ) 0.04 { = straight F } {}
            ? & <= . sp stems 1 < ( stray ( tree_bent g 0.08 3 ) ) + ( stray g ) 0.01 { = crooked F } {}
            ? ( same_mesh m ( tree_mesh_of ( tree_raised sp h * 0.5 . sp life + 3 k ) c 6000 0.004 5 ) ) {} { = again F }
            ? < . ( tree_raised sp h 6.0 3 ) reach . ( tree_raised sp h . sp life 3 ) reach {} { = aged F }
        } {}
        = k + k 1
    }
    ( say t grows `every species grows with the years` )
    ( say t bounded `and stays within its height` )
    ( say t whole `every tree is whole: its corners are numbers, its triangles have corners` )
    ( say t few `leaves keep to the triangles they may have` )
    ( say t straight `trunks are straight` )
    ( say t crooked `those that are bent are bent` )
    : Grown seedling ( tree_bent ( tree_raised ( tree_species ROWAN ) ( place 0.5 0.5 0.5 0.1 ) 0.0 3 ) 0.08 3 )
    : ~ b finite T
    ~ s . seedling trunks { ~ q . s line { : f sum + + . q x . q y . q z ? != sum sum { = finite F } {} } }
    ( say t finite `and one of no height stays where it is` )
    ( say t aged `old crowns are wider than young ones` )
    ( say t again `the same tree again` )
    ( floor_checks t )
    ( pine_checks t )
    ( spruce_checks t )
    ? > . t bad 0 { ( nurl_println `flora: FAILED` ) ^ 1 } {}
    ( nurl_println `flora: all passed` )
    ^ 0
}
