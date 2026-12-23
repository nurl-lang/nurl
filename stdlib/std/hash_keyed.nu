// stdlib/std/hash_keyed.nu — the hash for map keys that somebody else chose.
//
// hash_string and hash_int (std/hashmap.nu) are the same in every run, so
// whoever picks the keys can pick many that share one hash, and each lookup
// in the map then walks all of them. A map whose keys arrive from outside
// (a connection id, a header name, a package name out of an index) hashes
// them with these: SipHash-1-3 under a key drawn once per process from the
// operating system's randomness.
//
//   ( hash_untrusted x )          s                → i
//   ( hash_untrusted_int x )      i                → i
//   ( hash_untrusted_bytes b )    ( Slice u )      → i
//   ( hash_sip13 k0 k1 b )        under a given key: u64 u64 ( Slice u ) → i
//
// A hash of this kind differs from run to run, and so does the order a map
// built with it is walked in: keep hash_string where the order is printed.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/random.nu`

// The process's key, two words: publish-once slot 13 (the registry of slots
// is in stdlib/std/tls_server.nu).
@ __hk_key → ( Vec u64 ) {
    : ~ i w ( once_published 13 )
    ? == w 0 {
        : ( Vec u64 ) k ( vec_new [u64] )
        ( vec_push [u64] k # u64 ( rand_u64 ) )
        ( vec_push [u64] k # u64 ( rand_u64 ) )
        = w ( vec_publish_once [u64] 13 k )
    } {}
    ^ # ( Vec u64 ) w
}

@ hash_untrusted_bytes ( Slice u ) b → i {
    : ( Vec u64 ) k ( __hk_key )
    ^ ( hash_sip13 ( vec_at [u64] k 0 ) ( vec_at [u64] k 1 ) b )
}

@ hash_untrusted s x → i { ^ ( hash_untrusted_bytes ( slice_of_str x ) ) }

// The word's eight bytes, low one first, hashed as hash_untrusted_bytes
// hashes them.
@ hash_untrusted_int i x → i {
    : ( Vec u64 ) k ( __hk_key )
    : ~ Sip st ( __sip_new ( vec_at [u64] k 0 ) ( vec_at [u64] k 1 ) )
    ( __sip_word st # u64 x )
    ^ ( __sip_end st # u64 << 8 56 )
}

: Sip { u64 v0 u64 v1 u64 v2 u64 v3 }

@ __sip_new u64 k0 u64 k1 → Sip {
    ^ @ Sip {
        ^^ k0 # u64 8317987319222330741
        ^^ k1 # u64 7237128888997146477
        ^^ k0 # u64 7816392313619706465
        ^^ k1 # u64 8387220255154660723
    }
}

@ __sip_round inout Sip s → v {
    : ~ u64 a + . s v0 . s v1
    : ~ u64 b ^^ ( nurl_rotl64 . s v1 # u64 13 ) a
    = a ( nurl_rotl64 a # u64 32 )
    : ~ u64 c + . s v2 . s v3
    : ~ u64 d ^^ ( nurl_rotl64 . s v3 # u64 16 ) c
    = a + a d
    = d ^^ ( nurl_rotl64 d # u64 21 ) a
    = c + c b
    = b ^^ ( nurl_rotl64 b # u64 17 ) c
    = c ( nurl_rotl64 c # u64 32 )
    = . s v0 a
    = . s v1 b
    = . s v2 c
    = . s v3 d
}

@ __sip_word inout Sip s u64 m → v {
    = . s v3 ^^ . s v3 m
    ( __sip_round s )
    = . s v0 ^^ . s v0 m
}

@ __sip_end inout Sip s u64 last → i {
    ( __sip_word s last )
    = . s v2 ^^ . s v2 # u64 255
    ( __sip_round s )
    ( __sip_round s )
    ( __sip_round s )
    ^ # i ^^ ^^ . s v0 . s v1 ^^ . s v2 . s v3
}

// SipHash-1-3 of `b` under the key k0, k1.
@ hash_sip13 u64 k0 u64 k1 ( Slice u ) b → i {
    : i n ( slice_len [u] b )
    : ~ Sip st ( __sip_new k0 k1 )
    : ~ i at 0
    ~ <= + at 8 n {
        : ~ u64 m 0
        : ~ i k 0
        ~ < k 8 { = m | m << # u64 ( slice_byte b + at k ) * 8 k = k + k 1 }
        ( __sip_word st m )
        = at + at 8
    }
    // What is left, and the length's low byte on top.
    : ~ u64 m << # u64 & n 255 56
    : ~ i k 0
    ~ < + at k n { = m | m << # u64 ( slice_byte b + at k ) * 8 k = k + k 1 }
    ^ ( __sip_end st m )
}
