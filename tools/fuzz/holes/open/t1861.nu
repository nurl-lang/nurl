$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ f K p → B { ^ { @ B { p 1 } } }

@ main → i { : B b ( f ( mk 1 ) ) ^ - . . b k n 1 }
