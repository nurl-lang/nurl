// topomap/figures.nu — the levels that are printed beside waters: 100.9, 96.9.
//
// Such a number has a point, and the point tells all the rest: where its figures stand, and by how large it is, how
// large they are. So each speck of blue that may be one is tried, and its figures are read where they have to be, though a
// shore or a ditch runs through them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `ink.nu`

// What is written, the middle of where it stands and how high it is, in dots.
: Figure { f x f y f high f value }

// The figures 0 to 9 of a plain typeface, twelve by sixteen with a row to spare above and below, how much ink there is
// from 0 to 9.
: s __FIGURES `000112211000001356553100014665566410136632246630157410025741266310014752366200003662366200003662366200003662366200003662266300013652256310014751146520025631025643356520013566665210001234432100000001110000000002431000000124641000012457741000013568841000012336741000000014741000000014741000000014741000000014741000000014741000000014741000000014741000000014641000000013531000000001210000000112221000002456654210025665566531147631135751256410013662144200003662011100014752000001246631000123566310001356642100014664310000136631000000257521111110367655555531356666666642123333333221000122211000012456654200035665566420147521236631256310015741133100025741011012246630000024677410000024567520000001135741121000013662354100003662366310014752147643346631024666665310001344432100000000011100000000244200000002576200000014786200000136776200001355566200002553366200024641266200146421266200366422477421477666688652345555688642111111366310000000266200000000244200000000122100001111111110013555555420025776666520026642222210036520000000146532221000147756654210157755567530135321135751011100013662000000002663132100003662255310014652146643346631024666665310001344432100000012221000001345654210013665566520026642135631146510013431256311111110266434443100367666666420378643346641367410014762266300002663256310003663146520014752025653346631013566665310001234432100011111111111245555555542246666667763122222235752000000135520000000245310000001464100000002552000000014641000000036520000000146410000000266300000001465200000001564100000001452000000001221000000000122211000002456654200025665566420147631236631157410015741147510025741136643346520024776677410135665566520256421125651366200013662366200003663266310014752146643346641024666666410001244432100000122211000012456553100025665566410157521236631366310014641366200013652366200014762257421136863136654567863013566655762001222224652122100014741145310136631136643456410014666664200001344431000`

// How much ink a figure has in its cell, 0 … 1, at `u` across and `v` down.
@ _figure_ink i digit f u f v → f {
    : i x # i ( f_clamp * 12.0 u 0.0 11.0 )
    : i y # i ( f_clamp * 16.0 v 0.0 15.0 )
    ^ / # f - # i ( slice_at [u] ( slice_of_str __FIGURES ) + * 192 digit + * 12 y x ) 48 9.0
}

