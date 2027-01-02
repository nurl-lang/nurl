// topomap/levels.nu — how high the land between the contours is.
//
// Contours part the sheet into regions, and who steps over one is a step higher or lower; which of the two the map does not
// say. But waters, mires and brooks lie low, and a ring with nothing wet in it is a hill far more often than a pit. What
// that costs is counted for each region, and of all ways to put up and down over the whole sheet the cheapest is taken:
// the regions hang together as a tree, where that is found at once and exactly.

$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `contours.nu`
$ `basins.nu`
$ `cliffs.nu`

: MapRegion { i area i water i mire i brook b rim }

// `of`: which region each place is in, -1 on a contour; `level`: how many steps each is up, the lowest 0; `torn`: how
// much of the contours, 0 … 1, has sides that are not one step apart.
: MapLevels { ( Vec i32 ) of ( Vec MapRegion ) regions ( Vec i ) level f torn }

// `ink`: how wide the contours' ink is along it, added up over its places.
: _Border { i a i b i long i brook f ink }

@ __regions inout ( Vec i32 ) of MapInks o MapContours c → ( Vec MapRegion ) {
    : i w . o w
    : i h . o h
    : i n ( basins_of c of )
    : ~ ( Vec MapRegion ) all ( vec_with_cap [MapRegion] n )
    ~ < ( vec_len [MapRegion] all ) n { ( vec_push [MapRegion] all @ MapRegion { 0 0 0 0 F } ) }
    : ~ i k 0
    ~ < k * w h {
        : i id # i ( vec_at [i32] of k )
        ? >= id 0 {
            : ~ MapRegion r ( vec_at [MapRegion] all id )
            : i x % k w
            : i y / k w
            = . r area + . r area 1
            : i g # i ( vec_at [u] . o ground k )
            ? == g GROUND_WATER { = . r water + . r water 1 } {}
            ? | == g GROUND_MIRE == g GROUND_OPEN_MIRE { = . r mire + . r mire 1 } {}
            ? & == # i ( vec_at [u] . o ink k ) INK_BLUE > # f ( vec_at [f32] . o much k ) 0.6 { = . r brook + . r brook 1 } {}
            ? | | == x 1 == y 1 | == x - w 2 == y - h 2 { = . r rim T } {}
            ( vec_put [MapRegion] all id r )
        } {}
        = k + k 1
    }
    ^ all
}

// The regions beside each place of a contour, two by two, and how long each two lie side by side.
@ __borders ( Vec i32 ) of MapInks o MapContours c i many → ( Vec _Border ) {
    : i w . c w
    : ~ ( HashMap i i ) which ( map_new [i i] )
    : ~ ( Vec _Border ) all ( vec_new [_Border] )
    : ~ i k w
    ~ < k * w - . c h 1 {
        ? & > # i ( vec_at [u] . c on k ) 0 & > % k w 0 < % k w - w 1 {
            : ~ ( Vec i ) near ( vec_new [i] )
            : ~ i d 0
            ~ < d 8 { : i r # i ( vec_at [i32] of + + k * w ( _dy d ) ( _dx d ) ) ? & >= r 0 ! ( __has_it near r ) { ( vec_push [i] near r ) } {} = d + d 1 }
            : i brook ? ( __by_brook o k ) 1 0
            : f ink ( __ink_wide o c k )
            : ~ i p 0
            ~ < p ( vec_len [i] near ) {
                : ~ i q + p 1
                ~ < q ( vec_len [i] near ) {
                    : i a ( __low ( vec_at [i] near p ) ( vec_at [i] near q ) )
                    : i b2 ( __high ( vec_at [i] near p ) ( vec_at [i] near q ) )
                    : i key + * a many b2
                    ?? ( map_get [i i] which key \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) {
                        T at → { : _Border e ( vec_at [_Border] all at ) ( vec_put [_Border] all at @ _Border { a b2 + . e long 1 + . e brook brook + . e ink ink } ) }
                        F → { : ?i _o ( map_set [i i] which key ( vec_len [_Border] all ) \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) ( vec_push [_Border] all @ _Border { a b2 1 brook ink } ) }
                    }
                    = q + q 1
                }
                = p + p 1
            }
        } {}
        = k + k 1
    }
    ^ all
}

