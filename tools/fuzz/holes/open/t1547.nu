$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: B { ? String o i k }

@ eat sink ? String x → i { ^ ?? x { T s → ( string_len s ) F → 0 } }

@ mkb → B { ^ @ B { @ ?String { T ( txt ) } 1 } }

@ main → i { ( nurl_println_int ( eat { . ( mkb ) o } ) ) ^ 0 }
