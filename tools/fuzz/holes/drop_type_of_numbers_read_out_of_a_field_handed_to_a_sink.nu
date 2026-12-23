// drop_type_of_numbers_read_out_of_a_field_handed_to_a_sink: AGORA-1465: a field of a type with a destructor, its own fields only numbers, handed to a `sink` through a binding
// The struct kept the value, and the destructor ran twice. With a String field in the type it was refused already.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a struct whose fields are only numbers, with a destructor of its own, was no resource to the ownership checks
: H { i n }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: R { H h i k }

@ mk → R { ^ @ R { @ H { 1 } 1 } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : R r ( mk )
    : H v . r h
    ( nurl_println_int ( eat v ) )
    ^ 0
}
