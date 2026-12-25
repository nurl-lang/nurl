// packages/video/src/h264_edge.nu — the deblocking filter on one edge
// (ITU-T H.264, 8.7.2), sixteen samples at a time.
//
// The samples on the two sides of an edge lie in registers p3 to q3, one
// lane for each place along it. An edge between rows is read as it lies; one
// between columns is turned first, and back. Chroma's two planes share a
// register, half each. What a lane does follows from masks, so every lane
// does all the work and there is nothing to branch on.
//
//   _h4_edge_luma    16 samples of luma
//   _h4_edge_chroma  8 samples of Cb and the same 8 of Cr

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// How to filter: for each lane the two thresholds less one, how far a sample
// may move, and whether the lane is filtered at all.
: H4Bounds { v128 alpha v128 beta v128 limit v128 on }

: H4Four { v128 a v128 b v128 c v128 d }

: H4Eight { v128 a v128 b v128 c v128 d v128 e v128 f v128 g v128 h }

// The bytes of |a - b|.
inline @ __he_diff v128 a v128 b → v128 { ^ ( nurl_v128_or ( nurl_v128_subs8u a b ) ( nurl_v128_subs8u b a ) ) }

// Lanes, all ones or all zeros, where |a - b| is at most `most`.
inline @ __he_near v128 a v128 b v128 most → v128 {
    ^ ( nurl_v128_eq8 ( nurl_v128_subs8u ( __he_diff a b ) most ) ( nurl_v128_zero ) )
}

inline @ __he_pick v128 mask v128 yes v128 no → v128 { ^ ( nurl_v128_or ( nurl_v128_and mask yes ) ( nurl_v128_andnot mask no ) ) }

// Which lanes are filtered: the step across the edge is small enough to be
// the coding's doing and not the picture's.
inline @ __he_mask H4Bounds h v128 p1 v128 p0 v128 q0 v128 q1 → v128 {
    : v128 far ( nurl_v128_or ( nurl_v128_subs8u ( __he_diff p0 q0 ) . h alpha ) ( nurl_v128_or ( nurl_v128_subs8u ( __he_diff p1 p0 ) . h beta ) ( nurl_v128_subs8u ( __he_diff q1 q0 ) . h beta ) ) )
    ^ ( nurl_v128_and . h on ( nurl_v128_eq8 far ( nurl_v128_zero ) ) )
}

// The two samples at the edge, moved towards each other by
// ((q0 - p0) · 4 + p1 - q1 + 4) >> 3, `most` at most. The sum is made of
// means of bytes, which leave it 161 too high; the test of h264_edge in
// tests/units.nu holds every case against the formula.
inline @ __he_meet v128 p1 v128 p0 v128 q0 v128 q1 v128 most → H4Four {
    : v128 ones ( nurl_v128_bcast8 255 )
    : v128 outer ( nurl_v128_avg8u ( nurl_v128_avg8u ( nurl_v128_xor q1 ones ) p1 ) ( nurl_v128_bcast8 3 ) )
    : v128 inner ( nurl_v128_avg8u ( nurl_v128_xor p0 ones ) q0 )
    : v128 odd ( nurl_v128_and ( nurl_v128_xor p0 q0 ) ( nurl_v128_bcast8 1 ) )
    : v128 sum ( nurl_v128_adds8u ( nurl_v128_avg8u outer odd ) inner )
    : v128 up ( nurl_v128_min8u ( nurl_v128_subs8u sum ( nurl_v128_bcast8 161 ) ) most )
    : v128 down ( nurl_v128_min8u ( nurl_v128_subs8u ( nurl_v128_bcast8 161 ) sum ) most )
    ^ @ H4Four {
        p1
        ( nurl_v128_adds8u ( nurl_v128_subs8u p0 down ) up )
        ( nurl_v128_adds8u ( nurl_v128_subs8u q0 up ) down )
        q1
    }
}

// The sample next to the edge's own, drawn towards the mean of its
// neighbours, `most` at most.
inline @ __he_second v128 far v128 own v128 mean v128 most → v128 {
    // (far + mean) >> 1, rounded down
    : v128 want ( nurl_v128_sub8 ( nurl_v128_avg8u far mean ) ( nurl_v128_and ( nurl_v128_xor far mean ) ( nurl_v128_bcast8 1 ) ) )
    ^ ( nurl_v128_min8u ( nurl_v128_max8u want ( nurl_v128_subs8u own most ) ) ( nurl_v128_adds8u own most ) )
}

