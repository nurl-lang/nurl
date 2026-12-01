// should_warn_field_store_into_a_borrowed_struct_copy.nu — AGORA-850.
//
// AGORA-798 warns a field store into a struct binding of a CALL's lend
// (`: App e ( vec_at [App] ps 0 )`). The same copy is made by other
// spellings, and a store into it was lost without a word:
//   - a field read  `: App e . w app`             (lost: warned)
//   - a value block `: App e { ( vec_at … ) }`    (may be lost: warned)
//   - a join        `: App e ? c ( vec_at … ) …`  (may be lost: warned)
//   - a `??` arm's payload of an option a call lends or a binding keeps
//     (lost: warned; an owning value stored there is refused, see
//     diag_owning_store_into_a_lent_option_payload).
// Not warned: a copy read again after the store (put back, printed), a
// binding given a value of its own by `=` first, a payload of an option a
// call handed over, a copyable struct read out of a field (a plain copy).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: App { String name i n }
: W { App app i k }
: P { i x i y }
: Q { P p i k }

@ fresh → ?App { ^ @ ?App { T @ App { ( string_from `made fresh, long enough for a heap buffer` ) 3 } } }

@ main → i {
    : ( Vec App ) ps ( vec_new [App] )
    ( vec_push [App] ps @ App { ( string_from `the element, long enough for a heap buffer` ) 1 } )
    : W w @ W { @ App { ( string_from `the field, long enough for a heap buffer` ) 1 } 0 }
    : b c == 1 ( vec_len [App] ps )
    // Warned: a field read binds a copy of the field.
    : App a . w app
    = . a n 7
    ( nurl_println_int . . w app n )
    // Warned (may be lost): a value block's lend.
    : App b { ( vec_at [App] ps 0 ) }
    = . b n 7
    // Warned (may be lost): a join whose arm lends.
    : App j ? c ( vec_at [App] ps 0 ) @ App { ( string_from `the other arm, long enough for a heap buffer` ) 5 }
    = . j n 7
    ( nurl_println_int . ( vec_at [App] ps 0 ) n )
    // Warned: the payload of an option `vec_get` lends.
    ?? ( vec_get [App] ps 0 ) { T e → { = . e n 7 } F _ → {} }
    ( nurl_println_int . ( vec_at [App] ps 0 ) n )
    // Not warned: the copy is put back where it lives.
    ?? ( vec_get [App] ps 0 ) { T e → { = . e n 8 ( vec_put [App] ps 0 e ) } F _ → {} }
    ( nurl_println_int . ( vec_at [App] ps 0 ) n )
    // Not warned: the copy is read after the store.
    : App r . w app
    = . r n 9
    ( nurl_println_int . r n )
    // Not warned: `=` gave the binding a value of its own first.
    : ~ App g . w app
    = g @ App { ( string_from `a value of its own, long enough for a heap buffer` ) 2 }
    = . g n 10
    ( nurl_println_int . g n )
    // Not warned: a call handed its option over, the payload is the arm's.
    ?? ( fresh ) { T f → { = . f n 11 } F _ → {} }
    // Not warned: a copyable struct read out of a field is a plain copy.
    : Q q @ Q { @ P { 1 2 } 3 }
    : P p . q p
    = . p x 12
    ( nurl_println_int . . q p x )
    ^ 0
}
