// packages/video/src/h264_inter.nu — a block predicted from another picture
// (ITU-T H.264, 8.4.2).
//
// Luma moves by quarters of a sample: halves are a filter over six
// neighbours, quarters the mean of two of those. Chroma moves by eighths, a
// mean of four weighted by nearness. A block that reaches past the edge of
// the picture sees the edge again and again; it is first built in a buffer
// of its own, so the filters need not know.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// Room for the filters: 21 × 21 samples with their edge, and two
// predictions.
: H4Room {
    ( Vec u ) edge
    ( Vec u ) one
    ( Vec u ) two
}

@ _h4_room → H4Room { ^ @ H4Room { ( vec_zeroed [u] 576 ) ( vec_zeroed [u] 768 ) ( vec_zeroed [u] 768 ) } }

// One plane of a picture referred to: `w` × `h` samples, rows `stride`
// apart. `ready` of the rows are finished, and `data` ends behind them.
// Of a field they are every second row of a frame. `half` and `nudge` are as
// in H4From.
: H4Plane { ( Slice u ) data i stride i w i h i ready i half i nudge }

inline @ __hm_hold i v i most → i { ^ ? < v 0 0 ? > v most most v }

// `w` × `h` samples from (x, y) on, edge repeated, to `out` in rows of 24.
@ __hm_edge H4Plane p i x i y i w i h ( Slice u ) out → v {
    // so many columns are left of the plane, so many right of it
    : i before ( __hm_hold - 0 x w )
    : i behind ( __hm_hold - + x w . p w w )
    : i inside - - w before behind
    : ~ i r 0
    ~ < r h {
        : ( Slice u ) s ( slice_window [u] . p data * ( __hm_hold + y r - . p h 1 ) . p stride . p w )
        : ( Slice u ) o ( slice_window [u] out * r 24 w )
        ? > before 0 { ( __hm_fill o 0 before ( slice_at [u] s 0 ) ) } {}
        ? > inside 0 { : i _n ( slice_copy [u] ( slice_window [u] o before inside ) ( slice_window [u] s + x before inside ) ) } {}
        ? > behind 0 { ( __hm_fill o - w behind w ( slice_at [u] s - . p w 1 ) ) } {}
        = r + r 1
    }
}

@ __hm_fill ( Slice u ) o i from i to u x → v {
    : ~ i c from
    ~ < c to { ( slice_put [u] o c x ) = c + c 1 }
}

simd @ _h4_copy ( Slice u ) s i at i stride ( Slice u ) d i to i step i w i h → v {
    : ~ i y 0
    ~ < y h {
        : i _n ( slice_copy [u] ( slice_window [u] d + to * y step w ) ( slice_window [u] s + at * y stride w ) )
        = y + y 1
    }
}

// ── Eight at a time ─────────────────────────────────────────────────
//
// Samples are widened to 16 bits, eight a register; a block of 16 is two
// columns of eight, one of 4 or 2 a column that is stored in part. So eight
// samples are read whatever the width, which _h4_luma and _h4_chroma see to:
// where the plane ends sooner, they build the block in a buffer. Rows go by
// fours, but for the two of the smallest block of chroma.

inline @ __hm_wide v128 x → v128 { ^ ( nurl_v128_unpacklo8 x ( nurl_v128_zero ) ) }

inline @ __hm_wides V128x4 x → V128x4 { ^ @ V128x4 { ( __hm_wide . x a ) ( __hm_wide . x b ) ( __hm_wide . x c ) ( __hm_wide . x d ) } }

inline @ __hm_means V128x4 x V128x4 y → V128x4 {
    ^ @ V128x4 { ( nurl_v128_avg8u . x a . y a ) ( nurl_v128_avg8u . x b . y b ) ( nurl_v128_avg8u . x c . y c ) ( nurl_v128_avg8u . x d . y d ) }
}

// Store the first `w` bytes of four rows; `blend`: their mean with what is
// there.
inline @ __hm_out ( Slice u ) d i at i step i w b blend V128x4 x → v {
    ? == w 8 {
        ( slice_put_v128x4_low8 d at step ? blend ( __hm_means x ( slice_v128x4_low8 d at step ) ) x )
        ^
    } {}
    ( slice_put_v128x4_low4 d at step ? blend ( __hm_means x ( slice_v128x4_low4 d at step ) ) x )
}

