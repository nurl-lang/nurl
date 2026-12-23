$ `stdlib/core/string.nu`

: FF { String ff i n }

@ mk s x → String { ^ ( string_from x ) }

@ eat sink String a → v { ( nurl_println ( string_data a ) ) }

@ f1 b c → v { : FF b @ FF { ( mk `a long string on the heap` ) 1 } : String keep ? c . b ff ( mk `z long string on the heap` ) ( eat keep ) }

@ main → i { ( f1 T ) ( f1 F ) ^ 0 }
