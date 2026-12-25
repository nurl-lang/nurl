// packages/video/src/mjpeg.nu — Motion JPEG: every packet is a JPEG.
//
// The image package decodes the planes straight into the frame's buffer; no
// RGB is made. Each frame stands alone, so all are key frames and none is
// needed by another.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/yuv.nu`
$ `deps/image/src/jpeg.nu`
$ `err.nu`
$ `timebase.nu`
$ `demux.nu`
$ `frame.nu`
$ `decode.nu`

: VidMjpeg {
    ( FrontPool u ) pool
    VidStream info
    ? VidFrame ready
}

@ __mj_plane YuvPic f i k → VidPlane {
    ? >= k . f planes { ^ ( vid_plane_none ) } {}
    : YuvPlane p ( yuv_plane f k )
    ^ @ VidPlane { 0 . p off . p stride . p width . p height }
}

// log2 of how much coarser component 1 is than the picture, or -1 for a
// ratio a frame's layout cannot say.
@ __mj_sub i max i one → i { ^ ? == max one 0 ? == max * 2 one 1 ? == max * 4 one 2 -1 }

@ __mj_layout YuvPic f → ?VidLayout {
    : ~ i sx 0
    : ~ i sy 0
    ? == . f planes 3 {
        = sx ( __mj_sub . f hmax . . f p1 h )
        = sy ( __mj_sub . f vmax . . f p1 v )
        // luma at full size, both chroma planes alike
        ? | | | < sx 0 < sy 0 | != . . f p0 h . f hmax != . . f p0 v . f vmax | != . . f p1 h . . f p2 h != . . f p1 v . . f p2 v { ^ @ ?VidLayout { F } } {}
    } {}
    ^ @ ?VidLayout { T @ VidLayout { . f planes 8 sx sy ( __mj_plane f 0 ) ( __mj_plane f 1 ) ( __mj_plane f 2 ) ( vid_plane_none ) } }
}

// JPEG's own colour: BT.601's matrix over the full range, whatever the
// container says.
@ __mj_colour VidColour c → VidColour { ^ @ VidColour { 5 . c primaries . c transfer T } }

@ __mj_why → VideoErr { ^ ( vid_err_damaged ( image_error ) ) }

% VidDecoder VidMjpeg {
    @ vid_decode_setup inout VidMjpeg self VidStream f → !v VideoErr { = . self info ( mem_dup f ) ^ @ !v VideoErr { T 0 } }
    @ vid_decode_feed inout VidMjpeg self VidPacket p sink ( Vec u ) data → !v VideoErr {
        = . self ready @ ?VidFrame { F }
        : ( Slice u ) bytes ( slice_from_vec [u] data )
        ?? ( jpeg_info bytes ) {
            F → { ^ @ !v VideoErr { F ( __mj_why ) } }
            T f → {
                : YuvPic pic . f pic
                ? ! ( vid_size_ok . pic width . pic height ) { ^ @ !v VideoErr { F ( vid_err_limit `the JPEG picture is too large` ) } } {}
                ?? ( __mj_layout pic ) {
                    F → { ^ @ !v VideoErr { F ( vid_err_unsupported `JPEG with unusual chroma subsampling` ) } }
                    T layout → {
                        : ( Vec i ) per ( vec_new [i] )
                        ( vec_push [i] per . f size )
                        : ~ ( FrontWriter u ) w ( front_new_in [u] . self pool ( vid_frame_buffer . self pool . f size ) 1 per )
                        : i got ( jpeg_decode_into bytes f ( front_rest [u] w 0 ) )
                        ? == got 0 { ^ @ !v VideoErr { F ( __mj_why ) } } {}
                        ( front_publish [u] w 1 )
                        = . self ready @ ?VidFrame { T @ VidFrame {
                                ( front_reader [u] w ) layout . pic width . pic height
                                . p pts . p dur . . self info tb
                                . . self info rotation . . self info mirror
                                . . self info sar_num . . self info sar_den
                                ( __mj_colour . . self info colour ) 0 T . p hidden == got 2
                            } }
                        ? == got 2 { ^ @ !v VideoErr { F ( vid_err_damaged `a JPEG picture is cut short` ) } } {}
                        ^ @ !v VideoErr { T 0 }
                    }
                }
            }
        }
    }
    @ vid_decode_part VidMjpeg self → i { ^ 0 }
    @ vid_decode_next inout VidMjpeg self → !?VidFrame VideoErr {
        : ?VidFrame f . self ready
        = . self ready @ ?VidFrame { F }
        ^ @ !?VidFrame VideoErr { T f }
    }
    @ vid_decode_drain inout VidMjpeg self → v {}
    @ vid_decode_reset inout VidMjpeg self b keep → v { ? ! keep { = . self ready @ ?VidFrame { F } } {} }
    @ vid_decode_begins VidMjpeg self ( Slice u ) data ( Slice u ) next → i { ^ 1 }
    @ vid_decode_spare VidMjpeg self ( Slice u ) data → b { ^ T }
}

: VidMjpegCodec { b _any }

% VidCodec VidMjpegCodec {
    @ vid_codec_name VidMjpegCodec self → s { ^ `mjpeg` }
    @ vid_codec_open VidMjpegCodec self VidStream f i threads → !% VidDecoder VideoErr {
        ^ @ !% VidDecoder VideoErr { T ( dyn VidDecoder @ VidMjpeg { ( front_pool [u] 8 ) f @ ?VidFrame { F } } ) }
    }
}

@ vid_mjpeg_codec → %VidCodec { ^ ( dyn VidCodec @ VidMjpegCodec { T } ) }
