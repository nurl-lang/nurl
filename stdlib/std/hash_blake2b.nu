// stdlib/std/hash_blake2b.nu — BLAKE2b-512 in pure NURL (RFC 7693).
//
// Unkeyed BLAKE2b with a 64-byte digest — the hash minisign uses to prehash a
// message before the Ed25519 signature (algorithm `ED`). See stdlib/std/minisign.nu.
//
// API:
//   ( blake2b512_pure ( Vec u ) data ) → ( Vec u )   64-byte digest
//
// 64-bit words, 128-byte blocks, 12 rounds. u64 constants above 2^63-1 are
// written as their negative-two's-complement i64 (no hex literals); `# u64 -N`
// reinterprets the bit pattern.
//
// Shape: the sixteen working words, the sixteen message words and the eight
// chaining words are scalar locals, never a Vec. The mixing function G and
// the round take their working words `inout`, and both are `inline`, so after
// inlining every word is an SSA value the register allocator sees whole — the
// same code the C reference gets from its G/ROUND macros. The message
// schedule σ is not a table: each of the twelve round calls below passes the
// message words in that round's σ order, so every gather is resolved at
// compile time and costs nothing at run time. No bounds check survives in the
// rounds, because there is nothing indexed left in them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// G, the quarter-round, on four working words in place.
inline @ __b2b_g inout u64 a inout u64 b inout u64 c inout u64 d u64 x u64 y → v {
    = a + + a b x
    = d ( nurl_rotr64 ^^ d a 32 )
    = c + c d
    = b ( nurl_rotr64 ^^ b c 24 )
    = a + + a b y
    = d ( nurl_rotr64 ^^ d a 16 )
    = c + c d
    = b ( nurl_rotr64 ^^ b c 63 )
}

// One round: the four column mixes, then the four diagonal mixes. s0..s15 are
// the message words already permuted by this round's σ row.
inline @ __b2b_round inout u64 v0 inout u64 v1 inout u64 v2 inout u64 v3 inout u64 v4 inout u64 v5 inout u64 v6 inout u64 v7 inout u64 v8 inout u64 v9 inout u64 v10 inout u64 v11 inout u64 v12 inout u64 v13 inout u64 v14 inout u64 v15 u64 s0 u64 s1 u64 s2 u64 s3 u64 s4 u64 s5 u64 s6 u64 s7 u64 s8 u64 s9 u64 s10 u64 s11 u64 s12 u64 s13 u64 s14 u64 s15 → v {
    ( __b2b_g v0 v4 v8 v12 s0 s1 )
    ( __b2b_g v1 v5 v9 v13 s2 s3 )
    ( __b2b_g v2 v6 v10 v14 s4 s5 )
    ( __b2b_g v3 v7 v11 v15 s6 s7 )
    ( __b2b_g v0 v5 v10 v15 s8 s9 )
    ( __b2b_g v1 v6 v11 v12 s10 s11 )
    ( __b2b_g v2 v7 v8 v13 s12 s13 )
    ( __b2b_g v3 v4 v9 v14 s14 s15 )
}