// Strengths 1 to 3 on luma, in the lanes `on`: p1, p0, q0, q1.
inline @ __he_soft H4Bounds h v128 on v128 p2 v128 p1 v128 p0 v128 q0 v128 q1 v128 q2 → H4Four {
    : v128 left ( nurl_v128_and on ( __he_near p2 p0 . h beta ) )
    : v128 right ( nurl_v128_and on ( __he_near q2 q0 . h beta ) )
    : v128 mean ( nurl_v128_avg8u p0 q0 )
    // one more where the second sample moves too (a mask is -1)
    : v128 most ( nurl_v128_sub8 ( nurl_v128_sub8 ( nurl_v128_and . h limit on ) left ) right )
    : H4Four m ( __he_meet p1 p0 q0 q1 most )
    ^ @ H4Four {
        ( __he_second p2 p1 mean ( nurl_v128_and . h limit left ) )
        . m b
        . m c
        ( __he_second q2 q1 mean ( nurl_v128_and . h limit right ) )
    }
}

// (2 · b + a + c + 2) >> 2, for bytes: the mean of the mean of a and c,
// rounded down, and b, rounded up.
inline @ __he_quarter v128 a v128 b v128 c → v128 {
    : v128 low ( nurl_v128_sub8 ( nurl_v128_avg8u a c ) ( nurl_v128_and ( nurl_v128_xor a c ) ( nurl_v128_bcast8 1 ) ) )
    ^ ( nurl_v128_avg8u low b )
}

// One side of a strong edge, 8 lanes of 16 bits: new p0, p1 and p2 from p3 to
// p0 and q0, q1.
inline @ __he_side v128 p3 v128 p2 v128 p1 v128 p0 v128 q0 v128 q1 → H4Four {
    : v128 near ( nurl_v128_add16 ( nurl_v128_add16 p1 p0 ) q0 )
    : v128 all ( nurl_v128_add16 near p2 )
    : v128 four ( nurl_v128_bcast16 4 )
    ^ @ H4Four {
        ( nurl_v128_shr16 ( nurl_v128_add16 ( nurl_v128_add16 ( nurl_v128_add16 all near ) q1 ) four ) 3 )
        ( nurl_v128_shr16 ( nurl_v128_add16 all ( nurl_v128_bcast16 2 ) ) 2 )
        ( nurl_v128_shr16 ( nurl_v128_add16 ( nurl_v128_add16 ( nurl_v128_shl16 ( nurl_v128_add16 p3 p2 ) 1 ) all ) four ) 3 )
        p3
    }
}

inline @ __he_low v128 a → v128 { ^ ( nurl_v128_unpacklo8 a ( nurl_v128_zero ) ) }

inline @ __he_high v128 a → v128 { ^ ( nurl_v128_unpackhi8 a ( nurl_v128_zero ) ) }

// Strength 4 on one side of luma: its new p0, p1, p2. `flat`: where the step
// across the edge is small.
inline @ __he_strong_side v128 on v128 flat v128 beta v128 p3 v128 p2 v128 p1 v128 p0 v128 q0 v128 q1 → H4Four {
    : v128 deep ( nurl_v128_and flat ( __he_near p2 p0 beta ) )
    : H4Four lo ( __he_side ( __he_low p3 ) ( __he_low p2 ) ( __he_low p1 ) ( __he_low p0 ) ( __he_low q0 ) ( __he_low q1 ) )
    : H4Four hi ( __he_side ( __he_high p3 ) ( __he_high p2 ) ( __he_high p1 ) ( __he_high p0 ) ( __he_high q0 ) ( __he_high q1 ) )
    ^ @ H4Four {
        ( __he_pick deep ( nurl_v128_packus16 . lo a . hi a ) ( __he_pick on ( __he_quarter p0 p1 q1 ) p0 ) )
        ( __he_pick deep ( nurl_v128_packus16 . lo b . hi b ) p1 )
        ( __he_pick deep ( nurl_v128_packus16 . lo c . hi c ) p2 )
        p3
    }
}

inline @ __he_strong H4Bounds h v128 on H4Eight s → H4Eight {
    // |p0 - q0| < (alpha >> 2) + 2; `alpha` here is one less
    : v128 most ( nurl_v128_add8 ( nurl_v128_and ( nurl_v128_shr16 ( nurl_v128_add8 . h alpha ( nurl_v128_bcast8 1 ) ) 2 ) ( nurl_v128_bcast8 63 ) ) ( nurl_v128_bcast8 1 ) )
    : v128 flat ( nurl_v128_and on ( __he_near . s d . s e most ) )
    : H4Four p ( __he_strong_side on flat . h beta . s a . s b . s c . s d . s e . s f )
    : H4Four q ( __he_strong_side on flat . h beta . s h . s g . s f . s e . s d . s c )
    ^ @ H4Eight { . s a . p c . p b . p a . q a . q b . q c . s h }
}

