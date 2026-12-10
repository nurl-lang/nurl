// struct_literal_field_copied_from_a_borrowed_result_before_a_checked_read_under_recover_runs_clean: a struct literal copies a borrowed `!String String` holding Ok into its first field, and its second field's checked slice read panics past the end under `recover`; the copy is released.
// Guard for the review of github#2697 (AGORA-1189): the copy of a result copies each side its tag may hold, and each side's copy overwrote the condition the field was copied on, so an Ok copy was journaled on no run and leaked.
// 06a916975 (this change before the fix): accepted, LeakSanitizer reports the copied String.
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: a struct literal's copy of a borrowed result is released when a later field's index check panics
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: P { ! String String r i n }

@ make ! String String r [i xs i k → v {
    : P p @ P { r . xs k }
}

@ main → i {
    : !String String r @ !String String { T ( string_from `a string long enough to live on the heap` ) }
    : [i xs [i | 7]
    : !v PanicInfo e ( recover \ → v { ( make r xs 1 ) } )
    ?? e {
        T _ → { ( nurl_eprintln `probe check failed: the read past the end did not panic` ) }
        F _ → { ( nurl_println `recovered` ) }
    }
    ^ 0
}
