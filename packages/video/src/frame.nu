// packages/video/src/frame.nu — one picture, as samples in memory.
//
// A VidFrame is a small value that holds a share of its samples: copying it,
// queueing it or handing it to another thread copies no sample, and the
// buffer goes back to its pool when the last holder lets go. The samples
// are read-only.
//
//   : VidFrameView v ( vid_frame_view f )
//   : ( Slice u ) luma ( vid_frame_plane v 0 )
//   … sample (x, y) of plane k is at y · stride + x · bytes, by its layout
//
// The layout says up to four planes (Y, Cb, Cr, alpha), each with its own
// stride and size, a depth of 8 to 16 bits (two bytes a sample, low byte
// first, above 8) and how the chroma planes are subsampled, so 4:2:0,
// 4:2:2, 4:4:4 and grey, at any depth, are one type.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `timebase.nu`
$ `demux.nu`

// One side of a picture may not pass this many samples, nor the whole
// 2^28: checked before a buffer is made.
: i VID_MAX_SIDE 16384
: i VID_MAX_SAMPLES 268435456

// Where a plane's visible samples are: `off` bytes into lane `lane` of the
// buffer, rows `stride` bytes apart.
: VidPlane { i lane i off i stride i width i height }

: VidLayout {
    i planes  // 1 grey, 3 with chroma, 4 with alpha
    i depth  // bits a sample
    i sub_x  // log2 of the chroma planes' subsampling across and down
    i sub_y
    VidPlane p0
    VidPlane p1
    VidPlane p2
    VidPlane p3
}

@ vid_layout_plane VidLayout l i k → VidPlane { ^ ? == k 0 . l p0 ? == k 1 . l p1 ? == k 2 . l p2 . l p3 }

@ vid_plane_none → VidPlane { ^ @ VidPlane { 0 0 0 0 0 } }

: VidFrame {
    ( Front u ) mem
    VidLayout layout
    i width  // of the picture shown, before rotation
    i height
    i pts
    i dur
    VidTimebase tb
    i rotation  // clockwise quarter turns that bring it upright
    b mirror  // flipped left to right, after the rotation
    i sar_num
    i sar_den
    VidColour colour
    i fields  // 0 one picture; else two taken one after the other, in every second row each: 1 the upper field first, 2 the lower one
    b key
    b hidden  // decoded for others' sake, outside what an edit list shows
    b damaged  // part of it was made up, or rests on a picture that was
}

// A frame's samples, held for as long as this is.
: VidFrameView { ( FrontView u ) see VidLayout layout }

@ vid_frame_view VidFrame f → VidFrameView {
    : b _whole ( front_wait [u] . f mem ( front_units [u] . f mem ) )
    ^ @ VidFrameView { ( front_view [u] . f mem ) . f layout }
}

// Plane `k` from its first visible sample on; read-only.
@ vid_frame_plane VidFrameView v i k → ( Slice u ) {
    : VidPlane p ( vid_layout_plane . v layout k )
    : i size + * - . p height 1 . p stride * . p width ? > . . v layout depth 8 2 1
    ^ ( slice_window [u] ( front_lane [u] . v see . p lane ) . p off size )
}

// The size it has when it stands upright.
@ vid_frame_width VidFrame f → i { ^ ? == & . f rotation 1 0 . f width . f height }

@ vid_frame_height VidFrame f → i { ^ ? == & . f rotation 1 0 . f height . f width }

@ vid_frame_ns VidFrame f → i { ^ ( vid_ts_to_ns . f pts . f tb ) }

// Whether a picture of this size may be made at all.
@ vid_size_ok i w i h → b {
    ^ & & & > w 0 > h 0 & <= w VID_MAX_SIDE <= h VID_MAX_SIDE <= * w h VID_MAX_SAMPLES
}

// A frame's buffers are all of a size, so a stream keeps the ones let go of
// for its next frames.
@ vid_frame_buffer ( FrontPool u ) pool i n → ( Vec u ) {
    ^ ?? ( front_pool_take [u] pool n ) { T v → v F → ( vec_zeroed [u] n ) }
}
