// packages/video/src/enc_dct.nu — from a difference to levels (ITU-T H.264,
// 8.5, turned around).
//
// The transforms run on 16-bit lanes, wide enough for 8-bit samples. What
// they give lies column after column, as the decoder's side (h264_idct.nu)
// wants it. A level is a coefficient over the quantiser's step; both parts of
// that division are in tables, a factor and a shift.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_sets.nu`
$ `h264_idct.nu`

// ── Tables ──────────────────────────────────────────────────────────

// Which of the kinds of place a coefficient's is, by how its row and column
// are transformed: 3 kinds for 4 × 4 blocks, 6 for 8 × 8.
@ _e4_class i side i x i y → i {
    ? == side 4 { ^ ? == 0 & | x y 1 0 ? == 1 & & x y 1 1 2 } {}
    : i a & x 3
    : i b & y 3
    ? == 1 & & a b 1 { ^ 1 } {}
    ? == 1 & | a b 1 { ^ ? | == a 2 == b 2 5 3 } {}
    ^ ? & == a 0 == b 0 0 ? == a b 2 4
}

// The factors of 52 quantisers for blocks of side × side: a level is
// (|c| · factor + round) >> (15 + qp / 6), or 16 + for 8 × 8.
@ _e4_factors i side → ( Vec i32 ) {
    : ( Vec i ) four ( _h4_ints 18 [i | 13107 5243 8066 11916 4660 7490 10082 4194 6554 9362 3647 5825 8192 3355 5243 7282 2893 4559] )
    : ( Vec i ) eight ( _h4_ints 36 [i |
    13107 11428 20972 12222 16777 15481 11916 10826 19174 11058 14980 14290 10082 8943 15978 9675 12710 11985
    9362 8228 14913 8931 11984 11259 8192 7346 13159 7740 10486 9777 7282 6428 11570 6830 9118 8640] )
    : ( Vec i32 ) out ( vec_with_cap [i32] * 52 * side side )
    : ~ i qp 0
    ~ < qp 52 {
        : ~ i k 0
        ~ < k * side side {
            : i class ( _e4_class side / k side % k side )
            ( vec_push [i32] out # i32 ? == side 4 ( vec_at [i] four + * 3 % qp 6 class ) ( vec_at [i] eight + * 6 % qp 6 class ) )
            = k + k 1
        }
        = qp + qp 1
    }
    ^ out
}

// What a squared error of 1 in a coefficient is in squared samples, by its
// place: 1 over the length of what the transform multiplies with, squared.
@ _e4_worths i side → ( Vec f ) {
    : ( Vec f ) out ( vec_with_cap [f] * side side )
    : ~ i k 0
    ~ < k * side side {
        : i class ( _e4_class side / k side % k side )
        ( vec_push [f] out / 1.0 ? == side 4 ? == class 0 16.0 ? == class 1 100.0 40.0
        ? == class 0 64.0 ? == class 1 81.5634765625 ? == class 2 25.0 ? == class 3 72.25 ? == class 4 40.0 45.15625 )
        = k + k 1
    }
    ^ out
}

// ── 4 × 4 ───────────────────────────────────────────────────────────

inline @ __ed_pass4 H4Quad s → H4Quad {
    : v128 a ( nurl_v128_add16 . s a . s d )
    : v128 b ( nurl_v128_add16 . s b . s c )
    : v128 c ( nurl_v128_sub16 . s b . s c )
    : v128 d ( nurl_v128_sub16 . s a . s d )
    ^ @ H4Quad { ( nurl_v128_add16 a b ) ( nurl_v128_add16 ( nurl_v128_add16 d d ) c ) ( nurl_v128_sub16 a b ) ( nurl_v128_sub16 d ( nurl_v128_add16 c c ) ) }
}

// Two blocks side by side, a half of each register each: rows as columns.
inline @ __ed_turn4 H4Quad s → H4Quad {
    : v128 x ( nurl_v128_unpacklo16 . s a . s b )
    : v128 y ( nurl_v128_unpacklo16 . s c . s d )
    : v128 z ( nurl_v128_unpackhi16 . s a . s b )
    : v128 w ( nurl_v128_unpackhi16 . s c . s d )
    : v128 p ( nurl_v128_unpacklo32 x y )
    : v128 q ( nurl_v128_unpackhi32 x y )
    : v128 r ( nurl_v128_unpacklo32 z w )
    : v128 t ( nurl_v128_unpackhi32 z w )
    ^ @ H4Quad { ( nurl_v128_unpacklo64 p r ) ( nurl_v128_unpackhi64 p r ) ( nurl_v128_unpacklo64 q t ) ( nurl_v128_unpackhi64 q t ) }
}

inline @ __ed_less v128 a v128 b → v128 {
    : v128 z ( nurl_v128_zero )
    ^ ( nurl_v128_sub16 ( nurl_v128_unpacklo8 a z ) ( nurl_v128_unpacklo8 b z ) )
}

// Eight lanes of 16 bits as the first and the last four of 32.
inline @ __ed_put ( Slice i32 ) o i low i high v128 x → v {
    : v128 sign ( nurl_v128_sra16 x 15 )
    ( slice_put_v128_i32 o low ( nurl_v128_unpacklo16 x sign ) )
    ( slice_put_v128_i32 o high ( nurl_v128_unpackhi16 x sign ) )
}

inline @ __ed_two ( Slice u ) s i at i stride ( Slice u ) p i from i step ( Slice i32 ) o i k → v {
    : V128x4 a ( slice_v128x4_low8 s at stride )
    : V128x4 b ( slice_v128x4_low8 p from step )
    : H4Quad d ( __ed_pass4 ( __ed_turn4 ( __ed_pass4 @ H4Quad { ( __ed_less . a a . b a ) ( __ed_less . a b . b b ) ( __ed_less . a c . b c ) ( __ed_less . a d . b d ) } ) ) )
    ( __ed_put o k + k 16 . d a )
    ( __ed_put o + k 4 + k 20 . d b )
    ( __ed_put o + k 8 + k 24 . d c )
    ( __ed_put o + k 12 + k 28 . d d )
}

// The four blocks of 8 × 8 samples, from the difference of `s` and `p`, to 64
// words of `c` from `k` on.
simd @ _e4_fdct4x4 ( Slice u ) s i at i stride ( Slice u ) p i from i step ( Slice i32 ) c i k → v {
    : ( Slice i32 ) o ( slice_window [i32] c k 64 )
    ( __ed_two s at stride p from step o 0 )
    ( __ed_two s + at * 4 stride stride p + from * 4 step step o 32 )
}

// One block.
simd @ _e4_fdct4 ( Slice u ) s i at i stride ( Slice u ) p i from i step ( Slice i32 ) c i k → v {
    : ( Slice i32 ) o ( slice_window [i32] c k 16 )
    : V128x4 a ( slice_v128x4_low4 s at stride )
    : V128x4 b ( slice_v128x4_low4 p from step )
    : H4Quad d ( __ed_pass4 ( __ed_turn4 ( __ed_pass4 @ H4Quad { ( __ed_less . a a . b a ) ( __ed_less . a b . b b ) ( __ed_less . a c . b c ) ( __ed_less . a d . b d ) } ) ) )
    ( slice_put_v128_i32 o 0 ( nurl_v128_unpacklo16 . d a ( nurl_v128_sra16 . d a 15 ) ) )
    ( slice_put_v128_i32 o 4 ( nurl_v128_unpacklo16 . d b ( nurl_v128_sra16 . d b 15 ) ) )
    ( slice_put_v128_i32 o 8 ( nurl_v128_unpacklo16 . d c ( nurl_v128_sra16 . d c 15 ) ) )
    ( slice_put_v128_i32 o 12 ( nurl_v128_unpacklo16 . d d ( nurl_v128_sra16 . d d 15 ) ) )
}

// ── 8 × 8 ───────────────────────────────────────────────────────────

inline @ __ed_half v128 x → v128 { ^ ( nurl_v128_add16 x ( nurl_v128_sra16 x 1 ) ) }

inline @ __ed_pass8 H4Octet s → H4Octet {
    : v128 s07 ( nurl_v128_add16 . s a . s h )
    : v128 s16 ( nurl_v128_add16 . s b . s g )
    : v128 s25 ( nurl_v128_add16 . s c . s f )
    : v128 s34 ( nurl_v128_add16 . s d . s e )
    : v128 d07 ( nurl_v128_sub16 . s a . s h )
    : v128 d16 ( nurl_v128_sub16 . s b . s g )
    : v128 d25 ( nurl_v128_sub16 . s c . s f )
    : v128 d34 ( nurl_v128_sub16 . s d . s e )
    : v128 a0 ( nurl_v128_add16 s07 s34 )
    : v128 a1 ( nurl_v128_add16 s16 s25 )
    : v128 a2 ( nurl_v128_sub16 s07 s34 )
    : v128 a3 ( nurl_v128_sub16 s16 s25 )
    : v128 a4 ( nurl_v128_add16 ( nurl_v128_add16 d16 d25 ) ( __ed_half d07 ) )
    : v128 a5 ( nurl_v128_sub16 ( nurl_v128_sub16 d07 d34 ) ( __ed_half d25 ) )
    : v128 a6 ( nurl_v128_sub16 ( nurl_v128_add16 d07 d34 ) ( __ed_half d16 ) )
    : v128 a7 ( nurl_v128_add16 ( nurl_v128_sub16 d16 d25 ) ( __ed_half d34 ) )
    ^ @ H4Octet {
        ( nurl_v128_add16 a0 a1 )
        ( nurl_v128_add16 a4 ( nurl_v128_sra16 a7 2 ) )
        ( nurl_v128_add16 a2 ( nurl_v128_sra16 a3 1 ) )
        ( nurl_v128_add16 a5 ( nurl_v128_sra16 a6 2 ) )
        ( nurl_v128_sub16 a0 a1 )
        ( nurl_v128_sub16 a6 ( nurl_v128_sra16 a5 2 ) )
        ( nurl_v128_sub16 ( nurl_v128_sra16 a2 1 ) a3 )
        ( nurl_v128_sub16 ( nurl_v128_sra16 a4 2 ) a7 )
    }
}

inline @ __ed_deal H4Octet s → H4Octet {
    ^ @ H4Octet {
        ( nurl_v128_unpacklo16 . s a . s e ) ( nurl_v128_unpackhi16 . s a . s e )
        ( nurl_v128_unpacklo16 . s b . s f ) ( nurl_v128_unpackhi16 . s b . s f )
        ( nurl_v128_unpacklo16 . s c . s g ) ( nurl_v128_unpackhi16 . s c . s g )
        ( nurl_v128_unpacklo16 . s d . s h ) ( nurl_v128_unpackhi16 . s d . s h )
    }
}

simd @ _e4_fdct8 ( Slice u ) s i at i stride ( Slice u ) p i from i step ( Slice i32 ) c i k → v {
    : ( Slice i32 ) o ( slice_window [i32] c k 64 )
    : V128x4 a ( slice_v128x4_low8 s at stride )
    : V128x4 b ( slice_v128x4_low8 p from step )
    : V128x4 e ( slice_v128x4_low8 s + at * 4 stride stride )
    : V128x4 g ( slice_v128x4_low8 p + from * 4 step step )
    : H4Octet d ( __ed_pass8 ( __ed_deal ( __ed_deal ( __ed_deal ( __ed_pass8 @ H4Octet {
        ( __ed_less . a a . b a ) ( __ed_less . a b . b b ) ( __ed_less . a c . b c ) ( __ed_less . a d . b d )
        ( __ed_less . e a . g a ) ( __ed_less . e b . g b ) ( __ed_less . e c . g c ) ( __ed_less . e d . g d )
    } ) ) ) ) )
    ( __ed_put o 0 4 . d a ) ( __ed_put o 8 12 . d b ) ( __ed_put o 16 20 . d c ) ( __ed_put o 24 28 . d d )
    ( __ed_put o 32 36 . d e ) ( __ed_put o 40 44 . d f ) ( __ed_put o 48 52 . d g ) ( __ed_put o 56 60 . d h )
}

// ── Levels ──────────────────────────────────────────────────────────

// The levels of the `n` coefficients from `k` on, 16 or 64; T when one is not
// 0.
simd @ _e4_quant ( Slice i32 ) c i k i n ( Slice i32 ) factors i32 round i32 shift ( Slice i32 ) lev → b {
    : i size ? == n 64 64 16
    : ( Slice i32 ) a ( slice_window [i32] c k size )
    : ( Slice i32 ) o ( slice_window [i32] lev k size )
    : ( Slice i32 ) m ( slice_prefix [i32] factors size )
    : i32 down & shift # i32 31
    : ~ i32 any 0
    : ~ i j 0
    ~ < j size {
        : i32 x ( slice_at [i32] a j )
        : i32 sign >> x 31
        : i32 v >> + * - ^^ x sign sign ( slice_at [i32] m j ) round down
        = any | any v
        ( slice_put [i32] o j - ^^ v sign sign )
        = j + j 1
    }
    ^ != any # i32 0
}

// What the decoder makes of the levels.
simd @ _e4_scale ( Slice i32 ) lev i k i n ( Slice i32 ) scale i32 shift ( Slice i32 ) out → v {
    : i size ? == n 64 64 16
    : ( Slice i32 ) a ( slice_window [i32] lev k size )
    : ( Slice i32 ) o ( slice_window [i32] out k size )
    : ( Slice i32 ) m ( slice_prefix [i32] scale size )
    : i32 down & shift # i32 31
    : i32 round << # i32 1 - down 1
    : ~ i j 0
    ~ < j size {
        ( slice_put [i32] o j >> + * ( slice_at [i32] a j ) ( slice_at [i32] m j ) round down )
        = j + j 1
    }
}

// One level of a coefficient that was transformed once more.
inline @ _e4_level i v i factor i round i shift → i {
    ^ ? < v 0 - 0 >> + * - 0 v factor round shift >> + * v factor round shift
}

// The first coefficients of the sixteen blocks of a macroblock, taken out of
// `c`, transformed (8.5.10) and quantised into `dc`, in rows of four. T when
// one is not 0.
@ _e4_luma_dc ( Slice i32 ) c ( Slice i32 ) dc i factor i round i shift → b {
    : ~ i k 0
    ~ < k 16 {
        : i x | & k 1 & >> k 1 2
        : i y | & >> k 1 1 & >> k 2 2
        ( slice_put [i32] dc + * 4 y x ( slice_at [i32] c * 16 k ) )
        ( slice_put [i32] c * 16 k # i32 0 )
        = k + k 1
    }
    : ~ i pass 0
    : ~ i any 0
    ~ < pass 2 {
        : i step ? == pass 0 1 4
        : i next ? == pass 0 4 1
        = k 0
        ~ < k 4 {
            : i at * k next
            : i a # i ( slice_at [i32] dc at )
            : i b # i ( slice_at [i32] dc + at step )
            : i d # i ( slice_at [i32] dc + at * 2 step )
            : i e # i ( slice_at [i32] dc + at * 3 step )
            : i o0 + + a b + d e
            : i o1 - + a b + d e
            : i o2 + - a b - e d
            : i o3 + - a b - d e
            ? == pass 0 {
                ( slice_put [i32] dc at # i32 o0 ) ( slice_put [i32] dc + at step # i32 o1 )
                ( slice_put [i32] dc + at * 2 step # i32 o2 ) ( slice_put [i32] dc + at * 3 step # i32 o3 )
            } {
                : i l0 ( _e4_level >> + o0 1 1 factor * 2 round + shift 1 )
                : i l1 ( _e4_level >> + o1 1 1 factor * 2 round + shift 1 )
                : i l2 ( _e4_level >> + o2 1 1 factor * 2 round + shift 1 )
                : i l3 ( _e4_level >> + o3 1 1 factor * 2 round + shift 1 )
                = any | any | | l0 l1 | l2 l3
                ( slice_put [i32] dc at # i32 l0 ) ( slice_put [i32] dc + at step # i32 l1 )
                ( slice_put [i32] dc + at * 2 step # i32 l2 ) ( slice_put [i32] dc + at * 3 step # i32 l3 )
            }
            = k + k 1
        }
        = pass + pass 1
    }
    ^ != any 0
}

// The same for the four of a chroma component, whose blocks begin at `k`.
@ _e4_chroma_dc ( Slice i32 ) c i k ( Slice i32 ) dc i factor i round i shift → b {
    : i a # i ( slice_at [i32] c k )
    : i b # i ( slice_at [i32] c + k 16 )
    : i d # i ( slice_at [i32] c + k 32 )
    : i e # i ( slice_at [i32] c + k 48 )
    : ~ i j 0
    ~ < j 4 { ( slice_put [i32] c + k * 16 j # i32 0 ) = j + j 1 }
    : i l0 ( _e4_level + + a b + d e factor * 2 round + shift 1 )
    : i l1 ( _e4_level + - a b - d e factor * 2 round + shift 1 )
    : i l2 ( _e4_level - + a b + d e factor * 2 round + shift 1 )
    : i l3 ( _e4_level - - a b - d e factor * 2 round + shift 1 )
    ( slice_put [i32] dc 0 # i32 l0 ) ( slice_put [i32] dc 1 # i32 l1 )
    ( slice_put [i32] dc 2 # i32 l2 ) ( slice_put [i32] dc 3 # i32 l3 )
    ^ != 0 | | l0 l1 | l2 l3
}
