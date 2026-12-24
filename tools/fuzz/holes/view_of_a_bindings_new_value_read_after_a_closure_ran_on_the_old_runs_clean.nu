// view_of_a_bindings_new_value_read_after_a_closure_ran_on_the_old_runs_clean: `= z ( mk 22 )  : s sv ( string_data z )  ( g )`, and `sv` is read
// Refused until then: the run ended the views of `z`, whose old value alone it released.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: what a run changes is the environment's value
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ main → i {
    : ~ String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    = z ( mk 22 )
    : s sv ( string_data z )
    ( nurl_println_int ( g ) )
    ( nurl_println sv )
    ^ 0
}
