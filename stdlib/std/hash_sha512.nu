// stdlib/std/hash_sha512.nu — FIPS 180-4 SHA-512 + HMAC in pure NURL.
//
// 64-bit word SHA-2 with 128-byte blocks and 80 rounds.
//
// API:
//   ( sha512_pure ( Vec u ) data )       → ( Vec u )   64-byte digest
//   ( hmac_sha512_pure ( Vec u ) key
//                       ( Vec u ) msg )   → ( Vec u )   64-byte HMAC
//
// …and in pieces, for what is larger than memory or not all there yet:
//   : ~ Sha512 h ( sha512_init )              (or sha384_init)
//   ( sha512_update h piece )                 as often as there are pieces
//   ( sha512_final h ) → ( Vec u )            the digest of all of them
//
// u64 constants > 2^63-1 are written as their negative-two's-
// complement i64 equivalents (NURL has no hex literals; decimal-
// literal lexer caps at LLONG_MAX). `# u64 -N` is a zero-cost
// reinterpretation of the i64 bit pattern as u64.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

// Right-rotate u64 by c bits (0 < c < 64).
@ __sha512_rotr u64 x i c → u64 {
    // One `ror` instruction via the compiler's funnel-shift primitive,
    // rather than a shift pair, an `or` and the two intermediate
    // values they need materialised — see __sha256_rotr for the full
    // note. Every ISA NURL targets has the instruction.
    ^ # u64 ( nurl_rotr64 # u64 x # u64 c )
}

// ── 80-entry K table (FIPS 180-4 §4.2.3) ──────────────────────────

// One copy a process, built on first use (publish-once slot 18, the
// registry is in stdlib/std/tls_server.nu). The winner lives for the rest of
// the program.
@ __sha512_k_shared → ( Vec u64 ) {
    : ~ i w ( once_published 18 )
    ? == w 0 { = w ( vec_publish_once [u64] 18 ( __sha512_K ) ) } {}
    ^ # ( Vec u64 ) w
}

