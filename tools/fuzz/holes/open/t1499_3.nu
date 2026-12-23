$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D a → v { ( nurl_print `d` ) ( nurl_println_int . a n ) } }

: W { i a D d }

@ mk i n → W { ^ @ W { n @ D { n ( string_from `a long string on the heap` ) } } }

@ eat sink D q → v {}

@ main → i { : D q . ( mk 1 ) d ( eat q ) ^ 0 }
