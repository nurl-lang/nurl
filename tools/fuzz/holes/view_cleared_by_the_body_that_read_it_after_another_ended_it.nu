// view_cleared_by_the_body_that_read_it_after_another_ended_it: a closure reads a view and then clears what holds it, and another closure of the same run grew what it views before
// What a body ends itself another may have ended before it read it.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure reads a view and then clears what holds it, and another closure of the same run grew what it views before
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : ( Vec ( Slice i ) ) s ( vec_new [( Slice i )] )
    ( vec_push [( Slice i )] s w )
    : ( @ i ) read \ → i { : i y ( first ( vec_at [( Slice i )] s 0 ) ) ( vec_clear [( Slice i )] s ) ^ y }
    : ( @ i ) both \ → i { : i x ( grow ) ^ + x ( read ) }
    ^ ( both )
}
