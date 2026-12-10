// slice_made_by_a_call_read_past_the_end_under_recover_runs_clean: `. ( mk ) k` with `mk` making a fresh slice and k its length, under recover: the read's bounds check panics while the slice temporary is the caller's and not yet released.
// AGORA-1189 guard (CodeRabbit on github#2697): the check's failing branch releases an owned slice temporary before the panic (emit_slice_index_guard's `tmpfl`), as the read releases it after an index in range.
// d905424ab: accepted, LeakSanitizer: the buffer `mk` made.
// map: §7.6 | A2 | runs-clean | - | AGORA-1189 guard: a slice a call made, read past the end under recover, is released
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ mk → [i { ^ [i | 7 8 9] }

@ at i k → i { ^ . ( mk ) k }

@ main → i {
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( at 3 ) ) } )
    ( nurl_println_int ( at 2 ) )
    ^ 0
}
