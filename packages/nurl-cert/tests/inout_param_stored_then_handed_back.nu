$ `stdlib/core/vec.nu`

// AGORA-1269 (review of github#2844): touch changes its Vec parameter in
// place and keeps a local Vec under a drop flag. The test stores the
// parameter's value into that local's slot, sets the flag, loads the slot
// and returns it, in a mutant of this program's LLVM: the caller's Vec
// handed back as the callee's own through a local, which tv refuses.

@ eat sink ( Vec i ) x → i { ^ ( vec_len [i] x ) }

@ touch ( Vec i ) v b c → ( Vec i ) {
    ( vec_put [i] v 0 1 )
    : ( Vec i ) w ( vec_new [i] )
    ? c { ( eat w ) } {}
    ^ ( vec_new [i] )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 8 )
    : ( Vec i ) w ( touch v T )
    ^ ( vec_len [i] w )
}
