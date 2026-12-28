// closure_that_hands_on_a_copy_of_a_field_of_a_capture_held_by_reference_runs_clean: …a copy of the field, `( eat ( mem_dup . h s ) )` (AGORA-1948).
// map: §7.5 | A2 | runs-clean | - | AGORA-1948: a callee takes a copy of a field of a capture held by reference
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

: H { String s i n }

@ main → i {
    : ~ H h @ H { ( mk `a text long enough for the heap` ) 1 }
    : ( @ i ) g \ → i { ^ ( eat ( mem_dup . h s ) ) }
    ( nurl_println_int + ( g ) ( g ) )
    ( nurl_println_int ( string_len . h s ) )
    ^ 0
}
