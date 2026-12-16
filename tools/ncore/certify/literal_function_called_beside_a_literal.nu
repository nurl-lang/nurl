$ `stdlib/core/string.nu`

// AGORA-1296 step 6: a function that binds a literal and calls, beside it,
// another that binds one. The callee's block premises hold of the store
// after the caller's literal: its block is at m.nid + 2 and owns m.nid and
// m.nid + 1; every other block is the given store's (hsb, hids).
@ lenlit i n → i {
    : s a `hello`
    ^ + n ( nurl_str_len a )
}

@ ll i n → i {
    : s c `hi`
    : i m ( lenlit n )
    ^ + m ( nurl_str_len c )
}

@ main → i { ^ ( ll 1 ) }
