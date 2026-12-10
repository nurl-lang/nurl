// slice_store_past_the_end_of_a_fresh_string_or_a_closure_under_recover_runs_clean: under recover, `= . ss k ( string_from … )` and `= . cl k \ → i { … }` (the closure captures a String) with k the slice's length, a literal index and a computed one.
// AGORA-1189 guard (CodeRabbit on github#2697): the bounds check runs before the value is made, so the panic leaves no fresh String or environment copy nothing owns.
// 0d87a2533: accepted, LeakSanitizer: the String made before the check, and the closure's environment copy.
// map: §7.2 | A2 | runs-clean | - | AGORA-1189 guard: a slice store past the end under recover makes no value before its bounds check
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ str_lit [String ss → v { = . ss 2 ( string_from `a fresh string long enough for the heap, made for the store` ) }

@ str_at [String ss i k → v { = . ss k ( string_from `a fresh string long enough for the heap, made for the store` ) }

@ clo_lit [( @ i ) cl String s → v { = . cl 1 \ → i { ^ ( string_len s ) } }

@ clo_at [( @ i ) cl String s i k → v { = . cl k \ → i { ^ ( string_len s ) } }

@ main → i {
    : [String ss [String | ( string_from `the first element, long enough for a heap buffer` ) ( string_from `the second element, long enough for a heap buffer` )]
    : String s ( string_from `a captured string, long enough for a heap buffer` )
    : [( @ i ) cl [( @ i ) | \ → i { ^ 1 }]
    : !v PanicInfo a ( recover \ → v { ( str_lit ss ) } )
    : !v PanicInfo b ( recover \ → v { ( str_at ss 2 ) } )
    : !v PanicInfo c ( recover \ → v { ( clo_lit cl s ) } )
    : !v PanicInfo d ( recover \ → v { ( clo_at cl s 1 ) } )
    : i one 1
    ( nurl_println ( string_data . ss one ) )
    ^ 0
}
