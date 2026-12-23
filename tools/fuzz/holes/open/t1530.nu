$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap` ) } }

@ f inout H a → i { : H y a ^ . y n }

@ main → i { : ~ H p ( mkh 1 ) ( nurl_println_int ( f p ) ) ^ 0 }
