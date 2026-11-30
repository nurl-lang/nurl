// diag_owning_store_into_a_lent_option_payload.nu — AGORA-850.
//
// A `??` arm's payload of an option the arm is only lent (`vec_get`'s,
// an option a binding keeps) is a copy of the value where it lives. A
// String stored into a field of it was released by no one: LeakSanitizer
// found it, even when the copy was put back with vec_put. Refused, as for
// a program enum's payload (agora #883), with the way to say what was meant.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: App { String name i n }

@ main → i {
    : ( Vec App ) ps ( vec_new [App] )
    ( vec_push [App] ps @ App { ( string_from `the element, long enough for a heap buffer` ) 1 } )
    ?? ( vec_get [App] ps 0 ) { T e → { = . e name ( string_from `a new name, long enough for a heap buffer` ) ( vec_put [App] ps 0 e ) } F _ → {} }
    ^ 0
}
