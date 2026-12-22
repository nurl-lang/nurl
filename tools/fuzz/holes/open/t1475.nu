$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

: L { H o i n }

@ mk → L { ^ @ L { ( mkh 1 ) 1 } }

@ main → i { : H x . ( mk ) o ( nurl_println_int ( eat x ) ) ^ 0 }
