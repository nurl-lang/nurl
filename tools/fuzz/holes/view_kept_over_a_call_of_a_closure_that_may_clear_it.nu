// A closure that clears a field of what it is handed, and leaves in another a view
// of a third: it can not be assumed, and its callers must not take its type's call
// for a read (AGORA-2264).
// map: §2.4 | A2 | rejected | - | what a closure left out of the model does to its argument is not lost

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: G { ( Vec String ) v ( Vec String ) w ( Vec s ) b }

@ go ( @ v G ) f → v {
    : G h @ G { ( vec_new [String] ) ( vec_new [String] ) ( vec_new [s] ) }
    ( vec_push [String] . h v ( string_from `a string long enough for the heap` ) )
    ( vec_push [String] . h w ( string_from `another string for the heap` ) )
    : s z ( string_data ( vec_at [String] . h v 0 ) )
    ( f h )
    ( nurl_print z )
}

@ main → i {
    ( go \ G x → v { ( vec_clear [String] . x v ) ( vec_push [s] . x b ( string_data ( vec_at [String] . x w 0 ) ) ) } )
    ^ 0
}
