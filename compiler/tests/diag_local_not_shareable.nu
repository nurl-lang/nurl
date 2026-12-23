// diag_local_not_shareable.nu — a Local's value goes to every fiber and
// thread its context starts, so one that must stay on its thread is refused.

$ `stdlib/std/local.nu`
$ `stdlib/std/rc.nu`

@ main → i {
    : ( Local ( Rc i ) ) l ( local_new [( Rc i )] )
    ( local_with [( Rc i )] l ( rc_new [i] 1 ) \ → v {} )
    ^ 0
}
