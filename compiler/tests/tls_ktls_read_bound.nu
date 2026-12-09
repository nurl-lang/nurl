// tls_ktls_read_bound.nu — a kTLS read waits at most the socket's timeout
// as a whole, however many control records arrive meanwhile.
//
// The server hands its connection to the kernel, sets a 300 ms timeout
// and reads once on an OS thread. The client sends no data, only a
// KeyUpdate every 100 ms for 1.5 s: each one is a handshake record the
// read takes in (std/tls.nu _tls_post_hs) before it receives again. When
// each receive had the whole timeout again, the read outlasted every
// KeyUpdate and ended only when the client closed. A blocking receive
// also waited past its time inside the kernel, which takes in an empty
// record itself and waits again with the whole timeout.
//
// What is reported: the kernel took the server's read side (mask bit 2),
// KeyUpdates reached the read while it waited, and the read timed out
// within its bound, long before the client stopped sending.
// requires: live fibers ktls

// Port 18984, unique across the corpus.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`

: ~ i srv_mask -1
: ~ i srv_err 0
: ~ i srv_ms -1

@ label s k s v → v {
    ( nurl_print k ) ( nurl_print `=` ) ( nurl_print v ) ( nurl_print `\n` )
}

// 1: timed out, 2: closed, 3: another failure, 4: data.
@ serve TcpListener listener → v {
    ?? ( tcp_accept listener ) {
        T c → {
            = srv_mask ( tcp_tls_ktls c )
            ( tcp_set_timeout c 300 )
            : i t0 ( monotonic_ms )
            : ( Vec u ) got ( vec_new [u] )
            ?? ( tcp_read_into c got 64 ) {
                T _ → { = srv_err 4 }
                F e → { = srv_err ?? e { NetTimeout → 1 NetClosed → 2 _ → 3 } }
            }
            = srv_ms - ( monotonic_ms ) t0
            ( tcp_close_conn c )
        }
        F _ → {}
    }
}

@ main → i {
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : s cp `/tmp/nurl_tls_ktls_bound.crt`
    : s kp `/tmp/nurl_tls_ktls_bound.key`
    ?? ( write_file cp ( string_data . cert cert_pem ) ) { T _ → {} F _ → { ( label `cert_write` `FAIL` ) } }
    ?? ( write_file kp ( string_data . cert key_pem ) ) { T _ → {} F _ → { ( label `key_write` `FAIL` ) } }
    ( x509_selfsigned_free cert )
    ?? ( tcp_listen_tls `127.0.0.1` 18984 cp kp ) {
        T listener → {
            : ( @ v ) server \ → v { ( serve listener ) }
            ?? ( thread_spawn server ) {
                T t → {
                    ( sleep_ms 100 )
                    ?? ( tls_connect_insecure `127.0.0.1` 18984 `localhost` ) {
                        T c → {
                            // (until the server's read gives up and it
                            // closes: those sent before are what it read)
                            : ~ i k 0
                            : ~ i sent 0
                            ~ < k 15 {
                                ( sleep_ms 100 )
                                ?? ( tls_key_update c F ) { T _ → { = sent + sent 1 } F _ → { break } }
                                = k + k 1
                            }
                            ( tls_close c )
                            ( thread_join t )
                            ( label `server_reads_in_kernel` ? == & srv_mask 2 2 `ok` ( nurl_str_cat `FAIL ` ( nurl_str_int srv_mask ) ) )
                            ( label `key_updates_during_the_read` ? >= sent 2 `ok` ( nurl_str_cat `FAIL ` ( nurl_str_int sent ) ) )
                            ( label `read_timed_out` ? == srv_err 1 `ok` ( nurl_str_cat `FAIL ` ( nurl_str_int srv_err ) ) )
                            ( label `within_the_bound` ? & >= srv_ms 250 < srv_ms 1000 `ok` ( nurl_str_cat `FAIL ` ( nurl_str_int srv_ms ) ) )
                        }
                        F _ → { ( label `connect` `FAIL` ) ( thread_join t ) }
                    }
                }
                F _ → { ( label `spawn` `FAIL` ) }
            }
            ( tcp_close_listener listener )
        }
        F _ → { ( label `listen` `FAIL` ) }
    }
    ^ 0
}
