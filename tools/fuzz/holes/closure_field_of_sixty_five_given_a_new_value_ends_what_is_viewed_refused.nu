// closure_field_of_sixty_five_given_a_new_value_ends_what_is_viewed_refused: one closure field of a struct of 65 is given a new value: the drop of what the old one captured empties an Rc's Vec that is viewed
// With more than 64 closures in a value, what each captured was held by the struct, and the release of a field did not look there.
// map: §2.14 | A2 | rejected | - | AGORA-2254: one closure field of a struct of 65 is given a new value: the drop of what the old one captured empties an Rc's Vec that is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

: S { ( @ i ) c0 ( @ i ) c1 ( @ i ) c2 ( @ i ) c3 ( @ i ) c4 ( @ i ) c5 ( @ i ) c6 ( @ i ) c7 ( @ i ) c8 ( @ i ) c9 ( @ i ) c10 ( @ i ) c11 ( @ i ) c12 ( @ i ) c13 ( @ i ) c14 ( @ i ) c15 ( @ i ) c16 ( @ i ) c17 ( @ i ) c18 ( @ i ) c19 ( @ i ) c20 ( @ i ) c21 ( @ i ) c22 ( @ i ) c23 ( @ i ) c24 ( @ i ) c25 ( @ i ) c26 ( @ i ) c27 ( @ i ) c28 ( @ i ) c29 ( @ i ) c30 ( @ i ) c31 ( @ i ) c32 ( @ i ) c33 ( @ i ) c34 ( @ i ) c35 ( @ i ) c36 ( @ i ) c37 ( @ i ) c38 ( @ i ) c39 ( @ i ) c40 ( @ i ) c41 ( @ i ) c42 ( @ i ) c43 ( @ i ) c44 ( @ i ) c45 ( @ i ) c46 ( @ i ) c47 ( @ i ) c48 ( @ i ) c49 ( @ i ) c50 ( @ i ) c51 ( @ i ) c52 ( @ i ) c53 ( @ i ) c54 ( @ i ) c55 ( @ i ) c56 ( @ i ) c57 ( @ i ) c58 ( @ i ) c59 ( @ i ) c60 ( @ i ) c61 ( @ i ) c62 ( @ i ) c63 ( @ i ) c64 }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ num i n → ( @ i ) { ^ \ → i { ^ n } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ~ S h @ S { ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) ( num 1 ) }
    = . h c0 ( num 2 )
    ^ ( first w )
}
