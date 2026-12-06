// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing struct moved into a struct's field, its view copied out of the field, the field given a new value, the copy read
// Replacing the field releases the old value and the Vec the copy views. The engine kept the copy's loan on the binding the value came from, which the replacement did not end. main 4f22778, the default build: accepted, ASan heap-use-after-free; --walk-decides: refused.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: W { Pair p i n }

@ mk i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    ^ h
}

@ main → i {
    : ~ W w @ W { ( mk 1 ) 0 }
    : Pair q ( mk 42 )
    = . w p q
    : ( Slice i ) c . . w p s
    = . w p ( mk 5 )
    ( nurl_println_int ( slice_at [i] c 0 ) )
    ^ 0
}
