// struct_literal_slice_literal_field_before_a_checked_read_under_recover_runs_clean: `@ P { [i | 9] . xs k }` with k past the end of xs, under recover: the first field is a slice the literal made, and the second field's checked read panics.
// AGORA-1189 guard (CodeRabbit on github#2697): a slice the literal made waits in its journal (__fj_pend) as a call's value does, journaled by its buffer (__agg_field_journal, `p|buffer`), and forgotten once the literal is complete.
// 5fdd95456: accepted, LeakSanitizer: the slice literal's buffer.
// map: §7.2 | A2 | runs-clean | - | AGORA-1189 guard: a struct literal's slice-literal field is released when a later field's slice read panics under recover
$ `stdlib/std/panic.nu`

: P { [i a i n }

@ lit [i xs i k → i {
    : P p @ P { [i | 9] . xs k }
    ^ . p n
}

@ main → i {
    : [i xs [i | 7]
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( lit xs 1 ) ) } )
    ( nurl_println_int ( lit xs 0 ) )
    ^ 0
}
