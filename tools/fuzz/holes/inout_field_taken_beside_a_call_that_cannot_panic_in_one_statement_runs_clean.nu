// inout_field_taken_beside_a_call_that_cannot_panic_in_one_statement_runs_clean: AGORA-948 guard — `( add ( take . h buf ) ( next k ) )`: `next` runs after `take` took the field, in the same statement, and cannot panic: accepted (before, an earlier call's take in the statement was reported at once at every later call)
// map: §2.1 | A2 | runs-clean | - | AGORA-948 guard: a field taken by one call of a statement while a later call of it cannot panic
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }

@ next i k → i { ^ + k 1 }

@ add i a i b → i { ^ + a b }

@ cycle inout Holder h i k → v {
    : i s ( add ( take . h buf ) ( next k ) )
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
