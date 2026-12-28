// name_given_a_payload_on_some_runs_pushed_and_the_option_read_after: a `: ~` name with a text of its own is given the payload on some runs and pushed, the Vec cleared, then `o` is read (AGORA-1949).
// map: §7.6 | A2 | rejected | - | AGORA-1949: a payload a match took out of a local option goes with the option where its name is stored or handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ main → i {
    : ?String o @ ?String { T ( mk `a text long enough for the heap` ) }
    : ( Vec String ) v ( vec_new [String] )
    ?? o { T a → { : ~ String b ( mk `its own` ) ? < ( nurl_argc ) 5 { = b a } {} ( vec_push [String] v b ) } F → {} }
    ( vec_clear [String] v )
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
