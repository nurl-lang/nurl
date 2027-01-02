// trait_method_hands_back_its_closure_refused: a closure that a trait object hands back out of a field
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure that a trait object hands back out of a field
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

% Hn [T] { @ hn T h → ( @ v ) }

: St { ( @ v ) f i n }

% Hn St { @ hn St h → ( @ v ) { ^ . h f } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) ) : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : %Hn d ( dyn Hn @ St { \ → v { ( rc_set [( Vec i )] q ( mk 1 ) ) } 1 } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( @ v ) g ( hn d )
    ( g )
    ^ ( first w )
}
