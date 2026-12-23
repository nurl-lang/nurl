// diag_front_view_frozen.nu — what a FrontView lends is read-only.
//
// Other threads read the published part at the same time without a lock,
// so a write through a reader's view is rejected: directly, and through a
// function of the program's that changes its argument.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`

@ clear_first ( Slice i ) x → v { ( slice_put [i] x 0 0 ) }

@ main → i {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per 1 )
    : ~ ( FrontWriter i ) w ( front_new [i] ( vec_zeroed [i] 10 ) 10 per )
    ( front_publish [i] w 1 )
    : ( Front i ) f ( front_reader [i] w )
    : ( FrontView i ) v ( front_view [i] f )
    : ( Slice i ) a ( front_lane [i] v 0 )
    ( slice_put [i] a 0 1 )
    ( clear_first a )
    ^ 0
}
