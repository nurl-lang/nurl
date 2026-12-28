// `( show m { = m ( mk m ) 4 } )`: `m` is read, and then given a new value, before the call runs.
// Closed: the argument was taken for a copy of its own, and the call read the released string. AGORA-1926.
// ASan: use after free.
// map: §2.10, §2.13 | A3 | rejected | - | an argument that is a raw string binding views the string it holds there
$ `stdlib/core/string.nu`

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show s x i n → v { ( nurl_println_int + n ( nurl_str_len x ) ) }

@ main → i {
    : ~ s m ( mk `one` )
    ( show m { = m ( mk m ) 4 } )
    ^ 0
}
