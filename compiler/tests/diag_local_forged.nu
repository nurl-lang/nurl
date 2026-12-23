// diag_local_forged.nu — a FiberLocal is made by fiber_local_new alone: a
// literal could give one name's values another type.

$ `stdlib/core/string.nu`
$ `stdlib/std/fiber_local.nu`

@ main → i {
    : ( FiberLocal i ) n ( fiber_local_new [i] )
    : ( FiberLocal String ) t @ ( FiberLocal String ) { . n key }
    ^ 0
}
