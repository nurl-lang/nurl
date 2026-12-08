// primordial_canvas.nu — primordial particle chemistry, live on a pixel canvas
//
// Same rules as examples/primordial.nu (compounds via bitmask OR, summed
// velocities, catalyst scattering) but rendered as animated pixels into
// a real canvas instead of as ASCII snapshots.
//
// In the browser playground the canvas element above the output animates
// live; press Stop to exit. Natively the program opens an SDL2 window;
// close it or press Escape to exit.
//
// Particle types (bitmask):
//   A=1  →  vx=+1        (red channel)
//   B=2  →  vx=-1        (green channel)
//   C=4  →  vy=+1        (blue channel)
//   D=8  →  vy=-1        (yellow = R+G)
//   X=16 →  catalyst     (white; random-walks, scatters compounds)
//
// When a compound is rendered, its colour is the OR of its bits' colours,
// so AC (red + blue) draws purple, ABCD draws all-channel-on = white,
// and so on. Catalysts punch bright white pixels through the soup.
//
// The particle arrays and the framebuffer are Vecs, read with vec_at and
// written with vec_put: bounds-checked, no raw pointers, and every buffer
// frees itself (nothing is freed by hand). The window is
// stdlib/ext/canvas.nu.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`

// ── Config ────────────────────────────────────────────────────
: i W 180
: i H 100
: i SLOTS 360
: i PARTICLES 240
: i CATALYSTS 24
: i FPS 30

// Bit masks
: i BIT_A 1
: i BIT_B 2
: i BIT_C 4
: i BIT_D 8
: i BIT_X 16

// Background and particle colours (0xAARRGGBB)
: i COL_BG 4279769112  // 0xFF181a20 — matches playground panel
: i COL_A 4294901760  // 0xFFff0000 red
: i COL_B 4278222848  // 0xFF00d040 green
: i COL_C 4281784574  // 0xFF2090fe blue
: i COL_D 4294964035  // 0xFFfff143 yellow
: i COL_X 4294967295  // 0xFFffffff white

// ── RNG ───────────────────────────────────────────────────────
: ~ i RNG 305419896

@ rand_next → i {
    = RNG & + * RNG 1103515245 12345 2147483647
    ^ RNG
}

@ rand_range i n → i { ^ % ( rand_next ) n }

// ── Physics helpers ───────────────────────────────────────────
@ vel_x i b → i {
    : ~ i v 0
    ? != 0 & b BIT_A { = v + v 1 } {}
    ? != 0 & b BIT_B { = v - v 1 } {}
    ^ v
}

@ vel_y i b → i {
    : ~ i v 0
    ? != 0 & b BIT_C { = v + v 1 } {}
    ? != 0 & b BIT_D { = v - v 1 } {}
    ^ v
}

@ wrap i n i m → i { ^ % + m % n m m }

// Compose a colour from a compound bitmask by OR'ing per-bit colours.
@ colour_of i b → i {
    ? != 0 & b BIT_X { ^ COL_X } {}  // catalyst dominates
    : ~ i c COL_BG
    ? != 0 & b BIT_A { = c | c COL_A } {}
    ? != 0 & b BIT_B { = c | c COL_B } {}
    ? != 0 & b BIT_C { = c | c COL_C } {}
    ? != 0 & b BIT_D { = c | c COL_D } {}
    ^ c
}

// A Vec of `n` zeros.
@ zeros i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

@ find_free ( Vec i ) bs → i {
    : i N ( vec_len [i] bs )
    : ~ i k 0
    ~ < k N {
        ? == ( vec_at [i] bs k ) 0 { ^ k } {}
        = k + k 1
    }
    ^ - 0 1
}

