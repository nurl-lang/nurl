// stdlib/std/random.nu — secure random numbers (pure-NURL FFI)
//
// The runtime ships a single syscall-shaped bridge —
// `nurl_rand_fill(buf, n)` — that picks the right OS entropy source
// per platform (getrandom / arc4random_buf / BCryptGenRandom +
// /dev/urandom fallback). Everything else (the i64 pack, the hex
// encoder, the cap-to-4096 wrapper) is pure NURL here.
//
//   ( rand_u64 )                → i        full-range 64-bit signed
//                                          (interpret as unsigned for
//                                           round-trips through hex/string)
//   ( rand_id64 )                 → i        a random 64-bit identifier, never 0:
//                                          as random as rand_u64, drawn from
//                                          a pool of its thread (about 10 ns)
//   ( rand_range from to )      → i        uniform integer in [from, to)
//                                          when from < to; otherwise from.
//                                          Rejection-sampled, so unbiased.
//   ( rand_bytes n )            → ( Vec u ) n CSPRNG bytes, any n ≥ 0
//   ( rand_try_bytes n )        → ?( Vec u ) the same, none when there are none
//   ( rand_hex_str n )          → String   2*n lowercase hex chars from
//                                          n random bytes (n clamped to
//                                          [0, 4096])
//
// Note: rand_u64 returns a signed i; when you need an "unsigned" 8-byte
// value (for hex display, bit packing) feed it through `rand_hex_str 8`
// directly.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// Single syscall-shaped runtime bridge. Returns 1 on success, 0 on a
// total entropy failure (which the degraded /dev/urandom-or-PRNG fallback
// makes impossible on every supported target). Platform-branched in C:
// getrandom(2) on Linux, arc4random_buf on macOS, BCryptGenRandom on
// Windows, /dev/urandom otherwise.
& `c` @ nurl_rand_fill *u buf i n → i
// The same where the caller can do without: on a machine under no operating
// system a failure of the one above halts it, one of this is a 0.
& `c` @ nurl_rand_try *u buf i n → i

& `c` @ nurl_rand_id → i

// 0..9 → '0' (48), 10..15 → 'a' (97).
@ __rand_hex_digit i n → i {
    ? < n 10 { ^ + 48 n } {}
    ^ + 87 n
}

@ rand_u64 → i {
    : ( Vec u ) bv ( vec_zeroed [u] 8 )
    : *u p ( vec_data [u] bv )
    : i r ( nurl_rand_fill p 8 )
    // Fail closed: nurl_rand_fill returns 0 only when every OS entropy
    // source failed and the runtime degraded to a non-cryptographic LCG.
    // Proceeding would hand predictable bytes to whoever asked for random
    // ones — panic instead (same contract as the tls/rsa/x509 draws).
    ? == r 0 { ( nurl_panic `random: CSPRNG (nurl_rand_fill) failed` ) } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k 8 {
        : i b & 255 # i . p k
        = v | * v 256 b
        = k + k 1
    }
    ^ v
}

// An identifier for a trace, a request, a message: unguessable, and no
// system call for each. (A key is drawn with rand_bytes, which leaves nothing
// of it behind in a pool.)
@ rand_id64 → i { ^ ( nurl_rand_id ) }

// n bytes straight from the OS CSPRNG.
//
// The raw draw every key-generating caller actually wants: seeds, nonces,
// the `d`/`z` inputs to ML-KEM key generation, TLS client randoms. Before
// this existed each of those open-coded the same fill-and-check against
// `nurl_rand_fill`, which meant the fail-closed policy was restated once
// per call site and could drift in any one of them.
//
// Fails closed exactly like `rand_u64`: `nurl_rand_fill` returns 0 only
// when every OS entropy source failed, and handing back predictable bytes
// to a caller who asked for unpredictable ones is worse than stopping.
@ rand_bytes i n → ( Vec u ) {
    ^ ?? ( rand_try_bytes n ) {
        T v → v
        F → { ( nurl_panic `random: CSPRNG (nurl_rand_fill) failed` ) ^ ( vec_new [u] ) }
    }
}

// The same, or none when every OS entropy source failed: for a caller that
// can do without them.
@ rand_try_bytes i n → ?( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] ? > n 0 n 1 )
    ? <= n 0 { ^ @ ?( Vec u ) { T v } } {}
    : b _l ( vec_set_len [u] v n )
    ? == ( nurl_rand_try # *u ( vec_data [u] v ) n ) 0 { ^ @ ?( Vec u ) { F } } {}
    ^ @ ?( Vec u ) { T v }
}

// Uniform integer in [from, to). Empty / inverted range → returns from.
// Uses rejection sampling on a power-of-two mask of the range size to
// stay unbiased. The mask grows by doubling until it covers the range.
@ rand_range i from i to → i {
    ? >= from to { ^ from } {}
    // The span in u64, where `to - from` is exact for every from < to: as
    // an i64 it wraps negative past i64 max, and no value was ever
    // accepted (an endless loop).
    : u64 span - # u64 to # u64 from
    // Find the smallest mask >= span (power-of-two minus 1).
    : ~ u64 mask 1
    ~ < mask span { = mask | << mask 1 1 }
    : ~ u64 v 0
    : ~ b done F
    ~ ! done {
        = v & # u64 ( rand_u64 ) mask
        // Rejected when >= span.
        ? < v span { = done T } {}
    }
    ^ # i + # u64 from v
}

@ rand_hex_str i n → String {
    ? <= n 0 { ^ ( string_with_cap 0 ) } {}
    : i cap ? > n 4096 4096 n
    : ( Vec u ) bv ( vec_zeroed [u] cap )
    : *u p ( vec_data [u] bv )
    : i r ( nurl_rand_fill p cap )
    ? == r 0 { ( nurl_panic `random: CSPRNG (nurl_rand_fill) failed` ) } {}
    : String out ( string_with_cap * cap 2 )
    : ~ i k 0
    ~ < k cap {
        : i b & 255 # i . p k
        ( string_push_char out ( __rand_hex_digit / b 16 ) )
        ( string_push_char out ( __rand_hex_digit & b 15 ) )
        = k + k 1
    }
    ^ out
}
