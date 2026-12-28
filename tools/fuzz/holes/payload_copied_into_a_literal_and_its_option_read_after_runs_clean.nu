// payload_copied_into_a_literal_and_its_option_read_after_runs_clean: a copy of the payload is stored, `( mem_dup a )`, and `o` keeps its own (AGORA-1949).
// map: §7.6 | A2 | runs-clean | - | AGORA-1949: a payload a match took out of a local option goes with the option where its name is stored or handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

: H { String s i n }

@ main → i {
    : ?String o @ ?String { T ( mk `a text long enough for the heap` ) }
    ?? o { T a → { : H k @ H { ( mem_dup a ) 1 } ( nurl_println_int ( string_len . k s ) ) } F → {} }
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
