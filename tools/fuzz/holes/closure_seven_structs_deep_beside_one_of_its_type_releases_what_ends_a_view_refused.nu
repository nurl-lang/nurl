// closure_seven_structs_deep_beside_one_of_its_type_releases_what_ends_a_view_refused: two structs of one type, each with a closure, in the seventh struct in: the release of the second ends what is viewed
// Further in than six steps, the release of a type was followed once, whatever its values held.
// map: §2.14 | A2 | rejected | - | AGORA-2254: two structs of one type, each with a closure, in the seventh struct in: the release of the second ends what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

: Hold { ( @ i ) f }
: L6 { Hold p Hold q }
: L5 { L6 x }
: L4 { L5 x }
: L3 { L4 x }
: L2 { L3 x }
: L1 { L2 x }
: L0 { L1 x }
: Say { i n }

% Drop Say { @ drop Say d → v { ( nurl_println_int . d n ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ say sink Say x → ( @ i ) { ^ \ → i { ^ . x n } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : L0 c @ L0 { @ L1 { @ L2 { @ L3 { @ L4 { @ L5 { @ L6 { @ Hold { ( say @ Say { 1 } ) } @ Hold { ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) } } } } } } } } }
    ^ ( first w )
}
