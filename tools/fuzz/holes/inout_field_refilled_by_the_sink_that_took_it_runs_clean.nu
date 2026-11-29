// inout_field_refilled_by_the_sink_that_took_it_runs_clean: AGORA-947 guard — `= . h buf ( inner . h buf )` in an `inout` callee: the sink takes the field and the store gives it a value again in the same statement, and `inner` cannot panic: accepted (main 79b43d4 refused it at the function's end, the store's row walked before the take's)
// map: §2.1 | A2 | runs-clean | - | AGORA-947 guard: an inout parameter's field refilled, in one statement, by the sink that took it
$ `stdlib/core/vec.nu`

: Holder { ( Vec u ) buf }

@ inner sink ( Vec u ) v → ( Vec u ) { ^ v }

@ cycle inout Holder h → v {
    = . h buf ( inner . h buf )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 66 )
    ( cycle h )
    ( vec_push [u] . h buf # u 65 )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
