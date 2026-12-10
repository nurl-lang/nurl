// slice_made_by_a_call_stored_into_with_a_value_that_panics_under_recover_runs_clean: `= . ( mk9 ) 0 . xs k` and `= . ( mk9 ) j . xs k` with k past the end of xs, under recover: the store's own index is in range, and its value's checked read panics while the slice mk9 made is not yet released.
// AGORA-1189 guard (CodeRabbit on github#2697): that slice is journaled by its buffer while the store's index and value are evaluated (__st_tmp_journal), on the runs it is the caller's; releasing it ends the registration.
// 5fdd95456: accepted, LeakSanitizer: the slice mk9 made.
// map: §7.6 | A2 | runs-clean | - | AGORA-1189 guard: a call's slice stored into is released when the store's value panics under recover
$ `stdlib/std/panic.nu`

@ mk9 → [i {
    ^ [i | 9]
}

@ at0 [i xs i k → i {
    = . ( mk9 ) 0 . xs k
    ^ 1
}

@ atj [i xs i k i j → i {
    = . ( mk9 ) j . xs k
    ^ 1
}

@ main → i {
    : [i xs [i | 7]
    : !v PanicInfo r1 ( recover \ → v { ( nurl_println_int ( at0 xs 1 ) ) } )
    : !v PanicInfo r2 ( recover \ → v { ( nurl_println_int ( atj xs 1 0 ) ) } )
    ( nurl_println_int ( at0 xs 0 ) )
    ( nurl_println_int ( atj xs 0 0 ) )
    ^ 0
}
