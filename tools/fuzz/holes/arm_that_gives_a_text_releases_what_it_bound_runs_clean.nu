// arm_that_gives_a_text_releases_what_it_bound_runs_clean: an arm whose value is a raw text or a closure never released its own owners.
// map: §1 | A2 | runs-clean | - | AGORA-1813, beside AGORA-1479
$ `stdlib/core/string.nu`

@ f b c s nm → v {
    : s r ? c { : String a ( string_from `a text long enough` ) ( nurl_str_cat ( string_data a ) `!` ) } { nm }
    ( nurl_println r )
    : ( @ i ) g ? c { : String a ( string_from `a text long enough` ) : i n ( string_len a ) \ → i { ^ n } } { \ → i { ^ 5 } }
    ( nurl_println_int ( g ) )
}

@ main → i { ( f T `x` ) ( f F `x` ) ^ 0 }
