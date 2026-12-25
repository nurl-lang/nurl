// option_of_an_option_in_a_vec_runs_clean: `( Vec ??T )`: the instance is
// made for an option of an option, not for an option. `??T` was spelled as
// `?T` in an instance's name: the Vec was refused inside the library, and `(
// id [??T] x )` was given `( id [?T] … )`'s code (AGORA-1844).
// map: §1 | A2 | runs-clean | - | the instance is that of its own type
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ id [T] T x → T { ^ x }

@ main → i {
    : ( Vec ?? String ) v ( vec_new [?? String] )
    ( vec_push [?? String] v @ ?? String { T @ ?String { T ( string_from `some text on the heap, long` ) } } )
    ( vec_push [?? String] v @ ?? String { T @ ?String { F } } )
    ( vec_push [?? String] v @ ?? String { F } )
    ~ x v { ( nurl_println_int ?? x { T q → ?? q { T s → ( string_len s ) F → 1 } F → 2 } ) }
    : ?i a ( id [? i] @ ?i { T 3 } )
    : ?? i b ( id [?? i] @ ?? i { T @ ?i { T 4 } } )
    ( nurl_println_int + ?? a { T n → n F → 0 } ?? b { T q → ?? q { T n → n F → 0 } F → 0 } )
    ^ 0
}
