// A handle the standard library keeps its state in (`Ring { ( Shared RingImpl ) ctl }`, stdlib/core/rcbox.nu) is A3.5's cell share: one state every copy changes in place (`.cell`), the payload plain data. Before, `Shared`'s pointer field read as a raw string the library holds, and every function naming such a handle was left out (AGORA-1187).
$ `stdlib/core/vec.nu`
$ `stdlib/dist/ring.nu`

@ key i n → ( Vec u ) {
    : ( Vec u ) k ( vec_new [u] )
    ( vec_push [u] k # u n )
    ^ k
}

@ grow Ring r i n → v {
    : ( Vec u ) k ( key n )
    ( ring_add_member r k 4 )
}

@ main → i {
    : Ring r ( ring_new )
    ( grow r 1 )
    ( grow r 2 )
    ( nurl_print `ring grown\n` )
    ^ 0
}