// Where blue ink is, how much of it.
@ __blue MapInks o → ( Vec f32 ) {
    : ~ ( Vec f32 ) v ( vec_with_cap [f32] * . o w . o h )
    : ~ i k 0
    ~ < k * . o w . o h { ( vec_push [f32] v ? == # i ( vec_at [u] . o ink k ) INK_BLUE ( vec_at [f32] . o much k ) # f32 0.0 ) = k + k 1 }
    ^ v
}

@ __ink_at ( Slice f32 ) v i w i h f x f y → f {
    : f fx ( f_clamp - x 0.5 0.0 # f - w 2 )
    : f fy ( f_clamp - y 0.5 0.0 # f - h 2 )
    : i x0 # i fx
    : i y0 # i fy
    : f a - fx # f x0
    : i q + * y0 w x0
    ^ ( f_lerp ( f_lerp # f ( slice_at [f32] v q ) # f ( slice_at [f32] v + q 1 ) a ) ( f_lerp # f ( slice_at [f32] v + q w ) # f ( slice_at [f32] v + + q w 1 ) a ) - fy # f y0 )
}

// How well a figure fits, 0 … 1, and which.
: _Fits { i digit f well }

// The figure that stands in the cell whose left edge meets the foot of the line at x, its top at y, `high` dots high, and
// leaning to the left by `lean` of its height: the names of waters are printed so.
@ __figure_in ( Slice f32 ) v i w i h ( Slice u ) shapes f x f y f high f lean → _Fits {
    : f wide * 0.767 high
    : ~ ( Vec f ) seen ( vec_new [f] )
    : ~ f mean 0.0
    : ~ i k 0
    ~ < k 192 {
        : f down / * high - # f / k 12 0.5 14.0
        : f a ( __ink_at v w h - + x / * wide + 0.5 # f % k 12 12.0 * lean - high down + y down )
        ( vec_push [f] seen a )
        = mean + mean / a 192.0
        = k + k 1
    }
    : ~ _Fits best @ _Fits { -1 0.0 }
    : ~ f own 0.0
    ~ a seen { = own + own * - a mean - a mean }
    ? < mean 0.06 { ^ best } {}
    : ~ i d 0
    ~ < d 10 {
        : ~ f m 0.0
        = k 0
        ~ < k 192 { = m + m / # f - # i ( slice_at [u] shapes + * d 192 k ) 48 1728.0 = k + k 1 }
        : ~ f both 0.0
        : ~ f its 0.0
        = k 0
        ~ < k 192 { : f t - / # f - # i ( slice_at [u] shapes + * d 192 k ) 48 9.0 m = both + both * t - ( vec_at [f] seen k ) mean = its + its * t t = k + k 1 }
        : f well / both ( f_max 1.0e-9 ( float_sqrt * its own ) )
        ? > well . best well { = best @ _Fits { d well } } {}
        = d + d 1
    }
    ^ best
}

// The same, looked for a little to all sides.
@ __figure_near ( Slice f32 ) v i w i h ( Slice u ) shapes f x f y f high f lean → _Fits {
    : ~ _Fits best @ _Fits { -1 0.0 }
    : ~ i k 0
    ~ < k 9 {
        : _Fits one ( __figure_in v w h shapes + x * 0.6 # f - % k 3 1 + y * 0.6 # f - / k 3 1 high lean )
        ? > . one well . best well { = best one } {}
        = k + k 1
    }
    ^ best
}

@ __low2 i a i b → i { ^ ? < a b a b }

@ __high2 i a i b → i { ^ ? > a b a b }

// The numbers with one place after the point that are written in blue.
@ figures_of MapInks o → ( Vec Figure ) {
    : i w . o w
    : i h . o h
    : ( Vec f32 ) blue ( __blue o )
    : ( Slice f32 ) v ( slice_from_vec [f32] blue )
    : ( Slice u ) shapes ( slice_of_str __FIGURES )
    : ~ ( Vec Figure ) all ( vec_new [Figure] )
    : ~ ( Vec u ) left ( vec_zeroed [u] * w h )
    // (the heart of a point: its soft edge may touch the figure beside it)
    : ~ i k 0
    ~ < k * w h { ? > # f ( vec_at [f32] blue k ) 0.70 { ( vec_put [u] left k # u 1 ) } {} = k + k 1 }
    : ~ i tried 0
    = k 0
    ~ & < k * w h < tried 6000 {
        ? == # i ( vec_at [u] left k ) 1 {
            // a piece of ink: its box, if it is small enough for a point
            : ~ ( Vec i ) piece ( vec_new [i] )
            ( vec_push [i] piece k )
            ( vec_put [u] left k # u 0 )
            : ~ i at 0
            : ~ i x0 w
            : ~ i x1 0
            : ~ i y0 h
            : ~ i y1 0
            ~ < at ( vec_len [i] piece ) {
                : i q ( vec_at [i] piece at )
                : i x % q w
                : i y / q w
                ? < x x0 { = x0 x } {} ? > x x1 { = x1 x } {} ? < y y0 { = y0 y } {} ? > y y1 { = y1 y } {}
                : ~ i d 0
                ~ < d 9 {
                    : i nx + x - % d 3 1
                    : i ny + y - / d 3 1
                    ? & & >= nx 0 >= ny 0 & < nx w < ny h { : i n + * ny w nx ? == # i ( vec_at [u] left n ) 1 { ( vec_put [u] left n # u 0 ) ( vec_push [i] piece n ) } {} } {}
                    = d + d 1
                }
                = at + at 1
            }
            ? & < - x1 x0 5 < - y1 y0 5 {
                = tried + tried 1
                // all of its ink, and its middle
                : ~ f ink 0.0
                : ~ f mx 0.0
                : ~ f my 0.0
                : ~ i y ( __high2 0 - y0 1 )
                ~ <= y ( __low2 - h 1 + y1 1 ) {
                    : ~ i x ( __high2 0 - x0 1 )
                    ~ <= x ( __low2 - w 1 + x1 1 ) { : f a # f ( vec_at [f32] blue + * y w x ) = ink + ink a = mx + mx * a + 0.5 # f x = my + my * a + 0.5 # f y = x + x 1 }
                    = y + y 1
                }
                : f side ( float_sqrt ink )
                : f left_x - / mx ink * 0.5 side
                : f foot + / my ink * 0.5 side
                : ~ f best 0.0
                : ~ f value 0.0
                : ~ f middle 0.0
                : ~ f tall 0.0
                // (a point is a seventh to a fifth of a figure's height, and at the foot of the line it leans hardly at all)
                : ~ i way 0
                ~ < way 2 {
                    : f lean ? == way 0 0.22 0.0
                    : ~ f high ( f_max 8.0 * 4.6 side )
                    ~ <= high ( f_min 40.0 * 7.8 side ) {
                        : f cell - left_x * 0.10 high
                        : f top - foot high
                        : _Fits after ( __figure_near v w h shapes + cell * 0.383 high top high lean )
                        ? > . after well 0.50 {
                            : _Fits one ( __figure_near v w h shapes - cell * 0.767 high top high lean )
                            : _Fits ten ( __figure_near v w h shapes - cell * 1.534 high top high lean )
                            ? & > . one well 0.55 > . ten well 0.55 {
                                : _Fits hundred ( __figure_near v w h shapes - cell * 2.301 high top high lean )
                                : b three & & > . hundred well 0.62 > . hundred digit 0 < . hundred digit 5
                                : f well / + + . after well . one well . ten well 3.0
                                ? & > well 0.72 > well best {
                                    = best well
                                    = value + + + * 0.1 # f . after digit # f . one digit * 10.0 # f . ten digit ? three * 100.0 # f . hundred digit 0.0
                                    = middle - cell * ? three 0.95 0.58 high
                                    = tall high
                                } {}
                            } {}
                        } {}
                        = high + high 0.5
                    }
                    = way + way 1
                }
                // (what is cut off at the edge of the sheet is no number any more)
                ? & & & > best 0.0 > value 9.9 >= - foot tall 0.0 >= - middle * 1.3 tall 0.0 { ( vec_push [Figure] all @ Figure { middle - foot * 0.5 tall tall value } ) } {}
            } {}
        } {}
        = k + k 1
    }
    ^ all
}