// 1 -5 20 20 -5 1 on six registers of 16-bit lanes.
inline @ __hm_six v128 a v128 b v128 c v128 d v128 e v128 f → v128 {
    : v128 t ( nurl_v128_sub16 ( nurl_v128_shl16 ( nurl_v128_add16 c d ) 2 ) ( nurl_v128_add16 b e ) )
    ^ ( nurl_v128_add16 ( nurl_v128_add16 a f ) ( nurl_v128_add16 t ( nurl_v128_shl16 t 2 ) ) )
}

// That sum for eight samples of one row, half a sample to the right.
inline @ __hm_row ( Slice u ) s i at → v128 {
    : ( Slice u ) r ( slice_window [u] s - at 2 13 )
    ^ ( __hm_six ( __hm_wide ( slice_v128_low8 r 0 ) ) ( __hm_wide ( slice_v128_low8 r 1 ) ) ( __hm_wide ( slice_v128_low8 r 2 ) )
    ( __hm_wide ( slice_v128_low8 r 3 ) ) ( __hm_wide ( slice_v128_low8 r 4 ) ) ( __hm_wide ( slice_v128_low8 r 5 ) ) )
}

inline @ __hm_four ( Slice u ) s i at i stride → V128x4 {
    ^ @ V128x4 { ( __hm_row s at ) ( __hm_row s + at stride ) ( __hm_row s + at * 2 stride ) ( __hm_row s + at * 3 stride ) }
}

// The sum of one filter as samples: over 32, rounded, held to a byte.
inline @ __hm_round v128 sum → v128 {
    : v128 x ( nurl_v128_sra16 ( nurl_v128_add16 sum ( nurl_v128_bcast16 16 ) ) 5 )
    ^ ( nurl_v128_packus16 x x )
}

inline @ __hm_rounds V128x4 x → V128x4 { ^ @ V128x4 { ( __hm_round . x a ) ( __hm_round . x b ) ( __hm_round . x c ) ( __hm_round . x d ) } }

// The five rows of 16-bit lanes above the next four, which a filter down a
// column has at hand.
: H4Five { v128 a v128 b v128 c v128 d v128 e }

inline @ __hm_five ( Slice u ) s i at i stride → H4Five {
    : V128x4 x ( __hm_wides ( slice_v128x4_low8 s - at * 2 stride stride ) )
    ^ @ H4Five { . x a . x b . x c . x d ( __hm_wide ( slice_v128_low8 s + at * 2 stride ) ) }
}

inline @ __hm_next H4Five f V128x4 g → H4Five { ^ @ H4Five { . f e . g a . g b . g c . g d } }

// Those sums half a sample down, four rows of them.
inline @ __hm_sums H4Five f V128x4 g → V128x4 {
    ^ @ V128x4 {
        ( __hm_six . f a . f b . f c . f d . f e . g a )
        ( __hm_six . f b . f c . f d . f e . g a . g b )
        ( __hm_six . f c . f d . f e . g a . g b . g c )
        ( __hm_six . f d . f e . g a . g b . g c . g d )
    }
}

// The samples as they are.
simd @ __hm_full ( Slice u ) s i at i stride ( Slice u ) d i to i step i w i h b blend → v {
    : ~ i y 0
    ? == w 16 {
        ~ < y h {
            : i o + to * y step
            : V128x4 x ( slice_v128x4 s + at * y stride stride )
            ( slice_put_v128x4 d o step ? blend ( __hm_means x ( slice_v128x4 d o step ) ) x )
            = y + y 4
        }
        ^
    } {}
    ~ < y h {
        ( __hm_out d + to * y step step w blend ( slice_v128x4_low8 s + at * y stride stride ) )
        = y + y 4
    }
}

// Half a sample to the right; `near`: the mean of that and the full samples
// `near` places on, -1 for none.
simd @ __hm_across ( Slice u ) s i at i stride i near ( Slice u ) d i to i step i w i h b blend → v {
    : ~ i y 0
    ~ < y h {
        : i from + at * y stride
        : V128x4 x ( __hm_rounds ( __hm_four s from stride ) )
        ( __hm_out d + to * y step step w blend ? < near 0 x ( __hm_means x ( slice_v128x4_low8 s + from near stride ) ) )
        = y + y 4
    }
}

