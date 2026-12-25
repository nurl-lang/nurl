// packages/video/src/h264_idct.nu — from coefficients to a difference added
// onto the prediction (ITU-T H.264, 8.5).
//
// The transforms are exact in integers, and are done on whole registers: four
// columns of 32 bits, or eight of 16, which is all a stream may ask for. The
// coefficients are zero again afterwards, ready for the next block.
//
// A block's coefficients lie column after column. The standard transforms
// rows first, and because of its rounding the order counts; stored so, the
// first pass is the one that runs across them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

inline @ _h4_clamp i32 v → u { ^ # u ? < v 0 0 ? > v 255 255 v }

: H4Quad { v128 a v128 b v128 c v128 d }

// ── 4 × 4 ───────────────────────────────────────────────────────────

inline @ __hi_pass4 H4Quad s → H4Quad {
    : v128 s0 ( nurl_v128_add32 . s a . s c )
    : v128 s1 ( nurl_v128_sub32 . s a . s c )
    : v128 s2 ( nurl_v128_sub32 ( nurl_v128_sra32 . s b 1 ) . s d )
    : v128 s3 ( nurl_v128_add32 . s b ( nurl_v128_sra32 . s d 1 ) )
    ^ @ H4Quad { ( nurl_v128_add32 s0 s3 ) ( nurl_v128_add32 s1 s2 ) ( nurl_v128_sub32 s1 s2 ) ( nurl_v128_sub32 s0 s3 ) }
}

inline @ __hi_turn4 H4Quad s → H4Quad {
    : v128 x ( nurl_v128_unpacklo32 . s a . s b )
    : v128 y ( nurl_v128_unpacklo32 . s c . s d )
    : v128 z ( nurl_v128_unpackhi32 . s a . s b )
    : v128 w ( nurl_v128_unpackhi32 . s c . s d )
    ^ @ H4Quad { ( nurl_v128_unpacklo64 x y ) ( nurl_v128_unpackhi64 x y ) ( nurl_v128_unpacklo64 z w ) ( nurl_v128_unpackhi64 z w ) }
}

// Two rows of four samples and what is added to them, 16 bits a lane.
inline @ __hi_add_rows ( Slice u ) p i at i next v128 more → v {
    : v128 was ( nurl_v128_unpacklo8 ( nurl_v128_unpacklo32 ( slice_v128_low4 p at ) ( slice_v128_low4 p next ) ) ( nurl_v128_zero ) )
    : v128 now ( nurl_v128_add16 was more )
    : v128 out ( nurl_v128_packus16 now now )
    ( slice_put_v128_low4 p at out )
    ( slice_put_u32_le p next # i ( nurl_v128_get32 out 1 ) )
}

// Coefficients at `k` in `c`; samples at `at` in `p`.
simd @ _h4_add4 ( Slice i32 ) c i k ( Slice u ) p i at i stride → v {
    : ( Slice i32 ) w ( slice_window [i32] c k 16 )
    // the 32 that rounds the end result reaches every sum from here
    : v128 first ( nurl_v128_add32 ( slice_v128_i32 w 0 ) ( nurl_v128_set32 32 0 0 0 ) )
    : H4Quad across ( __hi_turn4 ( __hi_pass4 @ H4Quad { first ( slice_v128_i32 w 4 ) ( slice_v128_i32 w 8 ) ( slice_v128_i32 w 12 ) } ) )
    : H4Quad down ( __hi_pass4 across )
    ( __hi_add_rows p at + at stride ( nurl_v128_packs32 ( nurl_v128_sra32 . down a 6 ) ( nurl_v128_sra32 . down b 6 ) ) )
    ( __hi_add_rows p + at * 2 stride + at * 3 stride ( nurl_v128_packs32 ( nurl_v128_sra32 . down c 6 ) ( nurl_v128_sra32 . down d 6 ) ) )
    ( __hi_clear w 16 )
}

inline @ __hi_clear ( Slice i32 ) w i n → v {
    : ~ i z 0
    ~ < z n { ( slice_put_v128_i32 w z ( nurl_v128_zero ) ) = z + z 4 }
}

// The same for a block of n × n, 4 or 8, with only its first coefficient,
// which is the value `dc` before the last rounding.
simd @ _h4_add_flat i32 dc i n ( Slice u ) p i at i stride → v {
    : i d >> + # i dc 32 6
    : i size ? < d 0 - 0 d d
    : v128 most ( nurl_v128_bcast8 ? > size 255 255 size )
    : ~ i y 0
    ~ < y n {
        : i o + at * y stride
        : v128 x ? == n 8 ( slice_v128_low8 p o ) ( slice_v128_low4 p o )
        : v128 z ? < d 0 ( nurl_v128_subs8u x most ) ( nurl_v128_adds8u x most )
        ? == n 8 { ( slice_put_v128_low8 p o z ) } { ( slice_put_v128_low4 p o z ) }
        = y + y 1
    }
}

// ── 8 × 8 ───────────────────────────────────────────────────────────

: H4Octet { v128 a v128 b v128 c v128 d v128 e v128 f v128 g v128 h }

inline @ __hi_pass8 H4Octet s → H4Octet {
    : v128 a0 ( nurl_v128_add16 . s a . s e )
    : v128 a2 ( nurl_v128_sub16 . s a . s e )
    : v128 a4 ( nurl_v128_sub16 ( nurl_v128_sra16 . s c 1 ) . s g )
    : v128 a6 ( nurl_v128_add16 . s c ( nurl_v128_sra16 . s g 1 ) )
    : v128 b0 ( nurl_v128_add16 a0 a6 )
    : v128 b2 ( nurl_v128_add16 a2 a4 )
    : v128 b4 ( nurl_v128_sub16 a2 a4 )
    : v128 b6 ( nurl_v128_sub16 a0 a6 )
    : v128 a1 ( nurl_v128_sub16 ( nurl_v128_sub16 ( nurl_v128_sub16 . s f . s d ) . s h ) ( nurl_v128_sra16 . s h 1 ) )
    : v128 a3 ( nurl_v128_sub16 ( nurl_v128_sub16 ( nurl_v128_add16 . s b . s h ) . s d ) ( nurl_v128_sra16 . s d 1 ) )
    : v128 a5 ( nurl_v128_add16 ( nurl_v128_add16 ( nurl_v128_sub16 . s h . s b ) . s f ) ( nurl_v128_sra16 . s f 1 ) )
    : v128 a7 ( nurl_v128_add16 ( nurl_v128_add16 ( nurl_v128_add16 . s d . s f ) . s b ) ( nurl_v128_sra16 . s b 1 ) )
    : v128 b1 ( nurl_v128_add16 a1 ( nurl_v128_sra16 a7 2 ) )
    : v128 b7 ( nurl_v128_sub16 a7 ( nurl_v128_sra16 a1 2 ) )
    : v128 b3 ( nurl_v128_add16 a3 ( nurl_v128_sra16 a5 2 ) )
    : v128 b5 ( nurl_v128_sub16 ( nurl_v128_sra16 a3 2 ) a5 )
    ^ @ H4Octet {
        ( nurl_v128_add16 b0 b7 ) ( nurl_v128_add16 b2 b5 ) ( nurl_v128_add16 b4 b3 ) ( nurl_v128_add16 b6 b1 )
        ( nurl_v128_sub16 b6 b1 ) ( nurl_v128_sub16 b4 b3 ) ( nurl_v128_sub16 b2 b5 ) ( nurl_v128_sub16 b0 b7 )
    }
}

// The two halves of 64 lanes, a lane from each by turns. Three times over,
// rows are columns.
inline @ __hi_deal H4Octet s → H4Octet {
    ^ @ H4Octet {
        ( nurl_v128_unpacklo16 . s a . s e ) ( nurl_v128_unpackhi16 . s a . s e )
        ( nurl_v128_unpacklo16 . s b . s f ) ( nurl_v128_unpackhi16 . s b . s f )
        ( nurl_v128_unpacklo16 . s c . s g ) ( nurl_v128_unpackhi16 . s c . s g )
        ( nurl_v128_unpacklo16 . s d . s h ) ( nurl_v128_unpackhi16 . s d . s h )
    }
}

inline @ __hi_eight ( Slice i32 ) w i at → v128 { ^ ( nurl_v128_packs32 ( slice_v128_i32 w at ) ( slice_v128_i32 w + at 4 ) ) }

inline @ __hi_add_row ( Slice u ) p i at v128 sum → v {
    : v128 now ( nurl_v128_add16 ( nurl_v128_unpacklo8 ( slice_v128_low8 p at ) ( nurl_v128_zero ) ) ( nurl_v128_sra16 sum 6 ) )
    ( slice_put_v128_low8 p at ( nurl_v128_packus16 now now ) )
}

// Coefficients at `k` in `c`.
simd @ _h4_add8 ( Slice i32 ) c i k ( Slice u ) p i at i stride → v {
    : ( Slice i32 ) w ( slice_window [i32] c k 64 )
    : H4Octet s @ H4Octet {
        ( nurl_v128_add16 ( __hi_eight w 0 ) ( nurl_v128_set32 32 0 0 0 ) ) ( __hi_eight w 8 ) ( __hi_eight w 16 ) ( __hi_eight w 24 )
        ( __hi_eight w 32 ) ( __hi_eight w 40 ) ( __hi_eight w 48 ) ( __hi_eight w 56 )
    }
    : H4Octet o ( __hi_pass8 ( __hi_deal ( __hi_deal ( __hi_deal ( __hi_pass8 s ) ) ) ) )
    ( __hi_add_row p at . o a )
    ( __hi_add_row p + at stride . o b )
    ( __hi_add_row p + at * 2 stride . o c )
    ( __hi_add_row p + at * 3 stride . o d )
    ( __hi_add_row p + at * 4 stride . o e )
    ( __hi_add_row p + at * 5 stride . o f )
    ( __hi_add_row p + at * 6 stride . o g )
    ( __hi_add_row p + at * 7 stride . o h )
    ( __hi_clear w 64 )
}

// The first coefficients of the sixteen blocks of an Intra 16 × 16
// macroblock are transformed once more: `dc` in rows of four, to the first
// place of each block of `c`, which come in decoding order. `scale` is the
// table's first entry for the quantiser.
@ _h4_luma_dc ( Slice i32 ) dc i scale ( Slice i32 ) c → v {
    : ~ i x 0
    ~ < x 4 {
        : i a # i ( slice_at [i32] dc x )
        : i b # i ( slice_at [i32] dc + x 4 )
        : i d # i ( slice_at [i32] dc + x 8 )
        : i e # i ( slice_at [i32] dc + x 12 )
        ( slice_put [i32] dc x # i32 + + a b + d e )
        ( slice_put [i32] dc + x 4 # i32 - + a b + d e )
        ( slice_put [i32] dc + x 8 # i32 + - a b - e d )
        ( slice_put [i32] dc + x 12 # i32 + - a b - d e )
        = x + x 1
    }
    : ~ i y 0
    ~ < y 4 {
        : i r * y 4
        : i a # i ( slice_at [i32] dc r )
        : i b # i ( slice_at [i32] dc + r 1 )
        : i d # i ( slice_at [i32] dc + r 2 )
        : i e # i ( slice_at [i32] dc + r 3 )
        ( __hi_dc c scale 0 y + + a b + d e )
        ( __hi_dc c scale 1 y - + a b + d e )
        ( __hi_dc c scale 2 y + - a b - e d )
        ( __hi_dc c scale 3 y + - a b - d e )
        = y + y 1
    }
    = x 0
    ~ < x 16 { ( slice_put [i32] dc x 0 ) = x + x 1 }
}

inline @ __hi_dc ( Slice i32 ) c i scale i x i y i v → v {
    // blocks are numbered by quarters, and by quarters in those
    : i block | | | & x 1 << & y 1 1 << & x 2 1 << & y 2 2
    ( slice_put [i32] c * block 16 # i32 >> + * v scale 32 6 )
}

// The same for one chroma component's four blocks, whose first coefficients
// `dc` go to the first places of the blocks from `k` on.
@ _h4_chroma_dc ( Slice i32 ) dc i scale ( Slice i32 ) c i k → v {
    : i a # i ( slice_at [i32] dc 0 )
    : i b # i ( slice_at [i32] dc 1 )
    : i d # i ( slice_at [i32] dc 2 )
    : i e # i ( slice_at [i32] dc 3 )
    ( slice_put [i32] c k # i32 >> * + + a b + d e scale 5 )
    ( slice_put [i32] c + k 16 # i32 >> * + - a b - d e scale 5 )
    ( slice_put [i32] c + k 32 # i32 >> * - + a b + d e scale 5 )
    ( slice_put [i32] c + k 48 # i32 >> * - - a b - d e scale 5 )
    : ~ i x 0
    ~ < x 4 { ( slice_put [i32] dc x 0 ) = x + x 1 }
}
