// tcp_finish.nu — the end of one direction of a TCP connection: the peer
// reads the end of the stream, and its answer still arrives.
//
// One thread holds both ends of a loopback connection, so nothing here may
// block: what is read has been sent before.
// requires: live

$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`

@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: yes` `: NO` ) }

// what can be read now, as text; "end" at the end of the stream
@ hear TcpConn c → String {
    : ( Vec u ) got ?? ( tcp_read_chunk c 100 ) {
        T x → x
        F e → { ^ ?? e { NetClosed → ( string_from `end` ) _ → ( string_from `failed` ) } }
    }
    ^ ? == ( vec_len [u] got ) 0 ( string_from `end` ) ( bytes_to_str got )
}

@ is String got s want → b { ^ ( string_eq got ( string_from want ) ) }

@ main → i {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_println `no listener` ) ^ 1 } }
    : TcpConn a ?? ( tcp_connect `127.0.0.1` ( tcp_local_port l ) ) { T x → x F _ → { ( nurl_println `no connection` ) ^ 1 } }
    : TcpConn z ?? ( tcp_accept l ) { T x → x F _ → { ( nurl_println `nobody came` ) ^ 1 } }
    ?? ( tcp_write_str a `question` ) { T _ → {} F _ → {} }
    ( say `the end is said` ( tcp_finish a ) )
    ( say `the peer reads what came before` ( is ( hear z ) `question` ) )
    ( say `then the end` ( is ( hear z ) `end` ) )
    ?? ( tcp_write_str z `answer` ) { T _ → {} F _ → {} }
    ( say `its answer arrives` ( is ( hear a ) `answer` ) )
    ( say `nothing more can be sent` ?? ( tcp_write_str a `late` ) { T _ → F F _ → T } )
    ( tcp_close_conn z )
    ( say `the peer's end arrives` ( is ( hear a ) `end` ) )
    ( tcp_close_conn a )
    ( say `a closed connection cannot say it` ! ( tcp_finish a ) )
    ^ 0
}
