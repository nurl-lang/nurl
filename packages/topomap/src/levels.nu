// topomap/levels.nu — how high each contour of a map is.
//
// No contour says by itself how high it is, but all of them together do. Whoever walks over the sheet in a straight line
// meets them one after the other: two that follow each other are a step apart or on the same height, and a slope goes on
// as it went. Every fourth or fifth contour is drawn thick; beside waters it is printed how high they lie, and the next contour
// round them is the first above that; cliffs fall to the side of their teeth; mires lie low; and a ring with nothing in
// it is a hill far more often than a pit. Each of those is a cost for one piece of a contour or for two, and the levels
// are those that cost the least. So no piece has to be whole, and one that was misread stays the only one.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/vmath/src/vmath.nu`
$ `contours.nu`
$ `cliffs.nu`
$ `figures.nu`
$ `agree.nu`

// A water: how many places it has, and how high it lies, where that is printed, or -1.
: MapWater { i area f told }

// `level`: how many steps each piece of a contour is up, and after those each water: one lies between its level and the
// next; the lowest is 0, and that one is `lowest` steps above the sea, where `known`; one contour in `every` is drawn thick. `water`: the water that a place is in,
// or -1; `torn`: how much of what lies side by side, 0 … 1, is more than one step apart.
: MapLevels { ( Vec i ) level ( Vec i32 ) water ( Vec MapWater ) waters i lowest b known i every f torn }

@ __low i a i b → i { ^ ? < a b a b }

@ __high i a i b → i { ^ ? > a b a b }

