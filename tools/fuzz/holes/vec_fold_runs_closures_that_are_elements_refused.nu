// vec_fold_runs_closures_that_are_elements_refused: the closure given to vec_fold runs the elements, which are closures (vec_each knows)
// map: §2.11 | A2 | rejected | - | AGORA-2270: the closure given to vec_fold runs the elements, which are closures (vec_each knows)
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( Vec ( @ i ) ) c ( vec_new [( @ i )] ) ( vec_push [( @ i )] c \ → i { ( rc_set [( Vec i )] q ( mk 3 ) ) ^ 1 } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : i t ( vec_fold [( @ i ) i] c 0 \ i a ( @ i ) x → i { ^ + a ( x ) } )
    ^ ( first w )
}
