// callee_runs_a_closure_that_leaves_a_view_then_one_that_grows_refused: a callee runs a closure that leaves a view of a Vec, and then one that grows that
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs a closure that leaves a view of a Vec, and then one that grows that
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ note ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }

@ ap ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) f ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g ( Vec i ) x ( Vec ( Slice i ) ) y → v { ( g x y ) ( f x y ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    ( ap \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( fill p ) } \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( note p q ) } v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
