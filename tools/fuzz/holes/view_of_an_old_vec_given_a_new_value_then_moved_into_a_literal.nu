// view_of_an_old_vec_given_a_new_value_then_moved_into_a_literal: a slice of a Vec, the binding given a new Vec (the old one released, the slice ends), then the new Vec moved into a literal and the slice read
// The slice views the old Vec's buffer, released with it. Moving the binding's new Vec into the literal does not make the slice a view of it.
// main 87f2efc, the default build: accepted (heap-use-after-free under ASan); --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view of a binding's released value re-homed with its new value into a literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v i k }

@ main → i {
    : ~ ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    = a ( vec_new [i] )
    ( vec_push [i] a 7 )
    : W w @ W { a 1 }
    ^ - ( slice_at [i] s 0 ) 5
}
