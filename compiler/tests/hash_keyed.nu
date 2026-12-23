// SipHash-1-3 against the reference (the key 00 01 … 0f and the messages
// 00, 00 01, …, as in the reference implementation's vectors, computed with
// Python's own SipHash-1-3), and the keyed hashes of std/hash_keyed.nu:
// equal for equal keys, the same for a word and for its bytes.
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hash_keyed.nu`

@ main → i {
    : u64 k0 506097522914230528
    : u64 k1 1084818905618843912
    : ( Vec u ) m ( vec_new [u] )
    : ~ i n 0
    ~ < n 18 {
        ( nurl_print_int n )
        ( nurl_print ` ` )
        ( nurl_println_int ( hash_sip13 k0 k1 ( slice_from_vec [u] m ) ) )
        ( vec_push [u] m # u n )
        = n + n 1
    }
    ( nurl_println ? == ( hash_untrusted `connection` ) ( hash_untrusted `connection` ) `equal` `differ` )
    ( nurl_println ? == ( hash_untrusted `connection` ) ( hash_untrusted `connectioo` ) `equal` `differ` )
    : ( Vec u ) w ( vec_new [u] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [u] w # u & >> 81985529216486895 * 8 k 255 ) = k + k 1 }
    ( nurl_println ? == ( hash_untrusted_int 81985529216486895 ) ( hash_untrusted_bytes ( slice_from_vec [u] w ) ) `a word is its bytes` `a word is not its bytes` )
    ^ 0
}
