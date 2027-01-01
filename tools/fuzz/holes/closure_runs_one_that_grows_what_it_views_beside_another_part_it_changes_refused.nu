// closure_runs_one_that_grows_what_it_views_beside_another_part_it_changes_refused: a closure pushes to one field of what it captured and reads a view in another, after it ran a closure that ends the view
// What a body ends of a capture itself is of the part that it changes.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure pushes to one field of what it captured and reads a view in another, after it ran a closure that ends the view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: St { ( Slice i ) w ( Vec i ) o }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : St s @ St { w ( vec_new [i] ) }
    : ( @ i ) read \ → i { ( vec_push [i] . s o 1 ) ^ ( first . s w ) }
    : ( @ i ) both \ → i { : i x ( grow ) ^ + x ( read ) }
    ^ ( both )
}
