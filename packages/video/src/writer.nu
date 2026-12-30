// packages/video/src/writer.nu — a sequence of pictures as a video file.
//
//   ( vid_writer path w h num den quality )  → !VidWriter VideoErr
//   ( vid_write w image )                    → !v VideoErr   one more picture
//   ( vid_write_jpeg w bytes )               → !v VideoErr   one that is a JPEG
//   ( vid_write_at w slot image )            → !v VideoErr   …the last one till then
//   ( vid_writer_like path stream w h quality ) → !VidWriter VideoErr
//   ( vid_write_frame w frame image )        → !v VideoErr   shown when `frame` is
//   ( vid_writer_finish w )                  → !i VideoErr   pictures written
//
// Motion JPEG, `num / den` pictures a second, in AVI (`.avi`) or MP4 (`.mp4`,
// `.m4v`, `.mov`): the name says which. Pictures go to the file as they come;
// what stays in memory is one number for each.
//
// The file has its name only once it is finished (out_file.nu).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/ops.nu`
$ `deps/image/src/yuv.nu`
$ `deps/image/src/jpeg.nu`
$ `deps/image/src/jpeg_enc.nu`
$ `err.nu`
$ `timebase.nu`
$ `demux.nu`
$ `frame.nu`
$ `out_file.nu`

// The containers it can write, each a file of its own.
$ `avi_write.nu`
$ `mp4_write.nu`

: VidWriter {
    VidOutFile place
    VidOut o
    i quality
    i pictures
    i last  // the slot of the last one
    i next  // the first one that is free
    i first  // when the first frame of another video is shown
    b told  // how long the last one stays is known
    b mp4
}

@ __vw_put inout VidWriter w ( Vec u ) data → !v VideoErr {
    \ ( _vd_file_put . w place data )
    = . . w o at . . w place at
    ^ @ !v VideoErr { T 0 }
}

// Begin a video of w × h pictures, `num / den` of them a second. `quality`
// is that of the JPEGs, 1 to 100.
@ vid_writer s path i w i h i num i den i quality → !VidWriter VideoErr {
    : b avi ( _vd_ends path `.avi` )
    : b mov ( _vd_ends path `.mov` )
    ? ! | | avi mov | ( _vd_ends path `.mp4` ) ( _vd_ends path `.m4v` ) {
        ^ @ !VidWriter VideoErr { F ( vid_err_unsupported `a video is written as .avi, .mp4, .m4v or .mov` ) }
    } {}
    // (a JPEG has no more, and neither has a sample entry of MP4)
    ? | | < w 1 < h 1 | > w 65500 > h 65500 { ^ @ !VidWriter VideoErr { F ( vid_err_limit `a picture of a video is 1 to 65500 samples a side` ) } } {}
    ? | | < num 1 < den 1 | > num 2147483647 > den 2147483647 { ^ @ !VidWriter VideoErr { F ( vid_err_limit `the frame rate of a video is above 0` ) } } {}
    : VidOutFile place \ ( _vd_file path )
    : ~ VidWriter w1 @ VidWriter {
        place @ VidOut { w h ( vid_timebase den num ) mov 0 ( vec_new [i32] ) ( vec_new [i32] ) } quality 0 0 0 0 F ! avi
    }
    \ ( __vw_put w1 ? avi ( _vd_avi_head . w1 o ) ( _vd_mp4_head . w1 o ) )
    ^ @ !VidWriter VideoErr { T w1 }
}

// Whether an AVI has room for a chunk of `n` bytes, and `empty` chunks more.
@ __vw_room VidWriter w i empty i n → !v VideoErr {
    // 8 bytes for each, 16 in the index, and the index's own 8
    ? > + + + . . w o at n * 24 empty * 16 + ( vec_len [i32] . . w o sizes ) 3 VID_AVI_MOST { ^ @ !v VideoErr { F ( vid_err_limit `an AVI file ends at 4 GB; an .mp4 does not` ) } } {}
    ^ @ !v VideoErr { T 0 }
}

// One more picture, that is a JPEG already. Its header is read, no more: that
// the rest of it is whole is the caller's word.
@ vid_write_jpeg inout VidWriter w ( Vec u ) data → !v VideoErr {
    \ ( _vd_file_ready . w place )
    \ ( __vw_fits w data )
    ^ ( __vw_add w data )
}

@ __vw_fits VidWriter w ( Vec u ) data → !v VideoErr {
    ?? ( jpeg_info ( slice_from_vec [u] data ) ) {
        F → { ^ @ !v VideoErr { F ( vid_err_damaged ( image_error ) ) } }
        T f → {
            ? | != . . f pic width . . w o w != . . f pic height . . w o h { ^ @ !v VideoErr { F ( vid_err_unsupported `a picture has another size than the video` ) } } {}
        }
    }
    ? > ( vec_len [u] data ) 2147483647 { ^ @ !v VideoErr { F ( vid_err_limit `a picture has more than 2 GB` ) } } {}
    ^ @ !v VideoErr { T 0 }
}

