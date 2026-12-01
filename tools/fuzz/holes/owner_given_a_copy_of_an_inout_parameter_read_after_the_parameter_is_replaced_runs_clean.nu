// owner_given_a_copy_of_an_inout_parameter_read_after_the_parameter_is_replaced_runs_clean: `= o ( string_clone p )` of an `inout String` parameter, then `= p …` and o read: o owns a copy, and p's old value is freed once (AGORA-1103 twin)
// map: §7.6 | A2 | runs-clean | - | AGORA-1103 guard: an owner given a copy of an `inout` parameter keeps it past the parameter's replacement
$ `stdlib/core/string.nu`

@ swap_in inout String p → v {
    : ~ String o ( string_from `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb` )
    = o ( string_clone p )
    = p ( string_from `cccccccccccccccccccccccccccccc` )
    ( nurl_println ( string_data o ) )
}

@ main → i {
    : ~ String w ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` )
    ( swap_in w )
    ( nurl_println ( string_data w ) )
    ^ 0
}
