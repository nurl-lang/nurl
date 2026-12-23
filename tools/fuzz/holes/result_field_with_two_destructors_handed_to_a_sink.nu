// result_field_with_two_destructors_handed_to_a_sink: AGORA-1465: a result field of a struct handed to a `sink`, both its payload and its error a `% Drop` value
// No value of `!E E` drops nothing, so there is nothing to leave in the field: its destructor ran on a value nobody made. The checks did not count a result as owning what its two sides own.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a result owned nothing in the ownership checks
$ `stdlib/core/string.nu`

: E { i n String t }

% Drop E { @ drop sink E e → v { ( nurl_println ( string_data . e t ) ) } }

: R { ! E E r i k }

@ mk → R { ^ @ R { @ !E E { T @ E { 1 ( string_from `a text long enough for the heap` ) } } 1 } }

@ eat sink ! E E x → i { ^ ?? x { T v → . v n F e → . e n } }

@ main → i {
    : R r ( mk )
    ( nurl_println_int ( eat . r r ) )
    ^ 0
}
