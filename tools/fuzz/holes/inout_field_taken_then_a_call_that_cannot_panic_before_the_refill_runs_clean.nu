// inout_field_taken_then_a_call_that_cannot_panic_before_the_refill_runs_clean: AGORA-948 guard — a field a sink took from an `inout` parameter, a call of a function that cannot panic, then the refill: accepted (before, every later call of a function of the program counted as one that may unwind, decided at once)
// map: §2.1 | A2 | runs-clean | - | AGORA-948 guard: an inout parameter's taken field across a call the module's panic graph says cannot panic
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }

@ next i k → i { ^ + k 1 }

@ cycle inout Holder h i k → v {
    : i got ( take . h buf )
    : i n ( next k )
    = . h buf ( vec_new [u] )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 66 )
    : !v PanicInfo r ( recover \ → v { ( cycle h 3 ) } )
    ( vec_push [u] . h buf # u 65 )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
