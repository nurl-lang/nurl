$ `stdlib/core/string.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: | U { One K None }

@ show U u → i { ^ ?? u { One k → . k n None → 0 } }

@ f K p → i { ^ ( show { @ U { One p } } ) }

@ main → i { : K a ( mk 1 ) ^ - ( f a ) 1 }
