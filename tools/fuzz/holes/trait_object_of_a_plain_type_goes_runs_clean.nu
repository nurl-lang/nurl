// trait_object_of_a_plain_type_goes_runs_clean: a trait object of a type with no destructor goes, and a view is taken for ended since another type of the trait has one
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a trait object of a type with no destructor goes, and a view is taken for ended since another type of the trait has one
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

% Sh [T] { @ sh T x → i }

: Plain { i n }

% Sh Plain { @ sh Plain x → i { ^ 1 } }

% Sh Wr { @ sh Wr x → i { ^ 2 } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : %Sh keep ( dyn Sh @ Wr { ( rc_clone [( Vec i )] r ) } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : %Sh d ( dyn Sh @ Plain { 1 } ) : i z ( sh d ) }
    ( nurl_println_int ( first w ) )
    ^ 0
}
