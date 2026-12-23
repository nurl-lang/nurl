// drop_type_of_an_enum_of_numbers_read_out_of_a_field: AGORA-1465: an enum with a destructor, its payloads only numbers, let out of a field and handed to a `sink`
// The struct kept the value, and the destructor ran twice.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a struct whose fields are only numbers, with a destructor of its own, was no resource to the ownership checks
: | H { A i B }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int ?? h { A n → n B → -1 } ) } }

: R { H h i k }

@ mk → R { ^ @ R { @ H { A 1 } 1 } }

@ eat sink H h → i { ^ ?? h { A n → n B → 0 } }

@ main → i {
    : R r ( mk )
    : H v . r h
    ( nurl_println_int ( eat v ) )
    ^ 0
}
