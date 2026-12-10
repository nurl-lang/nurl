// slice_made_by_a_call_stored_into_in_range_and_past_the_end_under_recover_runs_clean: `= . ( mks ) k v` with `mks` making a fresh slice of Strings: in range, and at its length under recover, where the store's bounds check panics.
// AGORA-1189 guard (CodeRabbit on github#2697): the store reads whether the slice temporary is the caller's (__mb_slice_tmp_flag) before the index, releases it after writing, and the index check releases it before the panic.
// 7aca99cd9: accepted, LeakSanitizer: the slice `mks` made, on every run, in range too.
// map: §7.6 | A2 | runs-clean | - | AGORA-1189 guard: a slice a call made, stored into in range and past the end under recover, is released
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ mks → [String {
    ^ [String | ( string_from `one fresh string long enough for a heap buffer` ) ( string_from `two` )]
}

@ put i k → i {
    = . ( mks ) k ( string_from `a stored string long enough for a heap buffer too` )
    ^ k
}

@ main → i {
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( put 2 ) ) } )
    ( nurl_println_int ( put 1 ) )
    ( nurl_println_int ( put 0 ) )
    ^ 0
}