// How wide the ink of one line is round a place: where contours run so close that they are one line, it is as wide as all
// of them.
@ __ink_wide MapInks o MapContours c i k → f {
    : i x % k . o w
    : i y / k . o w
    : ~ f ink 0.0
    : ~ i line 0
    : ~ i j -3
    ~ <= j 3 {
        : ~ i i0 -3
        ~ <= i0 3 {
            ? ( _in . o w . o h + x i0 + y j ) {
                : i q + * + y j . o w + x i0
                ? == # i ( vec_at [u] . o ink q ) INK_CONTOUR { = ink + ink # f ( vec_at [f32] . o much q ) } {}
                ? > # i ( vec_at [u] . c on q ) 0 { = line + line 1 } {}
            } {}
            = i0 + i0 1
        }
        = j + j 1
    }
    ^ / ink # f ( __high 1 line )
}

// How many contours a border is: a thin one is hardly two places wide, one drawn thick about three.
@ __steps _Border e → i { : f wide / . e ink # f ( __high 1 . e long ) ^ ? < wide 3.3 1 ? < wide 5.0 2 3 }

// Does a brook cross the contour there?
@ __by_brook MapInks o i k → b {
    : i x % k . o w
    : i y / k . o w
    : ~ i d 0
    ~ < d 8 {
        : i a + x ( _dx d )
        : i b2 + y ( _dy d )
        ? ( _in . o w . o h a b2 ) { : i q + * b2 . o w a ? & & == # i ( vec_at [u] . o ink q ) INK_BLUE > # f ( vec_at [f32] . o much q ) 0.7 != # i ( vec_at [u] . o ground q ) GROUND_WATER { ^ T } {} } {}
        = d + d 1
    }
    ^ F
}

@ __has_it ( Vec i ) v i x → b { ~ y v { ? == y x { ^ T } {} } ^ F }

@ __low i a i b → i { ^ ? < a b a b }

@ __high i a i b → i { ^ ? > a b a b }

@ __root inout ( Vec i ) up i k → i {
    : ~ i r k
    ~ != r ( vec_at [i] up r ) { ( vec_put [i] up r ( vec_at [i] up ( vec_at [i] up r ) ) ) = r ( vec_at [i] up r ) }
    ^ r
}

// How wet a region is, 0 … 1.
@ __wet MapRegion r → f { ^ ( f_clamp / # f + + . r mire * 3 . r water * 5 . r brook # f ( __high 1 . r area ) 0.0 1.0 ) }

// What it costs that a region has higher ones beside it, or lower ones, or both.
@ __lies MapRegion r b higher b lower → f {
    : f wet ( __wet r )
    ? & lower ! higher {
        // the top of something: no place for water
        ^ + + * 2.5 wet ? > . r water 30 + 3.0 ( f_min 6.0 / # f . r water 200.0 ) 0.0 ? > . r brook 8 1.5 0.0
    } {}
    ? & higher ! lower {
        // the bottom of something: where it is dry, the water would have to go somewhere
        ? | | > . r water 12 > . r brook 3 > wet 0.15 { ^ 0.15 } {}
        ^ ? . r rim 0.8 ? < . r area 60 2.0 3.2
    } {}
    ^ ? > . r water 30 0.3 0.0
}

// What it costs that the second lies higher than the first: water does, mostly, not; a lake has land above it all round,
// but where a brook leaves it.
@ __rises MapRegion under MapRegion over b brook b inside f sure → f {
    : f lake ? & > . over water 40 > . over water * 2 . under water ? brook 0.15 1.6 0.0
    ^ * sure + + lake * 1.4 ( f_max 0.0 - ( __wet over ) ( __wet under ) ) ? inside 0.0 0.35
}

: _Link { i to f sure b brook }

// ── slopes ──

// Region `b` lies between `a` and `c`, and how much so: who goes over it from the one comes to the other, and sooner
// the more it counts. On a slope one goes on up or on down; a crest or a ditch between two contours is rare.
: _Between { i a i c f much }

// For each region what it lies between, looked for along rows, columns and both ways aslant.
@ __slopes ( Vec i32 ) of i w i h i many → ( Vec ( Vec _Between ) ) {
    : ~ ( Vec ( Vec _Between ) ) all ( vec_with_cap [( Vec _Between )] many )
    ~ < ( vec_len [( Vec _Between )] all ) many { ( vec_push [( Vec _Between )] all ( vec_new [_Between] ) ) }
    : ~ ( HashMap i i ) which ( map_new [i i] )
    : ~ i way 0
    ~ < way 4 {
        : i dx ?? way { 0 → 1 1 → 0 2 → 1 _ → -1 }
        : i dy ?? way { 0 → 0 _ → 1 }
        // (every line of places that way begins on one of two sides)
        : ~ i s 0
        ~ < s + w h {
            : ~ i x ? < s w s ? == way 2 0 - w 1
            : ~ i y ? < s w 0 - s w
            ? == way 0 { = x 0 = y s } {}
            ? & == way 0 >= s h { = x w } {}
            ? & == way 1 >= s w { = y h } {}
            : ~ i a -1
            : ~ i b2 -1
            : ~ i long 0
            : ~ i gap 0
            ~ ( _in w h x y ) {
                : i r # i ( vec_at [i32] of + * y w x )
                ? < r 0 { = gap + gap 1 } {
                    ? == r b2 { = long + long 1 } {
                        // (where two contours touch, or a hole lets one through, nothing is told)
                        ? & & & & >= a 0 >= b2 0 != a r < long 70 & > gap 0 < gap 6 {
                            : f near / 1.0 + 1.0 * * 0.006 # f long # f long
                            : i lo ( __low a r )
                            : i hi ( __high a r )
                            : i key + * + * b2 many lo many hi
                            : ( Vec _Between ) mine ( vec_at [( Vec _Between )] all b2 )
                            ?? ( map_get [i i] which key \ i x0 → i { ^ ( hash_int x0 ) } \ i x0 i y0 → b { ^ == x0 y0 } ) {
                                T at → { : _Between e ( vec_at [_Between] mine at ) ( vec_put [_Between] mine at @ _Between { lo hi + . e much near } ) }
                                F → { : ?i _o ( map_set [i i] which key ( vec_len [_Between] mine ) \ i x0 → i { ^ ( hash_int x0 ) } \ i x0 i y0 → b { ^ == x0 y0 } ) ( vec_push [_Between] mine @ _Between { lo hi near } ) }
                            }
                        } {}
                        = a ? & > gap 0 < gap 6 b2 -1
                        = b2 r
                        = long 1
                    }
                    = gap 0
                }
                = x + x dx
                = y + y dy
            }
            = s + s 1
        }
        = way + way 1
    }
    ^ all
}

// What it costs to turn back on a slope.
@ __turned f much → f { ^ ( f_min 5.0 * 0.05 much ) }

@ __between ( Vec ( Vec _Between ) ) slopes i r i a i c → f {
    : ( Vec _Between ) mine ( vec_at [( Vec _Between )] slopes r )
    ~ e mine { ? & == . e a ( __low a c ) == . e c ( __high a c ) { ^ . e much } {} }
    ^ 0.0
}

// The levels of the regions that the contours make.
@ levels_of MapInks o MapContours c → MapLevels {
    : ~ ( Vec i32 ) of ( vec_with_cap [i32] * . o w . o h )
    ~ < ( vec_len [i32] of ) * . o w . o h { ( vec_push [i32] of # i32 -1 ) }
    : ( Vec MapRegion ) regions ( __regions of o c )
    : i n ( vec_len [MapRegion] regions )
    : ~ ( Vec _Border ) borders ( __borders of o c n )
    ( sort_by [_Border] borders \ _Border p _Border q → i { ^ - . q long . p long } )
    // the tree: the longest borders that close no ring
    : ~ ( Vec i ) up ( vec_with_cap [i] n )
    : ~ ( Vec ( Vec _Link ) ) links ( vec_with_cap [( Vec _Link )] n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] up k ) ( vec_push [( Vec _Link )] links ( vec_new [_Link] ) ) = k + k 1 }
    ~ e borders {
        : i a ( __root up . e a )
        : i b2 ( __root up . e b )
        ? != a b2 {
            ( vec_put [i] up a b2 )
            : f sure ( f_clamp / # f . e long 8.0 0.25 1.0 )
            ( vec_push [_Link] ( vec_at [( Vec _Link )] links . e a ) @ _Link { . e b sure > . e brook 1 } )
            ( vec_push [_Link] ( vec_at [( Vec _Link )] links . e b ) @ _Link { . e a sure > . e brook 1 } )
        } {}
    }
    : ( Vec ( Vec _Between ) ) slopes ( __slopes of . o w . o h n )
    : ~ ( Vec i ) level ( vec_zeroed [i] n )
    : ~ ( Vec i ) parent ( vec_with_cap [i] n )
    ~ < ( vec_len [i] parent ) n { ( vec_push [i] parent -2 ) }
    : ~ ( Vec f ) sure_up ( vec_zeroed [f] n )
    // `cost`: of all that hangs on a region, by how what it hangs on lies: 0 higher, 1 lower, 2 there is none
    : ~ ( Vec f ) cost ( vec_zeroed [f] * 3 n )
    : ~ ( Vec u ) inner ( vec_zeroed [u] n )
    : ~ i start 0
    ~ < start n {
        ? == ( vec_at [i] parent start ) -2 {
            : ~ ( Vec i ) order ( vec_new [i] )
            ( vec_push [i] order start )
            ( vec_put [i] parent start -1 )
            = k 0
            ~ < k ( vec_len [i] order ) {
                : i r ( vec_at [i] order k )
                : ( Vec _Link ) mine ( vec_at [( Vec _Link )] links r )
                ~ l mine { ? == ( vec_at [i] parent . l to ) -2 { ( vec_put [i] parent . l to r ) ( vec_put [f] sure_up . l to . l sure ) ( vec_push [i] order . l to ) } {} }
                = k + k 1
            }
            // from the leaves inwards: does a region with all that hangs on it lie free of the rim?
            = k - ( vec_len [i] order ) 1
            ~ >= k 0 {
                : i r ( vec_at [i] order k )
                : ~ b free ! . ( vec_at [MapRegion] regions r ) rim
                : ( Vec _Link ) mine ( vec_at [( Vec _Link )] links r )
                ~ l mine { ? & != . l to ( vec_at [i] parent r ) == # i ( vec_at [u] inner . l to ) 0 { = free F } {} }
                ( vec_put [u] inner r # u ? free 1 0 )
                : ~ i how 0
                ~ < how 3 { ( vec_put [f] cost + * 3 r how ( __settled slopes links regions parent sure_up inner cost r how level F ) ) = how + how 1 }
                = k - k 1
            }
            // and outwards: each child up or down, as was cheapest
            = k 0
            ~ < k ( vec_len [i] order ) {
                : i r ( vec_at [i] order k )
                : i p ( vec_at [i] parent r )
                : i how ? < p 0 2 ? > ( vec_at [i] level p ) ( vec_at [i] level r ) 0 1
                : f _c ( __settled slopes links regions parent sure_up inner cost r how level T )
                = k + k 1
            }
        } {}
        = start + start 1
    }
    ( __mended slopes regions borders parent ( __falls of o n ) * . o w . o h level )
    : ~ i least 1000000
    ~ l level { ? < l least { = least l } {} }
    = k 0
    ~ < k n { ( vec_put [i] level k - ( vec_at [i] level k ) least ) = k + k 1 }
    : ~ i long 0
    : ~ i bad 0
    ~ e borders { = long + long . e long : i d - ( vec_at [i] level . e a ) ( vec_at [i] level . e b ) ? & != d 0 <= * d d * ( __steps e ) ( __steps e ) {} { = bad + bad . e long } }
    ^ @ MapLevels { of regions level / # f bad # f ( __high 1 long ) }
}

// The least that a region and all that hangs on it can cost, if what it hangs on lies as `how` says; with `put`, its
// children are given their levels that way.
@ __settled ( Vec ( Vec _Between ) ) slopes ( Vec ( Vec _Link ) ) links ( Vec MapRegion ) regions ( Vec i ) parent ( Vec f ) sure_up ( Vec u ) inner ( Vec f ) cost i r i how inout ( Vec i ) level b put → f {
    : MapRegion me ( vec_at [MapRegion] regions r )
    // (by whether there is something higher beside it, 1, and something lower, 2)
    : ~ ( Vec f ) best ( vec_zeroed [f] 4 )
    : ~ i s 0
    ~ < s 4 { ( vec_put [f] best s ? == s ?? how { 0 → 1 1 → 2 _ → 0 } 0.0 1.0e12 ) = s + s 1 }
    : ~ ( Vec i ) told ( vec_new [i] )
    : ~ ( Vec i ) kids ( vec_new [i] )
    : ( Vec _Link ) mine ( vec_at [( Vec _Link )] links r )
    ~ l mine {
        ? != . l to ( vec_at [i] parent r ) {
            : i c . l to
            : MapRegion it ( vec_at [MapRegion] regions c )
            : b free == # i ( vec_at [u] inner c ) 1
            : f over + ( vec_at [f] cost + * 3 c 1 ) ( __rises me it . l brook T ( vec_at [f] sure_up c ) )
            : f below + ( vec_at [f] cost * 3 c ) ( __rises it me . l brook ! free ( vec_at [f] sure_up c ) )
            // (going on over this one from what it hangs on, one goes on the same way)
            : f turned ? == how 2 0.0 ( __turned ( __between slopes r ( vec_at [i] parent r ) c ) )
            : ( Vec f ) was ( mem_dup best )
            = s 0
            ~ < s 4 { ( vec_put [f] best s 1.0e12 ) ( vec_push [i] told -1 ) = s + s 1 }
            : i row * 4 ( vec_len [i] kids )
            = s 0
            ~ < s 4 {
                : f a + + ( vec_at [f] was s ) over ? == how 0 turned 0.0
                : f b2 + + ( vec_at [f] was s ) below ? == how 1 turned 0.0
                ? < a ( vec_at [f] best | s 1 ) { ( vec_put [f] best | s 1 a ) ( vec_put [i] told + row | s 1 + * 2 s 1 ) } {}
                ? < b2 ( vec_at [f] best | s 2 ) { ( vec_put [f] best | s 2 b2 ) ( vec_put [i] told + row | s 2 * 2 s ) } {}
                = s + s 1
            }
            ( vec_push [i] kids c )
        } {}
    }
    : ~ f least 1.0e13
    : ~ i end 0
    = s 0
    ~ < s 4 { : f c + ( vec_at [f] best s ) ( __lies me != 0 & s 1 != 0 & s 2 ) ? < c least { = least c = end s } {} = s + s 1 }
    ? put {
        : ~ i k - ( vec_len [i] kids ) 1
        ~ >= k 0 {
            : i t ( vec_at [i] told + * 4 k end )
            ( vec_put [i] level ( vec_at [i] kids k ) + ( vec_at [i] level r ) ? == & t 1 1 1 -1 )
            = end / t 2
            = k - k 1
        }
    } {}
    ^ least
}

// ── against all that the map tells ──

// That region `a` is higher than `b`, and by how many teeth of cliffs it is told.
: _Falls { i a i b i teeth }

@ __falls ( Vec i32 ) of MapInks o i many → ( Vec _Falls ) {
    : i w . o w
    : i h . o h
    : ( Vec Tooth ) teeth ( cliff_teeth o )
    : ~ ( HashMap i i ) which ( map_new [i i] )
    : ~ ( Vec _Falls ) all ( vec_new [_Falls] )
    ~ t teeth {
        // the region behind the line, and the one in front of the tooth, each a little way off
        : ~ i step 0
        ~ < step 3 {
            : f far + 5.0 * 3.5 # f step
            : i hi ( __region_at of w h - . t x * . t dx far - . t y * . t dy far )
            : i lo ( __region_at of w h + . t x * . t dx + 3.0 far + . t y * . t dy + 3.0 far )
            ? & & >= hi 0 >= lo 0 != hi lo {
                : i key + * hi many lo
                ?? ( map_get [i i] which key \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) {
                    T at → { : _Falls e ( vec_at [_Falls] all at ) ( vec_put [_Falls] all at @ _Falls { hi lo + . e teeth 1 } ) }
                    F → { : ?i _o ( map_set [i i] which key ( vec_len [_Falls] all ) \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) ( vec_push [_Falls] all @ _Falls { hi lo 1 } ) }
                }
            } {}
            = step + step 1
        }
    }
    ^ all
}

@ __region_at ( Vec i32 ) of i w i h f x f y → i {
    : i a # i + x 0.5
    : i b2 # i + y 0.5
    ^ ? ( _in w h a b2 ) # i ( vec_at [i32] of + * b2 w a ) -1
}

// What it costs that two regions side by side are `d` levels apart where `steps` contours seem to run.
@ __apart i d i steps f weight → f {
    : i a ? < d 0 - 0 d d
    ? == a 0 { ^ * weight 2.6 } {}
    : i off ? < a steps - steps a - a steps
    ^ * weight ?? off { 0 → 0.0 1 → ? > steps 1 0.35 0.8 2 → ? > steps 1 0.9 1.7 _ → 2.5 }
}

: _Side { i to f weight f told b brook i steps }

// What a region and its borders cost as things are, with its own level `mine` and all others as they are, or, those that
// `moved` marks, `by` higher; with `over`, those turned upside down first.
@ __cost_at ( Vec ( Vec _Between ) ) slopes ( Vec ( Vec _Side ) ) sides ( Vec MapRegion ) regions ( Vec i ) level ( Vec u ) moved i by b over i r → f {
    : ( Vec _Side ) mine ( vec_at [( Vec _Side )] sides r )
    : i here ( __level_then level moved by over r )
    : ~ f sum 0.0
    : ~ b higher F
    : ~ b lower F
    // (brooks that come down to it, and that go down from it)
    : ~ i comes 0
    : ~ i goes 0
    : MapRegion me ( vec_at [MapRegion] regions r )
    ~ e mine {
        : i d - ( __level_then level moved by over . e to ) here
        ? > . e weight 0.0 {
            // (half of it: the other has the other half)
            = sum + sum * 0.5 ( __apart d . e steps . e weight )
            : MapRegion it ( vec_at [MapRegion] regions . e to )
            : f sure ( f_min 1.0 * 2.5 . e weight )
            ? > d 0 { = sum + sum * 0.5 ( __rises me it . e brook T sure ) } { ? < d 0 { = sum + sum * 0.5 ( __rises it me . e brook T sure ) } {} }
            ? . e brook { ? > d 0 { = comes + comes 1 } { ? < d 0 { = goes + goes 1 } {} } } {}
            ? > . e weight 0.1 { ? > d 0 { = higher T } { ? < d 0 { = lower T } {} } } {}
        } {}
        // `told`: that this one is the higher of the two
        ? & > . e told 0.0 >= d 0 { = sum + sum . e told } {}
    }
    // (a brook does not begin in two places at once by going down both ways, unless out of a mire)
    : f parted ? & > goes 1 == comes 0 * 2.4 - 1.0 ( __wet me ) 0.0
    : ( Vec _Between ) across ( vec_at [( Vec _Between )] slopes r )
    ~ e across {
        : i a - ( __level_then level moved by over . e a ) here
        : i c - ( __level_then level moved by over . e c ) here
        ? | & > a 0 > c 0 & < a 0 < c 0 { = sum + sum ( __turned . e much ) } {}
    }
    ^ + + sum parted ( __lies me higher lower )
}

@ __level_then ( Vec i ) level ( Vec u ) moved i by b over i r → i {
    : i l ( vec_at [i] level r )
    ^ ? == # i ( vec_at [u] moved r ) 0 l + by ? over - 0 l l
}

// So much is done at most to make the levels of a sheet of so many places agree, some half a minute's work; real sheets
// take about 250 a place.
@ __work_for i places → i { ^ ? > places 5000000 3000000000 * 600 places }

// Branches of the tree are lifted and let down as long as all together costs less for it: now every border counts, those
// that close a ring, too, and the cliffs.
@ __mended ( Vec ( Vec _Between ) ) slopes ( Vec MapRegion ) regions ( Vec _Border ) borders ( Vec i ) parent0 ( Vec _Falls ) falls i places inout ( Vec i ) level → v {
    : i n ( vec_len [MapRegion] regions )
    : ~ ( Vec ( Vec _Side ) ) sides ( vec_with_cap [( Vec _Side )] n )
    ~ < ( vec_len [( Vec _Side )] sides ) n { ( vec_push [( Vec _Side )] sides ( vec_new [_Side] ) ) }
    ~ e borders {
        : f weight * 0.045 ( f_min 120.0 # f . e long )
        : i steps ( __steps e )
        ( vec_push [_Side] ( vec_at [( Vec _Side )] sides . e a ) @ _Side { . e b weight 0.0 > . e brook 1 steps } )
        ( vec_push [_Side] ( vec_at [( Vec _Side )] sides . e b ) @ _Side { . e a weight 0.0 > . e brook 1 steps } )
    }
    ~ f2 falls { ( vec_push [_Side] ( vec_at [( Vec _Side )] sides . f2 a ) @ _Side { . f2 b 0.0 * 0.55 ( f_min 12.0 # f . f2 teeth ) F 1 } ) }
    // (`work`: how many neighbours may be looked at for it. Ruled paper and noise would take for ever)
    : ~ i work ( __work_for places )
    : ~ i round 0
    ~ & < round 14 > work 0 {
        ( __lifted slopes sides regions ? == round 0 ( mem_dup parent0 ) ( __some_tree borders level n round ) level work )
        = round + round 1
    }
}

// A tree over all regions, of borders taken by chance, but rather long ones and those that are one step high: with each
// tree there are other branches to move.
@ __some_tree ( Vec _Border ) borders ( Vec i ) level i n i seed → ( Vec i ) {
    : ~ ( Vec _Link ) pick ( vec_new [_Link] )
    : ~ i k 0
    ~ e borders {
        : i d - ( vec_at [i] level . e a ) ( vec_at [i] level . e b )
        ( vec_push [_Link] pick @ _Link { k * * # f ( __low . e long 200 ) ? == * d d 1 1.0 0.12 ( rand_between + 4000 seed k 0.25 1.6 ) F } )
        = k + k 1
    }
    ( sort_by [_Link] pick \ _Link p _Link q → i { ^ ? > . p sure . q sure -1 ? < . p sure . q sure 1 0 } )
    : ~ ( Vec i ) up ( vec_with_cap [i] n )
    : ~ ( Vec ( Vec i ) ) next ( vec_with_cap [( Vec i )] n )
    = k 0
    ~ < k n { ( vec_push [i] up k ) ( vec_push [( Vec i )] next ( vec_new [i] ) ) = k + k 1 }
    ~ l pick {
        : _Border e ( vec_at [_Border] borders . l to )
        : i a ( __root up . e a )
        : i b2 ( __root up . e b )
        ? != a b2 { ( vec_put [i] up a b2 ) ( vec_push [i] ( vec_at [( Vec i )] next . e a ) . e b ) ( vec_push [i] ( vec_at [( Vec i )] next . e b ) . e a ) } {}
    }
    : ~ ( Vec i ) parent ( vec_with_cap [i] n )
    ~ < ( vec_len [i] parent ) n { ( vec_push [i] parent -2 ) }
    : ~ i s 0
    ~ < s n {
        : i start % + s # i ( rand_between + 5000 seed 0 0.0 # f n ) n
        ? == ( vec_at [i] parent start ) -2 {
            : ~ ( Vec i ) order ( vec_new [i] )
            ( vec_push [i] order start )
            ( vec_put [i] parent start -1 )
            = k 0
            ~ < k ( vec_len [i] order ) {
                : i r ( vec_at [i] order k )
                : ( Vec i ) mine ( vec_at [( Vec i )] next r )
                ~ c mine { ? == ( vec_at [i] parent c ) -2 { ( vec_put [i] parent c r ) ( vec_push [i] order c ) } {} }
                = k + k 1
            }
        } {}
        = s + s 1
    }
    ^ parent
}

// Each branch of a tree lifted, let down or turned upside down, if all together costs less for it.
@ __lifted ( Vec ( Vec _Between ) ) slopes ( Vec ( Vec _Side ) ) sides ( Vec MapRegion ) regions ( Vec i ) parent inout ( Vec i ) level inout i work → v {
    : i n ( vec_len [MapRegion] regions )
    : ~ ( Vec i ) neighbours ( vec_with_cap [i] n )
    ~ < ( vec_len [i] neighbours ) n { : i r ( vec_len [i] neighbours ) ( vec_push [i] neighbours + + 2 ( vec_len [_Side] ( vec_at [( Vec _Side )] sides r ) ) ( vec_len [_Between] ( vec_at [( Vec _Between )] slopes r ) ) ) }
    : ~ ( Vec ( Vec i ) ) kids ( vec_with_cap [( Vec i )] n )
    ~ < ( vec_len [( Vec i )] kids ) n { ( vec_push [( Vec i )] kids ( vec_new [i] ) ) }
    : ~ i k 0
    ~ < k n { : i p ( vec_at [i] parent k ) ? >= p 0 { ( vec_push [i] ( vec_at [( Vec i )] kids p ) k ) } {} = k + k 1 }
    : ~ ( Vec u ) moved ( vec_zeroed [u] n )
    : ~ ( Vec u ) near ( vec_zeroed [u] n )
    : ~ i turn 0
    : ~ b more T
    ~ & more < turn 5 {
        = more F
        = k 0
        ~ & < k n > work 0 {
            // what hangs on k, with k; or k by itself
            : ~ i alone 0
            ~ < alone 2 {
                : ~ ( Vec i ) branch ( vec_new [i] )
                ( vec_push [i] branch k )
                ? == alone 0 { : ~ i q 0 ~ < q ( vec_len [i] branch ) { : ( Vec i ) c ( vec_at [( Vec i )] kids ( vec_at [i] branch q ) ) ~ x c { ( vec_push [i] branch x ) } = q + q 1 } } {}
                ~ x branch { ( vec_put [u] moved x # u 1 ) }
                // the regions whose cost changes: those on either side of its edge
                : ~ ( Vec i ) edge ( vec_new [i] )
                ~ x branch {
                    : ( Vec _Side ) s2 ( vec_at [( Vec _Side )] sides x )
                    : ~ b out F
                    ~ e s2 { ? == # i ( vec_at [u] moved . e to ) 0 { = out T ? == # i ( vec_at [u] near . e to ) 0 { ( vec_put [u] near . e to # u 1 ) ( vec_push [i] edge . e to ) } {} } {} }
                    ? & out == # i ( vec_at [u] near x ) 0 { ( vec_put [u] near x # u 1 ) ( vec_push [i] edge x ) } {}
                }
                // (a region takes as long to look at as it has neighbours)
                = work - work ( vec_len [i] branch )
                ~ x edge { = work - work * 9 ( vec_at [i] neighbours x ) }
                : ~ f was 0.0
                ~ x edge { = was + was ( __cost_at slopes sides regions level moved 0 F x ) }
                : ~ f best - was 0.02
                : ~ i by 0
                : ~ b over F
                : ~ i d -4
                ~ <= d 4 {
                    ? != d 0 {
                        : ~ f now 0.0
                        ~ x edge { ? < now best { = now + now ( __cost_at slopes sides regions level moved d F x ) } {} }
                        ? < now best { = best now = by d } {}
                    } {}
                    = d + d 1
                }
                // upside down, about what it hangs on: then everything in it counts anew
                : i p ( vec_at [i] parent k )
                ? & & == alone 0 >= p 0 > ( vec_len [i] branch ) 1 {
                    : ~ f inside 0.0
                    ~ x branch { ? == # i ( vec_at [u] near x ) 0 { = inside + inside ( __cost_at slopes sides regions level moved 0 F x ) } {} }
                    : ~ i e -1
                    ~ <= e 1 {
                        : i turn_by + * 2 ( vec_at [i] level p ) e
                        : ~ f now 0.0
                        ~ x edge { ? < now + best inside { = now + now ( __cost_at slopes sides regions level moved turn_by T x ) } {} }
                        ~ x branch { ? & == # i ( vec_at [u] near x ) 0 < now + best inside { = now + now ( __cost_at slopes sides regions level moved turn_by T x ) } {} }
                        ? < now + best inside { = best - now inside = by turn_by = over T } {}
                        = e + e 1
                    }
                } {}
                ? | over != by 0 { ~ x branch { ( vec_put [i] level x + by ? over - 0 ( vec_at [i] level x ) ( vec_at [i] level x ) ) } = more T } {}
                ~ x branch { ( vec_put [u] moved x # u 0 ) }
                ~ x edge { ( vec_put [u] near x # u 0 ) }
                = alone + alone 1
            }
            = k + k 1
        }
        = turn + turn 1
    }
}
