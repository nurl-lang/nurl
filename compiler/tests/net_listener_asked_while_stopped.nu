// net_listener_asked_while_stopped.nu — one thread asks a listener for its
// port and its mode, or waits for a connection to come, while another closes
// it: what it asks is answered of the socket or of none, never of a descriptor
// somebody else was given since, and the wait ends with the listener.

$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

@ ask TcpListener l i port → i {
    : ~ i wrong 0
    : ~ i k 0
    ~ < k 50 {
        : i now ( tcp_local_port l )
        ? & != now port != now 0 { = wrong + wrong 1 } {}
        ( tcp_set_nonblock_listener l & k 1 )
        = k + k 1
    }
    ^ wrong
}

@ round → v {
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → {
            : i port ( tcp_local_port l )
            ?? ( thread_spawn \ → v { ? != 0 ( ask l port ) { ( nurl_println `another port` ) } {} } ) {
                T t → { ( tcp_close_listener l ) : i _joined ( thread_join t ) }
                F _ → { ( nurl_println `no thread` ) }
            }
        }
        F _ → { ( nurl_println `no listener` ) }
    }
}

@ waits → v {
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → {
            ?? ( thread_spawn \ → v { ( nurl_println ( nurl_str_int ( tcp_listener_pending l -1 ) ) ) } ) {
                T t → { ( sleep_ms 30 ) ( tcp_close_listener l ) : i _joined ( thread_join t ) }
                F _ → { ( nurl_println `no thread` ) }
            }
        }
        F _ → { ( nurl_println `no listener` ) }
    }
}

@ main → i {
    : ~ i k 0
    ~ < k 50 { ( round ) = k + k 1 }
    ( waits )
    ^ 0
}
