// closure_hands_a_callee_another_to_run_and_what_it_ends_refused: a closure hands a function another closure and a view: the function runs the one and then reads the other
// What a callee reads after it ran a closure it was handed, its caller reads after that.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure hands a function another closure and a view: the function runs the one and then reads the other
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ then ( @ i ) g ( Slice i ) w → i { : i x ( g ) ^ + x ( first w ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : ( @ i ) both \ → i { ^ ( then grow w ) }
    ^ ( both )
}
