// text_a_call_may_hand_back_dropped_by_a_match_arm_runs_clean: `?? o { T q → ( pick c a ) F → {} }`: `pick` hands back its argument or a text of its own.
// Closed: where it made its own, the arm dropped the value and released nothing. AGORA-1918. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | a text an arm of a match drops is released where the call that gave it handed it over
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ pick b c s x → s { ? c { ^ x } {} ^ ( nurl_str_cat `a text long enough ` `for the heap` ) }

@ f b c → i {
    : s a ( nurl_str_cat `x` `y` )
    ?? @ ?i { T 1 } { T q → ( pick c a ) F → {} }
    ?? @ ?i { T 1 } { T q → { ( pick c a ) } F → {} }
    ^ ( nurl_str_len a )
}

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
