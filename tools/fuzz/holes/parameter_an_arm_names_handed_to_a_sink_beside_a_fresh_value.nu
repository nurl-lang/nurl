// parameter_an_arm_names_handed_to_a_sink_beside_a_fresh_value: `( eat ? c x ( mk ) )`, x a parameter that this function is only lent, of a type with no copy: on the runs that pick x, `eat` would release the caller's value.
// Closed: refused (agora #1439).
// map: §7.6 | A2 | rejected | - | a join of a lent parameter and a fresh value, given to a `sink`
$ `stdlib/core/string.nu`

: Entry { String s i id }

% Drop Entry { @ drop Entry x → v { ( nurl_println_int + . x id ( string_len . x s ) ) } }

@ mk i n → Entry { ^ @ Entry { ( string_from `a text long enough for the heap` ) n } }

@ eat sink Entry x → i { ^ ( string_len . x s ) }

@ go Entry x i n → i { ^ ( eat ? > n 2 x ( mk 9 ) ) }

@ main → i {
    : Entry a ( mk 1 )
    ( nurl_println_int ( go a 4 ) )
    ( nurl_println_int ( string_len . a s ) )
    ^ 0
}
