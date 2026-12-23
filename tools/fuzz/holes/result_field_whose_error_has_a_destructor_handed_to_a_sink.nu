// result_field_whose_error_has_a_destructor_handed_to_a_sink: AGORA-1446, AGORA-1465: a result field of a struct handed to a `sink`, its error a `% Drop` value
// The field stayed in its struct, and both released the error. Refused, as a field of the error's type is: a value with no copy is only lent out of a field.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a result owned nothing in the ownership checks
$ `stdlib/core/string.nu`

: E { i n String t }

% Drop E { @ drop sink E e → v { ( nurl_println ( string_data . e t ) ) } }

: R { ! i E o i n }

@ mk → R { ^ @ R { @ !i E { F @ E { 1 ( string_from `an error text long enough for the heap` ) } } 1 } }

@ eat sink ! i E o → i { ^ ?? o { T x → x F e → . e n } }

@ main → i {
    : R r ( mk )
    ( nurl_println_int ( eat . r o ) )
    ^ 0
}
