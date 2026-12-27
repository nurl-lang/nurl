// closure_payload_of_a_call_s_enum_one_arm_hands_on_runs_clean: `?? ( mken 1 ) { Vc a → ( us ? c a ( mk 2 ) ) … }`: the payload is a closure, and one arm of a join.
// Closed: the payload was taken out of the enum and given no owner. AGORA-1918. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | a match leaves a closure payload in the enum, which releases it
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ mk i n → ( @ i ) { : String t ( st n ) ^ \ → i { ^ ( string_len t ) } }

: | E { Vc ( @ i ) Wc i }

@ mken i n → E { ^ @ E { Vc ( mk n ) } }

@ us ( @ i ) g → i { ^ ( g ) }

@ f b c → i {
    ?? ( mken 1 ) { Vc a → { : i r ( us ? c a ( mk 2 ) ) ^ + r ( us a ) } Wc k → { ^ k } }
}

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
