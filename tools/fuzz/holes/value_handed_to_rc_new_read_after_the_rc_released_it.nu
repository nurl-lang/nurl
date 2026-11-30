// value_handed_to_rc_new_read_after_the_rc_released_it: `( rc_new [M] x )`, then `rc_set` gives the Rc a new value (dropping `x`'s), then `x` is read.
// Guard for AGORA-1096: `rc_new` keeps its argument in memory the library manages by hand (the Rc's block); a parameter of an owning type kept so is taken over by the call, and the caller's binding is moved. Before, the walk read `( rc_new x )`'s result as a borrow of `x` and `x` as still its own.
// main 6694baf: accepted, heap-use-after-free READ of the String's buffer (`x` read after the Rc released it).
// map: §2.12 | A2 | rejected | - | AGORA-1096 guard: a value handed to rc_new is moved; reading it after the Rc released it is refused
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: M { String name }

@ main → i {
    : M x @ M { ( string_from `the value, a name long enough for the heap` ) }
    : ( Rc M ) r ( rc_new [M] x )
    ( rc_set [M] r @ M { ( string_from `another value, a name long enough for the heap` ) } )
    ( nurl_println ( string_data . x name ) )
    ^ 0
}
