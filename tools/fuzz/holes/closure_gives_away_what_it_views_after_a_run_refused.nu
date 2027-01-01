// closure_gives_away_what_it_views_after_a_run_refused: a closure runs another that ends a view, and gives the struct that holds it to a function that reads it
// A capture that the body gives away was taken for one that it ends itself.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure runs another that ends a view, and gives the struct that holds it to a function that reads it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: St { ( Slice i ) w i k }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ eat sink St s → i { ^ ( first . s w ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : St s @ St { w 1 }
    : ( @ i ) both \ → i { : i x ( grow ) ^ + x ( eat s ) }
    ^ ( both )
}
