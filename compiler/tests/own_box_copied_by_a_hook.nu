// own_box_copied_by_a_hook.nu — a program's own `Box` with copy and drop
// hooks: a FiberLocal lends it while its copy hook runs, as any type's.

$ `stdlib/std/fiber_local.nu`

: Box [A] { A x }

@ Box_clone [A] ( Box A ) b → ( Box A ) {
    ( nurl_println ?? ( fiber_local_get [( Box i )] g_box ) { T _ → `found while it is copied` F → `out of its place` } )
    ^ @ ( Box A ) { . b x }
}

@ Box_drop [A] sink ( Box A ) b → v { ( nurl_println `dropped` ) }

@ make_box → ( FiberLocal ( Box i ) ) { ^ ( fiber_local_new [( Box i )] ) }

: ( FiberLocal ( Box i ) ) g_box ( make_box )

@ main → i {
    : ?( Box i ) _was ( fiber_local_set [( Box i )] g_box @ ?( Box i ) { T @ ( Box i ) { 7 } } )
    ?? ( fiber_local_get [( Box i )] g_box ) { T b → { ( nurl_println_int . b x ) } F → { ( nurl_println `lost` ) } }
    : ?( Box i ) _gone ( fiber_local_set [( Box i )] g_box @ ?( Box i ) { F } )
    ^ 0
}
