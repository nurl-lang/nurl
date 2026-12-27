// `( run \ i n → i { ^ ( eat ( st n ) ? > n 2 { ^ 7 } { n } ) } )`: the call that is left stands in a closure
// that is itself an argument.
// Closed: the look ahead of the outer call passed the closure over and called its body free of ways out, so the
// text was released by nobody. AGORA-1902. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | what a call in a closure has in hand is released, wherever the closure stands
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ eat sink String s i k → i { ^ + ( string_len s ) k }

@ run s name ( @ i i ) f i n → i { ^ + ( nurl_str_len name ) ( f n ) }

@ main → i {
    ( nurl_println_int ( run `one` \ i n → i { ^ ( eat ( st n ) ? > n 2 { ^ 7 } { n } ) } 1 ) )
    ( nurl_println_int ( run `two` \ i n → i { ^ ( eat ( st n ) ? > n 2 { ^ 7 } { n } ) } 5 ) )
    ^ 0
}
