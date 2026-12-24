// packages/recon-kit/tests/views.nu — the pictures views.nu hands out, held
// against a full decode of the same video.
//
//   views <video> <dir>            (views_test.sh makes the videos)
//   views <video> <dir> written    one that ffmpeg has to decode
//   views <mkv> <dir> told <avi>   what files say of their lengths
//   views <video> <dir> odd        an MP4 of Motion JPEG that gets damaged, and
//                                  one that claims to be endless

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `deps/image/src/core.nu`
$ `deps/video/src/video.nu`
$ `deps/video/src/writer.nu`
$ `src/sharp.nu`
$ `src/views.nu`

: Tally { i bad }

@ check inout Tally t b right s what → v {
    ( nurl_print ? right `  ok   ` `  FAIL ` ) ( nurl_print what ) ( nurl_print `\n` )
    ? ! right { = . t bad + . t bad 1 } {}
}

@ print_of Image im → String { ^ ( md5_hex . im data ) }

// Every picture of the views, by checksum.
@ all_of inout RkViews v → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ b more T
    ~ more {
        ?? ( rv_next v ) {
            F e → { ( nurl_print ( string_data e ) ) ( nurl_print `\n` ) = more F }
            T got → { ?? got { F → { = more F } T im → { ( vec_push [String] out ( print_of im ) ) } } }
        }
    }
    ^ out
}

// What there is to choose from: pts, sharpness and picture of each frame a
// decode hands out.
: Seen { ( Vec i ) pts ( Vec f ) sharp ( Vec String ) image }

