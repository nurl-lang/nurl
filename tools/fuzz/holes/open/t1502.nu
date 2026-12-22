$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ff ? H o → H { ?? o { T x → { : ~ H y x = y ( mkh 7 ) ^ y } F → { ^ ( mkh 3 ) } } }

@ main → i { : ?H o @ ?H { T ( mkh 1 ) } : H r ( ff o ) ( nurl_println_int . r n ) ^ 0 }
