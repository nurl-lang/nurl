// closure_in_a_trait_object_that_goes: a trait object that boxes a struct with a closure goes: the `% Drop` of its capture replaces what is viewed
// A trait object releases what it boxes: one of the types that it may.
// map: §2.14 | A2 | rejected | - | AGORA-2270: a trait object that boxes a struct with a closure goes: the `% Drop` of its capture replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Hold { ( @ i ) f }

% Sh [T] { @ sh T x → i }

% Sh Hold { @ sh Hold x → i { ^ 1 } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : %Sh d ( dyn Sh @ Hold { ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) } ) }
    ^ ( first w )
}
