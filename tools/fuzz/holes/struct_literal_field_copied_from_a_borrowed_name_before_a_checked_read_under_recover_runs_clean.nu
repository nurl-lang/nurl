// struct_literal_field_copied_from_a_borrowed_name_before_a_checked_read_under_recover_runs_clean: a struct literal copies a borrowed String parameter into its first field, and its second field's checked slice read panics past the end under `recover`; the copy is released.
// Guard for the review of github#2697 (AGORA-1189): a field named by a binding was never journaled while the literal was being made, also where the literal had copied the binding's value, so the copy leaked when a later field panicked.
// 5f088e2b9 (this change before the fix): accepted, LeakSanitizer reports the copied String. (main 907f5b562 has no slice index check: it reads past the end and goes on.)
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: a struct literal's copy of a borrowed name is released when a later field's index check panics
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: P { String s i n }

@ make String s [i xs i k → v {
    : P p @ P { s . xs k }
    ( nurl_println ( string_data . p s ) )
}

@ main → i {
    : String s ( string_from `a string long enough to live on the heap` )
    : [i xs [i | 7]
    : !v PanicInfo r ( recover \ → v { ( make s xs 1 ) } )
    ?? r {
        T _ → { ( nurl_eprintln `probe check failed: the read past the end did not panic` ) }
        F e → { ( nurl_println `recovered` ) }
    }
    ( nurl_println ( string_data s ) )
    ^ 0
}
