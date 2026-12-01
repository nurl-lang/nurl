// binding_of_an_inout_parameter_read_after_the_parameter_is_replaced: `: String o p` of an `inout String` parameter, then `= p …` and o read: codegen binds o as a lend of p (no drop flag), and `= p …` frees p's old value under o (AGORA-1103)
// The certificate translates the binding as a borrow of the parameter, as codegen builds it: A2 refuses the replacement while o lives. nurlc's walk refuses it too.
// map: §7.6 | A2 | rejected | - | AGORA-1103: `: String o p` of an `inout String` parameter, then `= p …` and o read: o is a lend of p, freed under it
$ `stdlib/core/string.nu`

@ swap_in inout String p → v {
    : String o p
    = p ( string_from `cccccccccccccccccccccccccccccc` )
    ( nurl_println ( string_data o ) )
}

@ main → i {
    : ~ String w ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` )
    ( swap_in w )
    ( nurl_println ( string_data w ) )
    ^ 0
}
