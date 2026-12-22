$ `stdlib/core/string.nu`

: P { String a i n }

@ mk → P { ^ @ P { ( string_from `the first text, on the heap` ) 1 } }

@ take P c0 → i {
    : ~ P b c0
    : ~ String v . b a
    = . b a ( string_from `the second text, on the heap` )
    = v ( string_from `the third text, on the heap` )
    ^ + ( string_len v ) ( string_len . b a )
}

@ main → i { : P p ( mk ) ( nurl_println_int ( take p ) ) ( nurl_println_int ( string_len . p a ) ) ^ 0 }
