// closure_grows_a_vec_and_then_leaves_a_view_of_it_runs_clean: a closure grows its argument, and then leaves a view of it
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a closure grows its argument, and then leaves a view of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ note ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( fill p ) ( note p q ) }
    ( g v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
