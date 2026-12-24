// packages/recon-kit/src/views.nu — the pictures a reconstruction is made
// of, one after another, from image files or straight out of a video.
//
//   ( rv_files paths )              → RkViews           image files, in order
//   ( rv_video path want )          → !RkViews String   a video the video package
//                                                       decodes itself
//   ( rv_open path want dir verbose ) → !RkViews String that, or the frames
//                                                       ffmpeg writes to `dir`
//   ( rv_count v )                  → i                 at most so many come;
//                                                       RV_UNTOLD where the file
//                                                       does not say
//   ( rv_peek v )                   → !?Image String    the next one, which stays
//   ( rv_next v )                   → !?Image String    the next one; F after the last
//   ( rv_name v )                   → String            what the last one was
//   ( rv_trouble v )                → String            what was wrong on the way,
//                                                       empty when nothing was
//
// A video's frames never become files, and only one stretch of it is in
// memory at a time. Of each stretch the sharpest frame is taken (sharp.nu):
// the candidates are measured on their brightness as decoded, and only the
// one that is kept becomes a picture, upright.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/ops.nu`
$ `deps/image/src/image.nu`
$ `deps/video/src/video.nu`
$ `sharp.nu`

// What to take from a video.
: RkWant {
    i views  // at most so many, spread over all of it; 0 for every one
    i fps  // look at so many frames a second; 0 for three a view
    i first  // no further than so many of those; 0 for all
    i stride  // and at every stride-th of them, 1 for each
    i side  // the longest side of a picture; 0 for the video's own
}

// What was asked for, in numbers that mean something.
@ __rv_sane RkWant w → RkWant {
    ^ @ RkWant {
        ? < . w views 0 0 . w views
        ? < . w fps 0 0 ? > . w fps 1000000 1000000 . w fps
        ? < . w first 0 0 . w first
        ? < . w stride 1 1 . w stride
        ? < . w side 0 0 . w side
    }
}

: i RV_UNTOLD 2000000000

// Where they come from.
% RkSource [T] {
    @ rk_source_next inout T self → !?Image String
    // the file, or the time in the video, of the one it gave last
    @ rk_source_name T self → String
    // what was wrong with the pictures so far, empty when nothing was
    @ rk_source_trouble T self → String
}

: RkViews {
    % RkSource from
    i count
    i given
    ? Image ahead  // peeked at
    String wrong  // the first error, which every later call gives again
    b full  // all that were promised came,
    b more  // and there was one more
}

// ── Image files ─────────────────────────────────────────────────────

: RkFiles { ( Vec String ) paths i at }

% RkSource RkFiles {
    @ rk_source_next inout RkFiles self → !?Image String {
        ? >= . self at ( vec_len [String] . self paths ) { ^ @ !?Image String { T @ ?Image { F } } } {}
        : s path ( string_data ( vec_at [String] . self paths . self at ) )
        = . self at + . self at 1
        ?? ( image_load path ) {
            T im → { ^ @ !?Image String { T @ ?Image { T im } } }
            F → {
                : String m ( string_from `cannot decode ` )
                ( string_push_str m path )
                ( string_push_str m ` — ` )
                ( string_push_str m ( image_error ) )
                ^ @ !?Image String { F m }
            }
        }
    }
    @ rk_source_name RkFiles self → String {
        ? == . self at 0 { ^ ( string_new ) } {}
        ^ ( string_from ( string_data ( vec_at [String] . self paths - . self at 1 ) ) )
    }
    // (one that is wrong is an error)
    @ rk_source_trouble RkFiles self → String { ^ ( string_new ) }
}

@ rv_files ( Vec String ) paths → RkViews {
    : ( Vec String ) own ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] paths ) {
        ( vec_push [String] own ( string_from ( string_data ( vec_at [String] paths k ) ) ) )
        = k + k 1
    }
    : %RkSource from ( dyn RkSource @ RkFiles { own 0 } )
    ^ @ RkViews { from k 0 @ ?Image { F } ( string_new ) F F }
}

// ── A video ─────────────────────────────────────────────────────────

: RkClip {
    VidReader r
    RkWant want
    i seen  // so many frames were looked at
    b picking  // the sharpest of each stretch
    i start
    i span  // how long the part of the video is that is looked at, in ticks
    ? VidFrame held  // came with the last stretch and belongs to the next
    i shown  // when the last one given is shown, in milliseconds
}

