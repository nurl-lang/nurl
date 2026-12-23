// drop_type_of_numbers_used_after_it_moved_to_a_second_name: AGORA-1465: `: H b a` and then `a` and `b` both handed to a `sink`, the type's fields only numbers
// One value, two destructor runs: the second name was taken for a copy of a number.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a struct whose fields are only numbers, with a destructor of its own, was no resource to the ownership checks
: H { i n }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : H a @ H { 1 }
    : H b a
    ( nurl_println_int + ( eat a ) ( eat b ) )
    ^ 0
}
