// packages/yoloe/src/v4l2.nu — webcam capture in pure NURL via Video4Linux2.
//
// Opens /dev/videoN, negotiates a YUYV capture format, sets up memory-mapped
// streaming buffers, and hands back decoded RGB frames — no ffmpeg, no
// OpenCV, just open/ioctl/mmap on the kernel's V4L2 ABI through the FFI. The
// ioctl request codes and struct field offsets below are the stable x86_64
// <linux/videodev2.h> layout (verified against the system headers):
//
//   v4l2_format          208 B  type@0  pix.width@8 height@12 pixelformat@16 field@20
//   v4l2_requestbuffers   20 B  count@0 type@4 memory@8
//   v4l2_buffer           88 B  index@0 type@4 bytesused@8 memory@60 m.offset@64 length@72
//
// Frames arrive as YUYV (4:2:2, 2 bytes/pixel) and are converted to packed
// RGB with the BT.601 integer transform. One Camera owns the fd plus the
// mmap'd ring of capture buffers: it is a handle, every copy is the same
// stream, and its last owner stops it, unmaps the ring and closes the fd
// (cam_close does that now — an optional early release).

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
// open / close / mmap / munmap come from the stdlib, which has the
// REAL C prototypes (`int open(const char *, int, ...)` and friends).
// This file used to restate them with `i` where C says `int`, which is
// a different ABI for the same linker symbol — and the compiler now
// says so instead of emitting a call the module never declared.
$ `stdlib/core/posix.nu`
$ `stdlib/ext/env.nu`

// `ioctl` as C declares it — `int ioctl(int, unsigned long, ...)`.
// stdlib/std/term.nu declares the same symbol, and one linker symbol
// has one ABI: stating it with `i` where C says `int` is a different
// function, which the compiler now rejects rather than miscompiling.
& `c` @ ioctl i32 fd i req ... → i32

// A camera's descriptor, -1 for none. Its drop stops the stream and closes it.
: CamFd { i fd }

% Drop CamFd {
    @ drop CamFd c → v {
        ? < . c fd 0 { ^ v } {}
        : b _r ( __cam_req . c fd ( __VIDIOC_STREAMOFF ) ( __cam_words 4 0 ( __BUF_TYPE_CAPTURE ) ) )
        ( close . c fd )
    }
}

// A capture buffer: memory the driver shares with this process, empty when
// there is none.
raw : CamBuf { ( Slice u ) bytes }

% Drop CamBuf {
    // SAFETY: the bytes are one mapping, which __cam_map made for this owner,
    // and whoever looks at them borrows the CamBuf.
    unsafe @ drop CamBuf b → v {
        : i n ( slice_len [u] . b bytes )
        ? > n 0 { ( munmap ( slice_data [u] . b bytes ) n ) } {}
    }
}

// A streaming webcam: descriptor, frame geometry, and the mmap'd buffer
// ring. One holder owns it; its drop stops the stream, closes the
// descriptor and unmaps the ring.
: Camera { CamFd fd i w i h ( Vec CamBuf ) ring b ok }

@ __O_RDWR → i { ^ 2 }

@ __VIDIOC_S_FMT → i { ^ 3234878981 }  // 0xc0d05605
@ __VIDIOC_REQBUFS → i { ^ 3222558216 }  // 0xc0145608
@ __VIDIOC_QUERYBUF → i { ^ 3227014665 }  // 0xc0585609
@ __VIDIOC_QBUF → i { ^ 3227014671 }  // 0xc058560f
@ __VIDIOC_DQBUF → i { ^ 3227014673 }  // 0xc0585611
@ __VIDIOC_STREAMON → i { ^ 1074026002 }  // 0x40045612
@ __VIDIOC_STREAMOFF → i { ^ 1074026003 }  // 0x40045613
@ __PIXFMT_YUYV → i { ^ 1448695129 }  // 0x56595559 'YUYV'
@ __BUF_TYPE_CAPTURE → i { ^ 1 }

@ __MEMORY_MMAP → i { ^ 1 }

@ __FIELD_NONE → i { ^ 1 }

@ __PROT_RW → i { ^ 3 }

@ __MAP_SHARED → i { ^ 1 }

// A request's struct of n bytes, zero but for the 32-bit word at `at`.
@ __cam_words i n i at i x → ( Vec u ) {
    : ( Vec u ) out ( vec_zeroed [u] n )
    ( __cam_put out at x )
    ^ out
}

@ __cam_put ( Vec u ) arg i at i x → v { ( slice_put_u32_le ( slice_from_vec [u] arg ) at x ) }

@ __cam_get ( Vec u ) arg i at → i { ^ ( slice_u32_le ( slice_from_vec [u] arg ) at ) }

