// (AGORA-1127) A cursor given a value of its own: `y`'s slot holds what `y`
// is over (A2 variable 2, a borrow of `v`) until `= y ( mk )`, and from there
// on the fresh A2 variable the term binds the new value to (tolean.nu's
// SPLIT, `ren_k`). No one map names `f`'s variables, so Drops.lean states no
// slot maps: `drops_safe`, but no `drops_lowered`.

$ `stdlib/core/vec.nu`

@ mk → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    ^ v
}

@ f ( Vec i ) v → i {
    : ~ ( Vec i ) y v
    : i a ( vec_len [i] y )
    = y ( mk )
    ^ + a ( vec_len [i] y )
}

@ main → i {
    : ( Vec i ) w ( mk )
    ^ ( f w )
}
