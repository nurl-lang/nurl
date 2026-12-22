// result_field_whose_error_has_a_destructor_handed_to_a_sink_runs_clean: AGORA-1446: a result field of a struct handed to a `sink`, its error a `% Drop` value
// The field stayed in its struct, and both released the error. It is left empty now: as a success with nothing in it, since all zeros are the error arm, whose destructor would run on an error nobody made.
// map: §2.1 | A2 | runs-clean | - | AGORA-1446: an option or a result field handed on was not emptied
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
