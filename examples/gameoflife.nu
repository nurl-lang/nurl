// gameoflife.nu — Conway's Life, classic two-color, big and clear
//
// The grids and the framebuffer are Vecs, read with vec_at and written
// with vec_put: bounds-checked, no raw pointers, and every buffer frees
// itself (nothing is freed by hand). The window is stdlib/ext/canvas.nu.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/canvas.nu`

: i CELL 8  // pixels per cell side
: i GW 80  // grid width in cells
: i GH 45  // grid height in cells
: i W 640  // GW * CELL
: i H 360  // GH * CELL
: i FPS 15

: i BLACK 4278190080
: i WHITE 4294967295

// A Vec of `n` zeros.
@ zeros i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

// Live neighbours of cell (cx, cy) in `cur`, the edges wrapping around.
@ neighbours ( Vec i ) cur i cx i cy → i {
    : ~ i count 0
    : ~ i dy -1
    ~ <= dy 1 {
        : ~ i dx -1
        ~ <= dx 1 {
            : b is_self & == dx 0 == dy 0
            ? is_self {} {
                : i ny0 + cy dy
                : i nx0 + cx dx
                : i ny ? < ny0 0 + ny0 GH ? >= ny0 GH - ny0 GH ny0
                : i nx ? < nx0 0 + nx0 GW ? >= nx0 GW - nx0 GW nx0
                = count + count ( vec_at [i] cur + * ny GW nx )
            }
            = dx + dx 1
        }
        = dy + dy 1
    }
    ^ count
}

// One generation: the next state of every cell of `cur` goes to `nxt`,
// and its CELL × CELL block is painted into `fb` (no trail).
@ step ( Vec i ) cur ( Vec i ) nxt ( Vec i ) fb → v {
    : ~ i cy 0
    ~ < cy GH {
        : ~ i cx 0
        ~ < cx GW {
            : i idx + * cy GW cx
            : i alive ( vec_at [i] cur idx )
            : i count ( neighbours cur cx cy )

            : b survives & == alive 1 & >= count 2 <= count 3
            : b births & == alive 0 == count 3
            : i alive_next ? | survives births 1 0
            ( vec_put [i] nxt idx alive_next )

            : i color ? == alive_next 1 WHITE BLACK
            : i px0 * cx CELL
            : i py0 * cy CELL
            : ~ i py 0
            ~ < py CELL {
                : i row + * + py0 py W px0
                : ~ i px 0
                ~ < px CELL {
                    ( vec_put [i] fb + row px color )
                    = px + px 1
                }
                = py + py 1
            }

            = cx + cx 1
        }
        = cy + cy 1
    }
}

@ main → i {
    : i ncells * GW GH
    : i frame_ms / 1000 FPS

    : ( Vec i ) grid_a ( zeros ncells )
    : ( Vec i ) grid_b ( zeros ncells )

    // Seed: Gosper Glider Gun + three free gliders, as (x, y) pairs
    : [i seed [i |
    29 5
    27 6 29 6
    17 7 18 7 25 7 26 7 39 7 40 7
    16 8 20 8 25 8 26 8 39 8 40 8
    5 9 6 9 15 9 21 9 25 9 26 9
    5 10 6 10 15 10 19 10 21 10 22 10 27 10 29 10
    15 11 21 11 29 11
    16 12 20 12
    17 13 18 13
    46 25 47 26 45 27 46 27 47 27
    61 35 62 36 60 37 61 37 62 37
    11 30 12 31 10 32 11 32 12 32
    ]
    : i seed_n 102

    : ~ i si 0
    ~ < si seed_n {
        : i si1 + si 1
        : i sx . seed si
        : i sy . seed si1
        ( vec_put [i] grid_a + * sy GW sx 1 )
        = si + si 2
    }

    : ( Vec i ) fb ( canvas_open W H )
    : ~ i parity 0

    ~ ! ( canvas_should_close ) {
        ? == parity 0 { ( step grid_a grid_b fb ) } { ( step grid_b grid_a fb ) }
        = parity ? == parity 0 1 0
        ( canvas_present fb )
        ( canvas_sleep frame_ms )
    }

    ( canvas_close )
    ^ 0
}
