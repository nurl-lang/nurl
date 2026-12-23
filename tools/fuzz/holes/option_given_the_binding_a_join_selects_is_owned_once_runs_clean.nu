// option_given_the_binding_a_join_selects_is_owned_once_runs_clean: an option or a result
// assigned the binding a `?` selects (`= keep ? c x y`): the selected one moves
// in and is released once, whichever arm ran, and the other keeps its own.
// map: §2.2 | A3 | runs-clean | - | `= keep ? c x y` of an option or a result: the arm's binding moves into `keep` on its path
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ opt s x → ?String { ^ @ ?String { T ( string_from x ) } }

@ res s x → !String i { ^ @ !String i { T ( string_from x ) } }

@ size ? String o → i { ?? o { T w → { ^ ( string_len w ) } F → { ^ 0 } } }

@ rsize ! String i o → i { ?? o { T w → { ^ ( string_len w ) } F _ → { ^ 0 } } }

@ over_options b c → i {
    : ?String x ( opt `first` )
    : ?String y ( opt `the second` )
    : ~ ? String keep ( opt `old` )
    = keep ? c x y
    ^ ( size keep )
}

@ over_results b c → i {
    : !String i x ( res `first` )
    : !String i y ( res `the second` )
    : ~ ! String i keep ( res `old` )
    = keep ? c x y
    ^ ( rsize keep )
}

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: a join gave another value than the arm it selects: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    ( want ( over_options T ) 5 `an option, first arm` )
    ( want ( over_options F ) 10 `an option, second arm` )
    ( want ( over_results T ) 5 `a result, first arm` )
    ( want ( over_results F ) 10 `a result, second arm` )
    ^ 0
}
