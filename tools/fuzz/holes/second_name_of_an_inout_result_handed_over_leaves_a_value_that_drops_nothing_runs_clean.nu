// second_name_of_an_inout_result_handed_over_leaves_a_value_that_drops_nothing_runs_clean: a second name of an `inout` parameter of type `!i H`, H with a destructor and no copy, is handed to a `sink`, and the parameter given a new value.
// Guard for AGORA-1868: the place was left all zeros, which is the result's error arm, and the destructor ran on an H that nobody made (`gone 0`).
// map: §7.6 | A2 | runs-clean | - | a place emptied through a second name holds the value that drops nothing, as one emptied through its own name
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H {
    @ drop H h → v {
        ? == . h n 0 { ( nurl_eprintln `probe check failed: an H that nobody made was released` ) } {}
        ( nurl_print `gone ` )
        ( nurl_println_int . h n )
    }
}

@ mk i n → !i H { ^ @ !i H { F @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us ! i H x → i { ^ ?? x { T q → q F e → ( string_len . e t ) } }

@ eat sink ! i H x → i { ^ ( us x ) }

@ f inout ! i H a → i {
    : !i H v a
    : i r ( eat v )
    = a ( mk 3 )
    ^ r
}

@ main → i {
    : ~ ! i H p ( mk 1 )
    : i r ( f p )
    ( nurl_println_int + r ( us p ) )
    ^ 0
}
