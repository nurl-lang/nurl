// (AGORA-1573) Numbers stored into a slice through a parameter that only
// lends it, from another slice and from itself while it is looped over, and
// elements handed straight to a call. The caller's slice stays its own.
@ copy_into [i from [i to → v {
    : ~ i k 0
    ~ x from {
        = . to k . from k
        = k + k 1
    }
}

@ double [i xs → v {
    : ~ i k 0
    ~ x xs {
        = . xs k * x 2
        = k + k 1
    }
}

@ add i a i b → i { ^ + a b }

@ main → i {
    : [i a [i | 1 2 3]
    : [i b [i | 0 0 0]
    ( copy_into a b )
    ( double b )
    = . a 0 + . b 2 1
    ^ - ( add . a 0 . b length ) 10
}
