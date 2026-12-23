// field_with_no_copy_of_a_struct_with_a_destructor_made_by_a_call_handed_to_a_sink: AGORA-1475: `: H x . ( mk ) o  ( eat x )`, where the struct `mk` makes has a `% Drop` of its own
// The destructor runs on the whole value, so the field cannot leave it: `x` is a lend, good to read until the scope ends.
// map: §7.6 | A2 | rejected | - | AGORA-1475: a field with no copy of a call's result whose type has a destructor of its own was handed to a `sink`, and the destructor read it freed
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ + . h n ( string_len . h t ) }

: L { H o i n }

% Drop L { @ drop L l → v { ( nurl_println_int ( string_len . . l o t ) ) } }

@ mk → L { ^ @ L { ( mkh 1 ) 1 } }

@ main → i { : H x . ( mk ) o ^ ? > ( eat x ) 0 0 1 }
