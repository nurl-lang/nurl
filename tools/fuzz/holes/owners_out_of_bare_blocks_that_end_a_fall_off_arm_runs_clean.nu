// owners_out_of_bare_blocks_that_end_a_fall_off_arm_runs_clean: guard: a String, a value with no copy, a raw text and a parameter leave such a block as they did, or whole where they were freed.
// map: §7.6 | A2 | runs-clean | - | AGORA-1846 guard
$ `stdlib/core/string.nu`

: K { String t i n }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mkk i n → K { ^ @ K { ( string_from `text of its own` ) n } }

@ st String nm b c → String { ? c { { : String a ( string_from `text of its own` ) a } } { nm } }

@ kk b c → K { ? c { { : K a ( mkk 1 ) a } } { ( mkk 2 ) } }

@ pp sink K q b c → K { ? c { { q } } { ( mkk 2 ) } }

@ tx s nm b c → s { ? c { ( nurl_print `.` ) { : s a ( nurl_str_cat `one ` `text` ) a } } { nm } }

@ main → i {
    : String o ( string_from `outer` )
    ( nurl_println ( string_data ( st o T ) ) ) ( nurl_println ( string_data ( st o F ) ) )
    : K x ( kk T ) ( nurl_println_int . x n )
    : K y ( pp ( mkk 3 ) T ) ( nurl_println_int . y n )
    ( nurl_println ( tx `o` T ) ) ( nurl_println ( tx `o` F ) )
    ^ 0
}
