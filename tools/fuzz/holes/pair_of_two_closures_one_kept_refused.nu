// pair_of_two_closures_one_kept_refused: a Pair of two closures is taken over, and one of them handed back
// map: §2.11 | A2 | rejected | - | AGORA-2270: a Pair of two closures is taken over, and one of them handed back
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/core/pair.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ fa sink ( Pair ( @ i ) ( @ i ) ) p → ( @ i ) { ^ ( pair_first [( @ i ) ( @ i )] p ) }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec ( @ i ) ) ks ( vec_new [( @ i )] )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( @ i ) k ( fa ( pair_new [( @ i ) ( @ i )] \ → i { ^ 1 } ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) ) )
    ^ ( first w )
}
