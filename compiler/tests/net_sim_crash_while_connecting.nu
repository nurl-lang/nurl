// net_sim_crash_while_connecting.nu — a simulated node crashes while a
// connect of its own waits: the wait lets the network go, the crash takes the
// node's sockets, and the connect reports a closed connection, whose socket
// it does not look at again.

$ `stdlib/std/net.nu`
$ `stdlib/std/net_sim.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

@ dial NetSim n → s {
    ^ ?? ( netsim_connect n 0 `10.0.0.2` 80 10000 ) { T _ → `connected` F e → ( net_err_name e ) }
}

@ main → i {
    : ~ i k 0
    ~ < k 5 {
        : NetSim n ( netsim_new 2 7 0 1 0 )
        ( netsim_partition n 0 1 )
        ?? ( thread_spawn \ → v { ( nurl_println ( dial n ) ) } ) {
            T t → {
                // (Its first frame, lost to the partition, says that it waits.)
                ~ == ( netsim_dropped n ) 0 { ( sleep_ms 1 ) }
                ( netsim_crash n 0 )
                : i _joined ( thread_join t )
            }
            F _ → { ( nurl_println `no thread` ) }
        }
        = k + k 1
    }
    ^ 0
}
