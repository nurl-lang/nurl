// view_of_a_vec_ended_by_a_push_then_the_vec_moved_into_a_literal: a slice of a Vec, the Vec grown (the slice ends), then the Vec moved into a struct literal and the slice read
// Growing the Vec may move its buffer: the slice ended there. Moving the Vec into the literal does not bring it back - the view of the buffer that goes with the Vec into its new place is only one still alive at the move.
// main 87f2efc, the default build: accepted (heap-use-after-free under ASan); --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: an ended view of a Vec re-homed with the Vec into a literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v i k }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] a k ) = k + k 1 }
    : W w @ W { a 1 }
    ^ - ( slice_at [i] s 0 ) 5
}
