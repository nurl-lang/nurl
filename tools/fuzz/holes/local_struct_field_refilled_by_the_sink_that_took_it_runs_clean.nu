// local_struct_field_refilled_by_the_sink_that_took_it_runs_clean: AGORA-947 guard — `= . h buf ( inner . h buf )` on a local struct, the field read afterwards: accepted (main 79b43d4 walked the take after the store and refused the read as a use of a moved field)
// map: §2.1 | A2 | runs-clean | - | AGORA-947 guard: a local struct's field refilled, in one statement, by the sink that took it, then read
$ `stdlib/core/vec.nu`

: Holder { ( Vec u ) buf }

@ inner sink ( Vec u ) v → ( Vec u ) { ^ v }

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 66 )
    = . h buf ( inner . h buf )
    ( vec_push [u] . h buf # u 65 )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
