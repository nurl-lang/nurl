// fdlimit_accept.nu — a server that runs out of descriptors goes
// on when there are some again.
//
// An accept loop reads a failed accept as "the listener was stopped", so
// accept(2)'s EMFILE used to end the server for good: enough idle
// connections from one machine, and the process was gone. Here the process
// opens files until no descriptor is left and makes one connection. The
// server cannot accept it, and serves it once the files are closed. A
// server that is full can still be stopped.
//
// Each of the three accept loops: fibers, one thread, a pool of threads.
// Linux-only (setrlimit's RLIMIT_NOFILE numbering; compiler/tests/
// test_skips.sh).
//
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_server.nu`

& `c` @ setrlimit i32 res s lim → i32

// Files until the process has no descriptor left.
@ fill ( Vec File ) held → v {
    : ~ b more T
    ~ more {
        ?? ( file_open `/dev/null` ) {
            T f → { ( vec_push [File] held f ) }
            F _ → { = more F }
        }
    }
}

// With no descriptor to spare, a connection that the server cannot accept.
@ connect_when_full ( Vec File ) held i port → ?TcpConn {
    ( fill held )
    ?? ( vec_pop [File] held ) { T _ → {} F → {} }
    ?? ( tcp_connect `127.0.0.1` port ) {
        T c → { ( sleep_ms 150 ) ^ @ ?TcpConn { T c } }
        F _ → { ^ @ ?TcpConn { F } }
    }
}

@ get TcpConn c → String {
    ( tcp_set_timeout c 5000 )
    : ( Vec u ) req ( bytes_from_str `GET / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n` )
    ?? ( tcp_write_all c req ) { T _ → {} F _ → { ^ ( string_from `could not write` ) } }
    : String got ( string_new )
    : ~ b more T
    ~ more {
        ?? ( tcp_read_chunk c 4096 ) {
            T b → {
                ? == ( vec_len [u] b ) 0 { = more F } {}
                ( string_push_window got ( slice_from_vec [u] b ) 0 ( vec_len [u] b ) )
            }
            F _ → { = more F }
        }
    }
    ? ( string_ends_with got `hello` ) { ^ ( string_from `hello` ) } {}
    ^ ( string_from `no answer` )
}

@ round s label i mode → v {
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → {
            : i port ( tcp_local_port l )
            : HttpServer srv ( server_new l \ HttpRequest r → HttpResponse { ^ ( response_text 200 `hello` ) } )
            : Atomic ended ( atomic_new 0 )
            : ( @ v ) run \ → v {
                : !v NetErr _r ? == mode 0 ( server_run_async srv ) ? == mode 1 ( server_run srv ) ( server_run_pool srv 3 )
                ( atomic_store ended 1 )
            }
            ?? ( thread_spawn run ) {
                T th → {
                    ( sleep_ms 100 )
                    : ( Vec File ) held ( vec_new [File] )
                    ?? ( connect_when_full held port ) {
                        T c → {
                            ( nurl_print label )
                            ( nurl_print ? == ( atomic_load ended ) 0 `: runs on, ` `: gave up, ` )
                            ( vec_clear [File] held )
                            : String a ( get c )
                            ( nurl_print ( string_data a ) )
                        }
                        F → ( nurl_print `no connection` )
                    }
                    ?? ( connect_when_full held port ) {
                        T c → {
                            ( server_stop srv )
                            ( nurl_print ? == ( thread_join th ) 0 `, stopped while full\n` `, join failed\n` )
                        }
                        F → ( nurl_print `, no second connection\n` )
                    }
                }
                F _ → ( nurl_print `no thread\n` )
            }
        }
        F _ → ( nurl_print `cannot listen\n` )
    }
}

unsafe @ main → i {
    // RLIMIT_NOFILE (7): soft and hard limit 64.
    : s lim ( nurl_alloc 16 )
    : *i lp # *i lim
    = . lp 0 64
    = . lp 1 64
    ? != 0 ( setrlimit 7 lim ) { ( nurl_print `setrlimit failed\n` ) ^ 1 } {}
    ( nurl_free lim )
    ( round `fibers` 0 )
    ( round `one thread` 1 )
    ( round `three threads` 2 )
    ^ 0
}
