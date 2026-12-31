// (AGORA-2199) `wrapped` hands the text of what `found` gives on in another value: whether the result
// still owns it is asked by comparing the two addresses, which are one.
$ `stdlib/core/string.nu`

: Named { String text i n }

@ found s x → !String i { ^ ? == 0 ( nurl_str_len x ) @ !String i { F 7 } @ !String i { T ( string_from x ) } }

@ wrapped s x i n → !Named i {
    ? < n 0 { ^ @ !Named i { F 1 } } {}
    : !String i r ( found x )
    ?? r {
        T t → { ^ @ !Named i { T @ Named { t n } } }
        F e → { ^ @ !Named i { F e } }
    }
}

@ main → i {
    ?? ( wrapped `ab` 2 ) { T w → ( nurl_println_int + ( string_len . w text ) . w n ) F e → ( nurl_println_int e ) }
    ?? ( wrapped `` 2 ) { T w → ( nurl_println_int . w n ) F e → ( nurl_println_int e ) }
    ^ 0
}
