// struct_rebuilt_with_one_of_its_closures_refused: a struct is made anew with one closure of another that is taken over
// map: §2.11 | A2 | rejected | - | AGORA-2270: a struct is made anew with one closure of another that is taken over
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: H { ( @ i ) a ( @ i ) b }

@ fa sink H h → H { ^ @ H { . h a \ → i { ^ 2 } } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec ( @ i ) ) ks ( vec_new [( @ i )] )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : H k ( fa @ H { \ → i { ^ 1 } ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) } )
    ^ ( first w )
}
