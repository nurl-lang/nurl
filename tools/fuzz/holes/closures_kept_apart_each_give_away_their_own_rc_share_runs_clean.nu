// closures_kept_apart_each_give_away_their_own_rc_share_runs_clean: `g` gives away the Rc it took over; two copies of it, each in an option of its own, run one after the other
// Each kept copy has a share of the payload to give.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: a run ends no share of another copy
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink ( Rc String ) a → i { ^ ( string_len ( rc_get [String] a ) ) }

@ main → i {
    : ( Rc String ) z ( rc_new [String] ( mk 1 ) )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : ?( @ i ) o @ ?( @ i ) { T g }
    : ?( @ i ) p @ ?( @ i ) { T g }
    ?? o { T h → ( nurl_println_int ( h ) ) F → {} }
    ?? p { T h → ( nurl_println_int ( h ) ) F → {} }
    ^ 0
}
