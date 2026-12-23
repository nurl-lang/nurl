$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `x long enough for the heap` ) }

@ main → i { : String a ( mem_dup ( mk ) ) ( nurl_println ( string_data a ) ) ^ 0 }
