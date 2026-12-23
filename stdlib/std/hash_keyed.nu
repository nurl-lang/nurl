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
//   ( hash_untrusted_ready )      → b    F: no key, and no randomness for one;
//                                       the three above would panic
//   ( hash_sip13 k0 k1 b )        under a given key: u64 u64 ( Slice u ) → i
//
// A hash of this kind differs from run to run, and so does the order a map
// built with it is walked in: keep hash_string where the order is printed.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/random.nu`

// The process's key, sixteen bytes: publish-once slot 13 (the registry of slots
// is in stdlib/std/tls_server.nu).
@ __hk_key → ( Vec u ) {
    : ~ i w ( once_published 13 )
    ? == w 0 { = w ( vec_publish_once [u] 13 ( rand_bytes 16 ) ) } {}
    ^ # ( Vec u ) w
}

// Has the process a key, or can it draw one now? Once T, always T.
@ hash_untrusted_ready → b {
    ? != ( once_published 13 ) 0 { ^ T } {}
    ?? ( rand_try_bytes 16 ) {
        T k → { : i _w ( vec_publish_once [u] 13 k ) ^ T }
        F → { ^ F }
    }
}

// Word 0 or 1 of it.
@ __hk_word ( Vec u ) k i at → u64 { ^ # u64 ( slice_u64_le ( slice_from_vec [u] k ) * 8 at ) }

@ hash_untrusted_bytes ( Slice u ) b → i {
    : ( Vec u ) k ( __hk_key )
    ^ ( hash_sip13 ( __hk_word k 0 ) ( __hk_word k 1 ) b )
}

@ hash_untrusted s x → i { ^ ( hash_untrusted_bytes ( slice_of_str x ) ) }

// The word's eight bytes, low one first, hashed as hash_untrusted_bytes
// hashes them.
@ hash_untrusted_int i x → i {
    : ( Vec u ) k ( __hk_key )
    : ~ Sip st ( __sip_new ( __hk_word k 0 ) ( __hk_word k 1 ) )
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
        ( __sip_word st # u64 ( slice_u64_le b at ) )
        = at + at 8
    }
    // What is left, and the length's low byte on top.
    : ~ u64 m << # u64 & n 255 56
    ? & > n 8 < at n {
        // (The last eight bytes, those already taken shifted out.)
        = m | m >> # u64 ( slice_u64_le b - n 8 ) - 64 * 8 - n at
    } {
        ~ < at n { = m | m << # u64 ( slice_byte b at ) * 8 & at 7 = at + at 1 }
    }
    ^ ( __sip_end st m )
}