// Half a sample down; `near`: with the full samples `near` places on.
simd @ __hm_down ( Slice u ) s i at i stride i near ( Slice u ) d i to i step i w i h b blend → v {
    : ~ H4Five f ( __hm_five s at stride )
    : ~ i y 0
    ~ < y h {
        : i from + at * y stride
        : V128x4 g ( __hm_wides ( slice_v128x4_low8 s + from * 3 stride stride ) )
        : V128x4 x ( __hm_rounds ( __hm_sums f g ) )
        ( __hm_out d + to * y step step w blend ? < near 0 x ( __hm_means x ( slice_v128x4_low8 s + from near stride ) ) )
        = f ( __hm_next f g )
        = y + y 4
    }
}

// Half right on one row and half down in one column, the mean of the two:
// the row begins at `row`, the column at `at`.
simd @ __hm_corner ( Slice u ) s i at i row i stride ( Slice u ) d i to i step i w i h b blend → v {
    : ~ H4Five f ( __hm_five s at stride )
    : ~ i y 0
    ~ < y h {
        : V128x4 g ( __hm_wides ( slice_v128x4_low8 s + at * + y 3 stride stride ) )
        : V128x4 x ( __hm_rounds ( __hm_sums f g ) )
        ( __hm_out d + to * y step step w blend ( __hm_means x ( __hm_rounds ( __hm_four s + row * y stride stride ) ) ) )
        = f ( __hm_next f g )
        = y + y 4
    }
}

// Four lanes of the second filter in 32 bits: a - 5 · b + 20 · c, over 1024
// and rounded.
inline @ __hm_deep v128 ab v128 c → v128 {
    : v128 x ( nurl_v128_madd16 ab ( nurl_v128_bcast32 4294639617 ) )
    ^ ( nurl_v128_sra32 ( nurl_v128_add32 x ( nurl_v128_madd16 c ( nurl_v128_bcast32 65556 ) ) ) 10 )
}

// Eight of them from the sums of six rows; each sum of two rows still fits 16
// bits.
inline @ __hm_both v128 a v128 b v128 c v128 d v128 e v128 f → v128 {
    : v128 half ( nurl_v128_bcast16 512 )
    : v128 af ( nurl_v128_add16 a f )
    : v128 be ( nurl_v128_add16 b e )
    : v128 cd ( nurl_v128_add16 c d )
    : v128 sum ( nurl_v128_packs32
    ( __hm_deep ( nurl_v128_unpacklo16 af be ) ( nurl_v128_unpacklo16 cd half ) )
    ( __hm_deep ( nurl_v128_unpackhi16 af be ) ( nurl_v128_unpackhi16 cd half ) ) )
    ^ ( nurl_v128_packus16 sum sum )
}

// Half a sample right and down: both filters, rounded once at the end.
// `side`: 0 for that alone; 1 or 2: the mean of it and of the half to the
// right on the same row, or on the next.
simd @ __hm_middle ( Slice u ) s i at i stride i side ( Slice u ) d i to i step i w i h b blend → v {
    : V128x4 first ( __hm_four s - at * 2 stride stride )
    : ~ H4Five f @ H4Five { . first a . first b . first c . first d ( __hm_row s + at * 2 stride ) }
    : ~ i y 0
    ~ < y h {
        : V128x4 g ( __hm_four s + at * + y 3 stride stride )
        : V128x4 x @ V128x4 {
            ( __hm_both . f a . f b . f c . f d . f e . g a )
            ( __hm_both . f b . f c . f d . f e . g a . g b )
            ( __hm_both . f c . f d . f e . g a . g b . g c )
            ( __hm_both . f d . f e . g a . g b . g c . g d )
        }
        : V128x4 near ? == side 1 @ V128x4 { . f c . f d . f e . g a } @ V128x4 { . f d . f e . g a . g b }
        ( __hm_out d + to * y step step w blend ? == side 0 x ( __hm_means x ( __hm_rounds near ) ) )
        = f ( __hm_next f g )
        = y + y 4
    }
}

// The w × h block of luma at (x, y), in quarters of a sample, to `d`; with
// `blend` the mean of it and what is there.
@ _h4_luma H4Plane p i x i y i w i h ( Slice u ) edge ( Slice u ) half ( Slice u ) d i to i step b blend → v {
    : i fx & x 3
    : i fy & y 3
    : i px >> x 2
    : i py >> y 2
    : ~ ( Slice u ) s . p data
    : ~ i at 0
    : ~ i stride . p stride
    : i wide ? < w 8 8 w
    // where it stands on samples of the plane, there is nothing to work out
    ? & & == 0 | fx fy & >= px 0 >= py 0 & <= + px wide . p w <= + py h . p h {
        ( __hm_full s + * py stride px stride d to step w h blend )
        ^
    } {}
    // else two more to the left and above, three to the right and below
    ? & & >= px 2 >= py 2 & <= + + px wide 3 . p w <= + + py h 3 . p h { = at + * py stride px } {
        ( __hm_edge p - px 2 - py 2 + wide 5 + h 5 edge )
        = s edge
        = stride 24
        = at 50
    }
    ? == 0 | fx fy { ( __hm_full s at stride d to step w h blend ) ^ } {}
    ( __hm_eight s at stride half d to step ? > w 8 8 w h fx fy blend )
    ? > w 8 { ( __hm_eight s + at 8 stride half d + to 8 step 8 h fx fy blend ) } {}
}

