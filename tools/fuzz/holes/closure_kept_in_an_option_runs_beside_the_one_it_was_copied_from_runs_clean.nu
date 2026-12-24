// closure_kept_in_an_option_runs_beside_the_one_it_was_copied_from_runs_clean: `@ ?( @ i ) { T g }`, `g` giving away the String it took: the option's closure runs, then `g`
// A kept closure copies in what `g` took over, so each has one to give.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: a run ends the loan of its own environment
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: S { ( @ i ) f i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ run ( @ i ) f → i { ^ ( f ) }

@ main → i {
    : String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : ?( @ i ) o @ ?( @ i ) { T g }
    ?? o { T h → ( nurl_println_int ( h ) ) F → {} }
    ( nurl_println_int ( g ) )
    ^ 0
}
