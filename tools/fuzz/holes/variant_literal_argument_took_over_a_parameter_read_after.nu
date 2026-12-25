// variant_literal_argument_took_over_a_parameter_read_after: `( read ( same @ U { One p } ) )`, `same` handing its argument back: the variant's box took p over, the result released it, and p is read after.
// Refused: p is moved there.
// map: §7.6 | A2 | rejected | - | AGORA-1831
$ `stdlib/core/string.nu`

: K { i n String t }

: | U { One K None }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ read U u → i { ^ ?? u { One k → . k n None → 0 } }

@ same U u → U { ^ u }

@ f K p → i {
    : i a ( read ( same @ U { One p } ) )
    ^ + a ( string_len . p t )
}

@ main → i { : K k ( mk 1 ) ^ ( f k ) }