@ __hm_eight ( Slice u ) s i at i stride ( Slice u ) half ( Slice u ) d i to i step i w i h i fx i fy b blend → v {
    // the nearer full or half sample on the far side
    : i right >> fx 1
    : i below * >> fy 1 stride
    ? == fy 0 { ( __hm_across s at stride ? == fx 2 -1 right d to step w h blend ) ^ } {}
    ? == fx 0 { ( __hm_down s at stride ? == fy 2 -1 below d to step w h blend ) ^ } {}
    ? == fx 2 { ( __hm_middle s at stride ? == fy 2 0 ? == fy 1 1 2 d to step w h blend ) ^ } {}
    ? == fy 2 {
        ( __hm_down s + at right stride -1 half 0 16 8 h F )
        ( __hm_middle s at stride 0 half 8 16 8 h F )
        : ~ i y 0
        ~ < y h {
            ( __hm_out d + to * y step step w blend ( __hm_means ( slice_v128x4_low8 half * y 16 16 ) ( slice_v128x4_low8 half + 8 * y 16 16 ) ) )
            = y + y 4
        }
        ^
    } {}
    ( __hm_corner s + at right + at below stride d to step w h blend )
}

// ── Chroma ──────────────────────────────────────────────────────────

// The mean of `a` and `b`, eight samples each, by eighths.
inline @ __hc_slide v128 a v128 b v128 less v128 more → v128 {
    : v128 x ( nurl_v128_add16 ( nurl_v128_mul16 ( __hm_wide a ) less ) ( nurl_v128_mul16 ( __hm_wide b ) more ) )
    : v128 y ( nurl_v128_shr16 ( nurl_v128_add16 x ( nurl_v128_bcast16 4 ) ) 3 )
    ^ ( nurl_v128_packus16 y y )
}

inline @ __hc_slides V128x4 a V128x4 b i part → V128x4 {
    : v128 less ( nurl_v128_bcast16 - 8 part )
    : v128 more ( nurl_v128_bcast16 part )
    ^ @ V128x4 { ( __hc_slide . a a . b a less more ) ( __hc_slide . a b . b b less more ) ( __hc_slide . a c . b c less more ) ( __hc_slide . a d . b d less more ) }
}

// A row between two samples each, times 8.
inline @ __hc_between v128 a v128 b v128 less v128 more → v128 {
    ^ ( nurl_v128_add16 ( nurl_v128_mul16 ( __hm_wide a ) less ) ( nurl_v128_mul16 ( __hm_wide b ) more ) )
}

// Two of those, a row apart, the mean of them.
inline @ __hc_below v128 a v128 b v128 less v128 more → v128 {
    : v128 x ( nurl_v128_add16 ( nurl_v128_mul16 a less ) ( nurl_v128_mul16 b more ) )
    : v128 y ( nurl_v128_shr16 ( nurl_v128_add16 x ( nurl_v128_bcast16 32 ) ) 6 )
    ^ ( nurl_v128_packus16 y y )
}

// Four rows of the block at `at`, `right` and `down` eighths of a sample on.
inline @ __hc_four ( Slice u ) s i at i stride i right i down → V128x4 {
    : V128x4 a ( slice_v128x4_low8 s at stride )
    ? == down 0 { ^ ( __hc_slides a ( slice_v128x4_low8 s + at 1 stride ) right ) } {}
    ? == right 0 { ^ ( __hc_slides a ( slice_v128x4_low8 s + at stride stride ) down ) } {}
    : V128x4 b ( slice_v128x4_low8 s + at 1 stride )
    : i last + at * 4 stride
    // across first, over 8, then down over 8: no rounding till the end
    : v128 less ( nurl_v128_bcast16 - 8 right )
    : v128 more ( nurl_v128_bcast16 right )
    : v128 r0 ( __hc_between . a a . b a less more )
    : v128 r1 ( __hc_between . a b . b b less more )
    : v128 r2 ( __hc_between . a c . b c less more )
    : v128 r3 ( __hc_between . a d . b d less more )
    : v128 r4 ( __hc_between ( slice_v128_low8 s last ) ( slice_v128_low8 s + last 1 ) less more )
    : v128 upper ( nurl_v128_bcast16 - 8 down )
    : v128 lower ( nurl_v128_bcast16 down )
    ^ @ V128x4 { ( __hc_below r0 r1 upper lower ) ( __hc_below r1 r2 upper lower ) ( __hc_below r2 r3 upper lower ) ( __hc_below r3 r4 upper lower ) }
}

