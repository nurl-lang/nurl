// net_read_deadline.nu — tcp_set_read_deadline: one deadline over reads,
// however the peer spreads its bytes.
//
//   1. Plain TCP, on a fiber: the peer sends a byte every 50 ms and the
//      socket's timeout is 5 s, so no single read waits long. Under a
//      300 ms deadline the reads still end with NetTimeout on time.
//   2. TLS, on a fiber: a client that connects and sends nothing. Under
//      a 300 ms deadline (the socket's timeout again 5 s) the record
//      read ends with NetTimeout on time, not NetRead.
//   3. A cleared deadline (0): reads go on as before.
//   4. A socket timeout sooner than the deadline still bounds a wait (a
//      silent peer, a 100 ms timeout, a deadline 5 s away), and is the
//      socket's again once the deadline is cleared.
//   5. Nothing asked for, past the deadline: an empty read, no error.
//   6. A deadline set before an in-place upgrade (tcp_starttls) bounds
//      the TLS reads after it: a server that completes the handshake and
//      sends nothing, the socket's timeout 5 s, a 500 ms deadline.
//   7. A read that does not wait (tcp_try_read_into) on TLS past its
//      deadline still reads the record that is there.
//   8. A read deadline does not shorten a later write on TLS: after a
//      read under a 300 ms deadline, 32 MB to a peer that starts reading
//      only after 700 ms go out whole (the socket's timeout is 5 s).
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/ext/env.nu`

@ tmp_path s name → String {
    : String p ( env_temp_dir )
    ( string_push_char p 47 )
    ( string_push_str p name )
    ^ p
}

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

@ __say s label s v → v {
    ( nurl_print label )
    ( nurl_print v )
    ( nurl_print `\n` )
}

// Read until an error; its name, and whether it came between `lo` and
// `hi` ms after `t0`.
@ __read_until_err TcpConn c i t0 i lo i hi → v {
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i n 0
    ~ T {
        ?? ( tcp_read_into c buf 64 ) {
            T k → { = n + n k }
            F e → {
                : i ms ( elapsed_ms_since t0 )
                ( __say `err=` ( net_err_name e ) )
                ( __say `on_time=` ? & >= ms lo < ms hi `yes` `no` )
                ^ v
            }
        }
    }
}

@ main → i {
    : String tp0 ( tmp_path `nurl_net_read_deadline.crt` )
    : String tp1 ( tmp_path `nurl_net_read_deadline.key` )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : s cp ( string_data tp0 )
    : s kp ( string_data tp1 )
    ?? ( write_file cp ( string_data . cert cert_pem ) ) { T _ → {} F _ → { ^ 1 } }
    ?? ( write_file kp ( string_data . cert key_pem ) ) { T _ → {} F _ → { ^ 1 } }
    ( runtime_init 2 )
    : TcpListener plain ?? ( tcp_listen `127.0.0.1` 0 ) { T l → l F _ → { ^ 2 } }
    : i pport ( __port plain )
    : TcpListener tls ?? ( tcp_listen_tls `127.0.0.1` 0 cp kp ) { T l → l F _ → { ^ 3 } }
    : i tport ( __port tls )
    : TcpListener quiet ?? ( tcp_listen `127.0.0.1` 0 ) { T l → l F _ → { ^ 4 } }
    : i qport ( __port quiet )
    : TcpListener up ?? ( tcp_listen_tls `127.0.0.1` 0 cp kp ) { T l → l F _ → { ^ 5 } }
    : i uport ( __port up )
    : TcpListener tr ?? ( tcp_listen_tls `127.0.0.1` 0 cp kp ) { T l → l F _ → { ^ 6 } }
    : i trport ( __port tr )
    : TcpListener wr ?? ( tcp_listen_tls `127.0.0.1` 0 cp kp ) { T l → l F _ → { ^ 7 } }
    : i wrport ( __port wr )

    // the dripping peer: a byte every 50 ms for 2 s
    ( spawn \ → v {
        ?? ( tcp_connect `127.0.0.1` pport ) {
            T c → {
                : ~ i k 0
                ~ < k 40 {
                    ?? ( tcp_write_str c `x` ) { T _ → {} F _ → { ^ v } }
                    ( sleep_ms 50 )
                    = k + k 1
                }
            }
            F _ → {}
        }
    } )
    // the silent TLS client: connects, then waits 2 s
    ( spawn \ → v {
        ?? ( tcp_connect_tls `127.0.0.1` tport `localhost` 0 ) {
            T c → { ( sleep_ms 2000 ) }
            F _ → {}
        }
    } )
    // the silent TLS server of case 6: the handshake, then 2 s of nothing
    ( spawn \ → v {
        ?? ( tcp_accept up ) {
            T c → { ( sleep_ms 2000 ) }
            F _ → {}
        }
    } )
    // case 7's client: one record 100 ms after the handshake (so it is
    // not read along with the handshake's last flight), then 2 s of nothing
    ( spawn \ → v {
        ?? ( tcp_connect_tls `127.0.0.1` trport `localhost` 0 ) {
            T c → {
                ( sleep_ms 100 )
                ?? ( tcp_write_str c `hello` ) { T _ → {} F _ → {} }
                ( sleep_ms 2000 )
            }
            F _ → {}
        }
    } )
    // case 8's client: one byte 100 ms after the handshake (the server's
    // read waits for it under the deadline), then 700 ms before it reads
    // the 32 MB
    ( spawn \ → v {
        ?? ( tcp_connect_tls `127.0.0.1` wrport `localhost` 0 ) {
            T c → {
                ( sleep_ms 100 )
                ?? ( tcp_write_str c `x` ) { T _ → {} F _ → {} }
                ( sleep_ms 700 )
                : ( Vec u ) b ( vec_new [u] )
                : ~ i got 0
                ~ < got 33554432 {
                    ( vec_clear [u] b )
                    ?? ( tcp_read_into c b 65536 ) { T k → { = got + got k } F _ → { ^ v } }
                }
            }
            F _ → {}
        }
    } )
    // the silent plain peer
    ( spawn \ → v {
        ?? ( tcp_connect `127.0.0.1` qport ) {
            T c → { ( sleep_ms 2000 ) }
            F _ → {}
        }
    } )
    ( spawn \ → v {
        // 1. plain, a byte every 50 ms
        ?? ( tcp_accept plain ) {
            T c → {
                ( tcp_set_timeout c 5000 )
                : i t0 ( monotonic_ns )
                ( tcp_set_read_deadline c + ( monotonic_ms ) 300 )
                ( __read_until_err c t0 250 1500 )
                // 3. cleared: the next byte comes
                ( tcp_set_read_deadline c 0 )
                ( tcp_set_timeout c 5000 )
                : ( Vec u ) b ( vec_new [u] )
                ?? ( tcp_read_into c b 64 ) {
                    T _ → { ( __say `cleared_reads=` `yes` ) }
                    F e → { ( __say `cleared_reads=` ( net_err_name e ) ) }
                }
            }
            F _ → {}
        }
        // 2. TLS, nothing sent
        ?? ( tcp_accept tls ) {
            T c → {
                ( tcp_set_timeout c 5000 )
                : i t0 ( monotonic_ns )
                ( tcp_set_read_deadline c + ( monotonic_ms ) 300 )
                ( __read_until_err c t0 250 1500 )
            }
            F _ → {}
        }
        // 4. the sooner socket timeout, kept and given back
        ?? ( tcp_accept quiet ) {
            T c → {
                ( tcp_set_timeout c 100 )
                : i t0 ( monotonic_ns )
                ( tcp_set_read_deadline c + ( monotonic_ms ) 5000 )
                ( __read_until_err c t0 80 1000 )
                ( tcp_set_read_deadline c 0 )
                : i t1 ( monotonic_ns )
                ( __read_until_err c t1 80 1000 )
                // 5. max 0 past a deadline
                ( tcp_set_read_deadline c + ( monotonic_ms ) 1 )
                ( sleep_ms 20 )
                ?? ( tcp_read_chunk c 0 ) {
                    T v → { ( __say `empty_read=` ? == ( vec_len [u] v ) 0 `yes` `no` ) }
                    F e → { ( __say `empty_read=` ( net_err_name e ) ) }
                }
            }
            F _ → {}
        }
        // 6. set before tcp_starttls, kept by the TLS reads after it
        ?? ( tcp_connect `127.0.0.1` uport ) {
            T c → {
                ( tcp_set_timeout c 5000 )
                : i t0 ( monotonic_ns )
                ( tcp_set_read_deadline c + ( monotonic_ms ) 500 )
                ?? ( tcp_starttls c `localhost` F ) {
                    T _ → { ( __read_until_err c t0 400 1500 ) }
                    F e → { ( __say `starttls=` ( net_err_name e ) ) }
                }
            }
            F _ → {}
        }
        // 7. a try-read past the deadline reads what is there
        ?? ( tcp_accept tr ) {
            T c → {
                ( tcp_set_timeout c 5000 )
                ( tcp_set_read_deadline c + ( monotonic_ms ) 1 )
                ( sleep_ms 300 )
                : ( Vec u ) b ( vec_new [u] )
                : ~ i n 0
                : ~ i tries 0
                ~ & == n 0 < tries 50 {
                    ?? ( tcp_try_read_into c b 64 ) {
                        T k → { = n k }
                        F e → { ( __say `try_read=` ( net_err_name e ) ) = tries 50 }
                    }
                    = tries + tries 1
                    ? == n 0 { ( sleep_ms 10 ) } {}
                }
                ( __say `try_read_past_deadline=` ? > n 0 `yes` `no` )
            }
            F _ → {}
        }
        // 8. a write after a read under a deadline has the socket's timeout
        ?? ( tcp_accept wr ) {
            T c → {
                ( tcp_set_timeout c 5000 )
                ( tcp_set_read_deadline c + ( monotonic_ms ) 300 )
                : ( Vec u ) b ( vec_new [u] )
                // the byte: this read gives the socket what is left of the
                // deadline as its timeout, and the deadline stays set
                ?? ( tcp_read_into c b 64 ) { T _ → {} F e → { ( __say `read=` ( net_err_name e ) ) } }
                : ( Vec u ) big ( vec_new [u] )
                : b _z ( vec_resize_zeroed [u] big 33554432 )
                ?? ( tcp_write_all c big ) {
                    T _ → { ( __say `write_after_read_deadline=` `yes` ) }
                    F e → { ( __say `write_after_read_deadline=` ( net_err_name e ) ) }
                }
            }
            F _ → {}
        }
    } )
    ( runtime_run )
    ^ 0
}
