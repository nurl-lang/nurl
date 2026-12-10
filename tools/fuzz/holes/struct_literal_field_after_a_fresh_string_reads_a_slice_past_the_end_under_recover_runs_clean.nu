// struct_literal_field_after_a_fresh_string_reads_a_slice_past_the_end_under_recover_runs_clean: `@ P { ( string_from … ) . xs k }` with k the slice's length, under recover: the second field's checked read panics while the first field's String is made and not yet stored.
// AGORA-1189 guard (CodeRabbit on github#2697): a slice's element at an index binding may panic, so the literal journals the fields made before it (__agg_field_quiet), and the unwind releases the String.
// 8f0cc8ca5: accepted, LeakSanitizer: the String of the literal's first field.
// map: §7.2 | A2 | runs-clean | - | AGORA-1189 guard: a struct literal's field reading a slice past the end under recover releases the fields made before it
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: P { String s i n }

@ mk [i xs i k → i {
    : P p @ P { ( string_from `a fresh string long enough for a heap buffer, made first` ) . xs k }
    ^ . p n
}

@ main → i {
    : [i xs [i | 4 5 6]
    : i k 3
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( mk xs k ) ) } )
    : i one 1
    ( nurl_println_int . xs one )
    ^ 0
}
