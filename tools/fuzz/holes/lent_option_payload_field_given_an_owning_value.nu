// lent_option_payload_field_given_an_owning_value: AGORA-850 — `?? ( vec_get [App] ps 0 ) { T e → { = . e name ( string_from … ) … } … }`
// main aa019f6: accepted, LeakSanitizer: the new String leaked (released by no one; the Vec kept its old element), also when the copy was put back with vec_put
// map: §2.10 | A2 | rejected | - | AGORA-850: a field of a `??` payload a lent option hands its arm given an owning value, as AGORA-883's enum payload
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: App { String name i n }

@ main → i {
    : ( Vec App ) ps ( vec_new [App] )
    ( vec_push [App] ps @ App { ( string_from `the old name, long enough to own a heap buffer surely` ) 1 } )
    ?? ( vec_get [App] ps 0 ) { T e → { = . e name ( string_from `the new name, long enough to own a heap buffer too` ) } F _ → {} }
    ( nurl_println ( string_data . ( vec_at [App] ps 0 ) name ) )
    ^ 0
}
