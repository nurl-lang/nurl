// option_field_with_no_copy_read_into_a_literal: AGORA-1446: an option field whose payload cannot be copied, read into a literal
// The literal and the struct both held the payload, and its destructor ran twice. A plain field of a type with no copy was refused already.
// map: §7.6 | A2 | rejected | - | AGORA-1446: an option of a `% Drop` value held by a struct and by a literal of its field
: H { i n }

% Drop H { @ drop sink H h → v { ( nurl_println_int . h n ) } }

: W { ? H o i n }

@ mk → W { ^ @ W { @ ?H { T @ H { 1 } } 1 } }

@ main → i {
    : W r ( mk )
    : W y @ W { . r o 2 }
    ( nurl_println_int . y n )
    ^ 0
}
