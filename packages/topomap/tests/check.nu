// tests/check.nu — a map is drawn of a land that is known, as such maps are drawn, and read back.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `src/topomap.nu`

: ~ i g_fail 0

@ say b good s what → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println what )
}

: i WIDE 620

: i HIGH 460

// The land: three hills, one of them long, and a hollow with a lake at 101 m. `x`, `y` in dots of four metres.
@ bump f x f y f cx f cy f wx f wy f high → f { : f a / - x cx wx : f b2 / - y cy wy ^ * high ( float_exp - 0.0 + * a a * b2 b2 ) }

@ true_land f x f y → f {
    ^ + + + + 103.5 ( bump x y 150.0 130.0 70.0 60.0 46.0 ) ( bump x y 430.0 120.0 110.0 45.0 33.0 ) ( bump x y 200.0 350.0 60.0 50.0 27.0 ) ( bump x y 440.0 340.0 75.0 60.0 -9.0 )
}

: f LAKE 101.0

@ dot inout Image im i x i y V3 c f much → v {
    ? & & >= x 0 >= y 0 & < x . im width < y . im height {
        : i k * 3 + * y . im width x
        ( vec_put [u] . im data k # u # i ( f_lerp # f ( vec_at [u] . im data k ) . c x much ) )
        ( vec_put [u] . im data + k 1 # u # i ( f_lerp # f ( vec_at [u] . im data + k 1 ) . c y much ) )
        ( vec_put [u] . im data + k 2 # u # i ( f_lerp # f ( vec_at [u] . im data + k 2 ) . c z much ) )
    } {}
}

// `marred`: with a road, a name and a gap that cut the contours.
@ drawn b marred → Image {
    : ~ Image im ( image_new WIDE HIGH 3 )
    : ~ i k 0
    ~ < k * WIDE HIGH {
        : i x % k WIDE
        : i y / k WIDE
        : f fx # f x
        : f fy # f y
        : f h ( true_land fx fy )
        : f dx - ( true_land + fx 0.5 fy ) ( true_land - fx 0.5 fy )
        : f dy - ( true_land fx + fy 0.5 ) ( true_land fx - fy 0.5 )
        : f steep ( f_max 1.0e-6 ( float_sqrt + * dx dx * dy dy ) )
        : b lake < h LAKE
        : b mire & & > x 300 < x 360 & > y 250 < y 330
        : b rock & & > x 120 < x 170 & > y 110 < y 150
        ( dot im x y ? lake ( v3 84.0 255.0 255.0 ) ? mire ( v3 192.0 235.0 235.0 ) ? rock ( v3 210.0 199.0 208.0 ) ( v3_all 255.0 ) 1.0 )
        ? ! lake {
            : i level # i ( float_round / h 5.0 )
            : f far / ( float_abs - h * 5.0 # f level ) steep
            : f wide ? == % level 5 0 1.25 0.65
            ( dot im x y ( v3 181.0 86.0 23.0 ) ( f_clamp - + wide 0.5 far 0.0 1.0 ) )
        } {}
        // the shore
        ( dot im x y ( v3 0.0 135.0 248.0 ) ( f_clamp - 1.1 / ( float_abs - h LAKE ) steep 0.0 1.0 ) )
        = k + k 1
    }
    ? marred {
        // a name with its white rim, a road right through the land, and a hole where nothing tells
        = k 0
        ~ < k 9 { : i x + 96 * 13 k : ~ i j 0 ~ < j 14 { : ~ i e -3 ~ <= e 4 { ( dot im + x e + 62 j ( v3_all 255.0 ) 1.0 ) = e + e 1 } ( dot im x + 62 j ( v3_zero ) 1.0 ) ( dot im + x 1 + 62 j ( v3_zero ) 1.0 ) = j + j 1 } = k + k 1 }
        = k 0
        ~ < k WIDE { : i y + 205 # i * 14.0 ( float_sin * 0.011 # f k ) : ~ i e -1 ~ <= e 1 { ( dot im k + y e ( v3 213.0 1.0 8.0 ) 1.0 ) = e + e 1 } = k + k 1 }
        = k 0
        ~ < k 81 { ( dot im + 222 % k 9 + 96 / k 9 ( v3_all 255.0 ) 1.0 ) = k + k 1 }
    } {}
    // a cross at every kilometre: 250 dots
    = k 0
    ~ < k 4 {
        : i cx + 60 * 250 % k 2
        : i cy + 30 * 250 / k 2
        : ~ i e -15
        ~ <= e 15 { ( dot im + cx e cy ( v3_all 40.0 ) 1.0 ) ( dot im cx + cy e ( v3_all 40.0 ) 1.0 ) = e + e 1 }
        = k + k 1
    }
    ^ im
}

// How far the land that was read is from the true one, in the middle over all, the whole lifted by what fits best.
: Off { f mean f most f lake }

@ off_by TopoMap m → Off {
    : ~ f lift 0.0
    : ~ i n 0
    : ~ i k 0
    ~ < k * . m w . m h { ? == % k 7 0 { = lift + lift - ( __truth % k . m w / k . m w ) # f ( vec_at [f32] . m height k ) = n + n 1 } {} = k + k 1 }
    = lift / lift # f n
    : ~ f sum 0.0
    : ~ f most 0.0
    = k 0
    ~ < k * . m w . m h {
        ? == % k 7 0 { : f d ( float_abs - ( __truth % k . m w / k . m w ) + lift # f ( vec_at [f32] . m height k ) ) = sum + sum d = most ( f_max most d ) } {}
        = k + k 1
    }
    : f lake # f ( vec_at [f32] . m water + * 340 . m w 440 )
    ^ @ Off { / sum # f n most - + lake lift LAKE }
}

@ __truth i x i y → f { ^ ( f_max LAKE ( true_land # f x # f y ) ) }

@ said f v → s { ^ ( nurl_str_int # i * 100.0 v ) }

@ main → i {
    : Image clean ( drawn F )
    : TopoMap a ( topo_read clean 0.0 5.0 )
    : Off oa ( off_by a )
    ( say == . a metre 4.0 `a map tells by its crosses that a dot is four metres` )
    ( say & < . oa mean 1.3 < . oa most 7.0 `the land is as it was drawn, 1.3 m off in the middle` )
    ( say < ( float_abs . oa lake ) 4.0 `the lake lies as high as it should` )
    ( say < . a torn 0.03 `and all contours agree` )
    : i mid + * 340 WIDE 440
    ( say & & == # i ( vec_at [u] . a ground mid ) GROUND_WATER == # i ( vec_at [u] . a ground + * 290 WIDE 330 ) GROUND_MIRE == # i ( vec_at [u] . a ground + * 130 WIDE 145 ) GROUND_BARE `water, mire and rock are where they are` )
    ( say == 0 ( vec_len [MapWay] . a ways ) `there are no roads where none are drawn` )
    : Image marred ( drawn T )
    : TopoMap b2 ( topo_read marred 0.0 5.0 )
    : Off ob ( off_by b2 )
    ( say & < . ob mean 2.0 < . ob most 9.0 `with a road, a name and a hole over the contours it is hardly further off` )
    : ~ i longest 0
    : ( Vec MapWay ) ways . b2 ways
    ~ w ways { ? . w main { : i n ( vec_len [V2] . w line ) ? > n longest { = longest n } {} } {} }
    ( say > * 5 longest 400 `and the road is found, from side to side` )
    : TopoMap told ( topo_read clean 2.5 5.0 )
    ( say == . told metre 2.5 `who knows the scale says it` )
    : TopoMap again ( topo_read marred 0.0 5.0 )
    : ~ b same T
    : ~ i k 0
    ~ < k * WIDE HIGH { ? != ( vec_at [f32] . again height k ) ( vec_at [f32] . b2 height k ) { = same F } {} = k + k 1 }
    ( say same `the same map, the same land` )
    // pictures that are no maps: nothing finite is lost, and nothing breaks
    : ~ b whole T
    : ~ i kind 0
    ~ < kind 5 {
        : ~ Image im ( image_new 200 170 3 )
        = k 0
        ~ < k * * 200 170 3 {
            ( vec_put [u] . im data k # u ?? kind { 0 → 0 1 → 255 2 → & 255 ( hash3 3 k 0 0 ) 3 → ? == 0 & 1 / k 3 181 86 _ → ? < % / k 3 200 100 84 255 } )
            = k + k 1
        }
        : TopoMap m ( topo_read im 0.0 5.0 )
        ~ y . m height { ? & > # f y -1.0e5 < # f y 1.0e5 {} { = whole F } }
        = kind + kind 1
    }
    ( say whole `black, white, noise, stripes and a sea are read to the end` )
    // ruled paper: a cross at every tenth dot, far more than any map has
    : ~ Image ruled ( image_new 700 700 3 )
    = k 0
    ~ < k * 700 700 { : i x % % k 700 10 : i y % / k 700 10 : b ink | | | == x 0 == x 1 == x 9 | | == y 0 == y 1 == y 9 : ~ i c 0 ~ < c 3 { ( vec_put [u] . ruled data + * 3 k c # u ? ink 0 255 ) = c + c 1 } = k + k 1 }
    ( say == 0.0 ( topo_scale ruled ) `ruled paper has no scale, and that is soon found out` )
    ( say & > ( nurl_str_len ( topo_refuses ( image_new 40 900 3 ) ) ) 0 == 0 ( nurl_str_len ( topo_refuses clean ) ) `what is too small to be a map is said to be` )
    ? > g_fail 0 { ( nurl_print `off by, in cm: ` ) ( nurl_print ( said . oa mean ) ) ( nurl_print ` ` ) ( nurl_print ( said . oa most ) ) ( nurl_print ` ` ) ( nurl_print ( said . oa lake ) ) ( nurl_print ` / ` ) ( nurl_print ( said . ob mean ) ) ( nurl_print ` ` ) ( nurl_print ( said . ob most ) ) ( nurl_print `, torn ` ) ( nurl_print ( said . a torn ) ) ( nurl_print `, road ` ) ( nurl_println ( nurl_str_int longest ) ) } {}
    ? == g_fail 0 { ^ 0 } { ( nurl_println `topomap: FAILURES` ) ^ 1 }
}
