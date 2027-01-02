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

// How drawn a map is: as it should be, or with a road, a name and a gap that cut the contours, or with a cliff, stones and
// the height of its lake, or with roads that meet.
: i CLEAN 0

: i MARRED 1

: i TOLD 2

: i ROADS 3

// A number like 101.0, leaning to the left as those of waters do, its point's foot at (x, y).
@ figure_at inout Image im i x i y i value → v {
    : f high 14.0
    : ~ i place 0
    ~ < place 4 {
        : i digit ?? place { 0 → % value 10 1 → % / value 10 10 2 → % / value 100 10 _ → / value 1000 }
        // (a point has a tenth of a figure's height free to its left)
        : f left - ? == place 0 * 0.383 high * * -0.767 high # f place * 0.1 high
        : ~ i j -1
        ~ < j 15 {
            : ~ i i0 -44
            ~ < i0 20 {
                : f down / + 1.5 # f j 16.0
                : f u / + - # f i0 left * 0.22 - high # f j * 0.767 high
                // (`i0` is counted from where the point stands)
                ? & & > u 0.0 < u 1.0 & > down 0.0 < down 1.0 { ( dot im + x i0 + - y 13 j ( v3 0.0 135.0 248.0 ) ( _figure_ink digit u down ) ) } {}
                = i0 + i0 1
            }
            = j + j 1
        }
        = place + place 1
    }
    : ~ i k 0
    ~ < k 4 { ( dot im + x % k 2 - y / k 2 ( v3 0.0 135.0 248.0 ) 1.0 ) = k + k 1 }
}

