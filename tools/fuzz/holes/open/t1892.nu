$ `stdlib/core/string.nu`

: B { String t i n }

@ id String p → String { ^ p }

@ mk i n → String { : ~ String s ( string_from `a string long enough for the heap ` ) ( string_push_int s n ) ^ s }

@ eat sink String x → i { ^ ( string_len x ) }

@ f → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : B x @ B { k 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
