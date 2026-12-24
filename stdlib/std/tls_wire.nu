// stdlib/std/tls_wire.nu — the bytes of TLS messages: big-endian numbers,
// put and read, a handshake message's frame, and random bytes. The common
// ground of std/tls.nu, std/tls_ident.nu and std/tls_server.nu.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`

& `c` @ nurl_rand_fill *u buf i n → i

@ _t_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

@ _tls_u16 ( Vec u ) v i n → v {
    ( vec_push [u] v # u & >> n 8 255 )
    ( vec_push [u] v # u & n 255 )
}

@ _tls_u32 ( Vec u ) v i n → v {
    ( vec_push [u] v # u & >> n 24 255 )
    ( vec_push [u] v # u & >> n 16 255 )
    ( vec_push [u] v # u & >> n 8 255 )
    ( vec_push [u] v # u & n 255 )
}

@ _tls_u64 ( Vec u ) v i n → v {
    ( _tls_u32 v & >> n 32 4294967295 )
    ( _tls_u32 v & n 4294967295 )
}

@ _u24 ( Vec u ) v i n → v {
    ( vec_push [u] v # u & >> n 16 255 )
    ( vec_push [u] v # u & >> n 8 255 )
    ( vec_push [u] v # u & n 255 )
}

// Bulk append — memcpy via bytes_extend_bytes rather than a per-byte
// push loop; this runs over every received record (socket → rxbuf,
// plaintext → appbuf) on the download hot path.
@ _tls_cat ( Vec u ) dst ( Vec u ) src → v {
    ( bytes_extend_bytes dst src )
}

// Append a 2-byte length prefix + the block bytes.
@ _blk16 ( Vec u ) dst ( Vec u ) sub → v {
    ( _tls_u16 dst ( vec_len [u] sub ) )
    ( _tls_cat dst sub )
}

// Read a big-endian integer of `n` bytes from `v` at `off`.
@ _rdint ( Vec u ) v i off i n → i {
    : ~ i acc 0
    : ~ i k 0
    ~ < k n { = acc | << acc 8 ( _t_bget v + off k ) = k + k 1 }
    ^ acc
}

@ _rand_bytes i n → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] ? > n 0 n 1 )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u 0 ) = k + k 1 }
    : i r ( nurl_rand_fill # *u ( vec_data [u] v ) n )
    // L4: never proceed with non-CSPRNG bytes. nurl_rand_fill returns 0 only on
    // total entropy failure; these bytes seed ephemeral keys and nonces, so
    // fail closed rather than emit predictable key material.
    ? & > n 0 == r 0 { ( nurl_panic `tls: CSPRNG (nurl_rand_fill) failed` ) } {}
    ^ v
}

// A handshake message: its type, the length of its body, the body.
@ _tls_hs_wrap i htype ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) hs ( vec_with_cap [u] + ( vec_len [u] body ) 4 )
    ( vec_push [u] hs # u htype )
    ( _u24 hs ( vec_len [u] body ) )
    ( _tls_cat hs body )
    ^ hs
}
