// packages/dnsd/src/buffers.nu — the server's tables and buffers, made once.

$ `stdlib/core/vec.nu`
$ `nums.nu`

// `n` zeros at the end of `v`.
@ add_zeros ( Vec i ) v i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
}

// The numbers of `from` at the end of `to`.
@ add_numbers ( Vec i ) to ( Vec i ) from → v {
    : i n ( vec_len [i] from )
    : ~ i k 0
    ~ < k n { ( vec_push [i] to ( num from k ) ) = k + k 1 }
}

// `v` becomes `n` zero bytes.
@ bytes_zero ( Vec u ) v i n → v {
    ( vec_clear [u] v )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v 0 ) = k + k 1 }
}
