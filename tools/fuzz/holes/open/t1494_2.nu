$ `stdlib/core/string.nu`

: Zc { i n String s ( @ v ) p }

@ mk7 String t → Zc { ^ @ Zc { 1 t \ → v { ( nurl_print ( string_data t ) ) } } }

@ main → i { : String t ( string_from `a text of its own, long enough` ) : Zc w ( mk7 t ) ( nurl_println_int + . w n ( string_len t ) ) ^ 0 }
