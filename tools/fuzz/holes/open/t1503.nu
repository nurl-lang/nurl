$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ main → i {
    : H a ( mkh 1 )
    : ~ H y a
    = y ( mkh 9 )
    ( nurl_println_int + . a n ( string_len . a t ) )
    ( nurl_println_int . y n )
    ^ 0
}
