// `[ s | m { = m ( mk m ) `z` } ]`: an element reads `m`, and a later one gives it a new value.
// Closed: the literal was read as if it took its elements at the `]`. AGORA-1926. ASan: use after free.
// map: §2.10, §2.13 | A3 | rejected | - | an element that is a raw string binding views the string it holds there
$ `stdlib/core/string.nu`

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show s x i n → v { ( nurl_println_int + n ( nurl_str_len x ) ) }

@ main → i {
    : ~ s m ( mk `one` )
    : [s xs [s | m { = m ( mk m ) `z` }]
    ( show . xs 0 1 )
    ^ 0
}
