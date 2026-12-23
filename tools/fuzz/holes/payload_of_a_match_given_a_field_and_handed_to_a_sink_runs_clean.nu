// payload_of_a_match_given_a_field_and_handed_to_a_sink_runs_clean: AGORA-1496: `T x → { : ~ H y x  = . y t new  ( eat y ) }`, H a `% Drop` type
// The field `y` was given on its own went over with the value and was dropped again where y ended. It goes with the value now, and the field it replaced is released once.
// map: §7.6 | A2 | runs-clean | - | AGORA-1496: a match's payload given a new field and handed to a `sink` released that field twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap` ) } } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : ?H o ( mk 1 )
    ?? o {
        T x → {
            : ~ H y x
            = . y t ( string_from `another text on the heap` )
            ( nurl_println_int ( eat y ) )
        }
        F → {}
    }
    ^ 0
}
