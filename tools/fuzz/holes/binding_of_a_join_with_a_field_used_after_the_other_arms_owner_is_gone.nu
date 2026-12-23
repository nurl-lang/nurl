// binding_of_a_join_with_a_field_used_after_the_other_arms_owner_is_gone: a `?` with a field on
// one arm lends its binding the other arm's owner too: once that is handed
// to a `sink`, the binding is gone.
// map: §2.2, §7.6 | A3 | rejected | - | the binding borrows what either arm names
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ pick b c → i {
    : Tag t @ Tag { ( string_from `field` ) 1 }
    : String y ( string_from `the outer y` )
    : String keep ? c . t name y
    ( string_free y )
    ^ ( string_len keep )
}

@ main → i { ^ + ( pick T ) ( pick F ) }