// a v4l2_buffer for buffer `k` of the ring
@ __cam_buffer i k → ( Vec u ) {
    : ( Vec u ) arg ( __cam_words 88 0 k )  // index @0
    ( __cam_put arg 4 ( __BUF_TYPE_CAPTURE ) )  // type @4
    ( __cam_put arg 60 ( __MEMORY_MMAP ) )  // memory @60
    ^ arg
}

// One of the requests above; F when the driver refuses it, or `arg` is not
// what it takes.
// SAFETY: a request says how large its struct is (bits 16 to 29), and `arg`
// has that size. A struct for a capture buffer in mapped memory has no
// address in it for the driver to follow, and one for anything else is refused.
unsafe @ __cam_req i fd i req ( Vec u ) arg → b {
    : i n ( vec_len [u] arg )
    ? | != & >> req 8 255 86 != & >> req 16 16383 n { ^ F } {}
    ? & | == n 208 == n 4 != ( __cam_get arg 0 ) ( __BUF_TYPE_CAPTURE ) { ^ F } {}
    ? & | == n 20 == n 88 != ( __cam_get arg 4 ) ( __BUF_TYPE_CAPTURE ) { ^ F } {}
    ? & == n 88 != ( __cam_get arg 60 ) ( __MEMORY_MMAP ) { ^ F } {}
    ? ! | | == n 4 == n 20 | == n 88 == n 208 { ^ F } {}
    ^ >= # i ( ioctl # i32 fd req ( vec_data [u] arg ) ) 0
}

