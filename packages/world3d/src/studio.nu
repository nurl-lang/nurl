// world3d/studio.nu — a film, shot by shot.
//
//   : ~ Studio st ?? ( studio_open `out.mp4` ( shot_new ) ) { T v → v F why → { … ^ 1 } }
//   : !v String a ( studio_shot st sc 6.0 \ inout Scene s inout Look l f t → i {
//       = . . s sky sun ( … t … )          what is different at t seconds of the shot
//       ^ cam                              the camera's node, or -1: it cannot be made
//   } )
//   : !i String n ( studio_close st )      pictures written
//
// The scene is posed again for every picture, and for every moment the shutter is
// open. What a mesh, a material or the land is made of is read once a shot.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `deps/image/src/image.nu`
$ `deps/video/src/film.nu`

: Shot {
    i width
    i height
    i num  // num / den pictures a second
    i den
    i paths  // for each pixel of a picture
    i depth  // how often a path may turn
    f shutter  // open for this share of the time from picture to picture; 0: no blur
    i moments  // posed while it is open
    f crf  // of the film: lower is better and larger
    b auto  // the exposure follows the light, on top of what the look says
    b say  // a line on stderr now and then
}

@ shot_new → Shot { ^ @ Shot { 1920 1080 24 1 128 8 0.5 4 17.0 T F } }

: Studio {
    GpuKit kit
    Shot shot
    ( Vec VidFilm ) film  // one, or none: then pictures go to `stills`
    String stills
    i shown  // pictures so far
    f level  // of the exposure, stops
    b fresh  // nothing is known of the light yet
}

// `path`: a film (.mp4), or a directory for one PNG a picture. `rate`: samples of
// sound a second, 0 for none.
@ studio_open s path Shot t i rate → !Studio String {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ^ @ !Studio String { F ( string_from `no graphics card, and no C++ compiler to do without one` ) } }
    : ~ Studio st @ Studio { kit t ( vec_new [VidFilm] ) ( string_new ) 0 0.0 T }
    ? ?? ( fs_stat path ) { T x → ( stat_is_dir x ) F _ → F } { = . st stills ( string_from path ) ^ @ !Studio String { T st } } {}
    : ~ VidFilmHow how ( vid_film_how )
    = . how crf . t crf
    = . how rate rate
    ?? ( vid_film path . t width . t height . t num . t den how ) {
        T v → { ( vec_push [VidFilm] . st film v ) }
        F e → { ^ @ !Studio String { F ( vid_err_text e ) } }
    }
    ^ @ !Studio String { T st }
}

