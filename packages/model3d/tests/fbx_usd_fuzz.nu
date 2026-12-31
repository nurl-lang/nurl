// tests/fbx_usd_fuzz.nu — damaged FBX and USD files: each round changes a few
// bytes of a good file where they matter (counts, offsets, kinds, numbers,
// braces), reads it, and poses what comes out.
//
//   fbx_usd_fuzz file rounds seed [keep]
//
// A panic or a sanitizer's finding ends the run; a round that takes long is
// told with its number. `keep` names a file that gets each round's bytes before
// they are read: what is in it after a crash is what crashed.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `src/files.nu`
$ `src/fbx.nu`
$ `src/usd.nu`
$ `src/usd_write.nu`

: Dice { u64 x }

@ roll inout Dice d i n → i {
    = . d x ^^ . d x << . d x 13
    = . d x ^^ . d x >> . d x 7
    = . d x ^^ . d x << . d x 17
    ^ # i % >> . d x 1 # u64 ? < n 1 1 n
}

// Numbers that readers trip over.
@ nasty inout Dice d → i {
    ^ ?? ( roll d 14 ) {
        0 → 0
        1 → -1
        2 → 1
        3 → 0x7FFFFFFF
        4 → 0x80000000
        5 → 0xFFFFFFFF
        6 → 0x7FFFFFFFFFFFFFFF
        7 → - 0 9223372036854775807
        8 → 0x100000000
        9 → 65535
        10 → 0x20000000
        11 → ( roll d 256 )
        12 → ( roll d 65536 )
        _ → - ( roll d 16 ) 8
    }
}

// Where in a binary FBX file the heads of records and arrays stand.
@ fbx_places ( Slice u ) b → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ FbState e ( fb_state b )
    : FbDoc d ( fb_parse b e )
    ? . d ascii { ^ out } {}
    : i head ? >= . d version 7500 25 13
    ~ r . d recs { ? > . r name 0 { ( vec_push [i] out - . r name head ) } {} }
    ~ p . d props { ? > . p a 27 { ( vec_push [i] out - . p a 13 ) ( vec_push [i] out - . p a 4 ) } {} }
    ^ out
}

// …and in a crate file its head, its table of contents and where each table
// starts, with the counts and lengths there.
@ usd_places ( Slice u ) b → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? ( us_is_crate b ) {} { ^ out }
    : i toc ( slice_u64_le b 16 )
    ( vec_push [i] out 8 )
    : ~ i k 0
    ~ < k 6 {
        : i e + + toc 8 * 32 k
        ? <= + e 32 ( slice_len [u] b ) {
            ( vec_push [i] out e ) ( vec_push [i] out + e 16 )
            : i at ( slice_u64_le b + e 16 )
            : ~ i j 0
            ~ < j 8 { ( vec_push [i] out + at * 8 j ) = j + j 1 }
        } {}
        = k + k 1
    }
    // the values between the head and the first table
    ~ < k 200 { ( vec_push [i] out + 88 * 4 k ) = k + k 1 }
    ^ out
}

@ is_text ( Slice u ) b → b {
    : ~ i k 0
    ~ & < k 512 < k ( slice_len [u] b ) { ? == 0 ( slice_byte b k ) { ^ F } {} = k + k 1 }
    ^ T
}

