// topomap — a map's picture on the command line: what was read out of it, as pictures.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `topomap.nu`
$ `figures.nu`
$ `marks.nu`

@ main → i {
    : ArgParser ap ( args_new `topomap` `the land out of the picture of a map` )
    ? & ( args_parse_argv ap ) > ( args_positional_count ap ) 1 {} { ( nurl_eprintln `topomap PICTURE OUT.png` ) ^ 1 }
    : ( Vec String ) args ( args_positionals ap )
    : String path ( string_clone ( vec_at [String] args 0 ) )
    ?? ( image_load ( string_data path ) ) {
        F → { ( nurl_eprintln ( image_error ) ) ^ 1 }
        T im → {
            : s why ( topo_refuses im )
            ? > ( nurl_str_len why ) 0 { ( nurl_eprintln why ) ^ 1 } {}
            : MapInks dots ( inks_of im )
            : Cliffs cliffs0 ( cliffs_seen im dots )
            : ( Vec MapWay ) ways ( ways_of dots cliffs0 )
            : ( Vec Figure ) figures ( figures_of dots )
            ~ g figures { : ~ String s3 ( string_from `figure ` ) ( string_push_int s3 # i . g x ) ( string_push_str s3 ` ` ) ( string_push_int s3 # i . g y ) ( string_push_str s3 ` ` ) ( string_push_float s3 . g value ) ( nurl_println ( string_data s3 ) ) }
            : ( Vec MapMark ) marks ( marks_of dots )
            ~ g marks { : ~ String s3 ( string_from ? == . g kind MARK_STONE `stone ` `stones ` ) ( string_push_int s3 # i . g x ) ( string_push_str s3 ` ` ) ( string_push_int s3 # i . g y ) ( nurl_println ( string_data s3 ) ) }
            : i km # i ( places_a_kilometre dots )
            : MapInks o ? > * . dots w . dots h FINE_MOST dots ( inks_finer dots )
            : Cliffs cliffs ( cliffs_finer cliffs0 . o fine )
            : MapContours co ( contours_of o cliffs )
            : MapLevels lv ( levels_of o co cliffs figures 5.0 )
            : MapLand land ( land_of o co lv cliffs 5.0 80.0 4.75 )
            : ~ String told ( string_new )
            ( string_push_str told `contours ` ) ( string_push_int told ( vec_len [MapLine] . co lines ) ) ( string_push_str told `, joins ` ) ( string_push_int told ( vec_len [MapJoin] . co joins ) )
            ( string_push_str told `, dots a kilometre ` ) ( string_push_int told km ) ( string_push_str told `, ways ` ) ( string_push_int told ( vec_len [MapWay] ways ) )
            ( string_push_str told `, teeth of cliffs ` ) ( string_push_int told . cliffs teeth )
            ( string_push_str told `, thick one in ` ) ( string_push_int told . lv every ) ( string_push_str told `, torn per mille ` ) ( string_push_int told # i * 1000.0 . lv torn )
            ( nurl_println ( string_data told ) )
            // (a walk along one row, if asked for: each line met, its level, width and length)
            ? > ( vec_len [String] args ) 4 {
                : i row ( nurl_str_to_int ( string_data ( vec_at [String] args 4 ) ) )
                ? | < row 0 >= row . im height { ( nurl_eprintln `topomap: the picture has no such row` ) ^ 1 } {}
                : ~ i q * * row . o fine . o w
                : i end + q . o w
                : ~ i was -9
                ~ < q end {
                    : i l # i ( vec_at [i32] . co of q )
                    : i in # i ( vec_at [i32] . lv water q )
                    : i r ? >= in 0 + in ( vec_len [MapLine] . co lines ) l
                    ? & != r was != r -1 {
                        : ~ String s4 ( string_from `at ` )
                        ( string_push_int s4 / % q . o w . o fine )
                        ( string_push_str s4 ` line ` ) ( string_push_int s4 r )
                        ? >= r 0 { ( string_push_str s4 ` level ` ) ( string_push_int s4 + . lv lowest ( vec_at [i] . lv level r ) ) } {}
                        ? >= l 0 { : MapLine m ( vec_at [MapLine] . co lines l ) ( string_push_str s4 ` wide ` ) ( string_push_float s4 . m wide ) ( string_push_str s4 ` long ` ) ( string_push_int s4 . m long ) ? . m ring { ( string_push_str s4 ` ring` ) } {} } {}
                        ( nurl_println ( string_data s4 ) )
                    } {}
                    = was r
                    = q + q 1
                }
            } {}
            ( __tell_lakes land . o fine )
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
                : V3 c ? wet ( v3 40.0 140.0 230.0 ) ? >= # i ( vec_at [i32] . co of k ) 0 ( v3 60.0 30.0 10.0 ) ( v3 * 255.0 ( f_clamp * 2.0 t 0.0 1.0 ) * 255.0 - 1.0 ( float_abs - * 2.0 t 1.0 ) * 255.0 ( f_clamp - 1.0 * 2.0 t 0.0 1.0 ) )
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
                // (each contour by how high it is: the fifth ones dark)
                : i on # i ( vec_at [i32] . co of k )
                : V3 ground ( v3_lerp ( v3_all 255.0 ) ( __ground_shade # i ( vec_at [u] . o ground k ) ) 0.5 )
                ( __dot seen k ? == on -3 ( v3_zero ) ? == on -2 ( v3 255.0 0.0 200.0 ) ? >= on 0 ( __level_shade + . lv lowest ( vec_at [i] . lv level on ) ) ground )
                = k + k 1
            }
            ~ a ways { : ( Vec V2 ) line . a line : ~ i j 1 ~ < j ( vec_len [V2] line ) { : V2 p ( vec_at [V2] line - j 1 ) : V2 q ( vec_at [V2] line j ) : ~ i e 0 ~ <= e 8 { : f t / # f e 8.0 ( __dot seen + * . o fine * # i ( f_lerp . p y . q y t ) w * . o fine # i ( f_lerp . p x . q x t ) ? . a main ( v3 220.0 0.0 0.0 ) ( v3 0.0 120.0 0.0 ) ) = e + e 1 } = j + j 1 } }
            // (the levels as numbers, for whoever wants to go on with them)
            ? > ( vec_len [String] args ) 3 { : ~ String raw ( string_new ) = k 0 ~ < k * w . o h { ( string_push_int raw # i * 10.0 # f ( vec_at [f32] . land height k ) ) ( string_push_char raw ? == % + k 1 w 0 10 32 ) = k + k 1 } : b written ?? ( write_file ( string_data ( vec_at [String] args 3 ) ) ( string_data raw ) ) { T _ → T F _ → F } ? written {} { ( nurl_eprintln `topomap: the heights could not be written` ) ^ 1 } } {}
            ? > ( vec_len [String] args ) 2 { ? ( image_save_png ( string_data ( vec_at [String] args 2 ) ) seen ) {} { ( nurl_eprintln `topomap: the picture could not be written` ) ^ 1 } } {}
            ^ 0
        }
    }
}

@ __ink_shade i k → V3 { ^ ?? k { 1 → ( v3 200.0 60.0 0.0 ) 2 → ( v3 0.0 0.0 0.0 ) 3 → ( v3 0.0 0.0 255.0 ) 4 → ( v3 255.0 0.0 0.0 ) 5 → ( v3 200.0 0.0 255.0 ) _ → ( v3 120.0 200.0 0.0 ) } }

// Ten hues that come round again every fifty metres.
@ __level_shade i l → V3 { : f a * 0.6283185307 # f l ^ ( v3 + 120.0 * 120.0 ( float_cos a ) + 110.0 * 110.0 ( float_cos - a 2.1 ) + 120.0 * 120.0 ( float_cos - a 4.2 ) ) }

@ __ground_shade i k → V3 { ^ ?? k { 0 → ( v3 255.0 255.0 255.0 ) 1 → ( v3 0.0 200.0 255.0 ) 2 → ( v3 150.0 220.0 200.0 ) 3 → ( v3 215.0 245.0 235.0 ) 4 → ( v3 170.0 160.0 170.0 ) 5 → ( v3 255.0 200.0 100.0 ) 6 → ( v3 190.0 170.0 60.0 ) 7 → ( v3 220.0 250.0 130.0 ) _ → ( v3 245.0 235.0 190.0 ) } }

@ __dot inout Image im i k V3 c → v { ( vec_put [u] . im data * 3 k # u # i . c x ) ( vec_put [u] . im data + * 3 k 1 # u # i . c y ) ( vec_put [u] . im data + * 3 k 2 # u # i . c z ) }

// Each water: its middle, how large it is, and how high.
@ __tell_lakes MapLand l i fine → v {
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
            ? > n * 60 * fine fine { : ~ String s2 ( string_from `water ` ) ( string_push_int s2 / sx * n fine ) ( string_push_str s2 ` ` ) ( string_push_int s2 / sy * n fine ) ( string_push_str s2 ` ` ) ( string_push_int s2 / n * fine fine ) ( string_push_str s2 ` ` ) ( string_push_float s2 # f ( vec_at [f32] . l water k ) ) ( nurl_println ( string_data s2 ) ) } {}
        } {}
        = k + k 1
    }
}
