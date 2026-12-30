// A slice of bytes in a result, `{ i8*, i64 }`, which is no raw text; and raw
// text out of a text made in an arm of a `?` by a call that has a term of its
// own (`string_from`), read in the same statement (AGORA-1625, AGORA-2030).
$ `stdlib/core/string.nu`

@ some i n → ![u i { ? > n 0 { ^ @ ![u i { T [u | 65 66 67] } } {} ^ @ ![u i { F 4 } }

@ total i n → i {
    ?? ( some n ) {
        T xs → { ^ + # i . xs 0 # i . xs 2 }
        F e → { ^ e }
    }
}

@ small i n → ![i8 i { ? > n 0 { ^ @ ![i8 i { T [i8 | 7 8] } } {} ^ @ ![i8 i { F 5 } }

@ first i n → i { ?? ( small n ) { T xs → { ^ # i . xs 0 } F e → { ^ e } } }

@ greet b c → i { ^ ( nurl_str_len ? c ( string_data ( string_from `made here` ) ) `x` ) }

@ main → i {
    ( nurl_println_int ( total 1 ) )
    ( nurl_println_int ( total 0 ) )
    ( nurl_println_int ( first 1 ) )
    ( nurl_println_int ( greet T ) )
    ^ 0
}
