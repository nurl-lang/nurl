// closure_handed_back_over_a_field_of_a_parameter_changed_before_it_runs_runs_clean: a closure handed back that captures a name of a field of a parameter has a copy: the caller gives the field a new value and runs it (AGORA-1614).
// map: §7.5 | A2 | runs-clean | - | AGORA-1614: a closure that gives away a name of a part of another value has a copy of its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

: H { String s i n }

@ reads H h → ( @ i ) { : String a . h s ^ \ → i { ^ ( string_len a ) } }

@ gives inout H h → ( @ i ) { : String a . h s ^ \ → i { ^ ( eat a ) } }

@ main → i {
    : ~ H h @ H { ( mk `first` ) 1 }
    : ( @ i ) f ( reads h )
    : ( @ i ) g ( gives h )
    = . h s ( mk `the second one` )
    ( nurl_println_int + ( f ) ( g ) )
    ( nurl_println_int ( string_len . h s ) )
    ^ 0
}