@ __rv_open s path RkWant want → !RkViews VideoErr {
    : ~ VidReader r \ ( vid_open path )
    : VidStream f ( vid_info r )
    : i length \ ( vid_length r )
    // so many frames will be looked at, or a few less
    : ~ i looked RV_UNTOLD
    ? > . want fps 0 {
        // in so many seconds, rounded, and the one at the start
        : i n ( vid_ts_scale length * . . f tb num . want fps . . f tb den )
        ? < n looked { = looked + n 1 } {}
        \ ( vid_rate r . want fps 1 )
    } {
        ? > . want views 0 {
            ? < . want views / looked 3 { = looked * 3 . want views } {}
            \ ( vid_spread r looked )
        } {}
    }
    ? & > . f packets 0 > looked . f packets { = looked . f packets } {}
    : ~ i span ? > length 0 length 1
    ? & > . want first 0 > looked . want first {
        = span ( vid_ts_scale span . want first looked )
        = looked . want first
    } {}
    = looked / + looked - . want stride 1 . want stride
    : b picking & > . want views 0 > looked . want views
    : i count ? picking . want views looked
    : %RkSource from ( dyn RkSource @ RkClip { r want 0 picking . f start ? > span 0 span 1 @ ?VidFrame { F } 0 } )
    ^ @ !RkViews VideoErr { T @ RkViews { from count 0 @ ?Image { F } ( string_new ) F F } }
}

// Fails with the reason where the video package has no decoder for what is
// in the file, or cannot read it.
@ rv_video s path RkWant want → !RkViews String {
    ?? ( __rv_open path ( __rv_sane want ) ) {
        F e → { ^ @ !RkViews String { F ( vid_err_text e ) } }
        T v → { ^ @ !RkViews String { T v } }
    }
}

// The next frame of the video that is to be looked at.
@ __rv_frame inout RkClip c → !?VidFrame VideoErr {
    ~ | == . . c want first 0 < . c seen . . c want first {
        : ?VidFrame got \ ( vid_next . c r )
        ? ?? got { T _ → == 0 % . c seen . . c want stride F → T } {
            = . c seen + . c seen 1
            ^ @ !?VidFrame VideoErr { T got }
        } {}
        = . c seen + . c seen 1
    }
    ^ @ !?VidFrame VideoErr { T @ ?VidFrame { F } }
}

