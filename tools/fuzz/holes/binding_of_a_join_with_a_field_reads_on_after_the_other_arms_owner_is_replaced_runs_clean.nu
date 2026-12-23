// binding_of_a_join_with_a_field_reads_on_after_the_other_arms_owner_is_replaced_runs_clean: a
// `?` with a field on one arm lends its binding what either arm names. The
// value a `=` then replaces in the other arm's binding goes over on the
// paths that selected it and is released on the others.
// map: §2.2, §7.6 | A3 | runs-clean | - | the binding borrows both; the replaced value's one owner is told by the handle's identity
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ mk s x → String { ^ ( string_from x ) }

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: another value than expected of: ` ) ( nurl_eprintln what ) } {}
}

@ other_arm_replaced b c i is → v {
    : Tag t @ Tag { ( mk `field` ) 1 }
    : ~ String y ( mk `the outer y` )
    : String keep ? c . t name y
    = y ( mk `new` )
    ( want ( string_len keep ) is `the binding, the other arm's owner replaced` )
    ( want ( string_len y ) 3 `the owner replaced` )
    ( want ( string_len . t name ) 5 `the field` )
}

@ changed_in_place b c i is → v {
    : Tag t @ Tag { ( mk `field` ) 1 }
    : ~ String y ( mk `the outer y` )
    : String keep ? c . t name y
    ( string_push_str y ` and a text long enough to grow it past its first buffer` )
    ( want ( string_len keep ) is `the binding, the other arm's owner changed` )
    ( want ( string_len y ) 67 `the owner changed` )
}

@ main → i {
    ( other_arm_replaced T 5 )
    ( other_arm_replaced F 11 )
    ( changed_in_place T 5 )
    ( changed_in_place F 67 )
    ^ 0
}
