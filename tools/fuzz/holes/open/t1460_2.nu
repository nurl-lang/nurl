$ `stdlib/core/string.nu`

@ mk s x → String { ^ ( string_from x ) }

@ pick b c String a String b → String { ? c { ^ a } {} ^ b }

@ f4 b c → v { : ~ String x ( mk `x long string on the heap` ) : String y ( mk `y long string on the heap` ) : String keep ? c ( pick T x y ) ( mk `z long string on the heap` ) = x ( mk `n long string on the heap` ) ( nurl_println ( string_data keep ) ) }

@ main → i { ( f4 T ) ( f4 F ) ^ 0 }
