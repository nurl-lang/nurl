$ `stdlib/core/string.nu`

: B { String t i n }

@ id String p → String { ^ p }

@ mk i n → String { : ~ String s ( string_from `a string long enough for the heap ` ) ( string_push_int s n ) ^ s }

@ eat sink String x → i { ^ ( string_len x ) }

@ g b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k ^ + ( eat j ) ( string_len s ) }

@ main → i { ( nurl_println_int ( g T ) ) ( nurl_println_int ( g F ) ) ^ 0 }
