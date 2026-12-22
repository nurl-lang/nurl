// closure_hands_what_it_reads_out_of_a_capture_to_a_sink: in a closure's body, a field of a captured struct under a name, `: String s . b s ( eat s )`, and what a call lends out of two captures were handed to a `sink` as they were: the env released them again.
// The `sink` gets a copy; the captures stay whole, so the closure can run again.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a lend out of a closure's capture, given to a `sink`
$ `stdlib/core/string.nu`

: B { String s i n }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ size sink String s → i { ^ ( string_len s ) }

@ either String s String t b k → String { ^ ? k s t }

@ main → i {
    : B b @ B { ( txt ) 1 }
    : ( @ i ) f \ → i { : String s . b s ^ ( size s ) }
    ( nurl_println_int ( f ) )
    : String x ( txt )
    : String z ( txt )
    : ( @ i ) g \ → i { : String s ( either x z T ) ^ ( size s ) }
    ( nurl_println_int + ( g ) ( g ) )
    ^ 0
}
