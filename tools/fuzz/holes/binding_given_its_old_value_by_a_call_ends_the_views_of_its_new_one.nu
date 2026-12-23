// binding_given_its_old_value_by_a_call_ends_the_views_of_its_new_one: `: C n ( id c )`, then `= c ( id n )` once `c` may have been given another value: the call hands back `n`'s value, `c`'s old one, and a view of the newer value ends there.
// Accepted, the view reads released memory.
// map: §7.6 | A2 | rejected | - | AGORA-1481: `: C n ( id c )`, `= c ( mk )` on some runs, a view of `c`, `= c ( id n )`, the view read
$ `stdlib/core/string.nu`

: C { String s }

@ mk → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) } }

@ id C x → C { ^ x }

@ run b k → v {
    : ~ C c ( mk )
    : C n ( id c )
    ? k { = c ( mk ) } {}
    : s v ( string_data . c s )
    = c ( id n )
    ( nurl_println v )
}

@ main → i { ( run T ) ( run F ) ^ 0 }
