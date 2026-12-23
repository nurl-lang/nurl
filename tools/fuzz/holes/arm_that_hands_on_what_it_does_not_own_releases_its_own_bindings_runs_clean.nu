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
    : String y ( string_from `the outer y` )
    : String keep ? c { : String mine ( string_from `made by the arm` ) x } y
    ^ ( show keep )
}

@ outer_field b c → i {
    : Tag t @ Tag { ( string_from `field` ) 1 }
    : String y ( string_from `the outer y` )
    ^ ( show ? c { : String mine ( string_from `made by the arm` ) . t name } y )
}

@ inner_join b c b d → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `the outer y` )
    : String keep ? c { : String mine ( string_from `made by the arm` ) ? d x y } y
    ^ ( show keep )
}

@ cursor b c → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `the outer y` )
    ^ ( show ? c { : String mine ( string_from `made by the arm` ) : ~ String w x w } y )
}

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: an arm gave another value than the one it names: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    ( want ( outer_binding T ) 7 `an outer binding` )
    ( want ( outer_binding F ) 11 `the other arm` )
    ( want ( outer_field T ) 5 `a field of an outer binding` )
    ( want ( outer_field F ) 11 `the arm beside the field` )
    ( want ( inner_join T T ) 7 `a join in the arm` )
    ( want ( inner_join T F ) 11 `its other arm` )
    ( want ( inner_join F T ) 11 `the arm beside the join` )
    ( want ( cursor T ) 7 `a cursor` )
    ( want ( cursor F ) 11 `the arm beside the cursor` )
    ^ 0
}
