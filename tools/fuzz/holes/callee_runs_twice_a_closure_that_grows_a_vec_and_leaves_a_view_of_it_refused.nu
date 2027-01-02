// callee_runs_twice_a_closure_that_grows_a_vec_and_leaves_a_view_of_it_refused: a callee runs a closure twice that grows a Vec and leaves a view of it: the second run ends what the first left
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs a closure twice that grows a Vec and leaves a view of it: the second run ends what the first left
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ note ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }

@ ap ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) f ( Vec i ) x ( Vec ( Slice i ) ) y → v { : ~ i k 0 ~ < k 2 { ( f x y ) = k + k 1 } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    ( ap \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( fill p ) ( note p q ) } v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
