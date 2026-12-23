// closure_hands_one_of_its_captures_to_a_sink: in a closure's body, `: String s ? c x z ( eat s )` with both arms captures, or one of them a new value, was handed over as it was: the env released the capture again.
// The `sink` gets a copy on the runs the value is a capture's.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a join of a closure's captures, given to a `sink`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ size sink String s → i { ^ ( string_len s ) }

@ run ( @ i ) f → i { ^ ( f ) }

@ main → i {
    : String x ( txt )
    : String z ( txt )
    ( nurl_println_int ( run \ → i { : String s ? > ( string_len z ) 3 x z ^ ( size s ) } ) )
    : String y ( txt )
    : ( @ i i ) g \ i k → i { : String s ? > k 0 y ( txt ) ^ ( size s ) }
    ( nurl_println_int + ( g 1 ) ( g 0 ) )
    ^ 0
}
