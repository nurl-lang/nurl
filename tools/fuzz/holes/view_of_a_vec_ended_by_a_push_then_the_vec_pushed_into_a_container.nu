// view_of_a_vec_ended_by_a_push_then_the_vec_pushed_into_a_container: a slice of a Vec, the Vec grown (the slice ends), then the Vec pushed into a Vec of Vecs and the slice read
// Growing the Vec may move its buffer: the slice ended there. Pushing the Vec into the container does not bring it back.
// main 87f2efc, the default build: accepted (heap-use-after-free under ASan); --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: an ended view of a Vec re-homed with the Vec into a container
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v i k }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Vec ( Vec i ) ) vs ( vec_new [( Vec i )] )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] a k ) = k + k 1 }
    ( vec_push [( Vec i )] vs a )
    ^ - ( slice_at [i] s 0 ) 5
}
