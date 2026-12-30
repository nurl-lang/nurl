// diag_sync_rpc_handler_capture.nu
// Every thread that dispatches a call runs a Registry's handlers: one that
// captured a PNCounter, whose copies are one state with no lock, is refused as
// it is registered.

$ `stdlib/dist/crdt.nu`
$ `stdlib/ext/cluster.nu`

@ main → i {
    : PNCounter hits ( pncounter_new )
    : Registry g ( registry_new )
    ( registry_register g `hits` \ Json a → !Json ClusterErr { ( pncounter_inc hits 1 1 ) ^ @ !Json ClusterErr { T ( json_null ) } } )
    ^ 0
}
