// slice_of_zero_size_elements_with_a_drop_drops_each_runs_clean: an owned slice of a fieldless type with a `% Drop` runs that drop once per element when it is released, with and without a `recover` around it.
// Guard for the review of github#2697 (AGORA-1189): the runtime's release of elements whose drop runs code returned on an element size of 0, so a fieldless type's destructor never ran.
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: a slice of zero-size elements with a destructor drops each element once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_drops 0

: Unit {}

% Drop Unit {
    @ drop Unit u → v { = g_drops + g_drops 1 }
}

@ mk → Unit { ^ @ Unit {} }

@ three → v {
    : [Unit us [Unit | ( mk ) ( mk ) ( mk )]
}

@ check s what i want → v {
    ? != g_drops want { ( nurl_eprintln ( nurl_str_cat3 `probe check failed: ` what ` dropped a wrong number of elements` ) ) } {}
    ( nurl_println ( nurl_str_cat what ` ok` ) )
}

@ main → i {
    ( three )
    ( check `plain` 3 )
    : !v PanicInfo r ( recover \ → v { ( three ) } )
    ( check `under recover` 6 )
    ^ 0
}
