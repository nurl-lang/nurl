// right: 25 | drop
$ `stdlib/core/string.nu`

: H { String s }

% Drop H { @ drop sink H h → v { ( nurl_println `drop` ) } }

: C { i n H h }

@ id C c → C { ^ c }

@ mk → C { ^ @ C { 1 @ H { ( string_from `a long string on the heap` ) } } }

@ main → i { : ~ C c ( mk ) = c ( id c ) ( nurl_println_int ( string_len . . c h s ) ) ^ 0 }
