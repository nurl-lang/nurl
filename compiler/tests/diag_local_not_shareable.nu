// diag_local_not_shareable.nu — a FiberLocal's value goes to every fiber and
// thread its context starts, so one that must stay on its thread is refused.

$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/rc.nu`

@ main → i {
    : ( FiberLocal ( Rc i ) ) l ( fiber_local_new [( Rc i )] )
    ( fiber_local_with [( Rc i )] l ( rc_new [i] 1 ) \ → v {} )
    ^ 0
}
