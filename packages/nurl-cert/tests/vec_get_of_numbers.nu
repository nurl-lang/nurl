// (AGORA-1329) `vec_get` of numbers: an A2 construct (the index bound,
// `None` made, and, in bounds, the element read into `Some`), its row
// `B.vec_get_refines` proved against the library code's model. No function
// is assumed; every function is proved, the term the kernel's own.
$ `stdlib/core/vec.nu`

@ second ( Vec i ) v → i {
    ^ ?? ( vec_get [i] v 1 ) { T x → x F → -1 }
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    ( vec_push [i] v 9 )
    : ( Vec u ) b ( vec_new [u] )
    ( vec_push [u] b 3 )
    : i s ( second v )
    : i far ?? ( vec_get [i] v 5 ) { T x → x F → 0 }
    : i bb ?? ( vec_get [u] b 0 ) { T x → # i x F → 0 }
    ^ - + + s far bb 12
}
