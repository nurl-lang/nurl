$ `stdlib/core/vec.nu`

// AGORA-1269 (review of github#2844): halve_all changes its Vec parameter
// in place (A2's `inout`). The test hands that parameter to a sink in the
// compiled code (a mutant of this program's LLVM): the caller's Vec given
// away, which tv refuses.
@ eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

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
    : ( Vec i ) w ( vec_new [i] )
    ^ ( eat w )
}
