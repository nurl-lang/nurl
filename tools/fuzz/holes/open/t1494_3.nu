$ `stdlib/core/string.nu`

: W { i n ? ( @ v ) o String s }

@ mk String t → W { ^ @ W { 1 @ ?( @ v ) { F } t } }

@ main → i { : String t ( string_from `a long string on the heap` ) : W w ( mk t ) ( nurl_println_int + . w n ( string_len t ) ) ^ 0 }
