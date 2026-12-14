$ `stdlib/core/vec.nu`

// AGORA-1269 (review of github#2844): touch changes its Vec parameter in
// place. The test returns that parameter in the compiled code (a mutant of
// this program's LLVM): the caller's Vec handed back as the callee's own,
// which tv refuses.
@ touch ( Vec i ) v → ( Vec i ) {
    ( vec_put [i] v 0 1 )
    ^ ( vec_new [i] )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 8 )
    : ( Vec i ) w ( touch v )
    ^ ( vec_len [i] w )
}
