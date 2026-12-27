// second_name_of_an_inout_string_given_to_a_sink_before_a_new_value_refused: `: String z a  ( eat z )  = a ( text )`, `a` an `inout` parameter, and the caller reads its binding after.
// Guard for AGORA-1868: a type with a copy was taken for one whose place codegen empties, and `= a …` released what the sink had.
// map: §7.6 | A2 | rejected | - | a second name of an `inout` value that has a copy, given to a `sink`, takes the parameter over
$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ f inout String a → i {
    : String z a
    : i r ( eat z )
    = a ( text )
    ^ r
}

@ main → i {
    : ~ String p ( text )
    ( nurl_println_int + ( f p ) ( string_len p ) )
    : i r ( f p )
    ( nurl_println_int + r ( string_len p ) )
    ^ 0
}
