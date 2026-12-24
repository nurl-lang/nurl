// field_holding_a_result_whose_error_has_a_destructor_moved_into_a_returned_literal: the field was zeroed in the struct it left, and the struct's release ran the error's destructor on the zeros: a value nobody made (beside AGORA-1489).
// map: §7.6 | A2 | rejected | - | a field moved whole out of its struct, whose zeros would run a destructor
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `D` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ( nurl_print `M` ) ( nurl_println_int n ) ^ @ H { n ( string_from `some text on the heap, long` ) } }

: W { ! i H r String s }
: O { W w i n }
: U { W w }

@ f → U { : O o @ O { @ W { @ !i H { F ( mkh 1 ) } ( string_from `text` ) } 2 } ^ @ U { . o w } }

@ main → i { : U u ( f ) ( nurl_println_int ( string_len . . u w s ) ) ^ 0 }