// ── Turning ─────────────────────────────────────────────────────────

// One round of dealing two halves of 128 bytes like cards. Four of them on
// rows of 8 make columns, three more the rows again.
inline @ __he_deal H4Eight s → H4Eight {
    ^ @ H4Eight {
        ( nurl_v128_unpacklo8 . s a . s e ) ( nurl_v128_unpackhi8 . s a . s e )
        ( nurl_v128_unpacklo8 . s b . s f ) ( nurl_v128_unpackhi8 . s b . s f )
        ( nurl_v128_unpacklo8 . s c . s g ) ( nurl_v128_unpackhi8 . s c . s g )
        ( nurl_v128_unpacklo8 . s d . s h ) ( nurl_v128_unpackhi8 . s d . s h )
    }
}

// The same with 64 bytes.
inline @ __he_deal4 V128x4 s → V128x4 {
    ^ @ V128x4 {
        ( nurl_v128_unpacklo8 . s a . s c ) ( nurl_v128_unpackhi8 . s a . s c )
        ( nurl_v128_unpacklo8 . s b . s d ) ( nurl_v128_unpackhi8 . s b . s d )
    }
}

// The first round for rows in a register each: row k and row k + 8.
inline @ __he_meld V128x4 a V128x4 b V128x4 c V128x4 d → H4Eight {
    ^ @ H4Eight {
        ( nurl_v128_unpacklo8 . a a . c a ) ( nurl_v128_unpacklo8 . a b . c b )
        ( nurl_v128_unpacklo8 . a c . c c ) ( nurl_v128_unpacklo8 . a d . c d )
        ( nurl_v128_unpacklo8 . b a . d a ) ( nurl_v128_unpacklo8 . b b . d b )
        ( nurl_v128_unpacklo8 . b c . d c ) ( nurl_v128_unpacklo8 . b d . d d )
    }
}

// 16 rows of 8 samples as 8 columns.
inline @ __he_columns ( Slice u ) p i at i stride → H4Eight {
    : i four * 4 stride
    ^ ( __he_deal ( __he_deal ( __he_deal ( __he_meld
    ( slice_v128x4_low8 p at stride ) ( slice_v128x4_low8 p + at four stride )
    ( slice_v128x4_low8 p + at * 2 four stride ) ( slice_v128x4_low8 p + at * 3 four stride ) ) ) ) )
}

inline @ __he_unpair ( Slice u ) p i at i stride v128 a v128 b → v {
    ( slice_put_v128x4_low8 p at stride @ V128x4 { a ( nurl_v128_unpackhi64 a a ) b ( nurl_v128_unpackhi64 b b ) } )
}

inline @ __he_rows H4Eight s ( Slice u ) p i at i stride → v {
    : H4Eight r ( __he_deal ( __he_deal ( __he_deal s ) ) )
    : i four * 4 stride
    ( __he_unpair p at stride . r a . r b )
    ( __he_unpair p + at four stride . r c . r d )
    ( __he_unpair p + at * 2 four stride . r e . r f )
    ( __he_unpair p + at * 3 four stride . r g . r h )
}

// Eight rows of 4 samples in `p` and eight in `q` as 4 columns.
inline @ __he_four_columns ( Slice u ) p ( Slice u ) q i at i stride → V128x4 {
    : i four * 4 stride
    : H4Eight s ( __he_meld
    ( slice_v128x4_low4 p at stride ) ( slice_v128x4_low4 p + at four stride )
    ( slice_v128x4_low4 q at stride ) ( slice_v128x4_low4 q + at four stride ) )
    ^ ( __he_deal4 ( __he_deal4 @ V128x4 {
        ( nurl_v128_unpacklo8 . s a . s e ) ( nurl_v128_unpacklo8 . s b . s f )
        ( nurl_v128_unpacklo8 . s c . s g ) ( nurl_v128_unpacklo8 . s d . s h )
    } ) )
}

inline @ __he_quads ( Slice u ) p i at i stride v128 x → v {
    ( slice_put_v128x4_low4 p at stride @ V128x4 { x ( nurl_v128_rotlanes1 x ) ( nurl_v128_rotlanes2 x ) ( nurl_v128_rotlanes3 x ) } )
}

