$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ use B b → i { ^ . . b k n }

@ f b c K p K q → i { ^ ( use ? c @ B { p 1 } @ B { q 1 } ) }

@ main → i { : K a ( mk 1 ) : K e ( mk 2 ) ( nurl_println_int ( f T a e ) ) ^ - . a n 1 }
