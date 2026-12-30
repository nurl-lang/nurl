// stdlib/std/hash_sha256.nu — FIPS 180-4 SHA-256 in pure NURL.
//
// API:
//   ( sha256_pure ( Vec u ) data )       → ( Vec u )   32-byte digest
//   ( hmac_sha256_pure ( Vec u ) key
//                       ( Vec u ) msg )   → ( Vec u )   32-byte HMAC
//   ( sha256_init ) → Sha256, sha256_update / _final / _snapshot — the
//   streaming core below; the handle releases itself.
//   ( hmac_sha256_key ( Vec u ) key )   → HmacSha256  a prepared key
//   ( hmac_sha256_mac HmacSha256 k
//                     ( Vec u ) msg )   → ( Vec u )   32-byte HMAC
//   ( hmac_sha256_mac_in HmacSha256 k ( Vec u ) msg
//                        ( Vec u ) out i at ) → b     into out[at, at+32)

$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/bytes.nu`

// Right-rotate u32 by c bits (0 < c < 32).
//
// `nurl_rotr32` is the compiler's funnel-shift primitive: one `ror`
// instruction on every ISA that has one. Spelled as the shift pair and
// the `or` it replaces, the two shifts also had to be materialised as
// 32-bit values first, and the six rotations a SHA-256 round performs
// each paid for that. This routine runs 64 times per 64-byte block, on
// every transcript hash, every HKDF expansion and every HMAC of the TLS
// handshake.
inline @ __sha256_rotr u32 x i c → u32 {
    ^ # u32 ( nurl_rotr32 # u64 x # u64 c )
}

// ── 64-entry round-constant table per FIPS 180-4 §4.2.2 ────────────

// One process-wide copy of the round-constant table, built on first use
// and BORROWED by every handle: the table is a public constant, and a TLS
// key schedule runs one `sha256_init` per HMAC leg — a 64-word build and
// a heap alloc/free per digest bought nothing. Two first callers may both
// build: the runtime's publish-once slot 3 picks one, and the other copy
// is dropped (stdlib/std/tls_server.nu keeps the slot registry).
@ __sha256_k_shared → ( Vec u32 ) {
    : ~ i w ( once_published 3 )
    // The winner lives for the rest of the program.
    ? == w 0 { = w ( vec_publish_once [u32] 3 ( __sha256_K ) ) } {}
    ^ # ( Vec u32 ) w
}

@ __sha256_K → ( Vec u32 ) {
    // Filled by index through a raw `*u32`.
    : ( Vec u32 ) k ( vec_with_cap [u32] 64 )
    : b _l ( vec_set_len [u32] k 64 )
    : *u32 kp ( vec_data [u32] k )
    = . kp 0 # u32 1116352408 = . kp 1 # u32 1899447441 = . kp 2 # u32 3049323471 = . kp 3 # u32 3921009573
    = . kp 4 # u32 961987163 = . kp 5 # u32 1508970993 = . kp 6 # u32 2453635748 = . kp 7 # u32 2870763221
    = . kp 8 # u32 3624381080 = . kp 9 # u32 310598401 = . kp 10 # u32 607225278 = . kp 11 # u32 1426881987
    = . kp 12 # u32 1925078388 = . kp 13 # u32 2162078206 = . kp 14 # u32 2614888103 = . kp 15 # u32 3248222580
    = . kp 16 # u32 3835390401 = . kp 17 # u32 4022224774 = . kp 18 # u32 264347078 = . kp 19 # u32 604807628
    = . kp 20 # u32 770255983 = . kp 21 # u32 1249150122 = . kp 22 # u32 1555081692 = . kp 23 # u32 1996064986
    = . kp 24 # u32 2554220882 = . kp 25 # u32 2821834349 = . kp 26 # u32 2952996808 = . kp 27 # u32 3210313671
    = . kp 28 # u32 3336571891 = . kp 29 # u32 3584528711 = . kp 30 # u32 113926993 = . kp 31 # u32 338241895
    = . kp 32 # u32 666307205 = . kp 33 # u32 773529912 = . kp 34 # u32 1294757372 = . kp 35 # u32 1396182291
    = . kp 36 # u32 1695183700 = . kp 37 # u32 1986661051 = . kp 38 # u32 2177026350 = . kp 39 # u32 2456956037
    = . kp 40 # u32 2730485921 = . kp 41 # u32 2820302411 = . kp 42 # u32 3259730800 = . kp 43 # u32 3345764771
    = . kp 44 # u32 3516065817 = . kp 45 # u32 3600352804 = . kp 46 # u32 4094571909 = . kp 47 # u32 275423344
    = . kp 48 # u32 430227734 = . kp 49 # u32 506948616 = . kp 50 # u32 659060556 = . kp 51 # u32 883997877
    = . kp 52 # u32 958139571 = . kp 53 # u32 1322822218 = . kp 54 # u32 1537002063 = . kp 55 # u32 1747873779
    = . kp 56 # u32 1955562222 = . kp 57 # u32 2024104815 = . kp 58 # u32 2227730452 = . kp 59 # u32 2361852424
    = . kp 60 # u32 2428436474 = . kp 61 # u32 2756734187 = . kp 62 # u32 3204031479 = . kp 63 # u32 3329325298
    ^ k
}

// ── Transform one 64-byte block. Mutates state (8 × u32) in place.
//
// Every limb here goes through a raw `*u32` / `*u` rather than the
// bounds-checked Vec accessors. One block used to make about 380 of those
// calls — 64 pushes to build the message schedule, 192 gets to expand it,
// and 128 more to read K and the schedule back in the round loop — for a
// compression function whose actual work is 64 rounds of ALU. The indices
// are all fixed-count and provably in range, so the checks were pure
// overhead; they showed up as 12% of a TLS handshake.
//
// The schedule `mp` is the caller's 64-word scratch, allocated once per
// hash instead of once per block; the block is the 64 bytes at `bp`.
//
// The rounds run eight to a pass, each one `inline` call updating the two
// words a round changes (`inout`) with the variables written already
// rotated into their roles, so no round moves a word — 1.21x the rolled
// loop that shifted all eight every round. Fully unrolled, with the
// schedule in registers too, the transform was 10 KB of code, slower than
// this, and every program that hashes compiled a third of a second longer.

// One round: T1 = h + Σ1(e) + Ch(e, f, g) + (k + w), T2 = Σ0(a) + Maj(a, b, c);
// d += T1, h = T1 + T2 — the next round sees h as a, d as e.
inline @ __sha256_rnd u32 a u32 b u32 c inout u32 d u32 e u32 f u32 g inout u32 h u32 wk inout u32 bc → v {
    : u32 s1 ^^ ^^ ( __sha256_rotr e 6 ) ( __sha256_rotr e 11 ) ( __sha256_rotr e 25 )
    : u32 ch ^^ g & e ^^ f g
    : u32 t1 + + + h s1 ch wk
    : u32 s0 ^^ ^^ ( __sha256_rotr a 2 ) ( __sha256_rotr a 13 ) ( __sha256_rotr a 22 )
    // Maj(a, b, c) = b ^ ((a ^ b) & (b ^ c)), and this round's a ^ b is
    // the next round's b ^ c: one operation fewer a round.
    : u32 ab ^^ a b
    : u32 mj ^^ b & ab bc
    = bc ab
    = d + d t1
    = h + t1 + s0 mj
}

// σ0 and σ1 of the message schedule on four words at once. A right
// rotate by n is a left one by 32 − n, and a shift right by n the left
// rotate by 32 − n with its top n bits masked off.
@ __sha256_s0x4 v128 x → v128 {
    : v128 sh ( nurl_v128_and ( nurl_v128_rotl32 x 29 ) ( nurl_v128_bcast32 536870911 ) )
    ^ ( nurl_v128_xor ( nurl_v128_xor ( nurl_v128_rotl32 x 25 ) ( nurl_v128_rotl32 x 14 ) ) sh )
}

@ __sha256_s1x4 v128 x → v128 {
    : v128 sh ( nurl_v128_and ( nurl_v128_rotl32 x 22 ) ( nurl_v128_bcast32 4194303 ) )
    ^ ( nurl_v128_xor ( nurl_v128_xor ( nurl_v128_rotl32 x 15 ) ( nurl_v128_rotl32 x 13 ) ) sh )
}

// One step of the message schedule on v128: from x0..x3 = W[t−16..t−1]
// the four words W[t..t+3] = W[t−16] + σ0(W[t−15]) + W[t−7] + σ1(W[t−2]).
// The last two σ1 terms are of the step's own first two words, so σ1
// runs twice on half the lanes. The window moves on by four, and
// W[t..t+3] + K[t..t+3] goes to mp at byte offset `o` for the rounds.
// SAFETY: requires 16 bytes at kp + o and mp + o. Called by
// __sha256_transform_sw with o in 64 … 240, steps of 16, on 256-byte tables.
inline raw @ __sha256_step4 inout v128 x0 inout v128 x1 inout v128 x2 inout v128 x3 * u32 kp * u32 mp i o → v {
    : v128 base ( nurl_v128_add32 ( nurl_v128_add32 x0 ( nurl_v128_alignr4 x3 x2 ) ) ( __sha256_s0x4 ( nurl_v128_alignr4 x1 x0 ) ) )
    : v128 n01 ( nurl_v128_add32 base ( nurl_v128_and ( __sha256_s1x4 ( nurl_v128_unpackhi64 x3 x3 ) ) ( nurl_v128_set32 -1 -1 0 0 ) ) )
    : v128 nw ( nurl_v128_add32 n01 ( nurl_v128_and ( __sha256_s1x4 ( nurl_v128_unpacklo64 n01 n01 ) ) ( nurl_v128_set32 0 0 -1 -1 ) ) )
    = x0 x1
    = x1 x2
    = x2 x3
    = x3 nw
    ( nurl_v128_st # s + # i mp o ( nurl_v128_add32 nw ( nurl_v128_ld # s + # i kp o ) ) )
}

// The rounds read W[t] + K[t] from mp and add nothing to it. The
// schedule runs eight words ahead, inside the round loop, so its vector
// arithmetic fills the issue slots that the rounds' dependency chain
// leaves idle. Run as a separate pass before the rounds, the same
// arithmetic added about three cycles a round, and the scalar schedule
// before it cost as much. Not `simd`: the baseline SSE2 lowering is
// within 3 % of an x86-64-v3 clone, and a second copy of the transform
// would make every program that hashes compile slower.
// SAFETY: requires 8 words at sp, 64 bytes at bp, and 64 words each at kp and
// mp: every offset is a literal or a round number below 64. Called by
// __sha256_blocks.
raw @ __sha256_transform_sw * u32 sp * u bp * u32 kp * u32 mp → v {
    : ~ v128 x0 ( nurl_v128_bswap32 ( nurl_v128_ld # s bp ) )
    : ~ v128 x1 ( nurl_v128_bswap32 ( nurl_v128_ld # s + # i bp 16 ) )
    : ~ v128 x2 ( nurl_v128_bswap32 ( nurl_v128_ld # s + # i bp 32 ) )
    : ~ v128 x3 ( nurl_v128_bswap32 ( nurl_v128_ld # s + # i bp 48 ) )
    ( nurl_v128_st # s mp ( nurl_v128_add32 x0 ( nurl_v128_ld # s kp ) ) )
    ( nurl_v128_st # s + # i mp 16 ( nurl_v128_add32 x1 ( nurl_v128_ld # s + # i kp 16 ) ) )
    ( nurl_v128_st # s + # i mp 32 ( nurl_v128_add32 x2 ( nurl_v128_ld # s + # i kp 32 ) ) )
    ( nurl_v128_st # s + # i mp 48 ( nurl_v128_add32 x3 ( nurl_v128_ld # s + # i kp 48 ) ) )

    : ~ u32 a . sp 0
    : ~ u32 b . sp 1
    : ~ u32 c . sp 2
    : ~ u32 d . sp 3
    : ~ u32 e . sp 4
    : ~ u32 f . sp 5
    : ~ u32 g . sp 6
    : ~ u32 h . sp 7
    : ~ u32 bc ^^ b c

    // Eight rounds a pass: eight rounds rotate a..h back to their own
    // names, so no round moves a word. Passes 0..5 also make
    // W[ri+16..ri+23], which pass 2 and later read.
    : ~ i ri 0
    ~ < ri 64 {
        ? < ri 48 {
            ( __sha256_step4 x0 x1 x2 x3 kp mp * + ri 16 4 )
            ( __sha256_step4 x0 x1 x2 x3 kp mp * + ri 20 4 )
        } {}
        ( __sha256_rnd a b c d e f g h . mp ri bc )
        ( __sha256_rnd h a b c d e f g . mp + ri 1 bc )
        ( __sha256_rnd g h a b c d e f . mp + ri 2 bc )
        ( __sha256_rnd f g h a b c d e . mp + ri 3 bc )
        ( __sha256_rnd e f g h a b c d . mp + ri 4 bc )
        ( __sha256_rnd d e f g h a b c . mp + ri 5 bc )
        ( __sha256_rnd c d e f g h a b . mp + ri 6 bc )
        ( __sha256_rnd b c d e f g h a . mp + ri 7 bc )
        = ri + ri 8
    }

    = . sp 0 + . sp 0 a
    = . sp 1 + . sp 1 b
    = . sp 2 + . sp 2 c
    = . sp 3 + . sp 3 d
    = . sp 4 + . sp 4 e
    = . sp 5 + . sp 5 f
    = . sp 6 + . sp 6 g
    = . sp 7 + . sp 7 h
}

// ── The SHA extensions (SHA-NI) ─────────────────────────────────────
//
// Where the CPU has them (`nurl_cpu_has_sha`: Goldmont, Ice Lake and
// later Intel, every Zen), a block is 32 SHA256RNDS2 — two rounds each —
// and 12 + 12 SHA256MSG1 / MSG2 for the schedule, against the 64 rounds
// of ALU above: several times the throughput. The kernel takes a run of
// blocks so the state stays in its two registers from the first to the
// last; the dispatch (`__sha256_blocks`) asks once per run.
//
// Intel's arrangement (compiler: __emit_sha_prim): the state as the
// halves (A, B, E, F) and (C, D, G, H), lanes 3..0, so lane 0 is F and
// H. Each group of four rounds adds four schedule words to their round
// constants, runs two rounds into (C, D, G, H) and two more — the upper
// pair of words moved down — into (A, B, E, F), the halves trading roles
// every call. The schedule runs alongside in m0..m3, group g using
// m[g mod 4]: m[g+1] is finished (the W[t−7] term, then MSG2's σ1) from
// group 3 to 14, and m[g−1] started (MSG1's σ0) from group 1 to 12.
// `g` is public — the branches choose by the round number only.
// SAFETY: requires 8 words at sp, 64 · nblk bytes at bp and 64 words at kp,
// and a CPU with SHA-NI, which __sha256_blocks, the one caller, has asked
// for.
raw @ __sha256_blocks_ni * u32 sp * u bp i nblk * u32 kp → v {
    : ~ v128 abef ( nurl_v128_set32 # i . sp 5 # i . sp 4 # i . sp 1 # i . sp 0 )
    : ~ v128 cdgh ( nurl_v128_set32 # i . sp 7 # i . sp 6 # i . sp 3 # i . sp 2 )
    : ~ i blk 0
    ~ < blk nblk {
        : i at + # i bp * blk 64
        : v128 abef0 abef
        : v128 cdgh0 cdgh
        : ~ v128 m0 ( nurl_v128_bswap32 ( nurl_v128_ld # s at ) )
        : ~ v128 m1 ( nurl_v128_bswap32 ( nurl_v128_ld # s + at 16 ) )
        : ~ v128 m2 ( nurl_v128_bswap32 ( nurl_v128_ld # s + at 32 ) )
        : ~ v128 m3 ( nurl_v128_bswap32 ( nurl_v128_ld # s + at 48 ) )
        // Four groups a pass, so each m keeps its name.
        : ~ i q 0
        ~ < q 4 {
            : i kq + # i kp * q 64
            // group 4q: m0
            : ~ v128 wk ( nurl_v128_add32 m0 ( nurl_v128_ld # s kq ) )
            = cdgh ( nurl_v128_sha256rnds2 cdgh abef wk )
            ? > q 0 { = m1 ( nurl_v128_sha256msg2 ( nurl_v128_add32 m1 ( nurl_v128_alignr4 m0 m3 ) ) m0 ) } {}
            = abef ( nurl_v128_sha256rnds2 abef cdgh ( nurl_v128_rotlanes2 wk ) )
            ? > q 0 { = m3 ( nurl_v128_sha256msg1 m3 m0 ) } {}
            // group 4q + 1: m1
            = wk ( nurl_v128_add32 m1 ( nurl_v128_ld # s + kq 16 ) )
            = cdgh ( nurl_v128_sha256rnds2 cdgh abef wk )
            ? > q 0 { = m2 ( nurl_v128_sha256msg2 ( nurl_v128_add32 m2 ( nurl_v128_alignr4 m1 m0 ) ) m1 ) } {}
            = abef ( nurl_v128_sha256rnds2 abef cdgh ( nurl_v128_rotlanes2 wk ) )
            ? < q 3 { = m0 ( nurl_v128_sha256msg1 m0 m1 ) } {}
            // group 4q + 2: m2
            = wk ( nurl_v128_add32 m2 ( nurl_v128_ld # s + kq 32 ) )
            = cdgh ( nurl_v128_sha256rnds2 cdgh abef wk )
            ? > q 0 { = m3 ( nurl_v128_sha256msg2 ( nurl_v128_add32 m3 ( nurl_v128_alignr4 m2 m1 ) ) m2 ) } {}
            = abef ( nurl_v128_sha256rnds2 abef cdgh ( nurl_v128_rotlanes2 wk ) )
            ? < q 3 { = m1 ( nurl_v128_sha256msg1 m1 m2 ) } {}
            // group 4q + 3: m3
            = wk ( nurl_v128_add32 m3 ( nurl_v128_ld # s + kq 48 ) )
            = cdgh ( nurl_v128_sha256rnds2 cdgh abef wk )
            ? < q 3 { = m0 ( nurl_v128_sha256msg2 ( nurl_v128_add32 m0 ( nurl_v128_alignr4 m3 m2 ) ) m3 ) } {}
            = abef ( nurl_v128_sha256rnds2 abef cdgh ( nurl_v128_rotlanes2 wk ) )
            ? < q 3 { = m2 ( nurl_v128_sha256msg1 m2 m3 ) } {}
            = q + q 1
        }
        = abef ( nurl_v128_add32 abef abef0 )
        = cdgh ( nurl_v128_add32 cdgh cdgh0 )
        = blk + blk 1
    }
    = . sp 0 # u32 ( nurl_v128_get32 abef 3 )
    = . sp 1 # u32 ( nurl_v128_get32 abef 2 )
    = . sp 4 # u32 ( nurl_v128_get32 abef 1 )
    = . sp 5 # u32 ( nurl_v128_get32 abef 0 )
    = . sp 2 # u32 ( nurl_v128_get32 cdgh 3 )
    = . sp 3 # u32 ( nurl_v128_get32 cdgh 2 )
    = . sp 6 # u32 ( nurl_v128_get32 cdgh 1 )
    = . sp 7 # u32 ( nurl_v128_get32 cdgh 0 )
}

// ── ARMv8's SHA-256 instructions (FEAT_SHA256) ──────────────────────
//
// Where the CPU has them (`nurl_cpu_has_sha_arm`: Graviton, Ampere,
// Apple and every other ARMv8 core with the Cryptographic Extension), a
// block is 16 SHA256H / SHA256H2 pairs — four rounds each — and 12 + 12
// SHA256SU0 / SU1 for the schedule. ARM's arrangement (compiler:
// __emit_sha_a64_prim) keeps the state as (A, B, C, D) and (E, F, G, H),
// lanes 0..3, which is the state words' own order: H answers the four
// rounds' new (A, B, C, D) from both halves, H2 the new (E, F, G, H)
// from the (A, B, C, D) before them. Group g uses m[g mod 4], and while
// g < 12 rebuilds it for group g + 4: SU0 with the next block of words,
// then SU1 with the two after it (already rebuilt where they come
// later). `q` is public — the branch chooses by the round number only.
// SAFETY: as __sha256_blocks_ni, on a CPU with ARMv8's SHA-256 instructions.
raw @ __sha256_blocks_ce * u32 sp * u bp i nblk * u32 kp → v {
    : ~ v128 abcd ( nurl_v128_ld # s sp )
    : ~ v128 efgh ( nurl_v128_ld # s + # i sp 16 )
    : ~ i blk 0
    ~ < blk nblk {
        : i at + # i bp * blk 64
        : v128 abcd0 abcd
        : v128 efgh0 efgh
        : ~ v128 m0 ( nurl_v128_bswap32 ( nurl_v128_ld # s at ) )
        : ~ v128 m1 ( nurl_v128_bswap32 ( nurl_v128_ld # s + at 16 ) )
        : ~ v128 m2 ( nurl_v128_bswap32 ( nurl_v128_ld # s + at 32 ) )
        : ~ v128 m3 ( nurl_v128_bswap32 ( nurl_v128_ld # s + at 48 ) )
        : ~ i q 0
        ~ < q 4 {
            : i kq + # i kp * q 64
            // group 4q: m0
            : ~ v128 wk ( nurl_v128_add32 m0 ( nurl_v128_ld # s kq ) )
            : ~ v128 a0 abcd
            = abcd ( nurl_v128_sha256h abcd efgh wk )
            = efgh ( nurl_v128_sha256h2 efgh a0 wk )
            ? < q 3 { = m0 ( nurl_v128_sha256su1 ( nurl_v128_sha256su0 m0 m1 ) m2 m3 ) } {}
            // group 4q + 1: m1
            = wk ( nurl_v128_add32 m1 ( nurl_v128_ld # s + kq 16 ) )
            = a0 abcd
            = abcd ( nurl_v128_sha256h abcd efgh wk )
            = efgh ( nurl_v128_sha256h2 efgh a0 wk )
            ? < q 3 { = m1 ( nurl_v128_sha256su1 ( nurl_v128_sha256su0 m1 m2 ) m3 m0 ) } {}
            // group 4q + 2: m2
            = wk ( nurl_v128_add32 m2 ( nurl_v128_ld # s + kq 32 ) )
            = a0 abcd
            = abcd ( nurl_v128_sha256h abcd efgh wk )
            = efgh ( nurl_v128_sha256h2 efgh a0 wk )
            ? < q 3 { = m2 ( nurl_v128_sha256su1 ( nurl_v128_sha256su0 m2 m3 ) m0 m1 ) } {}
            // group 4q + 3: m3
            = wk ( nurl_v128_add32 m3 ( nurl_v128_ld # s + kq 48 ) )
            = a0 abcd
            = abcd ( nurl_v128_sha256h abcd efgh wk )
            = efgh ( nurl_v128_sha256h2 efgh a0 wk )
            ? < q 3 { = m3 ( nurl_v128_sha256su1 ( nurl_v128_sha256su0 m3 m0 ) m1 m2 ) } {}
            = q + q 1
        }
        = abcd ( nurl_v128_add32 abcd abcd0 )
        = efgh ( nurl_v128_add32 efgh efgh0 )
        = blk + blk 1
    }
    ( nurl_v128_st # s sp abcd )
    ( nurl_v128_st # s + # i sp 16 efgh )
}

// `nblk` consecutive blocks at `bp` into the state at `sp`: the SHA-NI
// kernel where the CPU has it, ARMv8's SHA-256 instructions on AArch64,
// the portable rounds otherwise (`mp` is their schedule scratch). Each
// question is a constant false off its own architecture, so a build
// keeps only its target's kernel. NURL_CPU_SHA=0 forces the portable
// path on either.
@ __sha256_blocks * u32 sp * u bp i nblk * u32 kp * u32 mp → v {
    ? ( nurl_cpu_has_sha ) { ( __sha256_blocks_ni sp bp nblk kp ) ^ v } {}
    ? ( nurl_cpu_has_sha_arm ) { ( __sha256_blocks_ce sp bp nblk kp ) ^ v } {}
    : ~ i b 0
    ~ < b nblk {
        ( __sha256_transform_sw sp # *u + # i bp * b 64 kp mp )
        = b + b 1
    }
}

// The block function __sha256_blocks runs on this CPU, by name: `sha-ni`,
// `armv8-sha2` or `portable` (NURL_CPU_SHA=0 masks the first two).
// HMAC-SHA-256, HKDF and every TLS transcript hash run on it too.
@ sha256_cpu_tier → s { ^ ? ( nurl_cpu_has_sha ) `sha-ni` ? ( nurl_cpu_has_sha_arm ) `armv8-sha2` `portable` }

// One block.
@ __sha256_transform * u32 sp * u bp * u32 kp * u32 mp → v {
    ( __sha256_blocks sp bp 1 kp mp )
}

// ── Incremental (streaming) hashing ────────────────────────────────
//
// Hash gigabytes without holding them: feed pieces as they arrive
// (file_read_chunk, an HTTP stream) and finalize once. The one-shot
// sha256_pure below is a thin init/update/final composition, so the
// two paths cannot drift.
//
//   ( sha256_init )          → Sha256
//   ( sha256_update h v )    → v          any piece size, any count
//   ( sha256_final h )       → ( Vec u )  32-byte digest; the stream is
//                                          spent after this
//   ( sha256_snapshot h )    → ( Vec u )  digest so far; h keeps absorbing
//
// A Sha256 is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same stream, and the last owner releases it.

// The state behind the handle. All of a stream's scratch is ONE block of
// words, so a stream costs the box and that block — a TLS key schedule
// opens a stream per HMAC, and the three Vecs this used to take (state,
// schedule, partial block: a control block and a buffer each, plus the
// buffer's growth for the padding) were a visible share of a handshake.
// Word offsets into `w`:
//
//   [  0,   8)  chaining state
//   [  8,  16)  a snapshot's copy of the state
//   [ 16,  80)  message schedule
//   [ 80, 112)  partial block, 128 bytes: room for the padding's second block
//   [112, 144)  a snapshot's copy of the partial block
//
// `k` is the process-wide round-constant table (`__sha256_k_shared`),
// borrowed for the program's lifetime and never released.
: Sha256Impl {
    ( Vec u32 ) w
    * u32 k
    i blen  // bytes waiting in the partial block, < 64
    i total  // bytes absorbed so far
}

: Sha256 { ( Shared Sha256Impl ) ctl }

@ Sha256_share Sha256 h → Sha256 { ^ @ Sha256 { ( shared_clone [Sha256Impl] . h ctl ) } }

@ Sha256_drop sink Sha256 h → v {}

@ __Sha256_ptr Sha256 h → *Sha256Impl { ^ ( shared_ptr [Sha256Impl] . h ctl ) }

// The chaining state's initial value, FIPS 180-4 §5.3.3.
inline @ __sha256_iv * u32 sp → v {
    = . sp 0 # u32 1779033703
    = . sp 1 # u32 3144134277
    = . sp 2 # u32 1013904242
    = . sp 3 # u32 2773480762
    = . sp 4 # u32 1359893119
    = . sp 5 # u32 2600822924
    = . sp 6 # u32 528734635
    = . sp 7 # u32 1541459225
}

// A fresh stream whose word block is `words` long (at least 144): a
// prepared HMAC key keeps its own state after the stream's words, in the
// same block (see HmacSha256).
@ __sha256_new i words → Sha256 {
    : ( Vec u32 ) w ( vec_with_cap [u32] words )
    : b _l ( vec_set_len [u32] w words )
    ( __sha256_iv ( vec_data [u32] w ) )
    // Built whole and moved into the box: every field is written, so the
    // block needs no zeroing first.
    ^ @ Sha256 { ( shared_new [Sha256Impl] @ Sha256Impl { w ( vec_data [u32] ( __sha256_k_shared ) ) 0 0 } ) }
}

@ sha256_init → Sha256 { ^ ( __sha256_new 144 ) }

// Let go of `h` now rather than at the end of its owner's scope.
@ sha256_free sink Sha256 h → v {}

@ sha256_update Sha256 h__h ( Vec u ) data → v {
    ( __sha256_absorb ( __Sha256_ptr h__h ) ( vec_data [u] data ) ( vec_len [u] data ) )
}

// The `n` bytes at `dp` into the stream behind `h`. The raw core of
// sha256_update, for a message that arrives in pieces no Vec holds whole
// (HMAC's legs, an HKDF info streamed field by field).
@ __sha256_absorb * Sha256Impl h * u dp i n → v {
    ? <= n 0 { ^ v } {}
    : *u32 sp ( vec_data [u32] . h w )
    : *u32 kp . h k
    : *u32 mp # *u32 + # i sp 64
    : *u blk # *u + # i sp 320
    = . h total + . h total n
    : ~ i off 0
    // top up a partial block first
    : i have . h blen
    ? > have 0 {
        : i need - 64 have
        : i take ? < n need n need
        ( nurl_memcpy # s + # i blk have # s dp take )
        = off take
        ? == take need {
            ( __sha256_transform sp blk kp mp )
            = . h blen 0
        } { = . h blen + have take }
    } {}
    // full blocks straight from the caller's data — no copy, one run
    : i nfull / - n off 64
    ( __sha256_blocks sp # *u + # i dp off nfull kp mp )
    = off + off * nfull 64
    // stash the tail
    ? < off n {
        ( nurl_memcpy # s blk # s + # i dp off - n off )
        = . h blen - n off
    } {}
}

// One byte into the stream: a length prefix or a counter, without a
// buffer around it.
@ __sha256_absorb_byte * Sha256Impl h i byte → v {
    : *u32 sp ( vec_data [u32] . h w )
    : *u blk # *u + # i sp 320
    : i have . h blen
    = . blk have # u & byte 255
    = . h total + . h total 1
    ? == have 63 {
        ( __sha256_transform sp blk . h k # *u32 + # i sp 64 )
        = . h blen 0
    } { = . h blen + have 1 }
}

// Pad the `blen` bytes at `blk` (which has room for 128), run the final
// block(s) over the state at `sp`, and serialise it big-endian.
@ __sha256_finish_to * u32 sp * u blk i blen i total * u32 kp * u32 mp * u op → v {
    = . blk blen # u 128
    : i end ? <= + blen 1 56 64 128
    : ~ i zi + blen 1
    ~ < zi - end 8 {
        = . blk zi # u 0
        = zi + zi 1
    }
    : i bitlen * total 8
    : ~ i bi 0
    ~ < bi 8 {
        = . blk - - end 1 bi # u & >> bitlen * bi 8 255
        = bi + bi 1
    }
    ( __sha256_transform sp blk kp mp )
    ? == end 128 { ( __sha256_transform sp # *u + # i blk 64 kp mp ) } {}

    : ~ i si 0
    ~ < si 8 {
        : i siv # i . sp si
        = . op * si 4 # u & >> siv 24 255
        = . op + * si 4 1 # u & >> siv 16 255
        = . op + * si 4 2 # u & >> siv 8 255
        = . op + * si 4 3 # u & siv 255
        = si + si 1
    }
}

// The same, into a fresh 32-byte Vec.
@ __sha256_finish * u32 sp * u blk i blen i total * u32 kp * u32 mp → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] 32 )
    : b _l ( vec_set_len [u] out 32 )
    ( __sha256_finish_to sp blk blen total kp mp ( vec_data [u] out ) )
    ^ out
}

// Finish the stream behind `h` into the 32 bytes at `op`; the stream is
// spent (a resume or a restart starts it over).
@ __sha256_digest_to * Sha256Impl h * u op → v {
    : *u32 sp ( vec_data [u32] . h w )
    ( __sha256_finish_to sp # *u + # i sp 320 . h blen . h total . h k # *u32 + # i sp 64 op )
    = . h blen 0
}

// Digest: pads, runs the final block(s) and serialises the state
// big-endian. The stream is spent — its storage goes with its last owner.
@ sha256_final Sha256 h__h → ( Vec u ) {
    : *Sha256Impl h ( __Sha256_ptr h__h )
    : *u32 sp ( vec_data [u32] . h w )
    : ( Vec u ) out ( __sha256_finish sp # *u + # i sp 320 . h blen . h total . h k # *u32 + # i sp 64 )
    = . h blen 0
    ^ out
}

// Digest-so-far WITHOUT consuming the stream: finalises a copy of the
// running state and partial block (the handle's own snapshot area);
// `h` stays live and can keep absorbing. This is what an incremental
// transcript hash needs — TLS 1.3 reads the transcript digest at five
// points while the transcript keeps growing, and re-hashing the whole
// transcript from scratch at each point costs ~5× the bytes this pays.
@ sha256_snapshot Sha256 h__h → ( Vec u ) {
    : *Sha256Impl h ( __Sha256_ptr h__h )
    : *u32 sp ( vec_data [u32] . h w )
    : *u32 snap # *u32 + # i sp 32
    ( nurl_memcpy # s snap # s sp 32 )
    : *u sblk # *u + # i sp 448
    ( nurl_memcpy # s sblk # s + # i sp 320 . h blen )
    ^ ( __sha256_finish snap sblk . h blen . h total . h k # *u32 + # i sp 64 )
}

// One-shot over the streaming core.
@ sha256_pure ( Vec u ) data → ( Vec u ) {
    : Sha256 h ( sha256_init )
    ( sha256_update h data )
    ^ ( sha256_final h )
}

// ── HMAC-SHA-256 (RFC 2104; block size B = 64 bytes for SHA-256). ──
//
// Every HMAC under one key starts the same way: the inner hash absorbs
// K0 ^ ipad and the outer one K0 ^ opad, one compression each, before a
// byte of the message. A prepared key (HmacSha256) runs those two
// compressions once and keeps the midstates they leave; every MAC under
// it then resumes from them — two compressions per MAC instead of four,
// and no K0 block built again. A TLS 1.3 key schedule derives two or
// three secrets from each of its secrets, and an HKDF-Expand of several
// blocks MACs once per block, so the saving is per derivation.
//
// Both legs stream through the key's one hasher: the message (or the
// inner digest) is absorbed straight from wherever it lives — no
// `ipad ‖ msg` concatenation, no Vec for the inner digest. The `_in`
// forms write the MAC into the caller's buffer: a MAC under a prepared
// key allocates nothing.
//
// The key's words, after the stream's own 144 (see Sha256Impl):
//
//   [144, 152)  inner midstate: the state after K0 ^ ipad
//   [152, 160)  outer midstate: the state after K0 ^ opad
//   [160, 168)  the inner digest, 32 bytes, on its way into the outer leg
//   [168, 176)  T(i), one HKDF-Expand output block (stdlib/std/hkdf.nu)
//   [176, 244)  an HkdfLabel's head, up to 259 bytes (stdlib/std/hkdf.nu)
//
// One MAC or derivation at a time per key: the streaming state and the
// HKDF scratch above live in the key itself, so two threads (or two
// interleaved derivations) must not use one HmacSha256 at once — give each
// its own; preparing a key costs two compressions. Copies of a key share
// that state (the hasher is a handle).
//
// The key-derived scratch (the K0 blocks, the inner digest, T) is wiped
// when the operation that wrote it ends.
//
// Sealed (`raw`, spec §3.3e): the MAC steps read and write the key's
// words past 144, so its hasher must be the 244-word one
// hmac_sha256_key builds — a literal around any other Sha256 would
// index past it. Reading `h` stays safe.
raw : HmacSha256 { Sha256 h }

@ hmac_sha256_key ( Vec u ) key → HmacSha256 {
    : Sha256 h ( __sha256_new 244 )
    : *Sha256Impl hi ( __Sha256_ptr h )
    : *u32 sp ( vec_data [u32] . hi w )
    : *u32 kp . hi k
    : *u32 mp # *u32 + # i sp 64
    : *u pp # *u + # i sp 320
    : *u32 mid # *u32 + # i sp 576
    // K0: the key, hashed down first when longer than a block, then
    // zero-padded to 64 bytes.
    ( nurl_memset # s pp 0 64 )
    : i klen ( vec_len [u] key )
    ? > klen 64 {
        : ( Vec u ) khash ( sha256_pure key )
        ( nurl_memcpy # s pp # s ( vec_data [u] khash ) 32 )
    } {
        ? > klen 0 { ( nurl_memcpy # s pp # s ( vec_data [u] key ) klen ) } {}
    }
    : ~ i xi 0
    ~ < xi 64 { = . pp xi # u ^^ # i . pp xi 54 = xi + xi 1 }
    ( __sha256_transform sp pp kp mp )
    ( nurl_memcpy # s mid # s sp 32 )
    // 0x36 ^ 0x5c = 0x6a: K0 ^ ipad becomes K0 ^ opad in place.
    = xi 0
    ~ < xi 64 { = . pp xi # u ^^ # i . pp xi 106 = xi + xi 1 }
    ( __sha256_iv sp )
    ( __sha256_transform sp pp kp mp )
    ( nurl_memcpy # s + # i mid 32 # s sp 32 )
    ( nurl_memset # s pp 0 64 )
    ^ @ HmacSha256 { h }
}

// The hasher resumed from the midstate at word `at` of its block: one
// 64-byte block already absorbed.
@ _hmac_resume * Sha256Impl h i at → v {
    : *u32 sp ( vec_data [u32] . h w )
    ( nurl_memcpy # s sp # s + # i sp * at 4 32 )
    = . h blen 0
    = . h total 64
}

// A MAC in three steps, so a message that is several pieces (HKDF's
// T(i-1) ‖ info ‖ counter) streams in without being assembled first:
// _hmac_begin, any number of _hmac_absorb / _hmac_absorb_byte, then
// _hmac_end_to writes the 32-byte MAC at `op`.
@ _hmac_begin HmacSha256 k → v { ( _hmac_resume ( __Sha256_ptr . k h ) 144 ) }

@ _hmac_absorb HmacSha256 k * u dp i n → v { ( __sha256_absorb ( __Sha256_ptr . k h ) dp n ) }

@ _hmac_absorb_byte HmacSha256 k i byte → v { ( __sha256_absorb_byte ( __Sha256_ptr . k h ) byte ) }

@ _hmac_end_to HmacSha256 k * u op → v {
    : *Sha256Impl h ( __Sha256_ptr . k h )
    : *u ib # *u + # i ( vec_data [u32] . h w ) 640
    ( __sha256_digest_to h ib )
    ( _hmac_resume h 152 )
    ( __sha256_absorb h ib 32 )
    ( __sha256_digest_to h op )
    ( nurl_memset # s ib 0 32 )
}

// The word block of `k`'s hasher, for the HKDF scratch documented above.
@ _hmac_words HmacSha256 k → *u32 { ^ ( vec_data [u32] . ( __Sha256_ptr . k h ) w ) }

// HMAC(key, msg) under a prepared key, into out[at, at + 32). False, and
// nothing written, when the range is not inside `out`.
@ hmac_sha256_mac_in HmacSha256 k ( Vec u ) msg ( Vec u ) out i at → b {
    // (`at > len - 32`, not `at + 32 > len`: the sum wraps for a huge `at`.)
    ? | < at 0 > at - ( vec_len [u] out ) 32 { ^ F } {}
    ( _hmac_begin k )
    ( _hmac_absorb k ( vec_data [u] msg ) ( vec_len [u] msg ) )
    ( _hmac_end_to k # *u + # i ( vec_data [u] out ) at )
    ^ T
}

// HMAC(key, msg) under a prepared key.
@ hmac_sha256_mac HmacSha256 k ( Vec u ) msg → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] 32 )
    : b _l ( vec_set_len [u] out 32 )
    ( _hmac_begin k )
    ( _hmac_absorb k ( vec_data [u] msg ) ( vec_len [u] msg ) )
    ( _hmac_end_to k ( vec_data [u] out ) )
    ^ out
}

// One-shot HMAC(key, msg). A key that MACs more than once is cheaper
// prepared (hmac_sha256_key) and reused.
@ hmac_sha256_pure ( Vec u ) key ( Vec u ) msg → ( Vec u ) {
    : ( Vec u32 ) w ( vec_with_cap [u32] 120 )
    : b _l ( vec_set_len [u32] w 120 )
    : *u32 sp ( vec_data [u32] w )
    : *u32 kp ( vec_data [u32] ( __sha256_k_shared ) )
    : *u32 mp # *u32 + # i sp 32
    : *u blk # *u + # i sp 288
    : *u opad_blk # *u + # i sp 416
    ( nurl_memset # s blk 0 64 )
    : i klen ( vec_len [u] key )
    ? > klen 64 {
        : ( Vec u ) khash ( sha256_pure key )
        ( nurl_memcpy # s blk # s ( vec_data [u] khash ) 32 )
    } {
        ? > klen 0 { ( nurl_memcpy # s blk # s ( vec_data [u] key ) klen ) } {}
    }
    : ~ i xi 0
    ~ < xi 64 {
        : i kb # i . blk xi
        = . opad_blk xi # u ^^ kb 92
        = . blk xi # u ^^ kb 54
        = xi + xi 1
    }
    = . sp 0 # u32 1779033703
    = . sp 1 # u32 3144134277
    = . sp 2 # u32 1013904242
    = . sp 3 # u32 2773480762
    = . sp 4 # u32 1359893119
    = . sp 5 # u32 2600822924
    = . sp 6 # u32 528734635
    = . sp 7 # u32 1541459225
    ( __sha256_transform sp blk kp mp )
    : i mlen ( vec_len [u] msg )
    : *u dp ( vec_data [u] msg )
    : i nfull / mlen 64
    ( __sha256_blocks sp dp nfull kp mp )
    : i off * nfull 64
    : i rem - mlen off
    ? > rem 0 { ( nurl_memcpy # s blk # s + # i dp off rem ) } {}
    = . blk rem # u 128
    : i end ? <= + rem 1 56 64 128
    : ~ i zi + rem 1
    ~ < zi - end 8 { = . blk zi # u 0 = zi + zi 1 }
    : i bitlen * + 64 mlen 8
    : ~ i bi 0
    ~ < bi 8 { = . blk - - end 1 bi # u & >> bitlen * bi 8 255 = bi + bi 1 }
    ( __sha256_transform sp blk kp mp )
    ? == end 128 { ( __sha256_transform sp # *u + # i blk 64 kp mp ) } {}
    : u32 in0 . sp 0
    : u32 in1 . sp 1
    : u32 in2 . sp 2
    : u32 in3 . sp 3
    : u32 in4 . sp 4
    : u32 in5 . sp 5
    : u32 in6 . sp 6
    : u32 in7 . sp 7
    = . sp 0 # u32 1779033703
    = . sp 1 # u32 3144134277
    = . sp 2 # u32 1013904242
    = . sp 3 # u32 2773480762
    = . sp 4 # u32 1359893119
    = . sp 5 # u32 2600822924
    = . sp 6 # u32 528734635
    = . sp 7 # u32 1541459225
    ( __sha256_transform sp opad_blk kp mp )
    = . blk 0 # u & >> # i in0 24 255 = . blk 1 # u & >> # i in0 16 255 = . blk 2 # u & >> # i in0 8 255 = . blk 3 # u & # i in0 255
    = . blk 4 # u & >> # i in1 24 255 = . blk 5 # u & >> # i in1 16 255 = . blk 6 # u & >> # i in1 8 255 = . blk 7 # u & # i in1 255
    = . blk 8 # u & >> # i in2 24 255 = . blk 9 # u & >> # i in2 16 255 = . blk 10 # u & >> # i in2 8 255 = . blk 11 # u & # i in2 255
    = . blk 12 # u & >> # i in3 24 255 = . blk 13 # u & >> # i in3 16 255 = . blk 14 # u & >> # i in3 8 255 = . blk 15 # u & # i in3 255
    = . blk 16 # u & >> # i in4 24 255 = . blk 17 # u & >> # i in4 16 255 = . blk 18 # u & >> # i in4 8 255 = . blk 19 # u & # i in4 255
    = . blk 20 # u & >> # i in5 24 255 = . blk 21 # u & >> # i in5 16 255 = . blk 22 # u & >> # i in5 8 255 = . blk 23 # u & # i in5 255
    = . blk 24 # u & >> # i in6 24 255 = . blk 25 # u & >> # i in6 16 255 = . blk 26 # u & >> # i in6 8 255 = . blk 27 # u & # i in6 255
    = . blk 28 # u & >> # i in7 24 255 = . blk 29 # u & >> # i in7 16 255 = . blk 30 # u & >> # i in7 8 255 = . blk 31 # u & # i in7 255
    ( nurl_memset # s + # i blk 32 0 32 )
    = . blk 32 # u 128
    = . blk 62 # u 3
    ( __sha256_transform sp blk kp mp )
    : ( Vec u ) out ( vec_with_cap [u] 32 )
    : b _lo ( vec_set_len [u] out 32 )
    : *u op ( vec_data [u] out )
    : ~ i si 0
    ~ < si 8 {
        : i siv # i . sp si
        = . op * si 4 # u & >> siv 24 255
        = . op + * si 4 1 # u & >> siv 16 255
        = . op + * si 4 2 # u & >> siv 8 255
        = . op + * si 4 3 # u & siv 255
        = si + si 1
    }
    ^ out
}

// ── SHA-224 (FIPS 180-4 §6.2) ──────────────────────────────────────
//
// The SHA-256 compression function with a different initial state,
// truncated to 224 bits. Nothing else changes — same block size, same
// round constants, same schedule — which is why this reuses the whole
// machinery above rather than repeating it.
//
// It exists here for HashML-DSA: FIPS 204's pre-hash mode names twelve
// approved digests by OID, and a caller who picks SHA2-224 needs the
// signer to compute exactly that.
@ sha224_pure ( Vec u ) data → ( Vec u ) {
    : Sha256 h ( sha256_init )
    : *u32 sp ( vec_data [u32] . ( __Sha256_ptr h ) w )
    = . sp 0 # u32 3238371032
    = . sp 1 # u32 914150663
    = . sp 2 # u32 812702999
    = . sp 3 # u32 4144912697
    = . sp 4 # u32 4290775857
    = . sp 5 # u32 1750603025
    = . sp 6 # u32 1694076839
    = . sp 7 # u32 3204075428
    ( sha256_update h data )
    : ( Vec u ) full ( sha256_final h )
    ^ ( bytes_slice full 0 28 )
}
