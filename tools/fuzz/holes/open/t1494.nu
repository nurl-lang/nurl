$ `stdlib/core/string.nu`

: W { i n String s ? ( @ v ) o }

@ mk1 String t → W { ^ @ W { 1 t @ ?( @ v ) { F } } }

@ main → i { : String t ( string_from `a text of its own, long enough` ) : W w ( mk1 t ) ( nurl_println_int + . w n ( string_len t ) ) ^ 0 }
