// value_block_ending_in_a_join_moves_the_owner_it_selects_runs_clean: a binding of a value block
// that ends in a `?`: the outer owner an arm selects moves into it on that
// path, as it does where the `?` stands alone, so a new value given to that
// owner later leaves the binding whole.
// map: §2.2 | A3 | runs-clean | - | `: T keep { … ? c z x }` takes `x` over on its path, as `: T keep ? c z x` does
$ `stdlib/core/string.nu`

@ f b c → i {
    : ~ String x ( string_from `outer x` )
    : String keep { : String z ( string_from `z` ) ? c z x }
    = x ( string_from `a new value for x` )
    ^ + ( string_len keep ) ( string_len x )
}

@ main → i {
    ? | != ( f T ) 18 != ( f F ) 24 { ( nurl_eprintln `probe check failed: the block gave another value than the arm it selects` ) } {}
    ^ 0
}
