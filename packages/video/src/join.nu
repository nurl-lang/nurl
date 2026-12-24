// packages/video/src/join.nu — `video join`: image files as a video.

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
$ `err.nu`
$ `writer.nu`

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
