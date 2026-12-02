// (AGORA-1109) `rw_get` clones the value under its read guard: the guard
// is owned across `__nurl_clone_Vec__u8`, which only allocates and copies
// (`nurl_vec_clone` with no element cloner; an allocation that fails aborts
// the process, nothing unwinds). No panic point: the guard needs no
// journal entry there.

$ `stdlib/std/panic.nu`
$ `stdlib/std/rwlock.nu`

@ read_it ( RwLocked ( Vec u ) ) l → i {
    : ( Vec u ) v ( rw_get [( Vec u )] l )
    ^ ( vec_len [u] v )
}

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v 7 )
    : ( RwLocked ( Vec u ) ) l ( rw_new [( Vec u )] v )
    : !v PanicInfo r ( recover \ → v { : i n ( read_it l ) } )
    ^ 0
}
