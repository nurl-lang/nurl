// second_name_a_join_picked_given_away_by_a_closure_runs_clean: `: ~ H a o  :
// H z ? c a ( mk )` in a closure that gives z away: what the arm named is z's
// from where the closure is made. The closure held a value it had no right to
// and stopped the program: "a closure that gave away a value it captured was
// run again" (AGORA-1844).
// map: §2.2, §7.5 | A2 | runs-clean | - | what the arm named is the environment's
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ named b c → i { : ~ H o ( mkh 1 ) : ~ H a o : H z ? c a ( mkh 3 ) : ( @ i ) g \ → i { ^ ( eath z ) } ^ ( g ) }

@ given b c → i { : ~ H o ( mkh 1 ) : ~ H a o ? c { = a ( mkh 2 ) } {} : H z ? c a ( mkh 3 ) : ( @ i ) g \ → i { ^ ( eath z ) } ^ ( g ) }

@ unrun b c → i { : ~ H o ( mkh 1 ) : ~ H a o : H z ? c a ( mkh 3 ) : ( @ i ) g \ → i { ^ ( eath z ) } ? c { ^ 7 } {} ^ ( g ) }

@ each b c → v { ( nurl_println_int ( named c ) ) ( nurl_println_int ( given c ) ) ( nurl_println_int ( unrun c ) ) }

// (A panic ends the program without a word to a sanitizer: it is said here.)
@ main → i {
    : !v PanicInfo r ( recover \ → v { ( each T ) ( each F ) } )
    ?? r { T → {} F _ → { ( nurl_eprintln `probe check failed: a closure gave away what it does not own` ) } }
    ^ 0
}
