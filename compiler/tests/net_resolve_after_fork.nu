// net_resolve_after_fork.nu — a forked child looks names up with a resolver of
// its own (AGORA-1960).
//
// A connect with a deadline hands the lookup of a name to the runtime's resolver
// threads. A child of fork has none of them, and what its parent's threads waited
// on is worth nothing to it: it starts both again when it first asks.
//
// requires: live

$ `stdlib/core/posix.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/net.nu`

@ __port TcpListener l → i {
    : String address ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len address ) {
        : i ch ( string_get address k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

@ __connects i port → b {
    ^ ?? ( tcp_connect_timeout `localhost` port 5000 ) {
        T c → { ( tcp_close_conn c ) T }
        F _ → F
    }
}

unsafe @ main → i {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ 1 } }
    : i port ( __port l )
    ( nurl_println ? ( __connects port ) `the parent connects` `the parent does not connect` )
    : i32 pid ( fork )
    ? < # i pid 0 {
        // (Windows has none.)
        ( nurl_println `no fork` )
        ^ 0
    } {}
    ? == # i pid 0 { ( _exit # i32 ? ( __connects port ) 7 1 ) } {}
    : *i status ( zalloc [i] 1 )
    : i32 _p ( nurl_waitpid pid # *u status # i32 0 )
    : b answered == ( nurl_wait_exit_status . status 0 ) 7
    ( nurl_free # s status )
    ( nurl_println ? answered `the child connects` `the child does not connect` )
    ( nurl_println ? ( __connects port ) `the parent still does` `the parent no longer does` )
    ^ 0
}
