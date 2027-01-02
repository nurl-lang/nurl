// topomap — a map's picture on the command line: what was read out of it, as pictures.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/args.nu`
$ `topomap.nu`

@ main → i {
    : ArgParser ap ( args_new `topomap` `the land out of the picture of a map` )
    ? & ( args_parse_argv ap ) > ( args_positional_count ap ) 1 {} { ( nurl_eprintln `topomap PICTURE OUT.png` ) ^ 1 }
    : ( Vec String ) args ( args_positionals ap )
    : String path ( string_clone ( vec_at [String] args 0 ) )
    ?? ( image_load ( string_data path ) ) {
        F → { ( nurl_eprintln ( image_error ) ) ^ 1 }
        T im → {
            : MapInks o ( inks_of im )
            : MapContours co ( contours_of o )
            ( nurl_print `gaps ` ) ( nurl_print ( nurl_str_int . co gaps ) ) ( nurl_print `, loose ends ` ) ( nurl_println ( nurl_str_int . co loose ) )
            : ( Vec MapWay ) ways ( ways_of o )
            ( nurl_print `places a kilometre ` ) ( nurl_print ( nurl_str_int # i ( places_a_kilometre o ) ) ) ( nurl_print `, ways ` ) ( nurl_println ( nurl_str_int ( vec_len [MapWay] ways ) ) )
            : MapLevels lv ( levels_of o co )
            ( nurl_print `regions ` ) ( nurl_print ( nurl_str_int ( vec_len [MapRegion] . lv regions ) ) ) ( nurl_print `, torn per mille ` ) ( nurl_println ( nurl_str_int # i * 1000.0 . lv torn ) )
            : MapLand land ( land_of o co lv 5.0 80.0 )
            ( __tell_lakes land )
            : ~ Image out ( image_new . o w * 2 . o h 3 )
            : ~ f most 0.0
            ~ y . land height { = most ( f_max most # f y ) }
            ( nurl_print `highest ` ) ( nurl_println ( nurl_str_int # i most ) )
            : i w . o w
            : ~ i k 0
            ~ < k * w . o h {
                : f y # f ( vec_at [f32] . land height k )
                : f t / - y 80.0 ( f_max 1.0 - most 80.0 )
                : b wet > # f ( vec_at [f32] . land water k ) 0.0
                : V3 c ? wet ( v3 40.0 140.0 230.0 ) ? > # i ( vec_at [u] . co on k ) 0 ( v3 60.0 30.0 10.0 ) ( v3 * 255.0 ( f_clamp * 2.0 t 0.0 1.0 ) * 255.0 - 1.0 ( float_abs - * 2.0 t 1.0 ) * 255.0 ( f_clamp - 1.0 * 2.0 t 0.0 1.0 ) )
                ( __dot out k c )
                // the same land with the sun on it
                : i x % k w
                : f here y
                : f dx ? & > x 0 < x - w 1 - # f ( vec_at [f32] . land height - k 1 ) # f ( vec_at [f32] . land height + k 1 ) 0.0
                : f dy ? & >= k w < k * w - . o h 1 - # f ( vec_at [f32] . land height - k w ) # f ( vec_at [f32] . land height + k w ) 0.0
                : V3 m ( v3_unit ( v3 * 1.6 dx 4.0 * 1.6 dy ) )
                : f light ( f_clamp ( v3_dot m ( v3_unit ( v3 -0.6 0.7 -0.5 ) ) ) 0.0 1.0 )
                ( __dot out + k * w . o h ? wet ( v3 90.0 160.0 220.0 ) ( v3_all * 255.0 light ) )
                = k + k 1
            }
            ? ( image_save_png ( string_data ( vec_at [String] args 1 ) ) out ) {} { ( nurl_eprintln `topomap: the picture could not be written` ) ^ 1 }
            : ~ Image seen ( image_new w . o h 3 )
            = k 0
            ~ < k * w . o h {
                // (a contour whose sides are not a step apart is red, and blue is where regions meet without one)
                : i on # i ( vec_at [u] . co on k )
                : i x % k w
                : i y / k w
                : ~ i lo 1000000
                : ~ i hi -1
                : ~ b meets F
                : i me # i ( vec_at [i32] . lv of k )
                : ~ i d 0
                ~ < d 8 {
                    : i a + x ( _dx d )
                    : i b2 + y ( _dy d )
                    ? ( _in w . o h a b2 ) {
                        : i r # i ( vec_at [i32] . lv of + * b2 w a )
                        ? >= r 0 { : i v ( vec_at [i] . lv level r ) ? < v lo { = lo v } {} ? > v hi { = hi v } {} ? & & >= me 0 != r me != v ( vec_at [i] . lv level me ) { = meets T } {} } {}
                    } {}
                    = d + d 1
                }
                : V3 ground ( v3_lerp ( v3_all 255.0 ) ( __ground_shade # i ( vec_at [u] . o ground k ) ) 0.5 )
                ( __dot seen k ? > on 0 ? | < hi 0 == - hi lo 1 ( v3 150.0 130.0 110.0 ) ? == hi lo ( v3 255.0 0.0 200.0 ) ( v3 255.0 0.0 0.0 ) ? meets ( v3 0.0 60.0 255.0 ) ground )
                = k + k 1
            }
            ~ a ways { : ( Vec V2 ) line . a line : ~ i j 1 ~ < j ( vec_len [V2] line ) { : V2 p ( vec_at [V2] line - j 1 ) : V2 q ( vec_at [V2] line j ) : ~ i e 0 ~ <= e 8 { : f t / # f e 8.0 ( __dot seen + * # i ( f_lerp . p y . q y t ) w # i ( f_lerp . p x . q x t ) ? . a main ( v3 220.0 0.0 0.0 ) ( v3 0.0 120.0 0.0 ) ) = e + e 1 } = j + j 1 } }
            ? > ( vec_len [String] args ) 2 { ? ( image_save_png ( string_data ( vec_at [String] args 2 ) ) seen ) {} { ( nurl_eprintln `topomap: the picture could not be written` ) ^ 1 } } {}
            ^ 0
        }
    }
}

@ __ink_shade i k → V3 { ^ ?? k { 1 → ( v3 200.0 60.0 0.0 ) 2 → ( v3 0.0 0.0 0.0 ) 3 → ( v3 0.0 0.0 255.0 ) 4 → ( v3 255.0 0.0 0.0 ) 5 → ( v3 200.0 0.0 255.0 ) _ → ( v3 120.0 200.0 0.0 ) } }

@ __ground_shade i k → V3 { ^ ?? k { 0 → ( v3 255.0 255.0 255.0 ) 1 → ( v3 0.0 200.0 255.0 ) 2 → ( v3 150.0 220.0 200.0 ) 3 → ( v3 215.0 245.0 235.0 ) 4 → ( v3 170.0 160.0 170.0 ) 5 → ( v3 255.0 200.0 100.0 ) 6 → ( v3 190.0 170.0 60.0 ) 7 → ( v3 220.0 250.0 130.0 ) _ → ( v3 245.0 235.0 190.0 ) } }

@ __dot inout Image im i k V3 c → v { ( vec_put [u] . im data * 3 k # u # i . c x ) ( vec_put [u] . im data + * 3 k 1 # u # i . c y ) ( vec_put [u] . im data + * 3 k 2 # u # i . c z ) }

// Each water: its middle, how large it is, and how high.
@ __tell_lakes MapLand l → v {
    : ~ ( Vec u ) left ( vec_zeroed [u] * . l w . l h )
    : ~ i k 0
    ~ < k * . l w . l h { ? > # f ( vec_at [f32] . l water k ) 0.0 { ( vec_put [u] left k # u 1 ) } {} = k + k 1 }
    = k 0
    ~ < k * . l w . l h {
        ? == # i ( vec_at [u] left k ) 1 {
            : ~ ( Vec i ) all ( vec_new [i] )
            ( vec_push [i] all k ) ( vec_put [u] left k # u 0 )
            : ~ i q 0
            : ~ i sx 0
            : ~ i sy 0
            ~ < q ( vec_len [i] all ) {
                : i c ( vec_at [i] all q )
                = sx + sx % c . l w = sy + sy / c . l w
                : ~ i d 0
                ~ < d 8 { : i x + % c . l w ( _dx d ) : i y + / c . l w ( _dy d ) ? ( _in . l w . l h x y ) { : i e + * y . l w x ? == # i ( vec_at [u] left e ) 1 { ( vec_put [u] left e # u 0 ) ( vec_push [i] all e ) } {} } {} = d + d 1 }
                = q + q 1
            }
            : i n ( vec_len [i] all )
            ? > n 60 { : ~ String s2 ( string_from `water ` ) ( string_push_int s2 / sx n ) ( string_push_str s2 ` ` ) ( string_push_int s2 / sy n ) ( string_push_str s2 ` ` ) ( string_push_int s2 n ) ( string_push_str s2 ` ` ) ( string_push_float s2 # f ( vec_at [f32] . l water k ) ) ( nurl_println ( string_data s2 ) ) } {}
        } {}
        = k + k 1
    }
}
