// bound_raw_string_kept_in_the_callers_container_past_its_scope: a function pushes its raw-text parameter into an inout Vec; its caller hands it a raw string it binds and releases when it returns, and the Vec is read after.
// The code keeps a view: the caller's binding releases the text at its scope's end (nurlc: "'h' is storage the caller holds … this stores into it a view of 'x'"). AGORA-1091: the certificate refuses it too (the callee's summary says the container holds the parameter, and the caller's binding dies under it).
// map: §2.13 | A2 | rejected | - | a bound raw string kept by a callee in the caller's caller's container, read after the binding's scope
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ keep inout ( Vec s ) h s x → v { ( vec_push [s] h x ) }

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