// ── One simulation tick ───────────────────────────────────────
@ tick ( Vec i ) xs ( Vec i ) ys ( Vec i ) bs → v {
    : i N ( vec_len [i] bs )
    // 1) Move
    : ~ i k 0
    ~ < k N {
        : i b ( vec_at [i] bs k )
        ? != 0 b {
            : ~ i vx ( vel_x b )
            : ~ i vy ( vel_y b )
            ? != 0 & b BIT_X {
                = vx + vx - ( rand_range 3 ) 1
                = vy + vy - ( rand_range 3 ) 1
            } {}
            ( vec_put [i] xs k ( wrap + ( vec_at [i] xs k ) vx W ) )
            ( vec_put [i] ys k ( wrap + ( vec_at [i] ys k ) vy H ) )
        } {}
        = k + k 1
    }
    // 2) Collisions
    : ~ i i_ 0
    ~ < i_ N {
        ? != 0 ( vec_at [i] bs i_ ) {
            : ~ i j_ + i_ 1
            ~ < j_ N {
                ? & != 0 ( vec_at [i] bs j_ ) & == ( vec_at [i] xs i_ ) ( vec_at [i] xs j_ ) == ( vec_at [i] ys i_ ) ( vec_at [i] ys j_ ) {
                    : i merged | ( vec_at [i] bs i_ ) ( vec_at [i] bs j_ )
                    : i xm ( vec_at [i] xs i_ )
                    : i ym ( vec_at [i] ys i_ )
                    ? != 0 & merged BIT_X {
                        ( vec_put [i] bs i_ BIT_X )
                        ( vec_put [i] bs j_ 0 )
                        : ~ i bit 1
                        ~ <= bit 8 {
                            ? != 0 & merged bit {
                                : i free ( find_free bs )
                                ? >= free 0 {
                                    ( vec_put [i] bs free bit )
                                    ( vec_put [i] xs free ( wrap + xm - ( rand_range 3 ) 1 W ) )
                                    ( vec_put [i] ys free ( wrap + ym - ( rand_range 3 ) 1 H ) )
                                } {}
                            } {}
                            = bit * bit 2
                        }
                    } {
                        ( vec_put [i] bs i_ merged )
                        ( vec_put [i] bs j_ 0 )
                    }
                } {}
                = j_ + j_ 1
            }
        } {}
        = i_ + i_ 1
    }
}

// ── Render one frame into the framebuffer ────────────────────
@ render ( Vec i ) fb ( Vec i ) xs ( Vec i ) ys ( Vec i ) bs → v {
    // Clear to background
    : ~ i g 0
    ~ < g * W H {
        ( vec_put [i] fb g COL_BG )
        = g + g 1
    }
    // Plot each live particle
    : i N ( vec_len [i] bs )
    : ~ i k 0
    ~ < k N {
        : i b ( vec_at [i] bs k )
        ? != 0 b {
            : i x ( vec_at [i] xs k )
            : i y ( vec_at [i] ys k )
            : i idx + * y W x
            ( vec_put [i] fb idx ( colour_of b ) )
            // 2x2 block so pixels are visible even at small FPS
            ? < + x 1 W { ( vec_put [i] fb + idx 1 ( colour_of b ) ) } {}
            ? < + y 1 H { ( vec_put [i] fb + idx W ( colour_of b ) ) } {}
            ? & < + x 1 W < + y 1 H { ( vec_put [i] fb + idx + W 1 ( colour_of b ) ) } {}
        } {}
        = k + k 1
    }
}

@ main → i {
    // The particle arrays: every slot starts empty (0).
    : ( Vec i ) xs ( zeros SLOTS )
    : ( Vec i ) ys ( zeros SLOTS )
    : ( Vec i ) bs ( zeros SLOTS )

    // Seed particles
    : ~ i p 0
    ~ < p PARTICLES {
        : i w ( rand_range 4 )
        : i bit ? == w 0 BIT_A ? == w 1 BIT_B ? == w 2 BIT_C BIT_D
        ( vec_put [i] bs p bit )
        ( vec_put [i] xs p ( rand_range W ) )
        ( vec_put [i] ys p ( rand_range H ) )
        = p + p 1
    }
    : ~ i c 0
    ~ < c CATALYSTS {
        : i slot + PARTICLES c
        ( vec_put [i] bs slot BIT_X )
        ( vec_put [i] xs slot ( rand_range W ) )
        ( vec_put [i] ys slot ( rand_range H ) )
        = c + c 1
    }

    : ( Vec i ) fb ( canvas_open W H )
    : i frame_ms / 1000 FPS

    ~ ! ( canvas_should_close ) {
        ( render fb xs ys bs )
        ( tick xs ys bs )
        ( canvas_present fb )
        ( canvas_sleep frame_ms )
    }

    ( canvas_close )
    ^ 0
}
