// closure_over_two_leaves_a_view_and_then_grows_refused: a closure runs one that leaves a view of a Vec and then one that grows that, handed to a callee
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure runs one that leaves a view of a Vec and then one that grows that, handed to a callee
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ ap ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) f ( Vec i ) x ( Vec ( Slice i ) ) y → v { ( f x y ) }

@ fill ( Vec i ) p → v { : ~ i k 0 ~ < k 400 { ( vec_push [i] p k ) = k + k 1 } }

@ main → i {
    : i c ( nurl_argc )
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec ( Slice i ) ) w ( vec_new [( Slice i )] )
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g2 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( fill p ) }
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g1 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( vec_push [( Slice i )] q ( slice_from_vec [i] p ) ) }
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g3 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ( g1 p q ) ( g2 p q ) }
    ( ap g3 v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