@ __sha512_K → ( Vec u64 ) {
    : ( Vec u64 ) k ( vec_with_cap [u64] 80 )
    ( vec_push [u64] k # u64 4794697086780616226 ) ( vec_push [u64] k # u64 8158064640168781261 )
    ( vec_push [u64] k # u64 -5349999486874862801 ) ( vec_push [u64] k # u64 -1606136188198331460 )
    ( vec_push [u64] k # u64 4131703408338449720 ) ( vec_push [u64] k # u64 6480981068601479193 )
    ( vec_push [u64] k # u64 -7908458776815382629 ) ( vec_push [u64] k # u64 -6116909921290321640 )
    ( vec_push [u64] k # u64 -2880145864133508542 ) ( vec_push [u64] k # u64 1334009975649890238 )
    ( vec_push [u64] k # u64 2608012711638119052 ) ( vec_push [u64] k # u64 6128411473006802146 )
    ( vec_push [u64] k # u64 8268148722764581231 ) ( vec_push [u64] k # u64 -9160688886553864527 )
    ( vec_push [u64] k # u64 -7215885187991268811 ) ( vec_push [u64] k # u64 -4495734319001033068 )
    ( vec_push [u64] k # u64 -1973867731355612462 ) ( vec_push [u64] k # u64 -1171420211273849373 )
    ( vec_push [u64] k # u64 1135362057144423861 ) ( vec_push [u64] k # u64 2597628984639134821 )
    ( vec_push [u64] k # u64 3308224258029322869 ) ( vec_push [u64] k # u64 5365058923640841347 )
    ( vec_push [u64] k # u64 6679025012923562964 ) ( vec_push [u64] k # u64 8573033837759648693 )
    ( vec_push [u64] k # u64 -7476448914759557205 ) ( vec_push [u64] k # u64 -6327057829258317296 )
    ( vec_push [u64] k # u64 -5763719355590565569 ) ( vec_push [u64] k # u64 -4658551843659510044 )
    ( vec_push [u64] k # u64 -4116276920077217854 ) ( vec_push [u64] k # u64 -3051310485924567259 )
    ( vec_push [u64] k # u64 489312712824947311 ) ( vec_push [u64] k # u64 1452737877330783856 )
    ( vec_push [u64] k # u64 2861767655752347644 ) ( vec_push [u64] k # u64 3322285676063803686 )
    ( vec_push [u64] k # u64 5560940570517711597 ) ( vec_push [u64] k # u64 5996557281743188959 )
    ( vec_push [u64] k # u64 7280758554555802590 ) ( vec_push [u64] k # u64 8532644243296465576 )
    ( vec_push [u64] k # u64 -9096487096722542874 ) ( vec_push [u64] k # u64 -7894198246740708037 )
    ( vec_push [u64] k # u64 -6719396339535248540 ) ( vec_push [u64] k # u64 -6333637450476146687 )
    ( vec_push [u64] k # u64 -4446306890439682159 ) ( vec_push [u64] k # u64 -4076793802049405392 )
    ( vec_push [u64] k # u64 -3345356375505022440 ) ( vec_push [u64] k # u64 -2983346525034927856 )
    ( vec_push [u64] k # u64 -860691631967231958 ) ( vec_push [u64] k # u64 1182934255886127544 )
    ( vec_push [u64] k # u64 1847814050463011016 ) ( vec_push [u64] k # u64 2177327727835720531 )
    ( vec_push [u64] k # u64 2830643537854262169 ) ( vec_push [u64] k # u64 3796741975233480872 )
    ( vec_push [u64] k # u64 4115178125766777443 ) ( vec_push [u64] k # u64 5681478168544905931 )
    ( vec_push [u64] k # u64 6601373596472566643 ) ( vec_push [u64] k # u64 7507060721942968483 )
    ( vec_push [u64] k # u64 8399075790359081724 ) ( vec_push [u64] k # u64 8693463985226723168 )
    ( vec_push [u64] k # u64 -8878714635349349518 ) ( vec_push [u64] k # u64 -8302665154208450068 )
    ( vec_push [u64] k # u64 -8016688836872298968 ) ( vec_push [u64] k # u64 -6606660893046293015 )
    ( vec_push [u64] k # u64 -4685533653050689259 ) ( vec_push [u64] k # u64 -4147400797238176981 )
    ( vec_push [u64] k # u64 -3880063495543823972 ) ( vec_push [u64] k # u64 -3348786107499101689 )
    ( vec_push [u64] k # u64 -1523767162380948706 ) ( vec_push [u64] k # u64 -757361751448694408 )
    ( vec_push [u64] k # u64 500013540394364858 ) ( vec_push [u64] k # u64 748580250866718886 )
    ( vec_push [u64] k # u64 1242879168328830382 ) ( vec_push [u64] k # u64 1977374033974150939 )
    ( vec_push [u64] k # u64 2944078676154940804 ) ( vec_push [u64] k # u64 3659926193048069267 )
    ( vec_push [u64] k # u64 4368137639120453308 ) ( vec_push [u64] k # u64 4836135668995329356 )
    ( vec_push [u64] k # u64 5532061633213252278 ) ( vec_push [u64] k # u64 6448918945643986474 )
    ( vec_push [u64] k # u64 6902733635092675308 ) ( vec_push [u64] k # u64 7801388544844847127 )
    ^ k
}

// ── The compression function ───────────────────────────────────────
//
// A block's message schedule depends on the block alone, so where there are
// registers of four words the schedules of four blocks are worked out side
// by side, before the rounds of the first. What a round adds, K[t] + W[t],
// lies in `w`, the caller's scratch: at `w[80 b + t]` for block b of four.
//
// The rounds run eight to a pass, each one `inline` call updating the two
// words a round changes with the variables written already rotated into
// their roles, so no round moves a word (as in hash_sha256.nu).

inline @ __sha512_next u64 w16 u64 w15 u64 w7 u64 w2 → u64 {
    : u64 s0 ^^ ^^ ( __sha512_rotr w15 1 ) ( __sha512_rotr w15 8 ) >> w15 7
    : u64 s1 ^^ ^^ ( __sha512_rotr w2 19 ) ( __sha512_rotr w2 61 ) >> w2 6
    ^ + + + w16 s0 w7 s1
}

inline @ __sha512_next4 v256 w16 v256 w15 v256 w7 v256 w2 → v256 {
    : v256 s0 ( nurl_v256_xor ( nurl_v256_xor ( nurl_v256_rotl64 w15 63 ) ( nurl_v256_rotl64 w15 56 ) ) ( nurl_v256_shr64 w15 7 ) )
    : v256 s1 ( nurl_v256_xor ( nurl_v256_xor ( nurl_v256_rotl64 w2 45 ) ( nurl_v256_rotl64 w2 3 ) ) ( nurl_v256_shr64 w2 6 ) )
    ^ ( nurl_v256_add64 ( nurl_v256_add64 w16 s0 ) ( nurl_v256_add64 w7 s1 ) )
}

inline @ __sha512_be ( Slice u ) d i at → u64 { ^ ( nurl_bswap64 # u64 ( slice_u64_le d at ) ) }

// Word `at` of four blocks that follow one another.
inline @ __sha512_be4 ( Slice u ) d i at → v256 {
    ^ ( nurl_v256_set64 ( __sha512_be d at ) ( __sha512_be d + at 128 ) ( __sha512_be d + at 256 ) ( __sha512_be d + at 384 ) )
}

// A block's schedule, and what its rounds add.
@ __sha512_sched ( Slice u ) d i off ( Slice u64 ) k0 ( Slice u64 ) w0 → v {
    : ( Slice u64 ) k ( slice_window [u64] k0 0 80 )
    : ( Slice u64 ) w ( slice_window [u64] w0 0 80 )
    : ( Slice u ) block ( slice_window [u] d off 128 )
    : ~ i t 0
    ~ < t 16 { ( slice_put [u64] w t ( __sha512_be block * t 8 ) ) = t + t 1 }
    ~ < t 80 {
        // (Two words a pass, out of the eighteen from the oldest that they need.)
        : ( Slice u64 ) x ( slice_window [u64] w - t 16 18 )
        ( slice_put [u64] x 16 ( __sha512_next ( slice_at [u64] x 0 ) ( slice_at [u64] x 1 ) ( slice_at [u64] x 9 ) ( slice_at [u64] x 14 ) ) )
        ( slice_put [u64] x 17 ( __sha512_next ( slice_at [u64] x 1 ) ( slice_at [u64] x 2 ) ( slice_at [u64] x 10 ) ( slice_at [u64] x 15 ) ) )
        = t + t 2
    }
    = t 0
    ~ < t 80 { ( slice_put [u64] w t + ( slice_at [u64] w t ) ( slice_at [u64] k t ) ) = t + t 1 }
}

// Word `t` of four blocks, side by side in `m`.
inline @ __sha512_word4 ( Slice u64 ) m i t → v256 { ^ ( slice_v256_u64 m * 4 t ) }

// The schedules of the four blocks from `off` on, where the CPU has registers of
// four words: `w0` holds them side by side behind the 320 words of the answer.
simd v4 @ __sha512_sched4 ( Slice u ) d i off ( Slice u64 ) k0 ( Slice u64 ) w0 → v {
    ? == ( nurl_cpu_x86_v3 ) 0 { ^ } {}
    : ( Slice u64 ) k ( slice_window [u64] k0 0 80 )
    : ( Slice u64 ) w ( slice_window [u64] w0 0 320 )
    : ( Slice u64 ) m ( slice_window [u64] w0 320 320 )
    : ~ i t 0
    ~ < t 16 { ( slice_put_v256_u64 m * 4 t ( __sha512_be4 d + off * 8 t ) ) = t + t 1 }
    : ~ v256 m14 ( __sha512_word4 m 14 )
    : ~ v256 m15 ( __sha512_word4 m 15 )
    ~ < t 80 {
        // (Two words a pass, out of the eighteen from the oldest that they need.)
        : ( Slice u64 ) x ( slice_window [u64] m * 4 - t 16 72 )
        : v256 m1 ( __sha512_word4 x 1 )
        = m14 ( __sha512_next4 ( __sha512_word4 x 0 ) m1 ( __sha512_word4 x 9 ) m14 )
        = m15 ( __sha512_next4 m1 ( __sha512_word4 x 2 ) ( __sha512_word4 x 10 ) m15 )
        ( slice_put_v256_u64 x 64 m14 )
        ( slice_put_v256_u64 x 68 m15 )
        = t + t 2
    }
    // What four rounds add: a register has one round of each of the four blocks,
    // and each block's go into a row of its own.
    = t 0
    ~ < t 80 {
        : ( Slice u64 ) x ( slice_window [u64] m * 4 t 16 )
        : ( Slice u64 ) kt ( slice_window [u64] k t 4 )
        : v256 a ( nurl_v256_add64 ( __sha512_word4 x 0 ) ( nurl_v256_bcast64 ( slice_at [u64] kt 0 ) ) )
        : v256 b ( nurl_v256_add64 ( __sha512_word4 x 1 ) ( nurl_v256_bcast64 ( slice_at [u64] kt 1 ) ) )
        : v256 c ( nurl_v256_add64 ( __sha512_word4 x 2 ) ( nurl_v256_bcast64 ( slice_at [u64] kt 2 ) ) )
        : v256 e ( nurl_v256_add64 ( __sha512_word4 x 3 ) ( nurl_v256_bcast64 ( slice_at [u64] kt 3 ) ) )
        : v256 even0 ( nurl_v256_unpacklo64 a b )
        : v256 even1 ( nurl_v256_unpacklo64 c e )
        : v256 odd0 ( nurl_v256_unpackhi64 a b )
        : v256 odd1 ( nurl_v256_unpackhi64 c e )
        ( slice_put_v256_u64 w t ( nurl_v256_permlo128 even0 even1 ) )
        ( slice_put_v256_u64 w + t 80 ( nurl_v256_permlo128 odd0 odd1 ) )
        ( slice_put_v256_u64 w + t 160 ( nurl_v256_permhi128 even0 even1 ) )
        ( slice_put_v256_u64 w + t 240 ( nurl_v256_permhi128 odd0 odd1 ) )
        = t + t 4
    }
}

// One round: T1 = h + Σ1(e) + Ch(e, f, g) + kw, T2 = Σ0(a) + Maj(a, b, c);
// d += T1, h = T1 + T2 — the next round sees h as a, d as e. Maj(a, b, c) =
// ((a ^ b) & (b ^ c)) ^ b, and this round's a ^ b is the next one's b ^ c:
// `bc` carries it over.
inline @ __sha512_rnd u64 a u64 b u64 c inout u64 d u64 e u64 f u64 g inout u64 h u64 kw inout u64 bc → v {
    : u64 early + h kw
    : u64 s1 ^^ ^^ ( __sha512_rotr e 14 ) ( __sha512_rotr e 18 ) ( __sha512_rotr e 41 )
    : u64 late + ^^ g & e ^^ f g s1
    : u64 s0 ^^ ^^ ( __sha512_rotr a 28 ) ( __sha512_rotr a 34 ) ( __sha512_rotr a 39 )
    : u64 ab ^^ a b
    : u64 mj ^^ b & ab bc
    = bc ab
    = d + + d early late
    = h + + early late + s0 mj
}

// The eighty rounds of one block, what they add in the eighty words of `kw0`, and
// the sum with the state they started from.
@ __sha512_rounds ( Slice u64 ) state ( Slice u64 ) kw0 → v {
    : ( Slice u64 ) kw ( slice_window [u64] kw0 0 80 )
    : ( Slice u64 ) st ( slice_window [u64] state 0 8 )
    : ~ u64 a ( slice_at [u64] st 0 )
    : ~ u64 b ( slice_at [u64] st 1 )
    : ~ u64 c ( slice_at [u64] st 2 )
    : ~ u64 d ( slice_at [u64] st 3 )
    : ~ u64 e ( slice_at [u64] st 4 )
    : ~ u64 f ( slice_at [u64] st 5 )
    : ~ u64 g ( slice_at [u64] st 6 )
    : ~ u64 h ( slice_at [u64] st 7 )
    : ~ u64 bc ^^ b c
    : ~ i t 0
    ~ < t 80 {
        : ( Slice u64 ) x ( slice_window [u64] kw t 8 )
        : u64 k0 ( slice_at [u64] x 0 )
        : u64 k1 ( slice_at [u64] x 1 )
        : u64 k2 ( slice_at [u64] x 2 )
        : u64 k3 ( slice_at [u64] x 3 )
        : u64 k4 ( slice_at [u64] x 4 )
        : u64 k5 ( slice_at [u64] x 5 )
        : u64 k6 ( slice_at [u64] x 6 )
        : u64 k7 ( slice_at [u64] x 7 )
        ( __sha512_rnd a b c d e f g h k0 bc )
        ( __sha512_rnd h a b c d e f g k1 bc )
        ( __sha512_rnd g h a b c d e f k2 bc )
        ( __sha512_rnd f g h a b c d e k3 bc )
        ( __sha512_rnd e f g h a b c d k4 bc )
        ( __sha512_rnd d e f g h a b c k5 bc )
        ( __sha512_rnd c d e f g h a b k6 bc )
        ( __sha512_rnd b c d e f g h a k7 bc )
        = t + t 8
    }
    ( slice_put [u64] st 0 + ( slice_at [u64] st 0 ) a )
    ( slice_put [u64] st 1 + ( slice_at [u64] st 1 ) b )
    ( slice_put [u64] st 2 + ( slice_at [u64] st 2 ) c )
    ( slice_put [u64] st 3 + ( slice_at [u64] st 3 ) d )
    ( slice_put [u64] st 4 + ( slice_at [u64] st 4 ) e )
    ( slice_put [u64] st 5 + ( slice_at [u64] st 5 ) f )
    ( slice_put [u64] st 6 + ( slice_at [u64] st 6 ) g )
    ( slice_put [u64] st 7 + ( slice_at [u64] st 7 ) h )
}

// The `blocks` blocks of `d` from `off` on into the state. `scratch` holds 80
// words, or 640 for four blocks and more.
@ __sha512_run ( Slice u64 ) state ( Slice u ) d i off i blocks ( Slice u64 ) k ( Slice u64 ) scratch → v {
    : b fours != 0 # i ( nurl_cpu_x86_v3 )
    : ~ i n 0
    ~ & fours <= n - blocks 4 {
        ( __sha512_sched4 d + off * n 128 k ( slice_window [u64] scratch 0 640 ) )
        : ~ i b 0
        ~ < b 4 {
            ( __sha512_rounds state ( slice_window [u64] scratch * 80 b 80 ) )
            = b + b 1
        }
        = n + n 4
    }
    ~ < n blocks {
        ( __sha512_sched d + off * n 128 k scratch )
        ( __sha512_rounds state scratch )
        = n + n 1
    }
}

// ── Public entry — bytes-in, 64-byte digest out. ──────────────────

@ __sha512_iv → ( Vec u64 ) {
    : ( Vec u64 ) state ( vec_with_cap [u64] 8 )
    ( vec_push [u64] state # u64 7640891576956012808 )
    ( vec_push [u64] state # u64 -4942790177534073029 )
    ( vec_push [u64] state # u64 4354685564936845355 )
    ( vec_push [u64] state # u64 -6534734903238641935 )
    ( vec_push [u64] state # u64 5840696475078001361 )
    ( vec_push [u64] state # u64 -7276294671716946913 )
    ( vec_push [u64] state # u64 2270897969802886507 )
    ( vec_push [u64] state # u64 6620516959819538809 )
    ^ state
}

@ sha512_pure ( Vec u ) data → ( Vec u ) { ^ ( __sha512_finish data ( __sha512_iv ) 64 ) }

// SHA-384 — SHA-512 with a distinct IV, truncated to 48 bytes.
@ __sha384_iv → ( Vec u64 ) {
    : ( Vec u64 ) state ( vec_with_cap [u64] 8 )
    ( vec_push [u64] state # u64 -3766243637369397544 )
    ( vec_push [u64] state # u64 7105036623409894663 )
    ( vec_push [u64] state # u64 -7973340178411365097 )
    ( vec_push [u64] state # u64 1526699215303891257 )
    ( vec_push [u64] state # u64 7436329637833083697 )
    ( vec_push [u64] state # u64 -8163818279084223215 )
    ( vec_push [u64] state # u64 -2662702644619276377 )
    ( vec_push [u64] state # u64 5167115440072839076 )
    ^ state
}

@ sha384_pure ( Vec u ) data → ( Vec u ) { ^ ( __sha512_finish data ( __sha384_iv ) 48 ) }

// The digest of `data`, `outlen` bytes of it, from the state a variant
// begins with.
@ __sha512_finish ( Vec u ) data ( Vec u64 ) state i outlen → ( Vec u ) {
    : ( Vec u64 ) kv ( __sha512_k_shared )
    : ( Slice u ) d ( slice_from_vec [u] data )
    : i n ( slice_len [u] d )
    // Complete 128-byte blocks straight from the input.
    : i whole >> n 7
    : ( Vec u64 ) sched ( vec_zeroed [u64] ? >= whole 4 640 80 )
    ( __sha512_run ( slice_from_vec [u64] state ) d 0 whole ( slice_from_vec [u64] kv ) ( slice_from_vec [u64] sched ) )
    : i left & n 127
    ^ ( __sha512_end state ( slice_window [u] d - n left left ) n sched outlen )
}

// The end of a message `n` bytes long: `rest`, fewer than 128 bytes that no
// whole block took, 0x80, zeros and the 128-bit big-endian count of bits (its
// high half always zero: an i64 count of bytes); then the state as big-endian
// bytes, `outlen` of them.
@ __sha512_end ( Vec u64 ) state ( Slice u ) rest i n ( Vec u64 ) sched i outlen → ( Vec u ) {
    : ( Vec u64 ) kv ( __sha512_k_shared )
    : ( Slice u64 ) st ( slice_from_vec [u64] state )
    : ( Vec u ) tail ( vec_zeroed [u] 256 )
    : ( Slice u ) t ( slice_from_vec [u] tail )
    : i left ( slice_len [u] rest )
    ( slice_copy [u] t rest )
    ( slice_put [u] t left # u 128 )
    : i blocks ? < left 112 1 2
    ( slice_put_u64_le t - * blocks 128 8 # i ( nurl_bswap64 # u64 * n 8 ) )
    ( __sha512_run st t 0 blocks ( slice_from_vec [u64] kv ) ( slice_from_vec [u64] sched ) )

    : ( Vec u ) out ( vec_zeroed [u] 64 )
    : ~ i j 0
    ~ < j 8 {
        ( slice_put_u64_le ( slice_from_vec [u] out ) * j 8 # i ( nurl_bswap64 ( slice_at [u64] st j ) ) )
        = j + j 1
    }
    ( vec_truncate [u] out outlen )
    ^ out
}

// ── In pieces ─────────────────────────────────────────────────────

: Sha512 {
    ( Vec u64 ) state
    ( Vec u64 ) sched  // the words of four blocks' rounds
    ( Vec u ) part  // what no whole block took yet, fewer than 128 bytes
    i total  // how long the message is so far
    i outlen  // the digest's bytes: 64, or SHA-384's 48
}

@ sha512_init → Sha512 { ^ @ Sha512 { ( __sha512_iv ) ( vec_zeroed [u64] 640 ) ( vec_new [u] ) 0 64 } }

@ sha384_init → Sha512 { ^ @ Sha512 { ( __sha384_iv ) ( vec_zeroed [u64] 640 ) ( vec_new [u] ) 0 48 } }

// The message goes on with `data`.
@ sha512_update inout Sha512 h ( Vec u ) data → v {
    : ( Vec u64 ) kv ( __sha512_k_shared )
    : ( Slice u64 ) k ( slice_from_vec [u64] kv )
    : ( Slice u ) all ( slice_from_vec [u] data )
    : i n ( slice_len [u] all )
    = . h total + . h total n
    // The block begun before is filled first.
    : i have ( vec_len [u] . h part )
    : i off ? == have 0 0 ? < n - 128 have n - 128 have
    ( bytes_extend_slice . h part ( slice_window [u] all 0 off ) )
    ? == ( vec_len [u] . h part ) 128 {
        ( __sha512_run ( slice_from_vec [u64] . h state ) ( slice_from_vec [u] . h part ) 0 1 k ( slice_from_vec [u64] . h sched ) )
        ( vec_clear [u] . h part )
    } {}
    : i whole >> - n off 7
    ( __sha512_run ( slice_from_vec [u64] . h state ) all off whole k ( slice_from_vec [u64] . h sched ) )
    : i done + off * whole 128
    ( bytes_extend_slice . h part ( slice_window [u] all done - n done ) )
}

// The digest of the pieces so far. The stream is as it was: it can go on.
@ sha512_final Sha512 h → ( Vec u ) {
    ^ ( __sha512_end ( vec_clone [u64] . h state ) ( slice_from_vec [u] . h part ) . h total . h sched . h outlen )
}

// ── HMAC-SHA-512 (RFC 2104; block size B = 128 bytes). ────────────

@ hmac_sha512_pure ( Vec u ) key ( Vec u ) msg → ( Vec u ) {
    // The key, or its digest where it is longer than a block, padded with
    // zeros and XORed with the two pads.
    : ( Vec u ) inner ( vec_with_cap [u] + 128 ( vec_len [u] msg ) )
    ( vec_extend [u] inner ? > ( vec_len [u] key ) 128 ( sha512_pure key ) ( vec_clone [u] key ) )
    ( vec_resize_zeroed [u] inner 128 )
    : ( Vec u ) outer ( vec_with_cap [u] 192 )
    ( vec_extend [u] outer inner )
    : ( Slice u ) ip ( slice_from_vec [u] inner )
    : ( Slice u ) op ( slice_from_vec [u] outer )
    : ~ i j 0
    ~ < j 128 {
        ( slice_put [u] ip j ^^ ( slice_at [u] ip j ) # u 54 )
        ( slice_put [u] op j ^^ ( slice_at [u] op j ) # u 92 )
        = j + j 1
    }
    ( vec_extend [u] inner msg )
    ( vec_extend [u] outer ( sha512_pure inner ) )
    ^ ( sha512_pure outer )
}

// ── SHA-512/224 and SHA-512/256 (FIPS 180-4 §6.7) ──────────────────
//
// Not truncations of SHA-512: each has its own initial state, derived
// by running SHA-512 with an IV of the standard one XOR 0xa5a5…, so
// SHA-512/256(m) and the first 32 bytes of SHA-512(m) are different
// values. Getting that wrong produces a hash that looks plausible and
// interoperates with nothing.
//
// On a 64-bit machine these are faster than SHA-256 for the same output
// width, because the compression function works on 64-bit words.

@ sha512_224_pure ( Vec u ) data → ( Vec u ) {
    : ( Vec u64 ) state ( vec_with_cap [u64] 8 )
    ( vec_push [u64] state # u64 -8341449602262348382 )
    ( vec_push [u64] state # u64 8350123849800275158 )
    ( vec_push [u64] state # u64 2160240930085379202 )
    ( vec_push [u64] state # u64 7466358040605728719 )
    ( vec_push [u64] state # u64 1111592415079452072 )
    ( vec_push [u64] state # u64 8638871050018654530 )
    ( vec_push [u64] state # u64 4583966954114332360 )
    ( vec_push [u64] state # u64 1230299281376055969 )
    ^ ( __sha512_finish data state 28 )
}

@ sha512_256_pure ( Vec u ) data → ( Vec u ) {
    : ( Vec u64 ) state ( vec_with_cap [u64] 8 )
    ( vec_push [u64] state # u64 2463787394917988140 )
    ( vec_push [u64] state # u64 -6965556091613846334 )
    ( vec_push [u64] state # u64 2563595384472711505 )
    ( vec_push [u64] state # u64 -7622211418569250115 )
    ( vec_push [u64] state # u64 -7626776825740460061 )
    ( vec_push [u64] state # u64 -4729309413028513390 )
    ( vec_push [u64] state # u64 3098927326965381290 )
    ( vec_push [u64] state # u64 1060366662362279074 )
    ^ ( __sha512_finish data state 32 )
}