@ damaged ( Slice u ) b ( Vec i ) places b text inout Dice d → ( Vec u ) {
    : ( Vec u ) v ( slice_to_vec [u] b )
    : ~ i times + 1 ( roll d 4 )
    ~ > times 0 {
        : i n ( vec_len [u] v )
        ? < n 16 { ^ v } {}
        : i np ( vec_len [i] places )
        : i at ? & > np 0 > ( roll d 4 ) 0 ( __near ( vec_at [i] places ( roll d np ) ) n d ) ( roll d - n 8 )
        : ( Slice u ) s ( slice_from_vec [u] v )
        ?? ( roll d ? text 9 7 ) {
            0 → { ( slice_put [u] s at # u ( roll d 256 ) ) }
            1 → { ( slice_put [u] s at ^^ ( slice_at [u] s at ) # u << 1 ( roll d 8 ) ) }
            2 → { ( slice_put_u32_le s at ( nasty d ) ) }
            3 → { ( slice_put_u64_le s at ( nasty d ) ) }
            4 → { : b _t ( vec_truncate [u] v + 8 ( roll d - n 8 ) ) }
            5 → {
                // a stretch copied over another
                : i m + 1 ( roll d 64 )
                : i from ( roll d n )
                : ~ i k 0
                ~ & & < k m < + from k n < + at k n { ( slice_put [u] s + at k ( slice_at [u] s + from k ) ) = k + k 1 }
            }
            6 → {
                : ~ i m + 1 ( roll d 12 )
                ~ & > m 0 < at ( vec_len [u] v ) { : ?u _r ( vec_remove [u] v at ) = m - m 1 }
            }
            _ → {
                // the next number or word of a text
                : ~ i k at
                ~ & < k n ! & >= ( slice_byte s k ) 48 <= ( slice_byte s k ) 57 { = k + k 1 }
                : String w ?? ( roll d 7 ) {
                    0 → ( string_from `99999999999` ) 1 → ( string_from `-1` ) 2 → ( string_from `1e309` ) 3 → ( string_from `{` )
                    4 → ( string_from `}` ) 5 → ( string_from `"` ) _ → ( string_from `0` )
                }
                : ~ i j 0
                ~ < j ( string_len w ) { : b _i ( vec_insert [u] v ? < + k j n + k j n # u ( string_get w j ) ) = j + j 1 }
            }
        }
        = times - times 1
    }
    ^ v
}

@ __near i at i n inout Dice d → i {
    : i x + at ( roll d 16 )
    ^ ? < x - n 8 ? < x 0 0 x - n 8
}

@ use Scene sc → i {
    : String bad ( scene_problem sc )
    ? > ( string_len bad ) 0 { ( nurl_print `a scene with a problem: ` ) ( nurl_println ( string_data bad ) ) ^ 1 } {}
    : Pose p ( pose_at sc ? > ( vec_len [Anim] . sc anims ) 0 0 -1 0.4 )
    : ~ i k 0
    : ~ f sum 0.0
    ?? ( usda_write sc `textures/` ) { T text → { = sum + sum # f ( string_len text ) } F _ → {} }
    ~ & < k ( vec_len [SceneNode] . sc nodes ) < k 50 {
        : i m . ( vec_at [SceneNode] . sc nodes k ) mesh
        ? >= m 0 {
            : ~ i j 0
            ~ & < j ( vec_len [Part] . ( vec_at [Mesh] . sc meshes m ) parts ) < j 4 {
                : Part q ( pose_part sc p k j )
                = sum + sum # f ( part_vertices q )
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ^ 0
}

@ main → i {
    : String path ( string_adopt ( nurl_argv_get 1 ) )
    : i rounds ( nurl_str_to_int ( nurl_argv_get 2 ) )
    : ~ Dice d @ Dice { # u64 + 88172645463325252 * 7919 ( nurl_str_to_int ( nurl_argv_get 3 ) ) }
    : ~ ( Vec u ) bytes ( vec_new [u] )
    ?? ( read_file_bytes ( string_data path ) ) {
        T b → { = bytes b }
        F _ → { ( nurl_eprint `cannot read ` ) ( nurl_eprintln ( string_data path ) ) ^ 2 }
    }
    : ( Slice u ) b ( slice_from_vec [u] bytes )
    : b fbx ( string_ends_with ( string_to_lower path ) `.fbx` )
    : ( Vec i ) places ? fbx ( fbx_places b ) ( usd_places b )
    : b text ( is_text b )
    : Around around ( around_dir ( string_data ( path_dirname ( string_data path ) ) ) )
    : String keep ( string_adopt ( nurl_argv_get 4 ) )
    : ~ i good 0
    : ~ i k 0
    ~ < k rounds {
        ( nurl_eprint ( string_data path ) ) ( nurl_eprint ` round ` ) ( nurl_eprintln ( nurl_str_int k ) )
        : ( Vec u ) v ( damaged b places text d )
        ? > ( string_len keep ) 0 { ?? ( write_file_bytes ( string_data keep ) v ) { T _ → {} F _ → { ^ 1 } } } {}
        : i t0 ( monotonic_ns )
        ?? ? fbx ( fbx_read ( slice_from_vec [u] v ) around ) ( usd_read ( slice_from_vec [u] v ) around ) {
            T sc → { = good + good 1 ? != 0 ( use sc ) { ( nurl_println ( nurl_str_int k ) ) ^ 1 } {} }
            F _ → {}
        }
        : i ms / - ( monotonic_ns ) t0 1000000
        ? > ms 1500 { ( nurl_print `slow: round ` ) ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` ms ` ) ( nurl_println ( nurl_str_int ms ) ) } {}
        = k + k 1
    }
    ( nurl_print ( nurl_str_int good ) ) ( nurl_print ` of ` ) ( nurl_print ( nurl_str_int rounds ) ) ( nurl_println ` rounds gave a scene` )
    ^ 0
}
