// packages/dnsd/src/nums.nu — a Vec of numbers as state.
//
// Everything the server knows between two steps is a `( Vec i )` with named
// slots, or a table in one: no index can stop the program. A read outside
// the Vec is 0, a write outside it does nothing.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`

@ num ( Vec i ) v i k → i { ^ ?? ( vec_get [i] v k ) { T x → x F → 0 } }

@ put ( Vec i ) v i k i x → v { : b _in ( vec_set [i] v k x ) }

// `v` becomes `n` zeros.
@ zeros ( Vec i ) v i n → v {
    ( vec_clear [i] v )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
}

// The bytes of a text at the end of `to`.
@ text_bytes s text ( Vec u ) to → v {
    : ( Slice u ) v ( slice_of_str text )
    : i n ( slice_len [u] v )
    : ~ i k 0
    ~ < k n { ( vec_push [u] to # u ( slice_byte v k ) ) = k + k 1 }
}

// `n` bytes of `from`, from `at` on, at the end of `to`.
@ copy_bytes ( Vec u ) from i at i n ( Vec u ) to → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] to # u ( dns_byte from + at k ) ) = k + k 1 }
}
