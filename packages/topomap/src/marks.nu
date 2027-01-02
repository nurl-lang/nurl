// topomap/marks.nu — the small marks of a map that stand for one thing: a stone, and a group of stones.

$ `stdlib/core/vec.nu`
$ `ink.nu`
$ `thin.nu`

// A large stone: an upright on a bar. Stones together: a small triangle.
: i MARK_STONE 0

: i MARK_STONES 1

// Where a mark stands, in dots.
: MapMark { f x f y i kind }

// The marks of a map. Each is a speck of black of its own: what touches a road or a name is not told from it.
@ marks_of MapInks o → ( Vec MapMark ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec MapMark ) all ( vec_new [MapMark] )
    : ~ ( Vec u ) on ( vec_zeroed [u] * w h )
    : ~ i k 0
    ~ < k * w h { ? & == # i ( vec_at [u] . o ink k ) INK_BLACK > # f ( vec_at [f32] . o much k ) 0.45 { ( vec_put [u] on k # u 1 ) } {} = k + k 1 }
    : ( Vec u ) black ( mem_dup on )
    = k 0
    ~ < k * w h {
        ? == # i ( vec_at [u] on k ) 1 {
            : ~ ( Vec i ) piece ( vec_new [i] )
            ( vec_push [i] piece k )
            ( vec_put [u] on k # u 0 )
            : ~ i x0 w
            : ~ i x1 0
            : ~ i y0 h
            : ~ i y1 0
            : ~ i at 0
            ~ < at ( vec_len [i] piece ) {
                : i q ( vec_at [i] piece at )
                : i x % q w
                : i y / q w
                ? < x x0 { = x0 x } {}
                ? > x x1 { = x1 x } {}
                ? < y y0 { = y0 y } {}
                ? > y y1 { = y1 y } {}
                : ~ i d 0
                ~ < d 8 {
                    : i nx + x ( _dx d )
                    : i ny + y ( _dy d )
                    ? ( _in w h nx ny ) { : i n + * ny w nx ? == # i ( vec_at [u] on n ) 1 { ( vec_put [u] on n # u 0 ) ( vec_push [i] piece n ) } {} } {}
                    = d + d 1
                }
                = at + at 1
            }
            : i wide + 1 - x1 x0
            : i high + 1 - y1 y0
            : i many ( vec_len [i] piece )
            ? & & >= wide 8 <= wide 13 & >= high 6 <= high 11 {
                // the bar at the foot, the upright over its middle, and nothing beside that
                : i foot ( __count black w x0 y1 x1 y1 )
                : i mid / + x0 x1 2
                : i up ( __count black w - mid 1 y0 + mid 1 - y1 2 )
                : i beside - ( __count black w x0 y0 x1 - y1 3 ) ( __count black w - mid 1 y0 + mid 1 - y1 3 )
                ? & & >= * 10 foot * 8 wide >= up - high 3 <= beside 2 { ( vec_push [MapMark] all @ MapMark { * 0.5 # f + x0 x1 # f y1 MARK_STONE } ) } {}
            } {}
            // (a house is a full square and a point a full circle: half as much is a triangle)
            ? & & & >= wide 4 <= wide 8 & >= high 4 <= high 8 & >= * 100 many * 42 * wide high <= * 100 many * 70 * wide high {
                ? ( __three_cornered black w x0 y0 x1 y1 ) { ( vec_push [MapMark] all @ MapMark { * 0.5 # f + x0 x1 * 0.5 # f + y0 y1 MARK_STONES } ) } {}
            } {}
        } {}
        = k + k 1
    }
    ^ all
}

@ __count ( Vec u ) on i w i x0 i y0 i x1 i y1 → i {
    : ~ i n 0
    : ~ i y y0
    ~ <= y y1 { : ~ i x x0 ~ <= x x1 { = n + n # i ( vec_at [u] on + * y w x ) = x + x 1 } = y + y 1 }
    ^ n
}

// Is one side of a box full, and the one across from it nearly empty, with less and less in between?
@ __three_cornered ( Vec u ) on i w i x0 i y0 i x1 i y1 → b {
    : i top ( __count on w x0 y0 x1 y0 )
    : i bottom ( __count on w x0 y1 x1 y1 )
    : i left ( __count on w x0 y0 x0 y1 )
    : i right ( __count on w x1 y0 x1 y1 )
    : i wide + 1 - x1 x0
    : i high + 1 - y1 y0
    ^ | | & >= top - wide 1 <= bottom 2 & >= bottom - wide 1 <= top 2 | & >= left - high 1 <= right 2 & >= right - high 1 <= left 2
}
