// payload_in_a_struct_literal_and_its_option_read_after: the payload that a match took out of `o` is stored in a literal, then `o` is read (AGORA-1949).
// map: §7.6 | A2 | rejected | - | AGORA-1949: a payload a match took out of a local option goes with the option where its name is stored or handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

: H { String s i n }

@ main → i {
    : ?String o @ ?String { T ( mk `a text long enough for the heap` ) }
    ?? o { T a → { : H k @ H { a 1 } ( nurl_println_int ( string_len . k s ) ) } F → {} }
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
