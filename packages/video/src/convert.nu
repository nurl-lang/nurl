// packages/video/src/convert.nu — a frame as a picture to look at.
//
//   ( vid_frame_image f maxside )   → Image   RGB (grey for a grey frame),
//                                         upright, colours right
//   ( vid_frame_luma f w h )        → ( Vec u )  the brightness alone, w × h
//
// Rotation, mirroring, colour matrix and range come from the frame, so a
// phone clip filmed upright and coded sideways comes out as it was seen.
// Making it smaller averages the planes before anything is turned to RGB:
// less to convert, and nothing lost to it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/yuv.nu`
$ `timebase.nu`
$ `demux.nu`
$ `frame.nu`

@ __cv_plane VidLayout l i k → YuvPlane {
    : VidPlane p ( vid_layout_plane l k )
    : b chroma | == k 1 == k 2
    ^ @ YuvPlane { 0 . p stride . p width . p height ? chroma 1 << 1 . l sub_x ? chroma 1 << 1 . l sub_y }
}

// The frame's planes as the image package describes them; each starts where
// vid_frame_plane's slice does.
@ __cv_pic VidFrame f → YuvPic {
    : VidLayout l . f layout
    ^ @ YuvPic {
        . f width . f height ? >= . l planes 3 3 1 . l depth << 1 . l sub_x << 1 . l sub_y
        ( __cv_plane l 0 ) ( __cv_plane l 1 ) ( __cv_plane l 2 )
    }
}

// The matrix a frame that does not say is taken to have: BT.709 from 720
// lines up, BT.601 below, as television had them.
@ vid_frame_matrix VidFrame f → YuvMatrix {
    : i code . . f colour matrix
    : i small ? < . f width . f height . f width . f height
    ^ ( yuv_matrix ? == code 2 ? >= small 720 1 6 code . . f colour full )
}

// The size of a picture w × h with its long side at most `maxside` (0: any),
// never larger than it is, never less than one sample.
@ vid_fit i w i h i maxside → VidSize {
    : i long ? > w h w h
    ? | <= maxside 0 <= long maxside { ^ @ VidSize { w h } } {}
    : i sw / + * w maxside / long 2 long
    : i sh / + * h maxside / long 2 long
    ^ @ VidSize { ? < sw 1 1 sw ? < sh 1 1 sh }
}

: VidSize { i w i h }

// The frame upright in RGB, its long side at most `maxside` samples; 0
// keeps its size.
@ vid_frame_image VidFrame f i maxside → Image {
    : VidFrameView v ( vid_frame_view f )
    : YuvPic pic ( __cv_pic f )
    : YuvMatrix m ( vid_frame_matrix f )
    : ( Slice u ) y ( vid_frame_plane v 0 )
    : ( Slice u ) cb ? > . pic planes 1 ( vid_frame_plane v 1 ) y
    : ( Slice u ) cr ? > . pic planes 1 ( vid_frame_plane v 2 ) y
    : VidSize to ( vid_fit . f width . f height maxside )
    ? & == . to w . f width == . to h . f height {
        ^ ( yuv_image pic y cb cr m . f rotation . f mirror )
    } {}
    : YuvSmall s ( yuv_shrink pic y cb cr . to w . to h )
    ^ ( yuv_small_image s m . f rotation . f mirror )
}

// The luma plane averaged down to w × h, as coded (not turned): what a
// measure of sharpness or motion looks at.
@ vid_frame_luma VidFrame f i w i h → ( Vec u ) {
    : VidFrameView v ( vid_frame_view f )
    : ~ YuvPic pic ( __cv_pic f )
    = . pic planes 1
    : ( Slice u ) y ( vid_frame_plane v 0 )
    : YuvSmall s ( yuv_shrink pic y y y w h )
    ^ . s data
}
