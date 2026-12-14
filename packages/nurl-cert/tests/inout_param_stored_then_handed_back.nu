$ `stdlib/core/vec.nu`

// AGORA-1269 (review of github#2844): touch and touch2 change their Vec
// parameter in place, each with a local Vec: touch's under a drop flag,
// touch2's released unconditionally. In mutants of this program's LLVM
// the test stores the parameter's value into the local's slot (touch: and
// sets its flag; touch2: after its release), loads the slot and returns
// it: the caller's Vec handed back as the callee's own through a local,
// which tv refuses.

@ eat sink ( Vec i ) x → i { ^ ( vec_len [i] x ) }

@ touch ( Vec i ) v b c → ( Vec i ) {
    ( vec_put [i] v 0 1 )
    : ( Vec i ) w ( vec_new [i] )
    ? c { ( eat w ) } {}
    ^ ( vec_new [i] )
}

@ touch2 ( Vec i ) v → ( Vec i ) {
    ( vec_put [i] v 0 1 )
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 3 )
    ^ ( vec_new [i] )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 8 )
    : ( Vec i ) w ( touch v T )
    : ( Vec i ) x ( touch2 v )
    ^ + ( vec_len [i] w ) ( vec_len [i] x )
}
