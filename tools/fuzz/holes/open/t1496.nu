$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap, long` ) } } }

@ eat sink H h → i { ^ . h n }

@ f → i {
    : ?H o ( mk 1 )
    : ~ H x . o 1
    = . x t ( string_from `another text on the heap` )
    ^ ( eat x )
}

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
