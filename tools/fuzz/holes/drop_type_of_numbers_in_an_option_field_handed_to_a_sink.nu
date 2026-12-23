// drop_type_of_numbers_in_an_option_field_handed_to_a_sink: AGORA-1465: the payload of an option field handed to a `sink`, its type's fields only numbers
// The struct's option still held the payload, and the destructor ran twice.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a struct whose fields are only numbers, with a destructor of its own, was no resource to the ownership checks
: H { i n }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: R { ? H o i k }

@ mk → R { ^ @ R { @ ?H { T @ H { 1 } } 1 } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : R r ( mk )
    ( nurl_println_int ?? . r o { T x → ( eat x ) F → 0 } )
    ^ 0
}
