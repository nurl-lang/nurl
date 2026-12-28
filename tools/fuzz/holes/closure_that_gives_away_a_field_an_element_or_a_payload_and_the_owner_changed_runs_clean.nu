// closure_that_gives_away_a_field_an_element_or_a_payload_and_the_owner_changed_runs_clean: a closure hands on a name of a field, of an element, of an enum's payload: the owner is given a new value before the closure runs (AGORA-1614).
// map: §7.5 | A2 | runs-clean | - | AGORA-1614: a closure that gives away a name of a part of another value has a copy of its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

: H { String s i n }

: | E { One String Two }

@ a_field → i {
    : ~ H h @ H { ( mk `first` ) 1 }
    : String a . h s
    : ( @ i ) g \ → i { ^ ( eat a ) }
    = . h s ( mk `the second one` )
    ^ + ( g ) ( string_len . h s )
}

@ an_element → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk `first` ) )
    ^ ?? ( vec_get [String] v 0 ) {
        T a → {
            : ( @ i ) g \ → i { ^ ( eat a ) }
            ( vec_clear [String] v )
            + ( g ) ( vec_len [String] v )
        }
        F → 0
    }
}

@ a_payload → i {
    : ~ E e @ E { One ( mk `first` ) }
    ^ ?? e {
        One a → {
            : ( @ i ) g \ → i { ^ ( eat a ) }
            = e @ E { Two }
            ( g )
        }
        Two → 0
    }
}

@ main → i {
    ( nurl_println_int ( a_field ) )
    ( nurl_println_int ( an_element ) )
    ( nurl_println_int ( a_payload ) )
    ^ 0
}
