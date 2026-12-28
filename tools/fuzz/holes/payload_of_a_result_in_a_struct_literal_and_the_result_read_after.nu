// payload_of_a_result_in_a_struct_literal_and_the_result_read_after: the payload of a result, its error arm's, is stored in a literal, then the result is read (AGORA-1949).
// map: §7.6 | A2 | rejected | - | AGORA-1949: a payload a match took out of a local option goes with the option where its name is stored or handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

: H { String s i n }

@ main → i {
    : !i String o @ !i String { F ( mk `a text long enough for the heap` ) }
    ?? o { T n → {} F a → { : H k @ H { a 1 } ( nurl_println_int ( string_len . k s ) ) } }
    ( nurl_println_int ?? o { T n → n F s → ( string_len s ) } )
    ^ 0
}
