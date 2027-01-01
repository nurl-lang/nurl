// closure_gives_a_binding_another_before_it_runs_it_runs_clean: a closure gives a binding that it captured by pointer another closure, and then runs what the binding holds: the first, which would replace what is viewed, never runs
// What a body finds in a binding runs only where the body reads it before it gives it another.
// map: §2.11 | A2 | runs-clean | - | AGORA-2254: a closure gives a binding that it captured by pointer another closure, and then runs what the binding holds
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ~ ( @ i ) slot \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 }
    : ( @ i ) run \ → i { = slot \ → i { ^ 3 } ^ ( slot ) }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : i y ( run )
    ( nurl_println_int + y ( first w ) )
    ^ 0
}
