// second_name_of_a_name_given_away_by_a_closure_runs_clean: `: ~ H v a : H z
// v`, z given away by a closure: the function takes a over, and the closure
// finds z the owner. It asked the flag of a name that borrows, and stopped
// with "a closure that gave away a value it captured was run again". So for a
// `sink` parameter, and after `= v a` (AGORA-1844).
// map: §2.2, §7.5 | A2 | runs-clean | - | the closure finds the name the owner
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f b c H a → i { : ~ H v a = v a : H z v : ( @ i ) g \ → i { ^ ( eath z ) } ? c { ^ ( g ) } {} ^ 7 }

@ k b c sink H a → i { : ~ H v a ? c { = v ( mkh 9 ) } {} : H z v : ( @ i ) g \ → i { ^ ( eath z ) } ^ ( g ) }

@ all → v {
    ( nurl_println_int ( f T ( mkh 1 ) ) ) ( nurl_println_int ( f F ( mkh 2 ) ) )
    ( nurl_println_int ( k T ( mkh 3 ) ) ) ( nurl_println_int ( k F ( mkh 4 ) ) )
}

// (A panic ends the program without a word to a sanitizer: it is said here.)
@ main → i {
    : !v PanicInfo r ( recover \ → v { ( all ) } )
    ?? r { T → {} F _ → { ( nurl_eprintln `probe check failed: a closure gave away what it does not own` ) } }
    ^ 0
}
