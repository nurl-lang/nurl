// taken_field_refilled_by_a_call_over_two_lines_that_cannot_panic_runs_clean: AGORA-947 guard (CodeRabbit on github#2439) — the refill's call runs over two lines, and an argument on its second line has a pending row of its own: the `unw` row still finds the statement's store behind it, and the report waits for the module's answer on `make`, which cannot panic: accepted
// map: §2.1 | A2 | runs-clean | - | AGORA-947 guard: a taken field refilled by a call written over two lines that cannot panic
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }

@ make i k ( Vec u ) like → ( Vec u ) {
    : ~ ( Vec u ) o ( vec_new [u] )
    ( vec_push [u] o # u ( vec_len [u] like ) )
    ^ o
}

@ cycle inout Holder h i k → v {
    : ( Vec u ) x ( vec_new [u] )
    : i n ( take . h buf )
    = . h buf ( make k
    x )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 66 )
    : !v PanicInfo r ( recover \ → v { ( cycle h 3 ) } )
    ( vec_push [u] . h buf # u 65 )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
