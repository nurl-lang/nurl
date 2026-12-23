// binding_of_a_join_with_a_field_in_an_inner_join_owns_what_it_took_runs_clean: a binding of a
// join whose arm is a join of its own, one arm of which reads a field: the
// field stays the struct's, the binding selected moves, and each is released
// once.
// map: §2.2 | A3 | runs-clean | - | `: T keep ? c ? d . b f x y`: the inner join answers per path which of its arms owns the value
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ pick b c b d → i {
    : Tag b @ Tag { ( string_from `field` ) 1 }
    : String x ( string_from `inner x` )
    : String y ( string_from `the outer y` )
    : String keep ? c ? d . b name x y
    ^ + ( string_len keep ) ( string_len . b name )
}

@ pick_option b c b d → i {
    : ?String x @ ?String { T ( string_from `inner x` ) }
    : ?String y @ ?String { T ( string_from `the outer y` ) }
    : ?String z @ ?String { T ( string_from `z` ) }
    : ?String keep ? c ? d z x y
    ?? keep { T w → { ^ ( string_len w ) } F → { ^ 0 } }
}

@ want s what i got i is → v {
    ? != got is {
        ( nurl_eprint `probe check failed: ` )
        ( nurl_eprint what )
        ( nurl_eprintln ` holds another value than the arm it selects` )
    } {}
}

@ main → i {
    ( want `keep, both` ( pick T T ) 10 )
    ( want `keep, c alone` ( pick T F ) 12 )
    ( want `keep, neither` ( pick F T ) 16 )
    ( want `the option, both` ( pick_option T T ) 1 )
    ( want `the option, c alone` ( pick_option T F ) 7 )
    ( want `the option, neither` ( pick_option F T ) 11 )
    ^ 0
}
