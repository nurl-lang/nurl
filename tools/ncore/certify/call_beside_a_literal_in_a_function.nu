$ `stdlib/core/string.nu`

// AGORA-1296 step 5: a numeric function whose body binds a literal and calls
// another beside it. The literal's sweep after the call frees none of the
// caller's store: a function's frame (F.Frame) now states its blocks too
// (F.BlkFrom: the given store's, or ones owning only addresses it made).
@ inc i x → i { ^ + x 1 }

@ clit i n → i {
    : s a `hello`
    : i m ( inc n )
    ^ + m ( nurl_str_len a )
}

@ main → i { ^ ( clit 1 ) }
