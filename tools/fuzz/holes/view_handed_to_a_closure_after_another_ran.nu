// view_handed_to_a_closure_after_another_ran: a closure runs one that grows what it views, and then hands the view to another
// What is handed to a closure is read.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure runs one that grows what it views, and then hands the view to another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : ( @ i ( Slice i ) ) read \ ( Slice i ) s → i { ^ ( first s ) }
    : ( @ i ) both \ → i { : i x ( grow ) ^ + x ( read w ) }
    ^ ( both )
}
