$ `stdlib/core/string.nu`

// AGORA-1243: a literal's static text bound immutably and handed to a raw
// `sink` twice, then read: each call is handed a copy of its own
// (`__nurl_sinkstr`), and the literal stays readable.

@ keep sink s x → i { ^ ( nurl_str_len x ) }

@ main → i {
    : s a `a literal`
    : i n ( keep a )
    : i m ( keep a )
    ^ + + n m ( nurl_str_len a )
}