// How sharp a frame is; one that was made up in part comes behind all
// others.
@ __rv_sharp VidFrame f → f {
    : i w ? > . f width 320 320 . f width
    : ~ i h / * . f height w . f width
    ? | < w 3 < h 3 { ^ -1.0 } {}
    : ( Vec u ) luma ( vid_frame_luma f w h )
    : i n * w h
    : ( Vec f ) grey ( vec_zeroed [f] n )
    : ( Slice u ) from ( slice_from_vec [u] luma )
    : ( Slice f ) to ( slice_from_vec [f] grey )
    : ~ i k 0
    ~ < k n { ( slice_put [f] to k # f # i ( slice_at [u] from k ) ) = k + k 1 }
    : f s ( sh_measure to w h )
    ^ ? . f damaged - s 1000000.0 s
}

@ __rv_stretch RkClip c VidFrame f → i {
    : ~ i at - . f pts . c start
    : ~ i span . c span
    // (as fine as a video needs it, and no product too large)
    ~ > span 1099511627776 { = span >> span 1 = at >> at 1 }
    ^ / * at . . c want views span
}

// The sharpest frame of the next stretch that has any.
@ __rv_best inout RkClip c → !?VidFrame VideoErr {
    : ~ ? VidFrame best . c held
    = . c held @ ?VidFrame { F }
    ? ?? best { T _ → F F → T } { = best \ ( __rv_frame c ) } {}
    : ~ i here 0
    ?? best { T f → { = here ( __rv_stretch c f ) } F → {} }
    : ~ f most -2000000.0
    : ~ b alone T
    : ~ b more ?? best { T _ → T F → F }
    ~ more {
        ?? \ ( __rv_frame c ) {
            F → { = more F }
            T f → {
                ? != ( __rv_stretch c f ) here {
                    = . c held @ ?VidFrame { T f }
                    = more F
                } {
                    // one that has its stretch for itself needs no measuring
                    ? alone { ?? best { T b → { = most ( __rv_sharp b ) } F → {} } = alone F } {}
                    : f sharp ( __rv_sharp f )
                    ? > sharp most { = most sharp = best @ ?VidFrame { T f } } {}
                }
            }
        }
    }
    ^ @ !?VidFrame VideoErr { T best }
}

@ __rv_shot inout RkClip c → !?Image VideoErr {
    : ?VidFrame got ? . c picking \ ( __rv_best c ) \ ( __rv_frame c )
    ?? got {
        F → { ^ @ !?Image VideoErr { T @ ?Image { F } } }
        T f → {
            = . c shown / ( vid_frame_ns f ) 1000000
            ^ @ !?Image VideoErr { T @ ?Image { T ( vid_frame_image f . . c want side ) } }
        }
    }
}

% RkSource RkClip {
    @ rk_source_next inout RkClip self → !?Image String {
        ?? ( __rv_shot self ) {
            F e → { ^ @ !?Image String { F ( vid_err_text e ) } }
            T im → { ^ @ !?Image String { T im } }
        }
    }
    @ rk_source_name RkClip self → String {
        : String n ( string_new )
        : i ms . self shown
        ( string_push_int n / ms 1000 )
        ( string_push_str n `.` )
        ( string_push_int n / % ms 1000 100 )
        ( string_push_int n / % ms 100 10 )
        ( string_push_str n ` s` )
        ^ n
    }
    @ rk_source_trouble RkClip self → String { ^ ( string_from ( vid_trouble . self r ) ) }
}

// The frames ffmpeg is to write for what is wanted, and those of them.
@ __rv_written s path RkWant want s dir i verbose → !( Vec String ) String {
    : b spread & > . want views 0 == . want fps 0
    : i fps ? > . want fps 0 . want fps 10
    : !i String got ? spread ( vid_extract_count path * 3 . want views . want side dir fps verbose ) ( vid_extract path fps dir verbose )
    : i _n \ got
    : ( Vec String ) all ( vec_new [String] )
    ?? ( dir_list dir ) {
        F _ → {}
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String full ( path_join dir ( string_data ( vec_at [String] names k ) ) )
                ? | ( __rv_ends ( string_data full ) `.jpg` ) ( __rv_ends ( string_data full ) `.png` ) { ( vec_push [String] all full ) } {}
                = k + k 1
            }
        }
    }
    ( sort_by [String] all \ String x String y → i { ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
    ^ @ !( Vec String ) String { T all }
}

@ __rv_ends s name s end → b {
    : i n ( nurl_str_len name )
    : i m ( nurl_str_len end )
    ^ & >= n m == 0 ( nurl_str_cmp ( nurl_str_slice name - n m m ) end )
}

// The video at `path`: out of memory where the video package decodes it, and
// otherwise through ffmpeg, which leaves the frames in `dir`.
@ rv_open s path RkWant asked s dir i verbose → !RkViews String {
    : RkWant want ( __rv_sane asked )
    ?? ( rv_video path want ) {
        T from → {
            : ~ RkViews v from
            // That nothing in it can be decoded may show only now.
            : b some ?? ( rv_peek v ) { T im → ( opt_is_some [Image] im ) F _ → F }
            ? some { ^ @ !RkViews String { T v } } {}
        }
        // the extraction says the reason itself
        F _ → {}
    }
    : ( Vec String ) all \ ( __rv_written path want dir verbose )
    : ( Vec String ) kept ( vec_new [String] )
    : ~ i k 0
    ~ & < k ( vec_len [String] all ) | == . want first 0 < k . want first {
        ( vec_push [String] kept ( string_from ( string_data ( vec_at [String] all k ) ) ) )
        = k + k . want stride
    }
    ? & > . want views 0 > ( vec_len [String] kept ) . want views { ( sh_pick kept . want views verbose ) } {}
    ^ @ !RkViews String { T ( rv_files kept ) }
}

// ── Either ──────────────────────────────────────────────────────────

@ rv_count RkViews v → i { ^ . v count }

// The source's next one. Behind an error there is none: what comes after it
// would pass for it.
@ __rv_more inout RkViews v → !?Image String {
    ? > ( string_len . v wrong ) 0 { ^ @ !?Image String { F ( string_from ( string_data . v wrong ) ) } } {}
    ?? ( rk_source_next . v from ) {
        T got → { ^ @ !?Image String { T got } }
        F e → {
            = . v wrong ( string_from ( string_data e ) )
            ^ @ !?Image String { F e }
        }
    }
}

@ rv_next inout RkViews v → !?Image String {
    // Never more than were promised: a caller may have made room for them. A
    // video can have more than it says, and then that is said (rv_trouble).
    ? >= . v given . v count {
        ? & ! . v full == 0 ( string_len . v wrong ) {
            = . v full T
            ?? ( __rv_more v ) { T got → { = . v more ( opt_is_some [Image] got ) } F _ → {} }
        } {}
        ^ @ !?Image String { T @ ?Image { F } }
    } {}
    : ~ ? Image ahead . v ahead
    = . v ahead @ ?Image { F }
    ? ?? ahead { T _ → F F → T } { = ahead \ ( __rv_more v ) } {}
    = . v given + . v given 1
    ^ @ !?Image String { T ahead }
}

@ rv_peek inout RkViews v → !?Image String {
    ? ?? . v ahead { T _ → F F → T } { = . v ahead \ ( __rv_more v ) } {}
    ^ @ !?Image String { T ( mem_dup . v ahead ) }
}

@ rv_name RkViews v → String { ^ ( rk_source_name . v from ) }

@ rv_trouble RkViews v → String {
    ? . v more { ^ ( string_from `there are more frames than the file says, and those are left out` ) } {}
    ^ ( rk_source_trouble . v from )
}
