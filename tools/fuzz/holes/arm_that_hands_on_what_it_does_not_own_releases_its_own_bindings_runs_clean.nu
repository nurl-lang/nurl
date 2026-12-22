// arm_that_hands_on_what_it_does_not_own_releases_its_own_bindings_runs_clean: an arm that makes
// bindings of its own and hands on a value it does not own - an outer binding,
// a field of one, a join of them, a cursor over one - releases its own at its
// end.
// map: §7.6 | A3 | runs-clean | - | an arm's own bindings end with the arm, whatever outer value it hands on
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ show String a → i { ^ ( string_len a ) }

@ outer_binding b c → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `outer y` )
    : String keep ? c { : String mine ( string_from `made by the arm` ) x } y
    ^ ( show keep )
}

@ outer_field b c → i {
    : Tag t @ Tag { ( string_from `field` ) 1 }
    : String y ( string_from `outer y` )
    ^ ( show ? c { : String mine ( string_from `made by the arm` ) . t name } y )
}

@ inner_join b c b d → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `outer y` )
    : String keep ? c { : String mine ( string_from `made by the arm` ) ? d x y } y
    ^ ( show keep )
}

@ cursor b c → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `outer y` )
    ^ ( show ? c { : String mine ( string_from `made by the arm` ) : ~ String w x w } y )
}

@ main → i {
    : i a + + ( outer_binding T ) ( outer_field T ) ( inner_join T T )
    : i b + + ( inner_join T F ) ( cursor T ) ( cursor F )
    ? != + a b 40 { ( nurl_eprintln `probe check failed: an arm gave another value than the one it names` ) } {}
    ^ 0
}
