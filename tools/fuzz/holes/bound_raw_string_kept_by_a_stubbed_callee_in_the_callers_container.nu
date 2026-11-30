// bound_raw_string_kept_by_a_stubbed_callee_in_the_callers_container: the same, with the keeping function outside the translation (a store into a number global), so a conditional certificate stubs it.
// AGORA-1091: the stub's signature says the container holds the parameter (its summary's vholds), so the checker refuses the caller, as nurlc does. A function that keeps a raw-text parameter (summary `keeps`, not a `sink`) gets no stub at all.
// map: §2.13 | A2 | rejected | - | a bound raw string kept by a stubbed callee in the caller's caller's container, read after the binding's scope
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_n 0

@ keep inout ( Vec s ) h s x → v {
    = g_n + g_n 1
    ( vec_push [s] h x )
}

@ mid inout ( Vec s ) h → v {
    : s x ( nurl_str_cat `a heap string` ` long enough to be on the heap` )
    ( keep h x )
}

@ main → i {
    : ~ ( Vec s ) h ( vec_new [s] )
    ( mid h )
    ( nurl_println ( vec_at [s] h 0 ) )
    ^ 0
}