// One short row of 2 or 4 samples.
@ __hc_short ( Slice u ) d i at i w b blend v128 x → v {
    ? == w 4 {
        ( slice_put_v128_low4 d at ? blend ( nurl_v128_avg8u x ( slice_v128_low4 d at ) ) x )
        ^
    } {}
    : v128 y ? blend ( nurl_v128_avg8u x ( nurl_v128_set32 ( slice_u16_le d at ) 0 0 0 ) ) x
    ( slice_put_u16_le d at # i ( nurl_v128_get32 y 0 ) )
}

// The w × h block of chroma at (x, y), in eighths of a sample, to `d`, or
// its mean with what is there.
simd @ _h4_chroma H4Plane p i x i y i w i h ( Slice u ) edge ( Slice u ) d i to i step b blend → v {
    : i px >> x 3
    : i py >> y 3
    : i right & x 7
    : i down & y 7
    // where it stands on samples of the plane, there is nothing to work out
    ? & & & == 0 | right down & >= w 4 >= h 4 & >= px 0 >= py 0 & <= + px 8 . p w <= + py h . p h {
        ( __hm_full . p data + * py . p stride px . p stride d to step w h blend )
        ^
    } {}
    : ~ ( Slice u ) s . p data
    : ~ i at 0
    : ~ i stride . p stride
    // four rows at least are read, and one more of each
    : i tall ? < h 4 4 h
    ? & & >= px 0 >= py 0 & <= + px 9 . p w <= + + py tall 1 . p h { = at + * py stride px } {
        ( __hm_edge p px py 9 + tall 1 edge )
        = s edge
        = stride 24
    }
    ? | < w 4 < h 4 {
        : V128x4 four ( __hc_four s at stride right down )
        ( __hc_short d to w blend . four a )
        ( __hc_short d + to step w blend . four b )
        ? < h 4 { ^ } {}
        ( __hc_short d + to * 2 step w blend . four c )
        ( __hc_short d + to * 3 step w blend . four d )
        ^
    } {}
    : ~ i r 0
    ~ < r h {
        ( __hm_out d + to * r step step w blend ( __hc_four s + at * r stride stride right down ) )
        = r + r 4
    }
}

// ── Weights ─────────────────────────────────────────────────────────

inline @ __hm_px ( Slice u ) p i at → i32 { ^ # i32 ( slice_at [u] p at ) }

inline @ __hm_clip i32 v → u { ^ # u ? < v 0 0 ? > v 255 255 v }

// One prediction, times `factor`, shifted down by `shift`, `offset` added; in
// place.
simd @ _h4_weigh ( Slice u ) d i to i step i w i h i32 factor i32 shift i32 offset → v {
    : i32 round ? > shift 0 << 1 - shift 1 0
    : ~ i y 0
    ~ < y h {
        : ( Slice u ) o ( slice_window [u] d + to * y step w )
        : ~ i x 0
        ~ < x w {
            ( slice_put [u] o x ( __hm_clip + >> + * ( __hm_px o x ) factor round shift offset ) )
            = x + x 1
        }
        = y + y 1
    }
}

// Two predictions, the first where the result goes: each times its factor.
simd @ _h4_weigh_two ( Slice u ) s i at i stride ( Slice u ) d i to i step i w i h i32 factor0 i32 factor1 i32 shift i32 offset → v {
    : i32 round << 1 shift
    : ~ i y 0
    ~ < y h {
        : ( Slice u ) a ( slice_window [u] s + at * y stride w )
        : ( Slice u ) o ( slice_window [u] d + to * y step w )
        : ~ i x 0
        ~ < x w {
            : i32 v + + * ( __hm_px o x ) factor0 * ( __hm_px a x ) factor1 round
            ( slice_put [u] o x ( __hm_clip + >> v + shift 1 offset ) )
            = x + x 1
        }
        = y + y 1
    }
}
