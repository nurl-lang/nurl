$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ f b c K p K q → B { ^ ? c @ B { p 1 } @ B { q 1 } }

@ main → i { : B b ( f T ( mk 1 ) ( mk 2 ) ) ^ - . . b k n 1 }
