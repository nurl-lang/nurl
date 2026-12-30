// stdlib/ext/canvas.nu — a pixel window, drawn through a bounds-checked Vec.
//
//   ( canvas_open i w i h )       → ( Vec i )  open a w × h window (the
//                                   playground's <canvas> in wasm) and hand
//                                   back its framebuffer: w*h pixels, all
//                                   0, row-major (pixel (x, y) is element
//                                   y*w + x), each an ARGB 0xAARRGGBB in
//                                   its low 32 bits. Panics when the window
//                                   cannot open.
//   ( canvas_try_open i w i h )   → ? ( Vec i )  the same, for a program
//                                   that can do without: F when the window
//                                   cannot open (no display), the reason on
//                                   standard error
//   ( canvas_title s title )      → v          name the window
//   ( canvas_present ( Vec i ) px ) → v       show px (its first w*h pixels;
//                                   a shorter Vec leaves the rest as they
//                                   were) and pump the host's events
//   ( canvas_sleep i ms )         → v          frame pacing; yields to the
//                                   browser's event loop in wasm
//   ( canvas_should_close )       → b          the user closed the window
//                                   (or pressed Escape, or Stop)
//   ( canvas_close )              → v          tear the window down
//   ( canvas_mouse_x )            → i          cursor, in framebuffer pixels
//   ( canvas_mouse_y )            → i
//   ( canvas_mouse_btn )          → b          left button held, or clicked
//                                   since the last frame
//
// The framebuffer is the program's own `( Vec i )`: it is written with
// `vec_put` and read with `vec_at` (bounds-checked, no raw pointer) and it
// is released with its owner like any Vec — nothing to free by hand. The
// host (stdlib/canvas.c, stdlib/canvas_wasm.c; canvas.h is the contract)
// never hands memory out: `canvas_present` lends it the pixels for the
// one call, so closing the window cannot leave the program holding a
// dangling buffer, and a program may draw into any Vec it likes (two, for
// double buffering) and present whichever is ready.
//
// The window needs nothing installed on Windows (user32 and gdi32) and, on
// Linux and the BSDs, the libX11 every desktop has, looked for when the
// window opens. A toolchain built where SDL2's headers are uses SDL2; macOS
// needs that one.
//
//   $ `stdlib/ext/canvas.nu`
//
//   @ main → i {
//       : ( Vec i ) fb ( canvas_open 320 180 )
//       : ~ i x 0
//       ~ ! ( canvas_should_close ) {
//           ( vec_put [i] fb + * 90 320 x 0xFFFF0000 )   // a red pixel at (x, 90)
//           = x % + x 1 320
//           ( canvas_present fb )
//           ( canvas_sleep 16 )
//       }
//       ( canvas_close )
//       ^ 0
//   }

$ `stdlib/core/vec.nu`

// ── The host (canvas.h) ─────────────────────────────────────────────

& `canvas` @ nurl_canvas_open i w i h → i

& `canvas` @ nurl_canvas_present in *i px i n → v

& `canvas` @ nurl_canvas_sleep i ms → v

& `canvas` @ nurl_canvas_should_close → i

& `canvas` @ nurl_canvas_title s title → v

& `canvas` @ nurl_canvas_close → v

& `canvas` @ nurl_canvas_mouse_x → i

& `canvas` @ nurl_canvas_mouse_y → i

& `canvas` @ nurl_canvas_mouse_btn → i

// ── The program's side ──────────────────────────────────────────────

// (Opened again at another size: the window keeps its own, and a
// framebuffer laid out for this one would be shown at its width. So that
// is a window that cannot open too.)
@ canvas_try_open i w i h → ?( Vec i ) {
    ? == 0 ( nurl_canvas_open w h ) { ^ @ ?( Vec i ) { F } } {}
    ^ @ ?( Vec i ) { T ( vec_zeroed [i] * w h ) }
}

@ canvas_open i w i h → ( Vec i ) {
    ? == 0 ( nurl_canvas_open w h ) {
        ( nurl_panic `canvas_open: the window could not be opened, or is open at another size` )
    } {}
    ^ ( vec_zeroed [i] * w h )
}

// SAFETY: the one place the framebuffer's address leaves NURL. Sound because the
// host only reads, only `vec_len` pixels from the start of the Vec's own
// buffer (it clamps to the window too), and only during this call — it
// keeps nothing (canvas.h) — while `px` is borrowed for the whole call, so
// the buffer can neither move nor be released under the read.
unsafe @ canvas_present ( Vec i ) px → v {
    ( nurl_canvas_present ( vec_data [i] px ) ( vec_len [i] px ) )
}

@ canvas_sleep i ms → v { ( nurl_canvas_sleep ms ) }

@ canvas_should_close → b { ^ != 0 ( nurl_canvas_should_close ) }

@ canvas_title s title → v { ( nurl_canvas_title title ) }

@ canvas_close → v { ( nurl_canvas_close ) }

@ canvas_mouse_x → i { ^ ( nurl_canvas_mouse_x ) }

@ canvas_mouse_y → i { ^ ( nurl_canvas_mouse_y ) }

@ canvas_mouse_btn → b { ^ != 0 ( nurl_canvas_mouse_btn ) }
