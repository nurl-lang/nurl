// closure_grows_a_vec_after_one_that_it_captured_left_a_view_of_it_refused: a closure grows its argument after one that it captured left a view of it
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure grows its argument after one that it captured left a view of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ note ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g1 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( note p q ) }
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g3 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( g1 p q ) ( fill p ) }
    ( g3 v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
