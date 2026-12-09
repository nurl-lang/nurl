// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing struct moved into a struct's field by `=`, its view read there
// The view goes with the value into the field and is read there.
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

    ( nurl_println_int ( slice_at [i] . . w p s 0 ) )
    ^ 0
}
