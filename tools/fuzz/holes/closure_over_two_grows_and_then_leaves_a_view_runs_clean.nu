// closure_over_two_grows_and_then_leaves_a_view_runs_clean: a closure runs one that grows a Vec, and then one that leaves a view of it
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a closure runs one that grows a Vec, and then one that leaves a view of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ note ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g2 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( fill p ) }
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g1 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( note p q ) }
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g3 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( g2 p q ) ( g1 p q ) }
    ( g3 v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
