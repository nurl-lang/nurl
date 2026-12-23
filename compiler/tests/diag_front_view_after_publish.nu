// diag_front_view_after_publish.nu — a writer's view ends at the publish.
//
// What front_rest lent reaches into what front_publish then hands to the
// readers. Writing through it afterwards would race them, so the view ends
// at the publish and the write is rejected; taken again, it is fine.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`

@ main → i {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per 1 )
    : ~ ( FrontWriter i ) w ( front_new [i] ( vec_zeroed [i] 10 ) 10 per )
    : ( Slice i ) a ( front_rest [i] w 0 )
    ( slice_put [i] a 0 1 )
    ( front_publish [i] w 1 )
    ( slice_put [i] a 0 2 )
    ( slice_put [i] ( front_rest [i] w 0 ) 0 2 )
    ^ 0
}
