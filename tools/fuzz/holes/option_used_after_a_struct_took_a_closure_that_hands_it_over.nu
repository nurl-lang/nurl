// option_used_after_a_struct_took_a_closure_that_hands_it_over: `@ Holder { g 1 }`, g a closure that hands over an option it captured, then the option handed to a `sink`: the struct holds a copy of g's environment, and g's own still owns the option
// Closed (AGORA-1524): the option is moved where the closure is made.
// main 949df9abd: accepted; the option was released twice.
// map: §7.5 | A1 | rejected | - | AGORA-1524: an option a closure hands over is used after the closure was stored in a struct
$ `stdlib/core/string.nu`

: Holder { ( @ i ) f i n }

@ eat sink ? String a → i { ^ ?? a { T s → ( string_len s ) F → 0 } }

@ main → i {
    : ~ ? String z @ ?String { T ( string_from `a string that is long enough` ) }
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : Holder ho @ Holder { g 1 }
    ( nurl_println_int + . ho n ( eat z ) )
    ^ 0
}
