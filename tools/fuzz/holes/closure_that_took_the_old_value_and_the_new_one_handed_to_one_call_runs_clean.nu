// closure_that_took_the_old_value_and_the_new_one_handed_to_one_call_runs_clean: `( both g z )` after `= z ( mk 22 )`
// Refused until then: the call was taken for one that reads `z` while `g` releases it. `g` releases the value it took where it was made.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: what a run changes is the environment's value
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ both ( @ i ) f String s → i { ^ + ( f ) ( string_len s ) }

@ main → i {
    : ~ String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    = z ( mk 22 )
    ( nurl_println_int ( both g z ) )
    ( nurl_println_int ( string_len z ) )
    ^ 0
}