// Compress the 128-byte block `m` into the chaining words h0..h7. `t` = bytes
// hashed through this block (the high counter word is always 0 for a
// Vec-sized input); `last` is all ones for the final block, else 0.
inline @ __b2b_compress inout u64 h0 inout u64 h1 inout u64 h2 inout u64 h3 inout u64 h4 inout u64 h5 inout u64 h6 inout u64 h7 ( Slice u ) m u64 t u64 last → v {
    : u64 m0 # u64 ( slice_u64_le m 0 )
    : u64 m1 # u64 ( slice_u64_le m 8 )
    : u64 m2 # u64 ( slice_u64_le m 16 )
    : u64 m3 # u64 ( slice_u64_le m 24 )
    : u64 m4 # u64 ( slice_u64_le m 32 )
    : u64 m5 # u64 ( slice_u64_le m 40 )
    : u64 m6 # u64 ( slice_u64_le m 48 )
    : u64 m7 # u64 ( slice_u64_le m 56 )
    : u64 m8 # u64 ( slice_u64_le m 64 )
    : u64 m9 # u64 ( slice_u64_le m 72 )
    : u64 m10 # u64 ( slice_u64_le m 80 )
    : u64 m11 # u64 ( slice_u64_le m 88 )
    : u64 m12 # u64 ( slice_u64_le m 96 )
    : u64 m13 # u64 ( slice_u64_le m 104 )
    : u64 m14 # u64 ( slice_u64_le m 112 )
    : u64 m15 # u64 ( slice_u64_le m 120 )

    // v = h ‖ IV, with the counter folded into v12 and the final-block flag
    // into v14 (the IV words are those of SHA-512).
    : ~ u64 v0 h0
    : ~ u64 v1 h1
    : ~ u64 v2 h2
    : ~ u64 v3 h3
    : ~ u64 v4 h4
    : ~ u64 v5 h5
    : ~ u64 v6 h6
    : ~ u64 v7 h7
    : ~ u64 v8 # u64 7640891576956012808
    : ~ u64 v9 # u64 -4942790177534073029
    : ~ u64 v10 # u64 4354685564936845355
    : ~ u64 v11 # u64 -6534734903238641935
    : ~ u64 v12 ^^ # u64 5840696475078001361 t
    : ~ u64 v13 # u64 -7276294671716946913
    : ~ u64 v14 ^^ # u64 2270897969802886507 last
    : ~ u64 v15 # u64 6620516959819538809

    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m0 m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m14 m10 m4 m8 m9 m15 m13 m6 m1 m12 m0 m2 m11 m7 m5 m3 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m11 m8 m12 m0 m5 m2 m15 m13 m10 m14 m3 m6 m7 m1 m9 m4 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m7 m9 m3 m1 m13 m12 m11 m14 m2 m6 m5 m10 m4 m0 m15 m8 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m9 m0 m5 m7 m2 m4 m10 m15 m14 m1 m11 m12 m6 m8 m3 m13 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m2 m12 m6 m10 m0 m11 m8 m3 m4 m13 m7 m5 m15 m14 m1 m9 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m12 m5 m1 m15 m14 m13 m4 m10 m0 m7 m6 m3 m9 m2 m8 m11 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m13 m11 m7 m14 m12 m1 m3 m9 m5 m0 m15 m4 m8 m6 m2 m10 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m6 m15 m14 m9 m11 m3 m0 m8 m12 m2 m13 m7 m1 m4 m10 m5 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m10 m2 m8 m4 m7 m6 m1 m5 m15 m11 m9 m14 m3 m12 m13 m0 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m0 m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 )
    ( __b2b_round v0 v1 v2 v3 v4 v5 v6 v7 v8 v9 v10 v11 v12 v13 v14 v15 m14 m10 m4 m8 m9 m15 m13 m6 m1 m12 m0 m2 m11 m7 m5 m3 )

    = h0 ^^ ^^ h0 v0 v8
    = h1 ^^ ^^ h1 v1 v9
    = h2 ^^ ^^ h2 v2 v10
    = h3 ^^ ^^ h3 v3 v11
    = h4 ^^ ^^ h4 v4 v12
    = h5 ^^ ^^ h5 v5 v13
    = h6 ^^ ^^ h6 v6 v14
    = h7 ^^ ^^ h7 v7 v15
}

// The same with a row of the working words to a register: the four column
// mixes are one G over rows, and so are the four diagonal ones once three rows
// are turned against the fourth. That one is b, which a G finishes last and
// the next one waits for: the diagonal through b[k] is a[k-1], c[k+1], d[k+2].
inline @ __b2b_vg inout v256 a inout v256 b inout v256 c inout v256 d v256 x v256 y → v {
    = a ( nurl_v256_add64 ( nurl_v256_add64 a x ) b )
    = d ( nurl_v256_rotl64 ( nurl_v256_xor d a ) 32 )
    = c ( nurl_v256_add64 c d )
    = b ( nurl_v256_rotl64 ( nurl_v256_xor b c ) 40 )
    = a ( nurl_v256_add64 ( nurl_v256_add64 a y ) b )
    = d ( nurl_v256_rotl64 ( nurl_v256_xor d a ) 48 )
    = c ( nurl_v256_add64 c d )
    = b ( nurl_v256_rotl64 ( nurl_v256_xor b c ) 1 )
}

// The row one word on: (x1, x2, x3, x0).
inline @ __b2b_turn v256 x → v256 { ^ ( nurl_v256_shrlane64 x x ) }

inline @ __b2b_vround inout v256 a inout v256 b inout v256 c inout v256 d v256 x0 v256 y0 v256 x1 v256 y1 → v {
    ( __b2b_vg a b c d x0 y0 )
    = a ( __b2b_turn ( __b2b_turn ( __b2b_turn a ) ) )
    = c ( __b2b_turn c )
    = d ( __b2b_turn ( __b2b_turn d ) )
    ( __b2b_vg a b c d x1 y1 )
    = a ( __b2b_turn a )
    = c ( __b2b_turn ( __b2b_turn ( __b2b_turn c ) ) )
    = d ( __b2b_turn ( __b2b_turn d ) )
}

