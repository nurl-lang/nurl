// closure_that_hands_on_a_field_of_a_capture_held_by_reference: a closure hands a field of `h`, which it holds by reference, to a sink, and `h` releases it too (AGORA-1948).
// map: §7.5 | A2 | rejected | - | AGORA-1948: a callee does not take a field of a capture held by reference
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

: H { String s i n }

@ main → i {
    : ~ H h @ H { ( mk `a text long enough for the heap` ) 1 }
    : ( @ i ) g \ → i { ^ ( eat . h s ) }
    ( nurl_println_int ( g ) )
    ^ 0
}
