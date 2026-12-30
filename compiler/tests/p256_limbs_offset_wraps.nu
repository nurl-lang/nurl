// p256_limbs_offset_wraps.nu — _p256_be32_to_limbs reads bytes past the end
// of its source as 0, whatever the offset: `off + 32` near 2^63 wrapped below
// the length, and 32 bytes were read 2^63 past the buffer.

$ `stdlib/core/vec.nu`
$ `stdlib/std/p256_field.nu`

@ show s label ( Vec i ) v → v {
    ( nurl_print label )
    : ~ i k 0
    ~ < k ( vec_len [i] v ) { ( nurl_print ` ` ) ( nurl_print ( nurl_str_int ( vec_at [i] v k ) ) ) = k + k 1 }
    ( nurl_println `` )
}

@ main → i {
    : ( Vec u ) b ( vec_zeroed [u] 40 )
    : ~ i k 0
    ~ < k 40 { ( vec_put [u] b k # u ? == % k 8 7 + k 1 0 ) = k + k 1 }
    ( show `whole:` ( _p256_be32_to_limbs b 0 ) )
    ( show `from 8:` ( _p256_be32_to_limbs b 8 ) )
    ( show `cut short:` ( _p256_be32_to_limbs b 16 ) )
    ( show `before:` ( _p256_be32_to_limbs b -8 ) )
    ( show `wraps:` ( _p256_be32_to_limbs b 9223372036854775800 ) )
    ( show `far:` ( _p256_be32_to_limbs b -9223372036854775807 ) )
    ^ 0
}
