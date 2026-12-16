// A closure that captures a library handle, a cell share (`PNCounter`, `cell …`), by name: the capture is the handle's share, as a number's or a String's is; the closure changes the counter through it, and main reads it (AGORA-1293).
$ `stdlib/dist/crdt.nu`

@ main → i {
    : PNCounter c ( pncounter_new )
    : ( @ v i ) bump \ i n → v { ( pncounter_inc c 0 n ) }
    ( bump 3 )
    ( bump 4 )
    ^ - ( pncounter_value c ) 7
}