inline @ __b2b_vcompress inout v256 h0 inout v256 h1 ( Slice u ) m u64 t u64 last → v {
    : u64 m0 # u64 ( slice_u64_le m 0 )
    : u64 m1 # u64 ( slice_u64_le m 8 )
    : u64 m2 # u64 ( slice_u64_le m 16 )
    : u64 m3 # u64 ( slice_u64_le m 24 )
    : u64 m4 # u64 ( slice_u64_le m 32 )
    : u64 m5 # u64 ( slice_u64_le m 40 )
    : u64 m6 # u64 ( slice_u64_le m 48 )
    : u64 m7 # u64 ( slice_u64_le m 56 )
    : u64 m8 # u64 ( slice_u64_le m 64 )
    : u64 m9 # u64 ( slice_u64_le m 72 )
    : u64 m10 # u64 ( slice_u64_le m 80 )
    : u64 m11 # u64 ( slice_u64_le m 88 )
    : u64 m12 # u64 ( slice_u64_le m 96 )
    : u64 m13 # u64 ( slice_u64_le m 104 )
    : u64 m14 # u64 ( slice_u64_le m 112 )
    : u64 m15 # u64 ( slice_u64_le m 120 )
    : ~ v256 a h0
    : ~ v256 b h1
    : ~ v256 c ( nurl_v256_set64 # u64 7640891576956012808 # u64 -4942790177534073029 # u64 4354685564936845355 # u64 -6534734903238641935 )
    : ~ v256 d ( nurl_v256_set64 ^^ # u64 5840696475078001361 t # u64 -7276294671716946913 ^^ # u64 2270897969802886507 last # u64 6620516959819538809 )
    ( __b2b_vround a b c d ( nurl_v256_set64 m0 m2 m4 m6 ) ( nurl_v256_set64 m1 m3 m5 m7 ) ( nurl_v256_set64 m14 m8 m10 m12 ) ( nurl_v256_set64 m15 m9 m11 m13 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m14 m4 m9 m13 ) ( nurl_v256_set64 m10 m8 m15 m6 ) ( nurl_v256_set64 m5 m1 m0 m11 ) ( nurl_v256_set64 m3 m12 m2 m7 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m11 m12 m5 m15 ) ( nurl_v256_set64 m8 m0 m2 m13 ) ( nurl_v256_set64 m9 m10 m3 m7 ) ( nurl_v256_set64 m4 m14 m6 m1 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m7 m3 m13 m11 ) ( nurl_v256_set64 m9 m1 m12 m14 ) ( nurl_v256_set64 m15 m2 m5 m4 ) ( nurl_v256_set64 m8 m6 m10 m0 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m9 m5 m2 m10 ) ( nurl_v256_set64 m0 m7 m4 m15 ) ( nurl_v256_set64 m3 m14 m11 m6 ) ( nurl_v256_set64 m13 m1 m12 m8 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m2 m6 m0 m8 ) ( nurl_v256_set64 m12 m10 m11 m3 ) ( nurl_v256_set64 m1 m4 m7 m15 ) ( nurl_v256_set64 m9 m13 m5 m14 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m12 m1 m14 m4 ) ( nurl_v256_set64 m5 m15 m13 m10 ) ( nurl_v256_set64 m8 m0 m6 m9 ) ( nurl_v256_set64 m11 m7 m3 m2 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m13 m7 m12 m3 ) ( nurl_v256_set64 m11 m14 m1 m9 ) ( nurl_v256_set64 m2 m5 m15 m8 ) ( nurl_v256_set64 m10 m0 m4 m6 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m6 m14 m11 m0 ) ( nurl_v256_set64 m15 m9 m3 m8 ) ( nurl_v256_set64 m10 m12 m13 m1 ) ( nurl_v256_set64 m5 m2 m7 m4 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m10 m8 m7 m1 ) ( nurl_v256_set64 m2 m4 m6 m5 ) ( nurl_v256_set64 m13 m15 m9 m3 ) ( nurl_v256_set64 m0 m11 m14 m12 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m0 m2 m4 m6 ) ( nurl_v256_set64 m1 m3 m5 m7 ) ( nurl_v256_set64 m14 m8 m10 m12 ) ( nurl_v256_set64 m15 m9 m11 m13 ) )
    ( __b2b_vround a b c d ( nurl_v256_set64 m14 m4 m9 m13 ) ( nurl_v256_set64 m10 m8 m15 m6 ) ( nurl_v256_set64 m5 m1 m0 m11 ) ( nurl_v256_set64 m3 m12 m2 m7 ) )
    = h0 ( nurl_v256_xor h0 ( nurl_v256_xor a c ) )
    = h1 ( nurl_v256_xor h1 ( nurl_v256_xor b d ) )
}

// The blocks of `d` from `off` on, `blocks` of them, into the state; the bytes
// hashed through the first are `t`, and `last` goes with every one (the final
// block comes by itself).
simd v4 @ __b2b_run ( Slice u64 ) state ( Slice u ) d i off i blocks i t u64 last → v {
    : ( Slice u64 ) st ( slice_window [u64] state 0 8 )
    : ~ u64 h0 ( slice_at [u64] st 0 )
    : ~ u64 h1 ( slice_at [u64] st 1 )
    : ~ u64 h2 ( slice_at [u64] st 2 )
    : ~ u64 h3 ( slice_at [u64] st 3 )
    : ~ u64 h4 ( slice_at [u64] st 4 )
    : ~ u64 h5 ( slice_at [u64] st 5 )
    : ~ u64 h6 ( slice_at [u64] st 6 )
    : ~ u64 h7 ( slice_at [u64] st 7 )
    ? != ( nurl_cpu_x86_v3 ) 0 {
        : ~ v256 lo ( nurl_v256_set64 h0 h1 h2 h3 )
        : ~ v256 hi ( nurl_v256_set64 h4 h5 h6 h7 )
        : ~ i k 0
        ~ < k blocks {
            ( __b2b_vcompress lo hi ( slice_window [u] d + off * k 128 128 ) # u64 + t * k 128 last )
            = k + k 1
        }
        = h0 ( nurl_v256_get64 lo 0 )
        = h1 ( nurl_v256_get64 lo 1 )
        = h2 ( nurl_v256_get64 lo 2 )
        = h3 ( nurl_v256_get64 lo 3 )
        = h4 ( nurl_v256_get64 hi 0 )
        = h5 ( nurl_v256_get64 hi 1 )
        = h6 ( nurl_v256_get64 hi 2 )
        = h7 ( nurl_v256_get64 hi 3 )
    } {
        : ~ i k 0
        ~ < k blocks {
            ( __b2b_compress h0 h1 h2 h3 h4 h5 h6 h7 ( slice_window [u] d + off * k 128 128 ) # u64 + t * k 128 last )
            = k + k 1
        }
    }
    ( slice_put [u64] st 0 h0 )
    ( slice_put [u64] st 1 h1 )
    ( slice_put [u64] st 2 h2 )
    ( slice_put [u64] st 3 h3 )
    ( slice_put [u64] st 4 h4 )
    ( slice_put [u64] st 5 h5 )
    ( slice_put [u64] st 6 h6 )
    ( slice_put [u64] st 7 h7 )
}

@ blake2b512_pure ( Vec u ) data → ( Vec u ) {
    // h = IV, with h0 ^= 0x01010040 (digest length 64, no key, fanout and
    // depth 1).
    : ( Vec u64 ) state ( vec_with_cap [u64] 8 )
    ( vec_push [u64] state ^^ # u64 7640891576956012808 # u64 16842816 )
    ( vec_push [u64] state # u64 -4942790177534073029 )
    ( vec_push [u64] state # u64 4354685564936845355 )
    ( vec_push [u64] state # u64 -6534734903238641935 )
    ( vec_push [u64] state # u64 5840696475078001361 )
    ( vec_push [u64] state # u64 -7276294671716946913 )
    ( vec_push [u64] state # u64 2270897969802886507 )
    ( vec_push [u64] state # u64 6620516959819538809 )
    : ( Slice u64 ) st ( slice_from_vec [u64] state )

    // Every block but the last straight from the input; the last one (which
    // may be partial, or empty for an empty input) from a zero-padded copy.
    : ( Slice u ) d ( slice_from_vec [u] data )
    : i n ( slice_len [u] d )
    : i whole ? > n 0 >> - n 1 7 0
    ( __b2b_run st d 0 whole 128 0 )
    : ( Vec u ) blk ( vec_zeroed [u] 128 )
    ( slice_copy [u] ( slice_from_vec [u] blk ) ( slice_window [u] d * whole 128 - n * whole 128 ) )
    ( __b2b_run st ( slice_from_vec [u] blk ) 0 1 n # u64 -1 )

    // The state as little-endian bytes.
    : ( Vec u ) out ( vec_zeroed [u] 64 )
    : ~ i j 0
    ~ < j 8 {
        ( slice_put_u64_le ( slice_from_vec [u] out ) * j 8 # i ( slice_at [u64] st j ) )
        = j + j 1
    }
    ^ out
}
