// closure_over_two_may_grow_then_leaves_a_view_and_grows_refused: …that may grow it before as well
// map: §2.11 | A2 | rejected | - | AGORA-2270: …that may grow it before as well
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
    : ( @ v ( Vec i ) ( Vec ( Slice i ) ) ) g3 \ ( Vec i ) p ( Vec ( Slice i ) ) q → v { ? > c 5 { ( g2 p q ) } {} ( g1 p q ) ( g2 p q ) }
    ( ap g3 v w )
    ~ s w { ( nurl_println ( nurl_str_int ( slice_at [i] s 0 ) ) ) }
    ^ 0
}
