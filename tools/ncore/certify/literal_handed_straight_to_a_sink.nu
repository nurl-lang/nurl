$ `stdlib/core/string.nu`

// AGORA-1285: a literal handed straight to a raw `sink` parameter, not
// bound first: nurlc hands the call a copy of its static text
// (`__nurl_sinkstr`), which the callee measures. The functional model's
// copy carries the literal's bytes, so main's result is the run's.

@ take sink s x → i { ^ ( nurl_str_len x ) }

@ main → i {
    : i n ( take `direct` )
    : i m ( take `ab` )
    ^ + * n 10 m
}
