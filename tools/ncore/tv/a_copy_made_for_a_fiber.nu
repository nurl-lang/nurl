// (AGORA-2051) A fiber starts with a copy of what its closure holds. The runtime makes it, inside
// `nurl_fiber_spawn`, where the `spawn` is: under the `recover`, with the `String` of `d` copied
// where the `Num`'s own copy panics.
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/panic.nu`

: Num { ( Arc i ) c i n }

@ Num_share Num x → Num {
    ? > . x n 0 { ( panic `no copy` ) } {}
    ^ @ Num { ( arc_clone [i] . x c ) . x n }
}

@ Num_drop sink Num x → v {}

: Duo { String a Num b }

@ main → i {
    : Duo d @ Duo { ( string_from `a` ) @ Num { ( arc_new [i] 1 ) 1 } }
    ?? ( recover \ → v { ( spawn \ → v { ( nurl_print ( string_data . d a ) ) } ) } ) { T u → {} F e → {} }
    ^ 0
}
