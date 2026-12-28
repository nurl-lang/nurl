// packages/yoloe/src/window.nu — a real GUI window for the live preview, on
// stdlib/ext/canvas.nu: Windows' own window, X11, or SDL2 where the
// toolchain was built with it.
//
// Opens a window the size of the camera frame and shows each segmented RGB
// frame at full resolution (so unlike the terminal view there's no
// down-scaling). Escape, a click in the window or its close button ends the
// loop.

$ `stdlib/core/option.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`
$ `image.nu`

// A window, owned by one holder; its drop closes it. `frame` is what is
// shown, w×h pixels; ok=F is the window that never opened.
: Win { ( Vec i ) frame i w i h b ok }

% Drop Win { @ drop Win x → v { ? . x ok { ( canvas_close ) } {} } }

// The window that never opened: w×h is still the frame size.
@ win_none i w i h → Win { ^ @ Win { ( vec_new [i] ) w h F } }

@ win_ok Win x → b { ^ . x ok }

// Open a window of w×h named `title`. Not ok without a display (headless):
// canvas_try_open has said why on standard error. One Win at a time: the
// canvas is the process's one window, and the first drop closes it.
@ win_open i w i h s title → Win {
    ?? ( canvas_try_open w h ) {
        T frame → {
            ( canvas_title title )
            ^ @ Win { frame w h T }
        }
        F → ^ ( win_none w h )
    }
}

// Show one RGB Image. The frame must match the window size.
@ win_show inout Win x Image im → v {
    ? ! . x ok { ^ {} } {}
    : i w . x w
    : i h . x h
    : ~ i y 0
    ~ < y h {
        : i row * y w
        : ~ i xx 0
        ~ < xx w {
            // 0xAARRGGBB, opaque
            : i px | | | 4278190080 << ( img_get im xx y 0 ) 16 << ( img_get im xx y 1 ) 8 ( img_get im xx y 2 )
            ( vec_put [i] . x frame + row xx px )
            = xx + xx 1
        }
        = y + y 1
    }
    ( canvas_present . x frame )
}

// T if the user asked to close: Escape, a click, or the close button.
@ win_should_close Win x → b {
    ? ! . x ok { ^ T } {}
    ^ | ( canvas_should_close ) ( canvas_mouse_btn )
}

// Close the window now (optional — its drop does it anyway).
@ win_close sink Win x → v {}