// `len` bytes of the camera's memory at `off`, 0 bytes when it cannot be had.
// SAFETY: a new mapping, wherever the system puts it.
unsafe @ __cam_map i fd i len i off → CamBuf {
    ? <= len 0 { ^ @ CamBuf { ( slice_empty [u] ) } } {}
    : *u m ( mmap # *u 0 len # i32 ( __PROT_RW ) # i32 ( __MAP_SHARED ) # i32 fd off )
    ? | == # i m 0 == # i m -1 { ^ @ CamBuf { ( slice_empty [u] ) } } {}
    ^ @ CamBuf { ( slice_from_raw [u] m len ) }
}

@ __cam_none i w i h → Camera { ^ @ Camera { @ CamFd { -1 } w h ( vec_new [CamBuf] ) F } }

// Open a webcam and start YUYV streaming at w×h with `nbuf` ring buffers.
@ cam_open s path i w i h i nbuf → Camera {
    : i fd # i ( open path # i32 ( __O_RDWR ) )
    ? < fd 0 { ^ ( __cam_none w h ) } {}
    : CamFd own @ CamFd { fd }

    // VIDIOC_S_FMT: request YUYV w×h, progressive.
    : ( Vec u ) fmt ( __cam_words 208 0 ( __BUF_TYPE_CAPTURE ) )
    ( __cam_put fmt 8 w )  // pix.width @8
    ( __cam_put fmt 12 h )  // pix.height @12
    ( __cam_put fmt 16 ( __PIXFMT_YUYV ) )  // pix.pixelformat @16
    ( __cam_put fmt 20 ( __FIELD_NONE ) )  // pix.field @20
    ? ! ( __cam_req fd ( __VIDIOC_S_FMT ) fmt ) { ^ ( __cam_none w h ) } {}
    // the driver may adjust all of it — read back what it granted; a camera
    // that has no YUYV grants another format, which cam_grab cannot read
    : i aw ( __cam_get fmt 8 )
    : i ah ( __cam_get fmt 12 )
    ? != ( __cam_get fmt 16 ) ( __PIXFMT_YUYV ) { ^ ( __cam_none aw ah ) } {}

    // VIDIOC_REQBUFS: nbuf mmap buffers.
    : ( Vec u ) rb ( __cam_words 20 0 nbuf )  // count @0
    ( __cam_put rb 4 ( __BUF_TYPE_CAPTURE ) )  // type @4
    ( __cam_put rb 8 ( __MEMORY_MMAP ) )  // memory @8
    ? ! ( __cam_req fd ( __VIDIOC_REQBUFS ) rb ) { ^ ( __cam_none aw ah ) } {}
    : i got ( __cam_get rb 0 )
    ? < got 1 { ^ ( __cam_none aw ah ) } {}

    // Query + mmap each buffer, then queue it.
    : ( Vec CamBuf ) ring ( vec_new [CamBuf] )
    : ~ i k 0
    ~ < k got {
        : ( Vec u ) bf ( __cam_buffer k )
        ? ! ( __cam_req fd ( __VIDIOC_QUERYBUF ) bf ) { ^ ( __cam_none aw ah ) } {}
        : CamBuf m ( __cam_map fd ( __cam_get bf 72 ) ( __cam_get bf 64 ) )  // length @72, m.offset @64
        ? == ( slice_len [u] . m bytes ) 0 { ^ ( __cam_none aw ah ) } {}
        ( vec_push [CamBuf] ring m )
        : b _q ( __cam_req fd ( __VIDIOC_QBUF ) bf )
        = k + k 1
    }

    ? ! ( __cam_req fd ( __VIDIOC_STREAMON ) ( __cam_words 4 0 ( __BUF_TYPE_CAPTURE ) ) ) { ^ ( __cam_none aw ah ) } {}
    ^ @ Camera { own aw ah ring T }
}

// Whether this system can have such a camera at all: Windows has no V4L2.
@ cam_here → b { ^ == 0 ( nurl_str_eq ( string_data ( env_var_or `OS` `` ) ) `Windows_NT` ) }

@ cam_ok Camera h → b { ^ . h ok }

@ cam_w Camera h → i { ^ . h w }

@ cam_h Camera h → i { ^ . h h }

@ __clip255 i v → i { ^ ? < v 0 0 ? > v 255 255 v }

// Sleep until there is something to read from `fd`, or from `other`, -1 for
// none: whether it is `fd`. A signal's handler alone does not end it.
// SAFETY: two records of the size the host says one has, which outlive the call.
unsafe @ cam_wait_fds i fd i other → b {
    : i each ( posix_pollfd_size )
    : ( Vec u ) both ( vec_zeroed [u] * 2 each )
    : i readable ( posix_const `POLLIN` )
    ( posix_pollfd_set ( vec_data [u] both ) 0 fd readable )
    ( posix_pollfd_set ( vec_data [u] both ) each other readable )
    ~ < ( poll ( vec_data [u] both ) 2 # i32 -1 ) 0 {
        ? != ( nurl_errno_get ) ( posix_const `EINTR` ) { ^ T } {}
    }
    // (an error or a camera that was pulled out counts: the grab says it)
    ^ & != 0 ( posix_pollfd_revents ( vec_data [u] both ) 0 ) == 0 ( posix_pollfd_revents ( vec_data [u] both ) each )
}

// Wait for the next frame: F when there was something on `other` first.
@ cam_wait Camera c i other → b { ^ ( cam_wait_fds . . c fd fd other ) }

// Grab one frame: dequeue a filled buffer, convert YUYV→RGB into `rgb`
// (packed, 3 bytes/pixel, w*h*3 bytes), and requeue. Returns T on success.
@ cam_grab Camera c ( Vec u ) rgb → b {
    : i fd . . c fd fd
    : ( Vec u ) bf ( __cam_buffer 0 )
    ? ! ( __cam_req fd ( __VIDIOC_DQBUF ) bf ) { ^ F } {}
    : i k ( __cam_get bf 0 )  // index @0
    : b ok & < k ( vec_len [CamBuf] . c ring ) ( yuyv_rgb . ( vec_at [CamBuf] . c ring k ) bytes * . c w . c h ( slice_from_vec [u] rgb ) )
    : b _q ( __cam_req fd ( __VIDIOC_QBUF ) bf )
    ^ ok
}

// npix pixels of YUYV as packed RGB; F, and nothing is written, when either
// side is too short or half a pair is asked for.
@ yuyv_rgb ( Slice u ) src i npix ( Slice u ) rgb → b {
    ? | | | < npix 0 != 0 & npix 1 > npix / ( slice_len [u] src ) 2 > npix / ( slice_len [u] rgb ) 3 { ^ F } {}
    // each 4-byte group is two pixels: Y0 U Y1 V
    : i ngrp / npix 2
    : ~ i g 0
    ~ < g ngrp {
        : i v ( slice_u32_le src * g 4 )
        : i d - & >> v 8 255 128
        : i e - & >> v 24 255 128
        // BT.601 full transform, fixed-point /256
        : i r + * 409 e 128
        : i gr - - 128 * 100 d * 208 e
        : i b + * 516 d 128
        : i y0 * 298 - & v 255 16
        : i y1 * 298 - & >> v 16 255 16
        : i o * g 6
        ( slice_put [u] rgb o # u ( __clip255 >> + y0 r 8 ) )
        ( slice_put [u] rgb + o 1 # u ( __clip255 >> + y0 gr 8 ) )
        ( slice_put [u] rgb + o 2 # u ( __clip255 >> + y0 b 8 ) )
        ( slice_put [u] rgb + o 3 # u ( __clip255 >> + y1 r 8 ) )
        ( slice_put [u] rgb + o 4 # u ( __clip255 >> + y1 gr 8 ) )
        ( slice_put [u] rgb + o 5 # u ( __clip255 >> + y1 b 8 ) )
        = g + g 1
    }
    ^ T
}

// Release the camera now (optional — its drop does it at the end of its
// holder's scope anyway).
@ cam_close sink Camera c → v {}
