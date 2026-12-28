// option_given_a_new_value_after_its_payload_went_into_a_literal_runs_clean: `o` is given a new value after its payload was stored (AGORA-1949).
// map: §7.6 | A2 | runs-clean | - | AGORA-1949: a payload a match took out of a local option goes with the option where its name is stored or handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

: H { String s i n }

@ main → i {
    : ~ ? String o @ ?String { T ( mk `a text long enough for the heap` ) }
    ?? o { T a → { : H k @ H { a 1 } ( nurl_println_int ( string_len . k s ) ) } F → {} }
    = o @ ?String { T ( mk `new` ) }
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
