// inout_enum_with_a_drop_of_its_own_given_away_and_refilled_runs_clean: `@ f inout G a { ( eat a )  = a ( mk 2 ) … }`, `G` an enum over a struct with a `% Drop`.
// Closed: the parameter had no drop flag, so the `=` released the value `eat` had taken. AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | an `inout` parameter of an enum with no copy has a drop flag, as one of a `% Drop` struct has
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: | G { Full H Gone }

@ mk i n → G { ^ @ G { Full @ H { n ( st n ) } } }

@ us G x → i { ^ ?? x { Full h → + . h n ( string_len . h t ) Gone → -1 } }

@ eat sink G x → i { ^ ?? x { Full h → . h n Gone → -1 } }

@ f b c inout G a → i {
    ? c { ( nurl_println_int ( eat a ) ) = a ( mk 2 ) } {}
    = a ( mk 3 )
    ^ ( us a )
}

@ main → i {
    : ~ G p ( mk 1 )
    ( nurl_println_int ( f T p ) )
    = p ( mk 4 )
    ( nurl_println_int ( f F p ) )
    ^ 0
}