// And back.
inline @ __he_four_rows H4Four m ( Slice u ) p i at ( Slice u ) q i from i stride → v {
    : V128x4 r ( __he_deal4 ( __he_deal4 @ V128x4 { . m a . m b . m c . m d } ) )
    : i four * 4 stride
    ( __he_quads p at stride . r a )
    ( __he_quads p + at four stride . r b )
    ( __he_quads q from stride . r c )
    ( __he_quads q + from four stride . r d )
}

// ── Edges ───────────────────────────────────────────────────────────

inline @ __he_empty v128 mask → b { ^ == 65535 ( nurl_v128_eqmask8 mask ( nurl_v128_zero ) ) }

// Luma's edge before the sample at `at`: between two columns of 16 rows
// (`upright`), or between two rows of 16 samples.
simd @ _h4_edge_luma ( Slice u ) p i at i stride b upright H4Bounds h b strong → v {
    ? upright {
        : H4Eight s ( __he_columns p - at 4 stride )
        : v128 on ( __he_mask h . s c . s d . s e . s f )
        ? ( __he_empty on ) { ^ } {}
        ? strong { ( __he_rows ( __he_strong h on s ) p - at 4 stride ) ^ } {}
        : i from - at 2
        ( __he_four_rows ( __he_soft h on . s b . s c . s d . s e . s f . s g ) p from p + from * 8 stride stride )
        ^
    } {}
    : V128x4 a ( slice_v128x4 p - at * 4 stride stride )
    : V128x4 b ( slice_v128x4 p at stride )
    : v128 on ( __he_mask h . a c . a d . b a . b b )
    ? ( __he_empty on ) { ^ } {}
    ? strong {
        : H4Eight n ( __he_strong h on @ H4Eight { . a a . a b . a c . a d . b a . b b . b c . b d } )
        ( slice_put_v128x4 p - at * 4 stride stride @ V128x4 { . a a . n b . n c . n d } )
        ( slice_put_v128x4 p at stride @ V128x4 { . n e . n f . n g . b d } )
    } {
        : H4Four m ( __he_soft h on . a b . a c . a d . b a . b b . b c )
        ( slice_put_v128x4 p - at * 2 stride stride @ V128x4 { . m a . m b . m c . m d } )
    }
}

inline @ __he_chroma H4Bounds h v128 on b strong v128 p1 v128 p0 v128 q0 v128 q1 → H4Four {
    ? strong {
        ^ @ H4Four { p1 ( __he_pick on ( __he_quarter p0 p1 q1 ) p0 ) ( __he_pick on ( __he_quarter q0 q1 p1 ) q0 ) q1 }
    } {}
    ^ ( __he_meet p1 p0 q0 q1 ( nurl_v128_and on ( nurl_v128_add8 . h limit ( nurl_v128_bcast8 1 ) ) ) )
}

// The same edge in both chroma planes. Cb has the low half of each lane.
simd @ _h4_edge_chroma ( Slice u ) cb ( Slice u ) cr i at i stride b upright H4Bounds h b strong → v {
    : i from - at ? upright 2 * 2 stride
    ? upright {
        : V128x4 s ( __he_four_columns cb cr from stride )
        : v128 on ( __he_mask h . s a . s b . s c . s d )
        ? ( __he_empty on ) { ^ } {}
        ( __he_four_rows ( __he_chroma h on strong . s a . s b . s c . s d ) cb from cr from stride )
        ^
    } {}
    : V128x4 b ( slice_v128x4_low8 cb from stride )
    : V128x4 r ( slice_v128x4_low8 cr from stride )
    : v128 p1 ( nurl_v128_unpacklo64 . b a . r a )
    : v128 p0 ( nurl_v128_unpacklo64 . b b . r b )
    : v128 q0 ( nurl_v128_unpacklo64 . b c . r c )
    : v128 q1 ( nurl_v128_unpacklo64 . b d . r d )
    : v128 on ( __he_mask h p1 p0 q0 q1 )
    ? ( __he_empty on ) { ^ } {}
    : H4Four m ( __he_chroma h on strong p1 p0 q0 q1 )
    ( slice_put_v128x4_low8 cb from stride @ V128x4 { . b a . m b . m c . b d } )
    ( slice_put_v128x4_low8 cr from stride @ V128x4 { . r a ( nurl_v128_unpackhi64 . m b . m b ) ( nurl_v128_unpackhi64 . m c . m c ) . r d } )
}
