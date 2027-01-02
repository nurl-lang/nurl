// topomap/basins.nu — the regions between contours, though a contour may have holes.
//
// A hole in a contour would make one region of its two sides, however long the contour is beside it. So the sheet is
// parted first at every narrow place, hole or not, and its parts are put together again beginning with those that have no
// contour between them at all. What is left last are holes: by then it is known how long the contour is on both
// sides of them, and two parts that are divided by far more line than they are joined by room stay apart.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/hashmap.nu`
$ `contours.nu`

// How far each place is from a contour or the rim, in thirds of a place; 0 on them.
@ __room_round MapContours c → ( Vec i32 ) {
    : i w . c w
    : i h . c h
    : ~ ( Vec i32 ) far ( vec_with_cap [i32] * w h )
    : ~ i k 0
    ~ < k * w h {
        : i x % k w
        : i y / k w
        ( vec_push [i32] far # i32 ? | | > # i ( vec_at [u] . c on k ) 0 | == x 0 == y 0 | == x - w 1 == y - h 1 0 1000000 )
        = k + k 1
    }
    : ( Slice i32 ) v ( slice_from_vec [i32] far )
    : ~ i y 1
    ~ < y - h 1 {
        : ~ i x 1
        ~ < x - w 1 {
            : i q + * y w x
            : i a ( __lesser + 3 # i ( slice_at [i32] v - q 1 ) + 3 # i ( slice_at [i32] v - q w ) )
            : i b2 ( __lesser + 4 # i ( slice_at [i32] v - - q w 1 ) + 4 # i ( slice_at [i32] v + - q w 1 ) )
            ( slice_put [i32] v q # i32 ( __lesser # i ( slice_at [i32] v q ) ( __lesser a b2 ) ) )
            = x + x 1
        }
        = y + y 1
    }
    = y - h 2
    ~ > y 0 {
        : ~ i x - w 2
        ~ > x 0 {
            : i q + * y w x
            : i a ( __lesser + 3 # i ( slice_at [i32] v + q 1 ) + 3 # i ( slice_at [i32] v + q w ) )
            : i b2 ( __lesser + 4 # i ( slice_at [i32] v + + q w 1 ) + 4 # i ( slice_at [i32] v - + q w 1 ) )
            ( slice_put [i32] v q # i32 ( __lesser # i ( slice_at [i32] v q ) ( __lesser a b2 ) ) )
            = x - x 1
        }
        = y - y 1
    }
    ^ far
}

@ __lesser i a i b → i { ^ ? < a b a b }

// Two parts side by side: how wide the widest way between them is, and how long the contour that divides them.
: _Joint { i a i b i room i line }

@ _root_of inout ( Vec i ) up i k → i {
    : ~ i r k
    ~ != r ( vec_at [i] up r ) { ( vec_put [i] up r ( vec_at [i] up ( vec_at [i] up r ) ) ) = r ( vec_at [i] up r ) }
    ^ r
}

// Each pair once, by the parts that `up` has made of them.
@ __gathered ( Vec _Joint ) all inout ( Vec i ) up i many → ( Vec _Joint ) {
    : ~ ( HashMap i i ) which ( map_new [i i] )
    : ~ ( Vec _Joint ) o ( vec_new [_Joint] )
    ~ j all {
        : i p ( _root_of up . j a )
        : i q ( _root_of up . j b )
        ? != p q {
            : i a ( __lesser p q )
            : i b2 - + p q a
            : i key + * a many b2
            ?? ( map_get [i i] which key \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) {
                T at → { : _Joint e ( vec_at [_Joint] o at ) ( vec_put [_Joint] o at @ _Joint { a b2 ? > . j room . e room . j room . e room + . e line . j line } ) }
                F → { : ?i _o ( map_set [i i] which key ( vec_len [_Joint] o ) \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) ( vec_push [_Joint] o @ _Joint { a b2 . j room . j line } ) }
            }
        } {}
    }
    ^ o
}

// Which region each place is in, numbered from 0, and -1 on contours and on the rim; and how many there are.
@ basins_of MapContours c inout ( Vec i32 ) of → i {
    : i w . c w
    : i h . c h
    : ( Vec i32 ) far ( __room_round c )
    // the places by how much room there is round them
    : ~ i most 0
    ~ f2 far { ? & < # i f2 1000000 > # i f2 most { = most # i f2 } {} }
    : ~ ( Vec i ) first ( vec_zeroed [i] + most 2 )
    ~ f2 far { : i d ( __lesser # i f2 most ) ( vec_put [i] first d + 1 ( vec_at [i] first d ) ) }
    : ~ i sum 0
    : ~ i d most
    ~ >= d 0 { : i n ( vec_at [i] first d ) ( vec_put [i] first d sum ) = sum + sum n = d - d 1 }
    : ~ ( Vec i32 ) order ( vec_zeroed [i32] * w h )
    : ~ i k 0
    ~ < k * w h { : i e ( __lesser # i ( vec_at [i32] far k ) most ) : i at ( vec_at [i] first e ) ( vec_put [i32] order at # i32 k ) ( vec_put [i] first e + at 1 ) = k + k 1 }
    // from the widest places to the narrowest: one with nobody beside it begins a part
    : ~ ( Vec i ) up ( vec_new [i] )
    : ~ ( Vec i ) peak ( vec_new [i] )
    : ~ ( Vec _Joint ) joints ( vec_new [_Joint] )
    ~ place order {
        : i q # i place
        : i room # i ( vec_at [i32] far q )
        ? > room 0 {
            : ~ i mine -1
            : ~ i e 0
            ~ < e 8 {
                : i l # i ( vec_at [i32] of + + q * w ( _dy e ) ( _dx e ) )
                ? >= l 0 {
                    : i r ( _root_of up l )
                    ? < mine 0 { = mine r } {
                        ? != r mine {
                            ? <= - ( __lesser ( vec_at [i] peak r ) ( vec_at [i] peak mine ) ) room 2 {
                                : i top ? > ( vec_at [i] peak r ) ( vec_at [i] peak mine ) r mine
                                ( vec_put [i] up ? == top r mine r top )
                                = mine top
                            } { ( vec_push [_Joint] joints @ _Joint { r mine room 0 } ) }
                        } {}
                    }
                } {}
                = e + e 2
            }
            ? < mine 0 { = mine ( vec_len [i] up ) ( vec_push [i] up mine ) ( vec_push [i] peak room ) } {}
            ( vec_put [i32] of q # i32 mine )
        } {}
    }
    // how much contour lies between them
    = k w
    ~ < k * w - h 1 {
        ? & > # i ( vec_at [u] . c on k ) 0 & > % k w 0 < % k w - w 1 {
            : ~ ( Vec i ) near ( vec_new [i] )
            : ~ i e 0
            ~ < e 8 { : i l # i ( vec_at [i32] of + + k * w ( _dy e ) ( _dx e ) ) ? >= l 0 { : i r ( _root_of up l ) ? ( __seen near r ) {} { ( vec_push [i] near r ) } } {} = e + e 1 }
            : ~ i p 0
            ~ < p ( vec_len [i] near ) { : ~ i q + p 1 ~ < q ( vec_len [i] near ) { ( vec_push [_Joint] joints @ _Joint { ( vec_at [i] near p ) ( vec_at [i] near q ) 0 1 } ) = q + q 1 } = p + p 1 }
        } {}
        = k + k 1
    }
    // together again: first what no line divides, last what has hardly more line between it than room
    : i many ( vec_len [i] up )
    : ~ i turn 0
    ~ < turn 8 {
        : f most_line ?? turn { 0 → 0.0 1 → 0.08 2 → 0.2 3 → 0.4 4 → 0.65 5 → 0.95 6 → 1.25 _ → 1.6 }
        : ~ b more T
        : ~ i passes 0
        ~ & more < passes 120 {
            = passes + passes 1
            = more F
            : ( Vec _Joint ) now ( __gathered joints up many )
            = joints ( mem_dup now )
            : ~ ( Vec _Joint ) good ( vec_new [_Joint] )
            ~ j now { ? & > . j room 0 <= ( __share j ) most_line { ( vec_push [_Joint] good j ) } {} }
            ( sort_by [_Joint] good \ _Joint p _Joint q → i { : f a ( __share p ) : f b2 ( __share q ) ^ ? < a b2 -1 ? > a b2 1 - . q room . p room } )
            // (each part once a turn, so that what lies between is counted anew)
            : ~ ( HashMap i i ) busy ( map_new [i i] )
            ~ j good {
                : b a ?? ( map_get [i i] busy . j a \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) { T _o → T F → F }
                : b b2 ?? ( map_get [i i] busy . j b \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) { T _o → T F → F }
                ? | a b2 {} {
                    ( vec_put [i] up . j a . j b )
                    = more T
                    : ?i _p ( map_set [i i] busy . j a 1 \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
                    : ?i _q ( map_set [i i] busy . j b 1 \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
                }
            }
        }
        = turn + turn 1
    }
    // and numbered
    : ~ ( Vec i ) name ( vec_with_cap [i] many )
    ~ < ( vec_len [i] name ) many { ( vec_push [i] name -1 ) }
    : ~ i count 0
    = k 0
    ~ < k * w h {
        : i l # i ( vec_at [i32] of k )
        ? >= l 0 {
            : i r ( _root_of up l )
            ? < ( vec_at [i] name r ) 0 { ( vec_put [i] name r count ) = count + count 1 } {}
            ( vec_put [i32] of k # i32 ( vec_at [i] name r ) )
        } {}
        = k + k 1
    }
    ^ count
}

@ __seen ( Vec i ) v i x → b { ~ y v { ? == y x { ^ T } {} } ^ F }

// How much line there is for each place of room (`room` is half of it, in thirds).
@ __share _Joint j → f { ^ / # f . j line ( f_max 1.0 * 0.6666666667 # f . j room ) }
