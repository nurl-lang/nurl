$ `stdlib/core/string.nu`

: B { ? String f i k }

@ mkb → B { ^ @ B { @ ?String { T ( string_from `some text on the heap` ) } 1 } }

@ main → i { ( nurl_println_int ( late . ( mkb ) f ) ) ^ 0 }

@ late ? String h → i { ^ ( eat h ) }

@ eat sink ? String h → i { ^ ?? h { T s → ( string_len s ) F → 0 } }
