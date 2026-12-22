// binding_of_a_join_with_a_field_reads_on_after_the_other_arms_owner_is_replaced_runs_clean: a
// `?` with a field on one arm lends its binding what either arm names. The
// value a `=` then replaces in the other arm's binding goes over on the
// paths that selected it and is released on the others.
// map: §2.2, §7.6 | A3 | runs-clean | - | the binding borrows both; the replaced value's one owner is told by the handle's identity
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ mk s x → String { ^ ( string_from x ) }

@ other_arm_replaced b c → i {
    : Tag t @ Tag { ( mk `field` ) 1 }
    : ~ String y ( mk `the outer y` )
    : String keep ? c . t name y
    = y ( mk `new` )
    ^ + + ( string_len keep ) ( string_len y ) ( string_len . t name )
}

@ changed_in_place b c → i {
    : Tag t @ Tag { ( mk `field` ) 1 }
    : ~ String y ( mk `the outer y` )
    : String keep ? c . t name y
    ( string_push_str y ` and a text long enough to grow it past its first buffer` )
    ^ + ( string_len keep ) ( string_len y )
}

@ main → i {
    : i a + ( other_arm_replaced T ) ( other_arm_replaced F )
    : i b + ( changed_in_place T ) ( changed_in_place F )
    ? != + a b 238 { ( nurl_eprintln `probe check failed: the binding does not read what its arm names` ) } {}
    ^ 0
}