@ __floor_of f x → i { : i k # i x ^ ? < x # f k - k 1 k }

// The waters of a sheet, each that is large enough to lie somewhere.
@ __waters_of MapInks o inout ( Vec i32 ) of → ( Vec MapWater ) {
    : i w . o w
    : i h . o h
    : i least * 30 * . o fine . o fine
    : ~ ( Vec MapWater ) all ( vec_new [MapWater] )
    : ~ i k 0
    ~ < k * w h { ( vec_push [i32] of # i32 ? == # i ( vec_at [u] . o ground k ) GROUND_WATER -2 -1 ) = k + k 1 }
    = k 0
    ~ < k * w h {
        ? == # i ( vec_at [i32] of k ) -2 {
            : i id ( vec_len [MapWater] all )
            : ~ ( Vec i ) places ( vec_new [i] )
            ( vec_push [i] places k )
            ( vec_put [i32] of k # i32 id )
            : ~ i q 0
            ~ < q ( vec_len [i] places ) {
                : i c ( vec_at [i] places q )
                : ~ i d 0
                ~ < d 8 {
                    : i x + % c w ( _dx d )
                    : i y + / c w ( _dy d )
                    ? ( _in w h x y ) { : i e + * y w x ? == # i ( vec_at [i32] of e ) -2 { ( vec_put [i32] of e # i32 id ) ( vec_push [i] places e ) } {} } {}
                    = d + d 2
                }
                = q + q 1
            }
            ? < ( vec_len [i] places ) least { ~ c places { ( vec_put [i32] of c # i32 -1 ) } } { ( vec_push [MapWater] all @ MapWater { ( vec_len [i] places ) -1.0 } ) }
        } {}
        = k + k 1
    }
    ^ all
}

// Which water a printed level stands in or beside: the one with the most of it close by, or -1.
@ __whose ( Vec i32 ) water i w i h i fine Figure g → i {
    : ~ ( HashMap i i ) which ( map_new [i i] )
    : ~ ( Vec i ) ids ( vec_new [i] )
    : ~ ( Vec i ) votes ( vec_new [i] )
    : i r # i * * 2.4 . g high # f fine
    : i cx # i * . g x # f fine
    : i cy # i * . g y # f fine
    : ~ i y - cy r
    ~ <= y + cy r {
        : ~ i x - cx r
        ~ <= x + cx r {
            : i id ? ( _in w h x y ) # i ( vec_at [i32] water + * y w x ) -1
            ? >= id 0 {
                ?? ( map_get [i i] which id \ i a → i { ^ ( hash_int a ) } \ i a i b2 → b { ^ == a b2 } ) {
                    T at → { ( vec_put [i] votes at + 1 ( vec_at [i] votes at ) ) }
                    F → { : ?i _o ( map_set [i i] which id ( vec_len [i] ids ) \ i a → i { ^ ( hash_int a ) } \ i a i b2 → b { ^ == a b2 } ) ( vec_push [i] ids id ) ( vec_push [i] votes 1 ) }
                }
            } {}
            = x + x 1
        }
        = y + y 1
    }
    : ~ i best -1
    : ~ i most * 12 * fine fine
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) { ? > ( vec_at [i] votes k ) most { = most ( vec_at [i] votes k ) = best ( vec_at [i] ids k ) } {} = k + k 1 }
    ^ best
}

// What was seen of two, `a` and `b`, by all who came from the one to the other: `near`: how often, each the more the
// nearer they are; `brook`: how much of that over a brook; `up`: how much speaks for `b` being the higher, by what is wet;
// `cliff`: how much for it lying below a cliff that the other stands on; `over`: how often they were the two sides of a
// third; `hollow`: how often `b` was met twice from `a` with nothing in between.
: _Seen { i a i b f near f brook f up f cliff f over f hollow }

: _Sight { ( HashMap i i ) which ( Vec _Seen ) all i many }

@ __seen_of inout _Sight s i a i b → i {
    : i key + * a . s many b
    ^ ?? ( map_get [i i] . s which key \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) {
        T at → at
        F → {
            : i at ( vec_len [_Seen] . s all )
            : ?i _o ( map_set [i i] . s which key at \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
            ( vec_push [_Seen] . s all @ _Seen { a b 0.0 0.0 0.0 0.0 0.0 0.0 } )
            at
        }
    }
}

// One came from `p` to `q`, which are not the same.
@ __see inout _Sight s i p i q f near f brook f up f cliff f over → v {
    : f turned ? < p q 1.0 -1.0
    : i at ( __seen_of s ( __low p q ) ( __high p q ) )
    : _Seen e ( vec_at [_Seen] . s all at )
    ( vec_put [_Seen] . s all at @ _Seen { . e a . e b + . e near near + . e brook brook + . e up * turned up + . e cliff * turned cliff + . e over over . e hollow } )
}

// What lies between two lines that follow each other: how many places, how many of them wet or under other ink, whether
// over a brook, and how much one came down cliffs (or up, below 0).
: _Gap { i long i wet i under b brook f cliff }

@ __no_gap → _Gap { ^ @ _Gap { 0 0 0 F 0.0 } }

// How much it counts that two lines follow each other over a gap: less the wider it is, and where other ink may hide one.
@ __counts _Gap g i fine → f {
    : f dots / # f . g long # f fine
    ^ * / / 1.0 + 1.0 * * 0.006 dots dots # f fine ? > . g under * 2 fine 0.35 1.0
}

@ __wet_share _Gap g → f { ^ / # f . g wet # f ( __high 1 . g long ) }

// All that is seen along the rows, the columns and both ways aslant.
@ __looked MapInks o MapContours c ( Vec i32 ) water Cliffs cliffs i many → _Sight {
    : i w . c w
    : i h . c h
    : i fine . o fine
    : i lines ( vec_len [MapLine] . c lines )
    : ~ _Sight s @ _Sight { ( map_new [i i] ) ( vec_new [_Seen] ) many }
    : ~ i way 0
    ~ < way 4 {
        : i dx ?? way { 0 → 1 1 → 0 2 → 1 _ → -1 }
        : i dy ?? way { 0 → 0 _ → 1 }
        // (every line of places that way begins on one of two sides)
        : ~ i t 0
        ~ < t + w h {
            : ~ i x ? < t w t ? == way 2 0 - w 1
            : ~ i y ? < t w 0 - t w
            ? == way 0 { = x 0 = y t } {}
            ? & == way 0 >= t h { = x w } {}
            ? & == way 1 >= t w { = y h } {}
            : ~ i a -1
            : ~ i last -1
            : ~ _Gap before ( __no_gap )
            : ~ _Gap gap ( __no_gap )
            ~ ( _in w h x y ) {
                : i k + * y w x
                : i l # i ( vec_at [i32] . c of k )
                : i in # i ( vec_at [i32] water k )
                : i r ? >= in 0 + lines in l
                ? < r 0 {
                    = . gap long + . gap long 1
                    : i g # i ( vec_at [u] . o ground k )
                    ? | == g GROUND_MIRE == g GROUND_OPEN_MIRE { = . gap wet + . gap wet 1 } {}
                    : i ink # i ( vec_at [u] . o ink k )
                    ? > # f ( vec_at [f32] . o much k ) 0.5 {
                        ? == ink INK_BLUE { = . gap brook T } { ? & != ink INK_NONE != ink INK_HATCH { = . gap under + . gap under 1 } {} }
                    } {}
                    ? == l -3 {
                        : f down + * # f dx # f ( vec_at [f32] . cliffs dx k ) * # f dy # f ( vec_at [f32] . cliffs dy k )
                        = . gap cliff + . gap cliff * ? & != dx 0 != dy 0 0.7071 1.0 down
                    } {}
                } {
                    ? & == r last == . gap long 0 {} {
                        ? & >= last 0 > . gap long 0 {
                            : b inside & & < r lines < last lines & == . ( vec_at [MapLine] . c lines r ) whole . ( vec_at [MapLine] . c lines last ) whole | == r last . ( vec_at [MapLine] . c lines r ) ring
                            ? | == r last inside {
                                // the same contour again, with nothing in between: the inside of a ring, or of a bend
                                ? & & >= a 0 != a r < r lines { : i at ( __seen_of s a r ) : _Seen e ( vec_at [_Seen] . s all at ) = . e hollow + . e hollow 1.0 ( vec_put [_Seen] . s all at e ) } {}
                                = a -1
                            } {
                                : f much ( __counts gap fine )
                                : b falls > ( float_abs . gap cliff ) 0.4
                                // what is wet lies lower than what goes on beyond its rim
                                : b dry_now < ( __wet_share gap ) 0.2
                                : b wet_then & >= a 0 > ( __wet_share before ) 0.5
                                ( __see s last r ? falls 0.0 much ? . gap brook much 0.0 ? & & wet_then dry_now ! falls much 0.0 ? falls * much ? > . gap cliff 0.0 1.0 -1.0 0.0 0.0 )
                                ? & & >= a 0 != a last ! falls {
                                    ? & > ( __wet_share gap ) 0.5 < ( __wet_share before ) 0.2 { ( __see s last a 0.0 0.0 ( __counts before fine ) 0.0 0.0 ) } {}
                                    // (nor is it a slope that goes on where a brook runs or a cliff breaks it off)
                                    ? & & & != a r < a lines & < last lines < r lines & < ( float_abs . before cliff ) 0.4 & ! . before brook ! . gap brook { ( __see s a r 0.0 0.0 0.0 0.0 ( f_min much ( __counts before fine ) ) ) } {}
                                } {}
                                = a last
                            }
                            = before gap
                        } { ? != r last { = a -1 = before ( __no_gap ) } {} }
                        = last r
                    }
                    = gap ( __no_gap )
                }
                = x + x dx
                = y + y dy
            }
            = t + t 1
        }
        = way + way 1
    }
    ^ s
}

// How wide a thin contour is drawn: as half of all that is drawn of them, for four of five are.
@ __thin_wide ( Vec MapLine ) lines → f {
    : ~ ( Vec i ) many ( vec_zeroed [i] 200 )
    : ~ i all 0
    ~ l lines { : i w ( __low 199 # i * 20.0 . l wide ) ( vec_put [i] many w + . l long ( vec_at [i] many w ) ) = all + all . l long }
    : ~ i w 0
    : ~ i sum 0
    ~ & < w 199 < * 5 sum * 2 all { = sum + sum ( vec_at [i] many w ) = w + w 1 }
    ^ ( f_max 0.5 / # f w 20.0 )
}

// What it costs that the second of two lies `d` steps above the first, for all that was seen of them.
@ __cost_of _Seen e i d i lines i steps b ring → f {
    : i up ? < d 0 - 0 d d
    : ~ f sum 0.0
    ? & < . e a lines < . e b lines {
        : f much ( f_min 4.0 * 0.07 . e near )
        : f wet ( f_clamp / . e brook ( f_max 0.01 . e near ) 0.0 1.0 )
        // side by side: a step apart, or as high as each other on both sides of a crest or a brook
        = sum + sum * much ?? up { 0 → * 0.35 - 1.0 wet 1 → * 0.25 wet _ → ? <= up steps 0.25 ?? - up steps { 1 → 0.4 2 → 0.9 _ → 1.8 } }
        // the two sides of a third: two steps apart
        : f over ( f_min 9.0 * 0.09 . e over )
        = sum + sum * over ?? up { 0 → 1.0 1 → 0.35 2 → 0.0 3 → 0.05 4 → 0.15 _ → 0.35 }
        // what lies round something wet is higher than that
        : f higher * ? > . e up 0.0 1.0 -1.0 # f d
        = sum + sum * ( f_min 2.5 * 0.05 ( float_abs . e up ) ) ? > higher 0.0 0.0 ? == d 0 0.5 1.0
        // a ring with nothing in it, seen from outside: not lower than what lies round it, though maybe as high, across a dip
        ? & ring > . e hollow 0.0 { = sum + sum * ( f_min 2.5 * 0.5 . e hollow ) ? > d 0 0.0 ? == d 0 0.05 1.0 } {}
    } {
        ? & >= . e a lines >= . e b lines {
            = sum + sum * ( f_min 3.0 * 0.05 . e near ) ?? up { 0 → 0.0 1 → 0.5 2 → 1.2 _ → 2.0 }
        } {
            // a contour and a water: the first above it, or where a brook leaves it, the one below
            : i above ? >= . e b lines - 0 d d
            = sum + sum * ( f_min 6.0 * 0.08 . e near ) ?? above { 1 → 0.0 0 → 0.5 2 → 0.9 3 → 1.5 -1 → 1.6 _ → 2.2 }
        }
    }
    // down a cliff there is one step or more
    ? != . e cliff 0.0 {
        : i down ? > . e cliff 0.0 - 0 d d
        = sum + sum * ( f_min 7.0 * 0.15 ( float_abs . e cliff ) ) ? >= down 1 0.0 ? == down 0 0.6 1.0
    } {}
    ^ sum
}

// The figures, each with the hundreds that bring it nearest to the middle one of all: those are read the worst, being a thin
// one mostly.
@ __hundreds_right ( Vec Figure ) figures → ( Vec Figure ) {
    : ~ ( Vec Figure ) all ( mem_dup figures )
    : ~ ( Vec f ) values ( vec_new [f] )
    ~ g figures { ( vec_push [f] values . g value ) }
    ? == ( vec_len [f] values ) 0 { ^ all } {}
    ( sort_by [f] values \ f p f q → i { ^ ? < p q -1 ? > p q 1 0 } )
    : f middle ( vec_at [f] values / ( vec_len [f] values ) 2 )
    : ~ i k 0
    ~ < k ( vec_len [Figure] all ) {
        : Figure g ( vec_at [Figure] all k )
        : f off - . g value middle
        ? > ( float_abs off ) 60.0 { ( vec_put [Figure] all k @ Figure { . g x . g y . g high - . g value * 100.0 ( float_round / off 100.0 ) } ) } {}
        = k + k 1
    }
    ^ all
}

// What each level costs each contour besides, when one in `every` is drawn thick.
@ __thick_ones ( Vec f32 ) own0 ( Vec MapLine ) lines f thin i base i every → ( Vec f32 ) {
    : ~ ( Vec f32 ) own ( mem_dup own0 )
    : ~ i k 0
    ~ < k ( vec_len [MapLine] lines ) {
        : MapLine l ( vec_at [MapLine] lines k )
        : f wide / . l wide thin
        : f thick ( f_smoothstep 1.2 1.42 wide )
        : f clear ( f_smoothstep 2.4 1.9 wide )
        : f much * * 0.06 ( f_min 80.0 # f . l long ) clear
        : ~ i q 0
        ~ < q LEVELS_MANY {
            : i at + * k LEVELS_MANY q
            ( vec_put [f32] own at # f32 + * much ? == % + base q every 0 - 1.0 thick thick # f ( vec_at [f32] own at ) )
            = q + q 1
        }
        = k + k 1
    }
    ^ own
}

// The levels of a sheet's contours and waters. `step`: how many metres contours are apart.
@ levels_of MapInks o MapContours c Cliffs cliffs ( Vec Figure ) figures f step → MapLevels {
    : i w . c w
    : i h . c h
    : ~ ( Vec i32 ) water ( vec_with_cap [i32] * w h )
    : ~ ( Vec MapWater ) waters ( __waters_of o water )
    : i lines ( vec_len [MapLine] . c lines )
    : i n + lines ( vec_len [MapWater] waters )
    : ~ _Sight sight ( __looked o c water cliffs n )
    : ( Vec _Seen ) seen ( mem_dup . sight all )
    : f thin ( __thin_wide . c lines )
    : ~ Pairs pairs ( pairs_new )
    ~ e seen {
        // (where contours run so close that they are one, it is as many as its ink is wide)
        : f wide ? & < . e a lines < . e b lines / ( f_max . ( vec_at [MapLine] . c lines . e a ) wide . ( vec_at [MapLine] . c lines . e b ) wide ) thin 1.0
        : i steps ? < wide 2.3 1 ( __low 4 # i ( float_round / wide 1.35 ) )
        : b ring & < . e b lines & < . e a lines . ( vec_at [MapLine] . c lines . e b ) ring
        : i at ( pairs_add pairs . e a . e b )
        : ~ i d - 0 APART
        ~ <= d APART { ( pairs_cost pairs at d ( __cost_of e d lines steps ring ) ) = d + d 1 }
        : f beyond ( f_max ( __cost_of e 7 lines steps ring ) ( __cost_of e -7 lines steps ring ) )
        ( vec_put [f32] . pairs far at # f32 beyond )
    }
    // the two sides of a gap are one contour, the surer the less the way over it costs; but not two that run beside each
    // other for long, which are two of a slope
    ~ j . c joins {
        ? != . j a . j b {
            : _Seen e ( vec_at [_Seen] . sight all ( __seen_of sight ( __low . j a . j b ) ( __high . j a . j b ) ) )
            : f much / * 3.5 - 1.0 / . j cost 50.0 + 1.0 / . e near 15.0
            : i at ( pairs_add pairs . j a . j b )
            : ~ i d - 0 APART
            ~ <= d APART { ( pairs_cost pairs at d * much ?? ? < d 0 - 0 d d { 0 → 0.0 1 → 1.0 _ → 1.4 } ) = d + d 1 }
            ( vec_put [f32] . pairs far at # f32 * 1.4 much )
        } {}
    }
    // the levels that are printed
    : ( Vec Figure ) sure ( __hundreds_right figures )
    : ~ i low 1000000
    : ~ ( Vec i ) whose ( vec_new [i] )
    ~ g sure {
        : i r ( __whose water w h . o fine g )
        ( vec_push [i] whose r )
        ? >= r 0 { = low ( __low low ( __floor_of / . g value step ) ) } {}
    }
    : b known < low 1000000
    : i base ? known - low 24 0
    : ~ ( Vec f32 ) own ( vec_zeroed [f32] * n LEVELS_MANY )
    : ~ i k 0
    ~ < k ( vec_len [Figure] sure ) {
        : i r ( vec_at [i] whose k )
        ? >= r 0 {
            : i at ( __floor_of / . ( vec_at [Figure] sure k ) value step )
            : ~ i l 0
            ~ < l LEVELS_MANY {
                : i off - + base l at
                : i q + * + lines r LEVELS_MANY l
                // (one that was misread does not hold for ever)
                ( vec_put [f32] own q # f32 + ( f_min 60.0 * 6.0 # f ? < off 0 - 0 off off ) # f ( vec_at [f32] own q ) )
                = l + l 1
            }
        } {}
        = k + k 1
    }
    ? & ! known > lines 0 {
        // (something has to stand still: the longest line, on one of five levels in the middle)
        : ~ i most 0
        = k 1
        ~ < k lines { ? > . ( vec_at [MapLine] . c lines k ) long . ( vec_at [MapLine] . c lines most ) long { = most k } {} = k + k 1 }
        = k 0
        ~ < k LEVELS_MANY { ? | < k 28 > k 32 { ( vec_put [f32] own + * most LEVELS_MANY k # f32 50.0 ) } {} = k + k 1 }
    } {}
    // one in four or five is drawn thick, as the map has it: whichever agrees better with all the rest
    // (a sheet takes some forty turns; one that is mad gets fewer)
    : i turns ( __high 3 ( __low 40 / 800000 ( __high 1 ( vec_len [i32] . pairs a ) ) ) )
    : ( Vec f32 ) own4 ( __thick_ones own . c lines thin base 4 )
    : ( Vec f32 ) own5 ( __thick_ones own . c lines thin base 5 )
    : ~ Agreed found ( agreed n own4 pairs 0.5 0.7 turns )
    : ~ Agreed fives ( agreed n own5 pairs 0.5 0.7 turns )
    : i every ? <= . found cost . fives cost 4 5
    ? == every 5 { = found @ Agreed { ( mem_dup . fives level ) . fives cost } } {}
    // (these shares came out best on all sheets that were tried, and which of them does on one is not to be told beforehand)
    : ~ i turn 0
    ~ < turn 4 {
        : Agreed more ( agreed n ? == every 4 own4 own5 pairs ?? turn { 0 → 0.45 1 → 0.55 2 → 0.5 _ → 0.45 } ? < turn 2 0.7 0.8 turns )
        ? < . more cost . found cost { = found more } {}
        = turn + turn 1
    }
    = found ( agreed_in_whole n ? == every 4 own4 own5 pairs found every )
    : ~ ( Vec i ) level ( mem_dup . found level )
    : ~ i least 1000000
    ~ l level { ? < l least { = least l } {} }
    = k 0
    ~ < k n { ( vec_put [i] level k - ( vec_at [i] level k ) least ) = k + k 1 }
    // what is printed beside a water holds if that is where it came to lie
    = k 0
    ~ < k ( vec_len [Figure] sure ) {
        : i r ( vec_at [i] whose k )
        ? >= r 0 {
            : f value . ( vec_at [Figure] sure k ) value
            ? == ( __floor_of / value step ) + + base least ( vec_at [i] level + lines r ) { ( vec_put [MapWater] waters r @ MapWater { . ( vec_at [MapWater] waters r ) area value } ) } {}
        } {}
        = k + k 1
    }
    : ~ f all 0.0
    : ~ f bad 0.0
    ~ e seen { = all + all . e near : i d - ( vec_at [i] level . e a ) ( vec_at [i] level . e b ) ? <= * d d 1 {} { = bad + bad . e near } }
    ^ @ MapLevels { level water waters + base least known every / bad ( f_max 1.0 all ) }
}
