// callee_runs_its_first_closure_that_leaves_a_view_then_one_that_grows_refused: …the first of its parameters first
// map: §2.11 | A2 | rejected | - | AGORA-2270: …the first of its parameters first
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ note ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }

@ ap ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) f ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g ( Vec i ) x ( Vec ( Slice i ) ) y → v { ( f x y ) ( g x y ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    ( ap \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( note p q ) } \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( fill p ) } v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
