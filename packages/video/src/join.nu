// packages/video/src/join.nu — `video join`: image files as a video, Motion
// JPEG (vid_join) or H.264 with sound (vid_join_film).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/image.nu`
$ `deps/image/src/yuv.nu`
$ `deps/image/src/jpeg.nu`
$ `deps/audio/src/wav.nu`
$ `err.nu`
$ `writer.nu`
$ `film.nu`

@ _vj_is_image s name → b {
    ^ | | | ( __vj_ends name `.jpg` ) ( __vj_ends name `.jpeg` ) ( __vj_ends name `.png` ) ( __vj_ends name `.ppm` )
}

@ __vj_ends s name s end → b {
    : i n ( nurl_str_len name )
    : i m ( nurl_str_len end )
    ? < n m { ^ F } {}
    : String low ( string_to_lower ( string_from ( nurl_str_slice name - n m m ) ) )
    ^ != 0 ( nurl_str_eq ( string_data low ) end )
}

// The images `name` stands for: the file itself, or those of a directory in
// the order of their names.
@ vid_join_inputs s name ( Vec String ) into → !v VideoErr {
    ? != 2 ( nurl_path_type_follow name ) { ( vec_push [String] into ( string_from name ) ) ^ @ !v VideoErr { T 0 } } {}
    ?? ( dir_list name ) {
        F e → { ^ @ !v VideoErr { F ( vid_err_io name e ) } }
        T names → {
            : ( Vec String ) found ( vec_new [String] )
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : s one ( string_data ( vec_at [String] names k ) )
                ? ( _vj_is_image one ) { ( vec_push [String] found ( path_join name one ) ) } {}
                = k + k 1
            }
            ( sort_by [String] found \ String x String y → i { ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
            ( vec_append [String] into found )
            ^ @ !v VideoErr { T 0 }
        }
    }
}

@ __vj_wrong s path s what → VideoErr {
    : String m ( string_from path )
    ( string_push_str m `: ` )
    ( string_push_str m what )
    ^ @ VideoErr { VideoDamaged m }
}

// A baseline JPEG goes in as it is, everything else is coded; one that cannot
// be decoded is nothing for a video.
@ __vj_add inout VidWriter w s path → !v VideoErr {
    ?? ( read_file_bytes path ) {
        F e → { ^ @ !v VideoErr { F ( vid_err_io path e ) } }
        T data → {
            : b ready ?? ( jpeg_info ( slice_from_vec [u] data ) ) { T f → ! . f progressive F → F }
            ?? ( image_decode data ) {
                T im → { ^ ? ready ( vid_write_jpeg w data ) ( vid_write w im ) }
                F → { ^ @ !v VideoErr { F ( __vj_wrong path ( image_error ) ) } }
            }
        }
    }
}

// Write the images at `paths`, `fps` of them a second, to `out`; all have the
// size of the first.
@ vid_join ( Vec String ) paths s out i fps i quality → !i VideoErr {
    ? == 0 ( vec_len [String] paths ) { ^ @ !i VideoErr { F ( vid_err_unsupported `there are no images to join` ) } } {}
    : s first ( string_data ( vec_at [String] paths 0 ) )
    ?? ( image_load first ) {
        F → { ^ @ !i VideoErr { F ( __vj_wrong first ( image_error ) ) } }
        T im → {
            : ~ VidWriter w \ ( vid_writer out . im width . im height fps 1 quality )
            : ~ i k 0
            ~ < k ( vec_len [String] paths ) {
                : s one ( string_data ( vec_at [String] paths k ) )
                ?? ( __vj_add w one ) {
                    T _ → {}
                    F e → { ^ @ !i VideoErr { F ( __vj_wrong one ( string_data ( vid_err_text e ) ) ) } }
                }
                = k + k 1
            }
            ^ ( vid_writer_finish w )
        }
    }
}

// ── As a film ───────────────────────────────────────────────────────

@ __vj_sound s msg → VideoErr { ^ @ VideoErr { VideoUnsupported ( string_from msg ) } }

// The next `n` samples of each channel into the film, of the file in `heard`
// if there is one.
@ __vj_hear inout VidFilm f ( Vec WavFile ) heard i n → !v VideoErr {
    ?? ( vec_pop [WavFile] heard ) {
        F → { ^ @ !v VideoErr { T 0 } }
        T w → {
            : ~ WavFile file w
            : !( Vec f ) String got ( wav_next file n )
            ( vec_push [WavFile] heard file )
            ?? got {
                T x → { ? == 0 ( vec_len [f] x ) { ^ @ !v VideoErr { T 0 } } {} ^ ( vid_film_sound f x ) }
                F e → { ^ @ !v VideoErr { F ( __vj_sound ( string_data e ) ) } }
            }
        }
    }
}

// Write the images at `paths`, `num / den` of them a second, to `out` as
// H.264, with the sound of the WAV file `sound` where that is not empty; all
// images have the size of the first. Sound that is longer than the images is
// cut off with them. The rate and channels of `how` are the sound's own.
@ vid_join_film ( Vec String ) paths s out i num i den VidFilmHow how s sound → !i VideoErr {
    ? == 0 ( vec_len [String] paths ) { ^ @ !i VideoErr { F ( vid_err_unsupported `there are no images to join` ) } } {}
    : ( Vec WavFile ) heard ( vec_new [WavFile] )
    : ~ VidFilmHow h how
    ? > ( nurl_str_len sound ) 0 {
        ?? ( wav_open sound ) {
            T w → { = . h rate . w rate = . h channels . w channels ( vec_push [WavFile] heard w ) }
            F e → { ^ @ !i VideoErr { F ( __vj_sound ( string_data e ) ) } }
        }
    } { = . h rate 0 }
    : s first ( string_data ( vec_at [String] paths 0 ) )
    ?? ( image_load first ) {
        F → { ^ @ !i VideoErr { F ( __vj_wrong first ( image_error ) ) } }
        T im → {
            : ~ VidFilm f \ ( vid_film out . im width . im height num den h )
            : ~ i given 0
            : ~ i k 0
            ~ < k ( vec_len [String] paths ) {
                : s one ( string_data ( vec_at [String] paths k ) )
                ?? ( image_load one ) {
                    F → { ^ @ !i VideoErr { F ( __vj_wrong one ( image_error ) ) } }
                    T pic → {
                        ?? ( vid_film_image f pic ) {
                            T _ → {}
                            F e → { ^ @ !i VideoErr { F ( __vj_wrong one ( string_data ( vid_err_text e ) ) ) } }
                        }
                    }
                }
                = k + k 1
                // as much sound as there are pictures now
                : i upto ( vid_ts_scale k * den . h rate num )
                ? > upto given { \ ( __vj_hear f heard - upto given ) = given upto } {}
            }
            ^ ( vid_film_finish f )
        }
    }
}
