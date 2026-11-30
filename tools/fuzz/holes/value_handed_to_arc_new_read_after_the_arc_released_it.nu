// value_handed_to_arc_new_read_after_the_arc_released_it: `( arc_new [M] x )`, the Arc dropped, then `x` is read.
// Guard for AGORA-1096: `arc_new` keeps its argument in the Arc's block, memory the library manages by hand, and takes it over.
// main 6694baf: accepted, heap-use-after-free READ (the Arc's last drop dropped `x`'s value).
// map: §2.12 | A2 | rejected | - | AGORA-1096 guard: a value handed to arc_new is moved
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: M { String name }

@ main → i {
    : M x @ M { ( string_from `the value, a name long enough for the heap` ) }
    : ( Arc M ) a ( arc_new [M] x )
    ( arc_free [M] a )
    ( nurl_println ( string_data . x name ) )
    ^ 0
}
