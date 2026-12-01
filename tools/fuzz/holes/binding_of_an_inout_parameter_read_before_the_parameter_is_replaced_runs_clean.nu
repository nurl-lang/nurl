// binding_of_an_inout_parameter_read_before_the_parameter_is_replaced_runs_clean: `: String o p` of an `inout String` parameter, o read, then `= p …`: o is a lend of p that ends before p's old value is freed (AGORA-1103 twin)
// map: §7.6 | A2 | runs-clean | - | AGORA-1103 guard: a binding of an `inout` parameter read before the parameter is replaced certifies, as a borrow of it
$ `stdlib/core/string.nu`

@ swap_in inout String p → v {
    : String o p
    ( nurl_println ( string_data o ) )
    = p ( string_from `cccccccccccccccccccccccccccccc` )
}

@ main → i {
    : ~ String w ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` )
    ( swap_in w )
    ( nurl_println ( string_data w ) )
    ^ 0
}
