// borrowed_parameter_with_no_copy_stored_into_a_field_of_a_local: AGORA-1465: `@ f H a → i { : ~ B y …  = . y f a … }`, H with a destructor and no copy
// The local's field and the caller's value were one value with two owners: a use after free. A literal, `@ B { a 1 }`, was refused already.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a borrowed parameter with no copy stored into a field of a local, which released the caller's value
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ + . h n ( string_len . h t ) }

: B { H f i k }

@ f H a → i { : ~ B y @ B { ( mkh 7 ) 1 } = . y f a ^ . . y f n }

@ main → i { : H p ( mkh 1 ) ( nurl_println_int ( f p ) ) ^ 0 }
