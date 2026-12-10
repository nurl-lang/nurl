// struct_literal_field_read_out_of_a_call_s_slice_before_a_checked_read_under_recover_runs_clean: `@ P { . ( mks ) good . xs bad }` with bad the length of xs, under recover: the first field is a String copied out of a slice a call made, and the second field's checked read panics.
// AGORA-1189 guard (CodeRabbit on github#2697): a field read the literal holds a copy of is its own, so it waits in the literal's journal (__fj_pend) for a later field that may panic, as a call's value does.
// 7aca99cd9: accepted, LeakSanitizer: the String copied out of the slice.
// map: §7.2 | A2 | runs-clean | - | AGORA-1189 guard: a struct literal's field copied out of a call's slice is released when a later field's slice read panics under recover
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: P { String s i n }

@ mks → [String {
    ^ [String | ( string_from `one fresh string long enough for a heap buffer` ) ( string_from `two` )]
}

@ mk [i xs i good i bad → i {
    : P p @ P { . ( mks ) good . xs bad }
    ^ . p n
}

@ main → i {
    : [i xs [i | 4 5 6]
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( mk xs 0 3 ) ) } )
    ( nurl_println_int ( mk xs 0 1 ) )
    ^ 0
}
