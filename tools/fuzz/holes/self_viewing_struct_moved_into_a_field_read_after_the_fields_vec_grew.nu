// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing struct moved into a struct's field by `=`, the field's Vec grown, the field's view read
// Growing the Vec moves its buffer: the view in the field points into freed memory. The ownership engine left the moved value's views of itself rooted at the binding it came from, so the growth through the field ended nothing. main 4f22778, the default build: accepted, ASan heap-use-after-free; --walk-decides: refused. The views are now rooted at the field (eng_reroot at a store into a part).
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
    ( vec_push [i] . . w p v 7 ) ( vec_push [i] . . w p v 7 ) ( vec_push [i] . . w p v 7 ) ( vec_push [i] . . w p v 7 ) ( vec_push [i] . . w p v 7 )
    ( nurl_println_int ( slice_at [i] . . w p s 0 ) )
    ^ 0
}
