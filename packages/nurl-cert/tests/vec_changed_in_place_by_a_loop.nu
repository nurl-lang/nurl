$ `stdlib/core/vec.nu`

// AGORA-1269: a function that changes its Vec parameter in place (A2's
// `inout`: the caller's slot, which the callee's frame does not hold). Its
// `.ctl` body, the loop, is placed in its graph.

@ halve_all ( Vec i ) fb → v {
    : i n ( vec_len [i] fb )
    : ~ i k 0
    ~ < k n {
        : i old ( vec_at [i] fb k )
        ( vec_put [i] fb k / old 2 )
        = k + k 1
    }
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 8 )
    ( halve_all v )
    ^ ( vec_at [i] v 0 )
}
