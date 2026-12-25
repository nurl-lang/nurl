// diag_pick_without_a_copy_taken.nu — a payload with no copy, read out of what a
// `?` picks among names, stays with them: the error says so, and gives the name
// that takes it over (AGORA-1439).
$ `stdlib/core/string.nu`

: Res { String s }

% Drop Res { @ drop Res r → v { ( nurl_print `drop ` ) } }

@ mk i t → !Res i { ^ ? > t 0 @ !Res i { T @ Res { ( string_from `a text long enough for the heap` ) } } @ !Res i { F 5 } }

@ eat sink Res r → v { ( nurl_println_int ( string_len . r s ) ) }

@ main → i {
    : !Res i a ( mk 1 )
    : !Res i b ( mk 2 )
    ?? ? > ( nurl_argc ) 1 { a } { b } { T v → { ( eat v ) } F _ → {} }
    ^ 0
}