@ drawn i how → Image {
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
            : f wide ? == % level 4 0 1.25 0.65
            ( dot im x y ( v3 181.0 86.0 23.0 ) ( f_clamp - + wide 0.5 far 0.0 1.0 ) )
        } {}
        // the shore
        ( dot im x y ( v3 0.0 135.0 248.0 ) ( f_clamp - 1.1 / ( float_abs - h LAKE ) steep 0.0 1.0 ) )
        = k + k 1
    }
    ? == how TOLD {
        ( figure_at im 455 346 1010 )
        // a cliff half way down the long hill's southern side, its teeth below it
        = k 380
        ~ < k 480 {
            : i y ( cliff_row k )
            ( dot im k - y 1 ( v3_zero ) 0.8 ) ( dot im k y ( v3_zero ) 1.0 ) ( dot im k + y 1 ( v3_zero ) 0.8 )
            ? == % k 7 3 { ( dot im k + y 2 ( v3_zero ) 1.0 ) ( dot im k + y 3 ( v3_zero ) 1.0 ) ( dot im k + y 4 ( v3_zero ) 1.0 ) } {}
            = k + k 1
        }
        // a stone, and stones
        = k 0
        ~ < k 10 { ( dot im + 300 k 420 ( v3_zero ) 1.0 ) ? < k 8 { ( dot im 304 - 420 k ( v3_zero ) 1.0 ) ( dot im 305 - 420 k ( v3_zero ) 1.0 ) } {} = k + k 1 }
        = k 0
        ~ < k 25 { ? <= + % k 5 / k 5 4 { ( dot im + 330 % k 5 + 410 / k 5 ( v3_zero ) 1.0 ) } {} = k + k 1 }
    } {}
    ? == how MARRED {
        // a name with its white rim, a road right through the land, and a hole where nothing tells
        = k 0
        ~ < k 9 { : i x + 96 * 13 k : ~ i j 0 ~ < j 14 { : ~ i e -3 ~ <= e 4 { ( dot im + x e + 62 j ( v3_all 255.0 ) 1.0 ) = e + e 1 } ( dot im x + 62 j ( v3_zero ) 1.0 ) ( dot im + x 1 + 62 j ( v3_zero ) 1.0 ) = j + j 1 } = k + k 1 }
        = k 0
        ~ < k WIDE { : i y + 205 # i * 14.0 ( float_sin * 0.011 # f k ) : ~ i e -1 ~ <= e 1 { ( dot im k + y e ( v3 213.0 1.0 8.0 ) 1.0 ) = e + e 1 } = k + k 1 }
        = k 0
        ~ < k 81 { ( dot im + 222 % k 9 + 96 / k 9 ( v3_all 255.0 ) 1.0 ) = k + k 1 }
    } {}
    ? == how ROADS {
        // a road with black edges; a track that crosses it under a kilometre's cross and is cut by a name; one that leads to
        // another; and letters
        = k 0
        ~ < k WIDE { : ~ i e -3 ~ <= e 3 { ( dot im k + 410 e ? < ( float_abs # f e ) 2.5 ( v3 213.0 1.0 8.0 ) ( v3_zero ) 1.0 ) = e + e 1 } = k + k 1 }
        = k 250
        ~ < k 440 { ? & > k 330 < k 338 {} { ( dot im 318 k ( v3_zero ) 1.0 ) ( dot im 319 k ( v3_zero ) 1.0 ) } = k + k 1 }
        = k 0
        ~ < k 197 { ? | < k 101 > k 120 { ( dot im + 120 k 300 ( v3_zero ) 1.0 ) ( dot im + 120 k 301 ( v3_zero ) 1.0 ) } {} = k + k 1 }
        = k 0
        ~ < k 22 { ( dot im + 220 k 300 ( v3_zero ) 1.0 ) ( dot im + 220 k 301 ( v3_zero ) 1.0 ) = k + k 1 }
        = k 200
        ~ < k 500 { ( dot im k + 30 / - k 307 6 ( v3_zero ) 1.0 ) ( dot im k + 31 / - k 307 6 ( v3_zero ) 1.0 ) = k + k 1 }
        = k 0
        ~ < k 12 { ( dot im 500 + 300 k ( v3_zero ) 1.0 ) ( dot im + 500 k 311 ( v3_zero ) 1.0 ) = k + k 1 }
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

// Where the cliff runs, in column x.
@ cliff_row i x → i { : ~ i y 122 ~ > ( true_land # f x # f y ) 122.5 { = y + y 1 } ^ y }

// How far the land that was read is from the true one, in the middle over all, the whole lifted by what fits best.
: Off { f mean f most f lake }

@ off_by TopoMap m → Off {
    : ~ f lift 0.0
    : ~ i n 0
    : ~ i k 0
    ~ < k * . m w . m h { ? == % k 7 0 { = lift + lift - ( __truth m k ) # f ( vec_at [f32] . m height k ) = n + n 1 } {} = k + k 1 }
    = lift / lift # f n
    : ~ f sum 0.0
    : ~ f most 0.0
    = k 0
    ~ < k * . m w . m h {
        ? == % k 7 0 { : f d ( float_abs - ( __truth m k ) + lift # f ( vec_at [f32] . m height k ) ) = sum + sum d = most ( f_max most d ) } {}
        = k + k 1
    }
    : f lake # f ( vec_at [f32] . m water ( place m 440 340 ) )
    ^ @ Off { / sum # f n most - + lake lift LAKE }
}

@ __truth TopoMap m i k → f { : f fine # f . m fine ^ ( f_max LAKE ( true_land - / + 0.5 # f % k . m w fine 0.5 - / + 0.5 # f / k . m w fine 0.5 ) ) }

// The place of a dot of the picture.
@ place TopoMap m i x i y → i { ^ + * + / . m fine 2 * y . m fine . m w + / . m fine 2 * x . m fine }

// Do two ways have the very same point close to a place, one of them red if `red`, and else both of them not?
@ joined ( Vec MapWay ) net f x f y b red → b {
    : ~ i i0 0
    ~ < i0 ( vec_len [MapWay] net ) {
        ~ p . ( vec_at [MapWay] net i0 ) line {
            ? & < ( float_abs - . p x x ) 5.0 < ( float_abs - . p y y ) 5.0 {
                : ~ i j + i0 1
                ~ < j ( vec_len [MapWay] net ) {
                    : b a_red . ( vec_at [MapWay] net i0 ) main
                    : b b_red . ( vec_at [MapWay] net j ) main
                    ? ? red != a_red b_red & ! a_red ! b_red { ~ q . ( vec_at [MapWay] net j ) line { ? & == . p x . q x == . p y . q y { ^ T } {} } } {}
                    = j + j 1
                }
            } {}
        }
        = i0 + i0 1
    }
    ^ F
}

// Does a way go over a column near a place, from one of its points to the next?
@ goes_over ( Vec MapWay ) net f x f y → b {
    ~ a net {
        : ( Vec V2 ) line . a line
        : ~ i j 1
        ~ < j ( vec_len [V2] line ) {
            : V2 p ( vec_at [V2] line - j 1 )
            : V2 q ( vec_at [V2] line j )
            ? & & <= * - . p x x - . q x x 0.0 != . p x . q x < ( float_abs - y + . p y * - . q y . p y / - x . p x - . q x . p x ) 2.5 { ^ T } {}
            = j + j 1
        }
    }
    ^ F
}

// Does a way go by a place: two of its points that follow each other on either side of it, near the same column?
@ passes ( Vec MapWay ) net f x f y → b {
    ~ a net {
        : ( Vec V2 ) line . a line
        : ~ i j 1
        ~ < j ( vec_len [V2] line ) {
            : V2 p ( vec_at [V2] line - j 1 )
            : V2 q ( vec_at [V2] line j )
            ? & & < ( float_abs - . p x x ) 3.0 < ( float_abs - . q x x ) 3.0 <= * - . p y y - . q y y 0.0 { ^ T } {}
            = j + j 1
        }
    }
    ^ F
}

@ said f v → s { ^ ( nurl_str_int # i * 100.0 v ) }

@ main → i {
    : Image clean ( drawn CLEAN )
    : TopoMap a ( topo_read clean 0.0 5.0 )
    : Off oa ( off_by a )
    ( say == * . a metre # f . a fine 4.0 `a map tells by its crosses that a dot is four metres` )
    ( say & < . oa mean 1.3 < . oa most 7.0 `the land is as it was drawn, 1.3 m off in the middle` )
    ( say < ( float_abs . oa lake ) 4.0 `the lake lies as high as it should` )
    ( say < . a torn 0.03 `and all contours agree` )
    : i mid ( place a 440 340 )
    ( say & & == # i ( vec_at [u] . a ground mid ) GROUND_WATER == # i ( vec_at [u] . a ground ( place a 330 290 ) ) GROUND_MIRE == # i ( vec_at [u] . a ground ( place a 145 130 ) ) GROUND_BARE `water, mire and rock are where they are` )
    ( say == 0 ( vec_len [MapWay] . a ways ) `there are no roads where none are drawn` )
    : Image marred ( drawn MARRED )
    : TopoMap b2 ( topo_read marred 0.0 5.0 )
    : Off ob ( off_by b2 )
    ( say & < . ob mean 2.0 < . ob most 9.0 `with a road, a name and a hole over the contours it is hardly further off` )
    : ~ i longest 0
    : ( Vec MapWay ) ways . b2 ways
    ~ w ways { ? . w main { : i n ( vec_len [V2] . w line ) ? > n longest { = longest n } {} } {} }
    ( say > * 5 longest 400 `and the road is found, from side to side` )
    : TopoMap told ( topo_read clean 2.5 5.0 )
    ( say == * . told metre # f . told fine 2.5 `who knows the scale says it` )
    // what is written and drawn besides: the lake's height, a cliff, stones
    : TopoMap c ( topo_read ( drawn TOLD ) 0.0 5.0 )
    : f level - # f ( vec_at [f32] . c water ( place c 440 340 ) ) . c sea
    ( say < ( float_abs - level 101.0 ) 0.01 `the height printed in the lake is read, and the lake lies there` )
    : i row ( cliff_row 430 )
    : f above # f ( vec_at [f32] . c height ( place c 430 - row 1 ) )
    : f below # f ( vec_at [f32] . c height ( place c 430 + row 1 ) )
    ( say > - above below 6.0 `a cliff falls off to the side of its teeth, higher than anybody climbs` )
    ( say == # i ( vec_at [u] . c ground ( place c 430 row ) ) GROUND_CLIFF `and its face is bare rock` )
    : ~ i stones 0
    : ~ i heaps 0
    : ( Vec MapMark ) marks . c marks
    ~ q marks { ? & == . q kind MARK_STONE < ( float_abs - . q x 304.5 ) 2.0 { = stones + stones 1 } {} ? & == . q kind MARK_STONES < ( float_abs - . q x 332.0 ) 2.0 { = heaps + heaps 1 } {} }
    ( say & & == stones 1 == heaps 1 == 2 ( vec_len [MapMark] marks ) `one stone and one heap of stones are found, where they are` )
    // roads: what meets has a point in common, and nothing is made two of
    : TopoMap r2 ( topo_read ( drawn ROADS ) 0.0 5.0 )
    : ( Vec MapWay ) net . r2 ways
    : ~ i reds 0
    : ~ b apart F
    ~ a net {
        ? . a main { = reds + reds 1 } {}
        ~ q . a line { ? & & ! . a main > . q x 327.0 > . q y 100.0 { = apart T } {} }
    }
    ( say & >= reds 1 ! apart `a road is one road, its edges and letters are none` )
    ( say & ( joined net 318.0 410.0 T ) ( joined net 318.0 300.0 F ) `a track meets the road it crosses, and the one that leads to it` )
    ( say ( passes net 318.5 334.0 ) `and goes on under what is printed over it` )
    ( say ( goes_over net 310.0 30.5 ) `as does one that runs aslant under a kilometre's cross` )
    : TopoMap again ( topo_read marred 0.0 5.0 )
    : ~ b same T
    : ~ i k 0
    ~ < k * . b2 w . b2 h { ? != ( vec_at [f32] . again height k ) ( vec_at [f32] . b2 height k ) { = same F } {} = k + k 1 }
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
    ? > g_fail 0 { ( nurl_print `off by, in cm: ` ) ( nurl_print ( said . oa mean ) ) ( nurl_print ` ` ) ( nurl_print ( said . oa most ) ) ( nurl_print ` ` ) ( nurl_print ( said . oa lake ) ) ( nurl_print ` / ` ) ( nurl_print ( said . ob mean ) ) ( nurl_print ` ` ) ( nurl_print ( said . ob most ) ) ( nurl_print `, lake at ` ) ( nurl_print ( said level ) ) ( nurl_print ` cliff ` ) ( nurl_print ( said - above below ) ) ( nurl_print ` marks ` ) ( nurl_print ( nurl_str_int ( vec_len [MapMark] marks ) ) ) ( nurl_print `, torn ` ) ( nurl_print ( said . a torn ) ) ( nurl_print `, road ` ) ( nurl_println ( nurl_str_int longest ) ) } {}
    ? == g_fail 0 { ^ 0 } { ( nurl_println `topomap: FAILURES` ) ^ 1 }
}