@ shot_seconds Shot t i pictures → f { ^ / * # f pictures # f . t den # f . t num }

@ shot_pictures Shot t f seconds → i { ^ # i ( float_round / * seconds # f . t num # f . t den ) }

@ __card_failed → String { ^ ( string_from `the graphics card failed` ) }

@ __not_made → String { ^ ( string_from `what the picture shows could not be made: the graphics card failed, or has too little memory` ) }

// One picture of the scene as `each` has it at `t`, its shutter opening then.
@ __picture inout Render r inout Finish fin inout Studio st inout Scene sc ( @ i inout Scene inout Look f ) each f t i frame → !Image String {
    : Shot k . st shot
    : ~ Look look ( look_new )
    ? ( render_begin r ) {} { ^ @ !Image String { F ( __card_failed ) } }
    : i many ? | <= . k shutter 0.0 < . k moments 2 1 ? > . k moments . k paths . k paths . k moments
    : f open * . k shutter ( shot_seconds k 1 )
    : ~ Sky sky ( mem_dup . sc sky )
    : ~ i j 0
    : ~ i done 0
    ~ < j many {
        = look ( look_new )
        : i cam ( each sc look + t / * open + # f j 0.5 # f many )
        ? < cam 0 { ^ @ !Image String { F ( __not_made ) } } {}
        // (the sky stands still while the shutter is open)
        ? == j 0 { = sky ( mem_dup . sc sky ) } { = . sc sky ( mem_dup sky ) }
        // (the paths that do not divide go to the first moments)
        : i spp - / * + j 1 . k paths many / * j . k paths many
        ? ( render_add r sc ( pose_all sc + t / * open + # f j 0.5 # f many ) cam spp ) {} { ^ @ !Image String { F ( __card_failed ) } }
        = done + done spp
        = j + j 1
    }
    ? . k auto {
        : f want ( film_exposure r )
        // the eye takes a while to get used to a new light
        = . st level ? . st fresh want + . st level * 0.12 - want . st level
        = . st fresh F
        = . look exposure + . look exposure . st level
    } {}
    : Image im ( finish_image fin r look frame )
    ? == ( image_width im ) 0 { ^ @ !Image String { F ( __card_failed ) } } {}
    ^ @ !Image String { T im }
}

// A picture into the film (which leaves the studio while it is changed) or into
// a file of its own.
@ __keep inout Studio st Image im → !v String {
    ? > ( vec_len [VidFilm] . st film ) 0 {
        ?? ( vec_pop [VidFilm] . st film ) {
            T f → {
                : ~ VidFilm v f
                : !v VideoErr w ( vid_film_image v im )
                ( vec_push [VidFilm] . st film v )
                ?? w { T _ → {} F e → { ^ @ !v String { F ( vid_err_text e ) } } }
            }
            F → {}
        }
    } {
        : ~ String p ( string_clone . st stills )
        : String n ( string_from ( nurl_str_int . st shown ) )
        ( string_push_str p `/` )
        // (six digits, or as many more as it takes)
        : ~ i k ( string_len n )
        ~ < k 6 { ( string_push_str p `0` ) = k + k 1 }
        ( string_append p n )
        ( string_push_str p `.png` )
        ?? ( write_file_bytes ( string_data p ) ( png_encode im ) ) { T _ → {} F _ → { ^ @ !v String { F ( string_from `a picture could not be written` ) } } }
    }
    = . st shown + . st shown 1
    ^ @ !v String { T 0 }
}

// `seconds` more of the film.
@ studio_shot inout Studio st inout Scene sc f seconds ( @ i inout Scene inout Look f ) each → !v String {
    : Shot k . st shot
    // (the scene as the shot begins, before anything is read from it)
    : ~ Look l0 ( look_new )
    ? < ( each sc l0 0.0 ) 0 { ^ @ !v String { F ( __not_made ) } } {}
    : ~ Render r \ ( render_new . st kit sc . k width . k height )
    = . r max_depth . k depth
    : ~ Finish fin ( finish_new r )
    = . st fresh T
    : i n ( shot_pictures k seconds )
    : i t0 ( monotonic_ns )
    : ~ i j 0
    ~ < j n {
        : Image im \ ( __picture r fin st sc each ( shot_seconds k j ) . st shown )
        : i _v \ ( __keep_ok st im )
        = j + j 1
        ? & . k say | == 0 % j 24 == j n {
            : ~ String o ( string_from `  ` )
            ( string_push_int o j ) ( string_push_str o ` / ` ) ( string_push_int o n ) ( string_push_str o ` pictures, ` )
            ( string_push_int o / / - ( monotonic_ns ) t0 1000000 j ) ( string_push_str o ` ms each` )
            ( nurl_eprintln ( string_data o ) )
        } {}
    }
    ^ @ !v String { T 0 }
}

@ __keep_ok inout Studio st Image im → !i String {
    ^ ?? ( __keep st im ) { T _ → @ !i String { T 0 } F e → @ !i String { F e } }
}

// One picture alone, `t` seconds into the shot.
@ studio_still Shot k inout Scene sc f t ( @ i inout Scene inout Look f ) each → !Image String {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ^ @ !Image String { F ( string_from `no graphics card, and no C++ compiler to do without one` ) } }
    : ~ Look l0 ( look_new )
    ? < ( each sc l0 t ) 0 { ^ @ !Image String { F ( __not_made ) } } {}
    : ~ Render r \ ( render_new kit sc . k width . k height )
    = . r max_depth . k depth
    : ~ Finish fin ( finish_new r )
    : ~ Studio st @ Studio { ( GpuKit_share kit ) k ( vec_new [VidFilm] ) ( string_new ) 0 0.0 T }
    ^ ( __picture r fin st sc each t 0 )
}

// Sound for the film: left, right, left, … (or one channel after `studio_open` with
// another VidFilmHow), -1 … 1.
@ studio_sound inout Studio st ( Vec f ) samples → !v String {
    ?? ( vec_pop [VidFilm] . st film ) {
        T f → {
            : ~ VidFilm v f
            : !v VideoErr w ( vid_film_sound v samples )
            ( vec_push [VidFilm] . st film v )
            ^ ?? w { T _ → @ !v String { T 0 } F e → @ !v String { F ( vid_err_text e ) } }
        }
        F → { ^ @ !v String { T 0 } }
    }
}

// How many pictures were written.
@ studio_close inout Studio st → !i String {
    ?? ( vec_pop [VidFilm] . st film ) {
        T f → {
            : ~ VidFilm v f
            ^ ?? ( vid_film_finish v ) { T n → @ !i String { T n } F e → @ !i String { F ( vid_err_text e ) } }
        }
        F → { ^ @ !i String { T . st shown } }
    }
}
