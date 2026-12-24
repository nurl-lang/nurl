// packages/yoloe/src/keep.nu — where `yoloe cam --out` puts its frames: into a
// directory as PPM files, or into a video as it plays.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `deps/image/src/core.nu`
$ `deps/video/src/err.nu`
$ `deps/video/src/video.nu`
$ `deps/video/src/writer.nu`
$ `image.nu`

% Keep [T] {
    // Frame `n`, seen `ms` thousandths of a second after the first one: where
    // it went.
    @ keep_frame inout T self Image im i n i ms → !String String
    // The last one was kept: what there is now.
    @ keep_done inout T self → !String String
}

// Nothing is kept.
: KeepNone { b _any }

% Keep KeepNone {
    @ keep_frame inout KeepNone self Image im i n i ms → !String String { ^ @ !String String { T ( string_new ) } }
    @ keep_done inout KeepNone self → !String String { ^ @ !String String { T ( string_new ) } }
}

: KeepDir { String dir }

@ __kp_path s dir i n → String {
    : String num ( string_from ( nurl_str_int n ) )
    : String name ( string_from `frame` )
    : ~ i z ( string_len num )
    ~ < z 5 { ( string_push_str name `0` ) = z + z 1 }
    ( string_push_str name ( string_data num ) )
    ( string_push_str name `.ppm` )
    ^ ( path_join dir ( string_data name ) )
}

% Keep KeepDir {
    @ keep_frame inout KeepDir self Image im i n i ms → !String String {
        : String at ( __kp_path ( string_data . self dir ) n )
        ? ( img_save ( string_data at ) im ) { ^ @ !String String { T at } } {}
        ^ @ !String String { F ( string_from `write failed` ) }
    }
    @ keep_done inout KeepDir self → !String String {
        : String m ( string_from `done — as a video: video join ` )
        ( string_push_str m ( string_data . self dir ) )
        ( string_push_str m ` --out seg.mp4 --fps 10` )
        ^ @ !String String { T m }
    }
}

// A video whose clock is the camera's: each frame is shown when it was seen.
: KeepClip { VidWriter w String path }

% Keep KeepClip {
    @ keep_frame inout KeepClip self Image im i n i ms → !String String {
        ?? ( vid_write_at . self w ms im ) {
            T _ → { ^ @ !String String { T ( string_from ( string_data . self path ) ) } }
            F e → { ^ @ !String String { F ( vid_err_text e ) } }
        }
    }
    @ keep_done inout KeepClip self → !String String {
        ?? ( vid_writer_finish . self w ) {
            T n → {
                : String m ( string_from `wrote ` )
                ( string_push_int m n )
                ( string_push_str m ` frames to ` )
                ( string_push_str m ( string_data . self path ) )
                ^ @ !String String { T m }
            }
            F e → { ^ @ !String String { F ( vid_err_text e ) } }
        }
    }
}

// What `--out` names, for frames of w × h: a video by its extension, else a
// directory, which is made.
@ keep_open s path i w i h → !

% Keep String {
    ? == 0 ( nurl_str_len path ) { ^ @ !% Keep String { T ( dyn Keep @ KeepNone { F } ) } } {}
    ? ( vid_is_video path ) {
        // thousandths of a second, which AVI has no way to say
        : String low ( string_to_lower ( string_from path ) )
        ? ( string_ends_with low `.avi` ) { ^ @ !% Keep String { F ( string_from `a camera's frames have times of their own: write .mp4 or .mov` ) } } {}
        ?? ( vid_writer path w h 1000 1 90 ) {
            T clip → { ^ @ !% Keep String { T ( dyn Keep @ KeepClip { clip ( string_from path ) } ) } }
            F e → { ^ @ !% Keep String { F ( vid_err_text e ) } }
        }
    } {}
    ?? ( dir_create_all path ) {
        T _ → { ^ @ !% Keep String { T ( dyn Keep @ KeepDir { ( string_from path ) } ) } }
        F _ → {
            : String m ( string_from `cannot create output dir ` )
            ( string_push_str m path )
            ^ @ !% Keep String { F m }
        }
    }
}
