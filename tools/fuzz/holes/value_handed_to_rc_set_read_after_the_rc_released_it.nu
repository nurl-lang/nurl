// value_handed_to_rc_set_read_after_the_rc_released_it: `( rc_set [M] r x )`, then another `rc_set` (dropping `x`'s value), then `x` is read.
// Guard for AGORA-1096: `rc_set` takes its value over as `rc_new` does.
// main 6694baf: accepted, heap-use-after-free READ of the String's buffer (`x` read after the Rc released it).
// map: §2.12 | A2 | rejected | - | AGORA-1096 guard: a value handed to rc_set is moved
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: M { String name }

@ main → i {
    : ( Rc M ) r ( rc_new [M] @ M { ( string_from `the first value, a name long enough for the heap` ) } )
    : M x @ M { ( string_from `the second value, a name long enough for the heap` ) }
    ( rc_set [M] r x )
    ( rc_set [M] r @ M { ( string_from `the third value, a name long enough for the heap` ) } )
    ( nurl_println ( string_data . x name ) )
    ^ 0
}