@ __vw_add inout VidWriter w ( Vec u ) data → !v VideoErr {
    : i n ( vec_len [u] data )
    ? ! . w mp4 {
        \ ( __vw_room w 0 n )
        \ ( __vw_put w ( _vd_avi_chunk_head n ) )
    } {}
    \ ( __vw_put w data )
    // a chunk of AVI has an even length
    ? & ! . w mp4 != 0 & n 1 { \ ( __vw_put w ( vec_zeroed [u] 1 ) ) } {}
    ( vec_push [i32] . . w o sizes # i32 n )
    ( vec_push [i32] . . w o holds 1 )
    = . w pictures + . w pictures 1
    = . w last . w next
    = . w next + . w next 1
    = . w told F
    ^ @ !v VideoErr { T 0 }
}

// One more picture, of the video's size.
@ vid_write inout VidWriter w Image im → !v VideoErr {
    \ ( _vd_file_ready . w place )
    : ( Vec u ) data \ ( __vw_code w im )
    ^ ( __vw_add w data )
}

@ __vw_code VidWriter w Image im → !( Vec u ) VideoErr {
    ? | != . im width . . w o w != . im height . . w o h { ^ @ !( Vec u ) VideoErr { F ( vid_err_unsupported `a picture has another size than the video` ) } } {}
    : ( Vec u ) data ? | == . im channels 1 == . im channels 3 ( jpeg_encode im . w quality ) ( jpeg_encode ( image_convert im 3 ) . w quality )
    \ ( __vw_fits w data )
    ^ @ !( Vec u ) VideoErr { T data }
}

// The picture that is shown from `slot` on, counted in pictures from the
// start: the one before it stays until then.
@ vid_write_at inout VidWriter w i slot Image im → !v VideoErr {
    \ ( _vd_file_ready . w place )
    // (first, for a picture that is refused leaves the others as they are)
    : ( Vec u ) data \ ( __vw_code w im )
    ? > ( vec_len [i32] . . w o holds ) 0 {
        // (a million empty chunks of AVI, or 31 bits of ticks in MP4)
        ? > - slot . w last ? . w mp4 / 2147483647 . . . w o tick num 1000000 { ^ @ !v VideoErr { F ( vid_err_limit `a picture is held too long` ) } } {}
        ? . w mp4 { ( __vw_hold w ? > slot . w last - slot . w last 1 ) } {
            // in AVI an empty chunk repeats the picture before it
            : i empty ? > slot . w next - slot . w next 0
            \ ( __vw_room w empty ( vec_len [u] data ) )
            ~ < . w next slot {
                \ ( __vw_put w ( _vd_avi_chunk_head 0 ) )
                ( vec_push [i32] . . w o sizes 0 )
                ( vec_push [i32] . . w o holds 1 )
                = . w next + . w next 1
            }
        }
    } {}
    ^ ( __vw_add w data )
}

// The last picture lasts for `slots`.
@ __vw_hold inout VidWriter w i slots → v {
    ( vec_put [i32] . . w o holds - ( vec_len [i32] . . w o holds ) 1 # i32 slots )
    = . w next + . w last slots
}

// ── After another video ─────────────────────────────────────────────

// A writer for pictures that are shown when the frames of `f` are: in MP4 at
// exactly those times, in AVI, which has none, at `f`'s average rate.
@ vid_writer_like s path VidStream f i w i h i quality → !VidWriter VideoErr {
    ? ! ( _vd_ends path `.avi` ) { ^ ( vid_writer path w h . . f tb den . . f tb num quality ) } {}
    ? | < . f packets 1 < . f duration 1 { ^ ( vid_writer path w h 25 1 quality ) } {}
    // packets · den / (duration · num) of them a second
    : VidTimebase each ( vid_timebase * . f duration . . f tb num * . f packets . . f tb den )
    ^ ( vid_writer path w h . each den . each num quality )
}

// The picture for frame `f`, shown when and as long as that is. (MP4 says up
// to 2^31 ticks for one: the last frame of a video may claim more.)
@ vid_write_frame inout VidWriter w VidFrame f Image im → !v VideoErr {
    ? == 0 . w pictures { = . w first . f pts } {}
    \ ( vid_write_at w ( vid_ts_rescale - . f pts . w first . f tb . . w o tick ) im )
    : i lasts ( vid_ts_rescale . f dur . f tb . . w o tick )
    : i most / 2147483647 . . . w o tick num
    ? & . w mp4 > . f dur 0 {
        ( __vw_hold w ? < lasts 1 1 ? > lasts most most lasts )
        = . w told T
    } {}
    ^ @ !v VideoErr { T 0 }
}

// Write what is still to be said of the pictures, and close the file.
@ __vw_end inout VidWriter w → !v VideoErr {
    ? . w mp4 {
        // where nobody said how long the last one stays: like the one before
        : i n ( vec_len [i32] . . w o holds )
        ? & > n 1 ! . w told { ( __vw_hold w # i ( vec_at [i32] . . w o holds - n 2 ) ) } {}
        : i end . . w o at
        \ ( __vw_put w ( _vd_mp4_tail . w o ) )
        \ ( _vd_file_patch . w place _VD_MP4_SIZE_AT ( _vd_mp4_size - end _VD_MP4_DATA_AT ) )
    } {
        \ ( __vw_put w ( _vd_avi_tail . w o ) )
        \ ( _vd_file_patch . w place 0 ( _vd_avi_head . w o ) )
    }
    ^ ( _vd_file_close . w place )
}

// Complete the file and give it its name. Without a picture it is no video,
// and an older one stays.
@ vid_writer_finish inout VidWriter w → !i VideoErr {
    \ ( _vd_file_ready . w place )
    ? == 0 . w pictures { ^ @ !i VideoErr { F ( vid_err_unsupported `there is no picture for the video` ) } } {}
    \ ( __vw_end w )
    \ ( _vd_file_take . w place )
    ^ @ !i VideoErr { T . w pictures }
}
