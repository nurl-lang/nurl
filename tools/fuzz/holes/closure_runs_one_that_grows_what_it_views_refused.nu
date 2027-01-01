// closure_runs_one_that_grows_what_it_views_refused: a closure runs another that grows a Vec, and then reads its own view of that
// What one body changes and views was asked of its own captures, not of those of a closure that it runs.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure runs another that grows a Vec, and then reads its own view of that
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : ( @ i ) both \ → i { : i x ( grow ) ^ + x ( first w ) }
    ^ ( both )
}