@ look s path i spread i fps i side → Seen {
    : Seen all @ Seen { ( vec_new [i] ) ( vec_new [f] ) ( vec_new [String] ) }
    ?? ( vid_open path ) {
        F _ → {}
        T r0 → {
            : ~ VidReader r r0
            ? > spread 0 { ?? ( vid_spread r spread ) { T _ → {} F _ → {} } } {}
            ? > fps 0 { ?? ( vid_rate r fps 1 ) { T _ → {} F _ → {} } } {}
            : ~ b more T
            ~ more {
                ?? ( vid_next r ) {
                    F _ → { = more F }
                    T got → {
                        ?? got {
                            F → { = more F }
                            T f → {
                                : i w ? > . f width 320 320 . f width
                                : i h / * . f height w . f width
                                : ( Vec u ) luma ( vid_frame_luma f w h )
                                : ( Vec f ) grey ( vec_with_cap [f] * w h )
                                : ~ i k 0
                                ~ < k * w h { ( vec_push [f] grey # f # i ( vec_at [u] luma k ) ) = k + k 1 }
                                ( vec_push [i] . all pts . f pts )
                                ( vec_push [f] . all sharp ( sh_measure ( slice_from_vec [f] grey ) w h ) )
                                ( vec_push [String] . all image ( print_of ( vid_frame_image f side ) ) )
                            }
                        }
                    }
                }
            }
        }
    }
    ^ all
}

@ same ( Vec String ) a ( Vec String ) b → b {
    ? != ( vec_len [String] a ) ( vec_len [String] b ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [String] a ) {
        ? != 0 ( nurl_str_cmp ( string_data ( vec_at [String] a k ) ) ( string_data ( vec_at [String] b k ) ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The sharpest of each of `n` equal parts of the video, from those looked at.
@ best_of Seen all i start i length i n → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i part 0
    ~ < part n {
        : ~ i best -1
        : ~ i k 0
        ~ < k ( vec_len [i] . all pts ) {
            ? == part / * - ( vec_at [i] . all pts k ) start n length {
                ? | < best 0 > ( vec_at [f] . all sharp k ) ( vec_at [f] . all sharp best ) { = best k } {}
            } {}
            = k + k 1
        }
        ? >= best 0 { ( vec_push [String] out ( string_from ( string_data ( vec_at [String] . all image best ) ) ) ) } {}
        = part + part 1
    }
    ^ out
}

@ views_of s path RkWant want s dir → RkViews {
    ^ ?? ( rv_open path want dir 0 ) {
        T v → v
        F e → {
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ( rv_files ( vec_new [String] ) )
        }
    }
}

// A Matroska file does not say how many frames it has, an AVI may say too few.
@ told inout Tally t s mkv s avi s dir → v {
    : ~ RkViews all ( views_of mkv @ RkWant { 0 0 0 1 0 } dir )
    : i n ( vec_len [String] ( all_of all ) )
    ( check t & == RV_UNTOLD ( rv_count all ) == n ( vec_len [String] . ( look mkv 0 0 0 ) image ) `every frame of a file that does not say how many` )
    : ( Vec u ) clip ?? ( read_file_bytes avi ) { T b → b F _ → ( vec_new [u] ) }
    : String changed ( string_from avi )
    ( string_push_str changed `.short.avi` )
    ( vec_put [u] clip + ( behind clip `strh` 0 ) 36 # u 2 )
    ?? ( write_file_bytes ( string_data changed ) clip ) { T _ → {} F _ → {} }
    : ~ RkViews short ( views_of ( string_data changed ) @ RkWant { 0 0 0 1 0 } dir )
    ( check t & == 2 ( rv_count short ) == 2 ( vec_len [String] ( all_of short ) ) `no more than an AVI promises` )
    ( check t > ( string_len ( rv_trouble short ) ) 0 `and that there were more is said` )
}

// A clock of 5/3 ticks a second: rounded to whole ones, 60 seconds of it at
// one frame a second would be 50.
@ slow_clock inout Tally t s dir → v {
    : String path ( string_from dir )
    ( string_push_str path `.slow.mp4` )
    ?? ( vid_writer ( string_data path ) 16 16 5 3 80 ) {
        F _ → { ( check t F `(a video is written)` ) }
        T w0 → {
            : ~ VidWriter w w0
            : ~ i k 0
            ~ < k 100 {
                : ( Vec u ) px ( vec_new [u] )
                ~ < ( vec_len [u] px ) 768 { ( vec_push [u] px # u * 2 k ) }
                ?? ( vid_write w ( image_of 16 16 3 px ) ) { T _ → {} F _ → { ( check t F `(a picture is written)` ) } }
                = k + k 1
            }
            ( check t ?? ( vid_writer_finish w ) { T n → == n 100 F _ → F } `(a video is written)` )
        }
    }
    : ~ RkViews v ( views_of ( string_data path ) @ RkWant { 0 1 0 1 0 } dir )
    : i n ( vec_len [String] ( all_of v ) )
    ( check t & == n ( vec_len [String] . ( look ( string_data path ) 0 1 0 ) image ) >= n 60 `one frame a second for all of a minute` )
    ( check t == 0 ( string_len ( rv_trouble v ) ) `and none is left out` )
}

// Of a video that went through ffmpeg: the views that were asked for, out of
// the files in `dir`.
@ written inout Tally t s path s dir → v {
    : ~ RkViews v ( views_of path @ RkWant { 4 0 0 1 64 } dir )
    ( check t == 4 ( vec_len [String] ( all_of v ) ) `four views out of the files ffmpeg wrote` )
    : String name ( rv_name v )
    ( check t != 0 ( nurl_str_starts ( string_data name ) dir ) `and they say which` )
    : ~ RkViews all ( views_of path @ RkWant { 0 5 0 0 0 } dir )
    : i n ( vec_len [String] ( all_of all ) )
    ( check t & > n 8 < n 13 `five a second, with a stride of 0` )
}

// The byte behind the `skip`-th `name` in a file.
@ behind ( Vec u ) d s name i skip → i {
    : ( Vec u ) what ( bytes_from_str name )
    : ~ i left skip
    : ~ i k 0
    ~ <= + k 4 ( vec_len [u] d ) {
        ? & & == ( vec_at [u] d k ) ( vec_at [u] what 0 ) == ( vec_at [u] d + k 1 ) ( vec_at [u] what 1 ) & == ( vec_at [u] d + k 2 ) ( vec_at [u] what 2 ) == ( vec_at [u] d + k 3 ) ( vec_at [u] what 3 ) {
            ? == left 0 { ^ + k 4 } {}
            = left - left 1
        } {}
        = k + k 1
    }
    ^ 0
}

@ odd inout Tally t s path s dir → v {
    : ( Vec u ) clip ?? ( read_file_bytes path ) { T b → b F _ → ( vec_new [u] ) }
    : String changed ( string_from path )
    ( string_push_str changed `.odd.mp4` )
    // the track's length, 64 bits' worth where it has 32: all but endless
    : i at + ( behind clip `mdhd` 0 ) 16
    : ( Vec u ) endless ( vec_clone [u] clip )
    : ~ i k 0
    ~ < k 4 { ( vec_put [u] endless + at k # u ? == k 0 127 255 ) = k + k 1 }
    ?? ( write_file_bytes ( string_data changed ) endless ) { T _ → {} F _ → {} }
    : ~ RkViews long ( views_of ( string_data changed ) @ RkWant { 0 5 0 0 0 } dir )
    ( check t & > ( rv_count long ) 0 <= ( rv_count long ) 2000000000 `a claimed length is no promise without end` )
    ( check t > ( vec_len [String] ( all_of long ) ) 0 `its pictures come, with a stride of 0 as well` )
    // asked for with numbers that mean nothing
    : ~ RkViews less ( views_of path @ RkWant { -3 0 -1 -2 -5 } dir )
    ( check t == ( vec_len [String] ( all_of less ) ) ( vec_len [String] . ( look path 0 0 0 ) image ) `negative numbers ask for every frame` )
    // a file that is no image, in front of one that is
    : ( Vec String ) files ( vec_new [String] )
    ( vec_push [String] files ( string_from path ) )
    : String good ( string_from path )
    ( string_push_str good `.ppm` )
    ? ! ( image_save_ppm ( string_data good ) ( image_of 1 1 3 ( bytes_from_str `abc` ) ) ) { ( check t F `(an image is written)` ) } {}
    ( vec_push [String] files ( string_from ( string_data good ) ) )
    : ~ RkViews two ( rv_files files )
    ( check t ?? ( rv_peek two ) { T _ → F F _ → T } `looking ahead at a file that is no image` )
    ( check t ?? ( rv_next two ) { T _ → F F _ → T } `does not make the next one the first` )
    // a picture in the middle is none any more
    : i jpeg - ( behind clip `JFIF` 3 ) 10
    ? > jpeg 0 { ( vec_put [u] clip jpeg 0 ) ( vec_put [u] clip + jpeg 1 0 ) } {}
    ?? ( write_file_bytes ( string_data changed ) clip ) { T _ → {} F _ → {} }
    : ~ RkViews hurt ( views_of ( string_data changed ) @ RkWant { 0 0 0 1 0 } dir )
    : i n ( vec_len [String] ( all_of hurt ) )
    ( check t & > n 0 == + n 1 ( rv_count hurt ) `of a damaged video all but that picture come` )
    ( check t > ( string_len ( rv_trouble hurt ) ) 0 `and what is wrong is said` )
}

@ main → i {
    : s path ( nurl_argv 1 )
    : s dir ( nurl_argv 2 )
    : ~ Tally t @ Tally { 0 }
    ? & > ( nurl_argc ) 3 != 0 ( nurl_str_eq ( nurl_argv 3 ) `odd` ) { ( odd t path dir ) ^ ? == . t bad 0 0 1 } {}
    ? & > ( nurl_argc ) 4 != 0 ( nurl_str_eq ( nurl_argv 3 ) `told` ) { ( told t path ( nurl_argv 4 ) dir ) ( slow_clock t dir ) ^ ? == . t bad 0 0 1 } {}
    ? > ( nurl_argc ) 3 { ( written t path dir ) ^ ? == . t bad 0 0 1 } {}
    : ~ i start 0
    : ~ i length 1
    ?? ( vid_open path ) {
        T r0 → {
            : ~ VidReader r r0
            : VidStream f ( vid_info r )
            = start . f start
            ?? ( vid_length r ) { T n → { = length n } F _ → {} }
        }
        F _ → {}
    }
    // the sharpest of three for each of 4 views
    : ~ RkViews v ( views_of path @ RkWant { 4 0 0 1 64 } dir )
    ( check t == 4 ( rv_count v ) `four views are promised` )
    : ( Vec String ) got ( all_of v )
    ( check t ( same got ( best_of ( look path 12 0 64 ) start length 4 ) ) `each is the sharpest of its part of the video` )
    // a rate, and every frame of it
    : ~ RkViews at_rate ( views_of path @ RkWant { 0 5 0 1 0 } dir )
    : Seen five ( look path 0 5 0 )
    : ( Vec String ) rate_got ( all_of at_rate )
    ( check t ( same rate_got . five image ) `five frames a second are the reader's, at full size` )
    ( check t >= ( rv_count at_rate ) ( vec_len [String] rate_got ) `no more come than were promised` )
    // no further than so many, and every second one
    : ~ RkViews some ( views_of path @ RkWant { 0 5 3 2 0 } dir )
    : ( Vec String ) some_got ( all_of some )
    : ( Vec String ) want ( vec_new [String] )
    ( vec_push [String] want ( string_from ( string_data ( vec_at [String] . five image 0 ) ) ) )
    ( vec_push [String] want ( string_from ( string_data ( vec_at [String] . five image 2 ) ) ) )
    ( check t ( same some_got want ) `the first three, and every second of those` )
    // looking ahead takes nothing away
    : ~ RkViews peeked ( views_of path @ RkWant { 0 5 0 1 0 } dir )
    ?? ( rv_peek peeked ) {
        T first → { ( check t ?? first { T im → == 0 ( nurl_str_cmp ( string_data ( print_of im ) ) ( string_data ( vec_at [String] . five image 0 ) ) ) F → F } `the first one, seen ahead` ) }
        F _ → { ( check t F `the first one, seen ahead` ) }
    }
    ( check t ( same ( all_of peeked ) . five image ) `and all of them after that` )
    ^ ? == . t bad 0 0 1
}
