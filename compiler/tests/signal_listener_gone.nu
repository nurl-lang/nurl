// signal_listener_gone.nu — a signal comes when the listener it was to stop
// has gone, or while another thread registers one: the handler finds a stopped
// listener, not freed memory.

$ `stdlib/std/net.nu`
$ `stdlib/std/signal.nu`
$ `stdlib/std/thread.nu`

@ register → v {
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → { ( signal_install_shutdown l ) }
        F _ → { ( nurl_println `no listener` ) }
    }
}

@ main → i {
    ?? ( thread_spawn \ → v { ( register ) } ) {
        T t → { ( register ) : i _joined ( thread_join t ) }
        F _ → { ( nurl_println `no thread` ) }
    }
    ( signal_trigger_shutdown )
    ( nurl_println `ok` )
    ^ 0
}
