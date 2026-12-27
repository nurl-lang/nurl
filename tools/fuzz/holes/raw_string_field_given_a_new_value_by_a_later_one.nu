// `@ W { m { = m ( mk m ) 4 } }`: a field reads `m`, and a later field gives it a new value.
// Closed: the literal was read as if it took its fields at the `}`. AGORA-1926. ASan: use after free.
// map: §2.10, §2.13 | A3 | rejected | - | a field that is a raw string binding views the string it holds there
$ `stdlib/core/string.nu`

: W { s v i n }

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show s x i n → v { ( nurl_println_int + n ( nurl_str_len x ) ) }

@ main → i {
    : ~ s m ( mk `one` )
    : W w @ W { m { = m ( mk m ) 4 } }
    ( show . w v . w n )
    ^ 0
}
