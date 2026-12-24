// closure_that_rotates_the_strings_it_captured_run_twice_runs_clean: a closure that moves three captured `: ~` Strings around (`= t a  = a b  = b t`), and one that gives a capture a new value before it hands it on, each run three times
// Guard for AGORA-1507: what a body gave a capture is that value, not what the capture held when the closure was run, so a run does not find it gone.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: captures by pointer given a value before they are read, over more than one run
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

@ st s t → String { ^ ( string_from ( nurl_str_cat t `, long enough for the heap` ) ) }

@ rotate → i {
    : ~ String a ( st `the first` )
    : ~ String b ( st `the second one` )
    : ~ String t ( st `the third of them` )
    : ( @ v ) f \ → v { = t a = a b = b t }
    ( f )
    ( f )
    ( f )
    = t ( st `new` )
    ^ + + ( string_len a ) ( string_len b ) ( string_len t )
}

@ filled_first → i {
    : ~ String a ( st `the first` )
    : ~ String t ( st `the third` )
    : ( @ v ) f \ → v { = t ( st `made anew` ) = a t }
    ( f )
    ( f )
    ( f )
    ^ ( string_len a )
}

@ main → i {
    ( nurl_println_int + ( rotate ) ( filled_first ) )
    ^ 0
}
