// `( show m ( eat m ) )`: `m` is an argument, and the next one hands `m` to a `sink` parameter, which releases it.
// Closed: the reading of `m` was taken for a copy. AGORA-1926. ASan: use after free.
// map: §2.1, §2.13 | A3 | rejected | - | an argument that names a raw string is not read after a later one gave the string away
$ `stdlib/core/string.nu`

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ eat sink s x → i { ^ ( nurl_str_len x ) }

@ show s x i n → v { ( nurl_println_int + n ( nurl_str_len x ) ) }

@ main → i {
    : s m ( mk `one` )
    ( show m ( eat m ) )
    ^ 0
}
