// sink_parameter_a_name_is_assigned_then_a_panic_runs_clean: `: ~ String v ( mk 9 )  = v a`, a a `sink` parameter, and a panic: the parameter is still the function's to release
// main c31525a62: `= v a` ended its entry in the panic journal, and the value leaked.
// map: §7.6 | A3 | runs-clean | - | AGORA-1837: a `sink` parameter assigned to a name, and a panic after it
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ f b c sink String a → i {
    : ~ String v ( mk 9 )
    = v a
    : ~ String z v
    = z ( mk 7 )
    ? c { ( nurl_panic `stop` ) } {}
    ^ + ( string_len v ) ( string_len z )
}

@ g b c → i {
    : ~ i r 0
    ?? ( recover \ → v { = r ( f c ( mk 1 ) ) } ) { T _ → {} F e → { = r 2 } }
    ^ r
}

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( g T ) ( g F ) 64 `the values read` )
    ^ 0
}
