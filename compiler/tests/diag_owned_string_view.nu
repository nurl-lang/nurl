// diag_owned_string_view.nu — a string binding that owns its buffer (one
// born from an owning call or a literal) is an owner, and a second name of it
// (`: s y x`) is a view of that buffer: it ends when the binding is given a
// new value (which frees the old buffer) or is dropped. Handed back, by its own
// name or by the second one, the buffer goes to the caller. What only points
// into it, a slice, does not take it along: the function frees it on the way
// out. The controls compile: the second name read before the binding changes,
// the string handed back by either name, or by a call that may hand back its
// argument.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ replaced → i {
    : ~ s x ( nurl_str_cat `ab` `cd` )
    : s y x
    = x ( nurl_str_cat `ef` `gh!` )
    ^ ( nurl_str_len y )
}

@ slice_handed_back s a → ( Slice u ) {
    : s x ( nurl_str_cat a `-tail` )
    : ( Slice u ) y ( slice_of_str x )
    ^ y
}

@ second_name_handed_back s a → s {
    : s x ( nurl_str_cat a `-tail` )
    : s y x
    ^ y
}

@ clone_or_lend s v i flag → s {
    ? == flag 1 { ^ ( nurl_str_cat v `` ) } {}
    ^ v
}

@ maybe_itself_handed_back s a i flag → s {
    : s v ( nurl_str_cat a `x` )
    : s r ( clone_or_lend v flag )
    ^ r
}

@ read_before → i {
    : ~ s x ( nurl_str_cat `ab` `cd` )
    : s y x
    : i n ( nurl_str_len y )
    = x ( nurl_str_cat `ef` `gh!` )
    ^ + n ( nurl_str_len x )
}

@ itself_handed_back s a → s {
    : s x ( nurl_str_cat a `-tail` )
    ^ x
}

@ main → i {
    : s c ( second_name_handed_back `h` )
    : s m ( maybe_itself_handed_back `h` 0 )
    : s t ( itself_handed_back `h` )
    : i n ( slice_len [u] ( slice_handed_back `h` ) )
    ^ + + + + + n ( replaced ) ( nurl_str_len c ) ( nurl_str_len m ) ( read_before ) ( nurl_str_len t )
}
