// value_in_a_vec_of_trait_objects_that_goes: a Vec of trait objects goes: the `% Drop` of a boxed value replaces what is viewed
// As one that goes by itself.
// map: §2.14 | A2 | rejected | - | AGORA-2270: a Vec of trait objects goes: the `% Drop` of a boxed value replaces what is viewed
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

% Sh Wr { @ sh Wr x → i { ^ 1 } }

@ eat sink %Sh d → v {}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : ( Vec % Sh ) c ( vec_new [% Sh] ) ( vec_push [% Sh] c ( dyn Sh @ Wr { ( rc_clone [( Vec i )] r ) } ) ) }
    ^ ( first w )
}
