// (AGORA-1674) Numbers taken `inout`: changed in the callee, handed on by it
// to another, a struct's field, a struct of numbers whole, and an index
// afterwards.
$ `stdlib/core/vec.nu`

: Span { i from i len }

: Cur { ( Vec i ) seen i at }

@ step inout i k i by → v { = k + k by }

@ wrap inout i k i n → b {
    ( step k 1 )
    ? >= k n { = k 0 ^ T } {}
    ^ F
}

@ shift inout Span s i by → v { = . s from + . s from by }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 5 )
    ( vec_push [i] v 6 )
    : ~ i k 0
    : b over ( wrap k 2 )
    : ~ Cur c @ Cur { ( vec_new [i] ) 1 }
    ( step . c at 0 )
    : ~ Span s @ Span { 1 2 }
    ( shift s 3 )
    ? over { ^ 1 } {}
    ^ - + ( vec_at [i] v k ) + ( vec_at [i] v . c at ) . s from 16
}
