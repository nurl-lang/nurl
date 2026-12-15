// A PNCounter (stdlib/dist/crdt.nu: `{ ( Shared PNCounterImpl ) ctl }`, a payload of Vecs of numbers) is A3.5's cell share in both translators: the `.nu` translator's term and C.Elab's are the same, and the kernel builds it (Cert.elab).
$ `stdlib/core/vec.nu`
$ `stdlib/dist/crdt.nu`

@ bump PNCounter c i r → v {
    ( pncounter_inc c r 2 )
}

@ main → i {
    : PNCounter c ( pncounter_new )
    ( bump c 1 )
    ( bump c 2 )
    ( pncounter_dec c 1 1 )
    ^ ( pncounter_value c )
}
