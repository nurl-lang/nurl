// vec_map_makes_closures_refused: closures made by the closure that vec_map runs
// map: §2.11 | A2 | rejected | - | AGORA-2270: closures made by the closure that vec_map runs
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ run1 ( @ i ) f → i { ^ ( f ) }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Rc ( Vec i ) ) q9 ( rc_clone [( Vec i )] r )
    : ( Vec i ) n ( mk 1 ) : ( Vec ( @ i ) ) d ( vec_map [i ( @ i )] n \ i x → ( @ i ) { ^ \ → i { ( rc_set [( Vec i )] q9 ( mk 3 ) ) ^ 1 } } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : i y ( run1 ( vec_at [( @ i )] d 0 ) )
    ( nurl_println_int + y ( first w ) )
    ^ 0
}
