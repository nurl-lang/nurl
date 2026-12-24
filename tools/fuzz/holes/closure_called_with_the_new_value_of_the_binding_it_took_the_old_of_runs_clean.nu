// closure_called_with_the_new_value_of_the_binding_it_took_the_old_of_runs_clean: `( g z )` after `= z ( mk 22 )`
// Refused before: the call was taken for one that gives its own argument a new value. `g` releases the value it took where it was made.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: what a run changes is the environment's value
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ main → i {
    : ~ String z ( mk 1 )
    : ( @ i String ) g \ String s → i { ^ + ( eat z ) ( string_len s ) }
    = z ( mk 22 )
    ( nurl_println_int ( g z ) )
    ( nurl_println_int ( string_len z ) )
    ^ 0
}
