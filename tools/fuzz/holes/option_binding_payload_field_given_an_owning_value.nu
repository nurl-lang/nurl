// option_binding_payload_field_given_an_owning_value: AGORA-850 — `?? o { T e → { = . e name ( string_from … ) } … }` over an option a binding keeps
// main aa019f6: accepted, prints the old name (the write was lost)
// map: §2.10 | A2 | rejected | - | AGORA-850: a field of the payload an option binding lends its `??` arm given an owning value: lost, refused as an enum's (AGORA-883)
$ `stdlib/core/string.nu`

: App { String name i n }

@ main → i {
    : ?App o @ ?App { T @ App { ( string_from `the old name, long enough to own a heap buffer surely` ) 1 } }
    ?? o { T e → { = . e name ( string_from `the new name, long enough to own a heap buffer too` ) } F → {} }
    ?? o { T e → { ( nurl_println ( string_data . e name ) ) } F → {} }
    ^ 0
}
