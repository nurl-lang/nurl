// A program's own declaration of nurl_closure_drop_nonnull, the runtime
// release every module's inline nurl_closure_drop calls past its NULL
// test, is the module's only one: the header registers it like any
// runtime function and does not declare it a second time (AGORA-1277).
// Closures read out of a container and only called, and closures that
// own what they capture, are released as they always were.
$ `stdlib/core/vec.nu`

& `c` @ nurl_closure_drop_nonnull s env → v

@ main → i {
    : ( Vec ( @ i i ) ) fs ( vec_new [( @ i i )] )
    : i k 3
    ( vec_push [( @ i i )] fs \ i x → i { ^ + x k } )
    ( vec_push [( @ i i )] fs \ i x → i { ^ * x k } )
    : ~ i t 0
    : ~ i j 0
    ~ < j 2 {
        : ( @ i i ) f ( vec_at [( @ i i )] fs j )
        = t + t ( f 10 )
        = j + j 1
    }
    ( nurl_println ( nurl_str_int t ) )
    ^ 0
}
