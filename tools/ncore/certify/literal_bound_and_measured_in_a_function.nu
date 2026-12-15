$ `stdlib/core/string.nu`

// AGORA-1283: a numeric function whose body binds a literal (a view of its
// static text, `.slit`) and reads its length. Its body sweeps the literal's
// block when the binding ends, so F's equation for every argument
// («lenlit.body», model_lenlit_eq) holds of a store whose blocks are a
// literal's text and none of them at or above the next fresh address
// (F.SInv): the sweep then frees only the block the body made.

@ lenlit i n → i {
    : s a `hello`
    ^ + n ( nurl_str_len a )
}

@ main → i {
    ^ ( lenlit 2 )
}
