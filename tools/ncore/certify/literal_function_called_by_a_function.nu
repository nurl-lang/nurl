$ `stdlib/core/string.nu`

// AGORA-1296 step 1: a numeric function that calls one whose body binds a
// literal. The callee's equation («lenlit.body») takes the store's blocks
// as premises; the caller's equation takes them too and hands them on at
// the call (its own steps change bindings only).

@ lenlit i n → i {
    : s a `hello`
    ^ + n ( nurl_str_len a )
}

@ twice i n → i {
    : i x ( lenlit n )
    ^ + x x
}

@ main → i {
    ^ ( twice 2 )
}
