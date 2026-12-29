// stdlib/std/hash_xxh64.nu — XXH64, the 64-bit xxHash (Yann Collet).
//
// A NON-CRYPTOGRAPHIC hash: fast, well-distributed, and trivial to
// forge. Use it for checksums, hash tables and content addressing where
// the adversary is bit rot, not a person. For anything an attacker can
// influence use `std/hash.nu` (SHA-2 / HMAC) instead.
//
// XXH64 is what Zstandard stores in a frame's optional content
// checksum (`std/zstd.nu` — the low 32 bits of the digest over the
// whole decompressed content), which is why it lives in the stdlib.
//
//   ( xxh64      ( Vec u ) data )          → i        seed 0
//   ( xxh64_seed ( Vec u ) data i seed )   → i
//   ( xxh64_slice ( Slice u ) data i seed ) → i      of a view
//   ( xxh64_hex  ( Vec u ) data )          → String   16 lowercase hex
//
// The digest is 64 bits of payload carried in NURL's signed `i`. Print
// it with `xxh64_hex`, or compare it against another `i` — the bit
// pattern is what matters, not the sign. To take the low 32 bits (the
// zstd checksum), mask: `& d 0xFFFFFFFF`.
//
// Verified against the reference implementation's test vectors:
// XXH64("") = 0xEF46DB3751D8E999, XXH64("abc") = 0x44BC2CF5AD770999.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

: i XXH64_P1 0x9E3779B185EBCA87
: i XXH64_P2 0xC2B2AE3D27D4EB4F
: i XXH64_P3 0x165667B19E3779F9
: i XXH64_P4 0x85EBCA77C2B2AE63
: i XXH64_P5 0x27D4EB2F165667C5

@ __xxh_round i acc i inp → i {
    : i a + acc * inp XXH64_P2
    ^ * ( nurl_rotl64 # u64 a # u64 31 ) XXH64_P1
}

@ __xxh_merge i acc i val → i {
    : i v ( __xxh_round 0 val )
    ^ + * ^^ acc v XXH64_P1 XXH64_P4
}

@ __xxh_avalanche i h0 → i {
    : ~ i h ^^ h0 >> # u64 h0 33
    = h * h XXH64_P2
    = h ^^ h >> # u64 h 29
    = h * h XXH64_P3
    = h ^^ h >> # u64 h 32
    ^ h
}

// The digest of a view: of all of a buffer, or of a part of one still being
// filled.
@ xxh64_slice ( Slice u ) data i seed → i {
    : i n ( slice_len [u] data )
    : ~ i h + seed XXH64_P5
    : ~ i pos 0
    ? >= n 32 {
        : ~ i v1 + + seed XXH64_P1 XXH64_P2
        : ~ i v2 + seed XXH64_P2
        : ~ i v3 seed
        : ~ i v4 - seed XXH64_P1
        ~ <= pos - n 32 {
            : ( Slice u ) w ( slice_window [u] data pos 32 )
            = v1 ( __xxh_round v1 ( slice_u64_le w 0 ) )
            = v2 ( __xxh_round v2 ( slice_u64_le w 8 ) )
            = v3 ( __xxh_round v3 ( slice_u64_le w 16 ) )
            = v4 ( __xxh_round v4 ( slice_u64_le w 24 ) )
            = pos + pos 32
        }
        = h + + + ( nurl_rotl64 # u64 v1 # u64 1 ) ( nurl_rotl64 # u64 v2 # u64 7 )
        ( nurl_rotl64 # u64 v3 # u64 12 ) ( nurl_rotl64 # u64 v4 # u64 18 )
        = h ( __xxh_merge h v1 )
        = h ( __xxh_merge h v2 )
        = h ( __xxh_merge h v3 )
        = h ( __xxh_merge h v4 )
    } {}
    = h + h n
    // The rest: eight bytes at a time, then four, then one.
    ~ <= pos - n 8 {
        = h ^^ h ( __xxh_round 0 ( slice_u64_le data pos ) )
        = h + * ( nurl_rotl64 # u64 h # u64 27 ) XXH64_P1 XXH64_P4
        = pos + pos 8
    }
    ? <= pos - n 4 {
        = h ^^ h * ( slice_u32_le data pos ) XXH64_P1
        = h + * ( nurl_rotl64 # u64 h # u64 23 ) XXH64_P2 XXH64_P3
        = pos + pos 4
    } {}
    ~ < pos n {
        = h ^^ h * ( slice_byte data pos ) XXH64_P5
        = h * ( nurl_rotl64 # u64 h # u64 11 ) XXH64_P1
        = pos + pos 1
    }
    ^ ( __xxh_avalanche h )
}

@ xxh64_seed ( Vec u ) data i seed → i {
    ^ ( xxh64_slice ( slice_from_vec [u] data ) seed )
}

@ xxh64 ( Vec u ) data → i {
    ^ ( xxh64_seed data 0 )
}

@ xxh64_hex ( Vec u ) data → String {
    : i d ( xxh64_seed data 0 )
    : ( Vec u ) b ( vec_with_cap [u] 8 )
    : ~ i k 56
    ~ >= k 0 {
        ( vec_push [u] b # u & >> # u64 d k 255 )
        = k - k 8
    }
    : String s ( bytes_to_hex b )
    ^ s
}
