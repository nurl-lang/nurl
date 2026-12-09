// tests/support/tls_probe.nu — one TLS request to a running nproxy, reporting
// what the handshake agreed on. Used by tests/nproxy_test.sh.
//
//   tls_probe PORT PATH   → `group=G sig=S` then the response's status line
//
// G is the key-exchange group (4588 = X25519MLKEM768), S the signature
// scheme of the certificate the server showed (2309 = ML-DSA-65,
// 1027 = ECDSA P-256). The certificate is self-signed, so it is not
// verified: the point is which algorithms the listener chose.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/net.nu`

@ main → i {
    : ArgParser p ( args_new `tls_probe` `one TLS request; what the handshake agreed on` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 2 { ( nurl_eprintln `usage: tls_probe PORT PATH` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    : TcpConn c ?? ( tcp_connect_tls_alpn `127.0.0.1` port `localhost` 0 `http/1.1` ) {
        T x → x
        F e → { ( nurl_eprint `tls_probe: connect: ` ) ( nurl_eprintln ( net_err_name e ) ) ^ 1 }
    }
    ( nurl_print `group=` )
    ( nurl_print_int ( tcp_tls_group c ) )
    ( nurl_print ` sig=` )
    ( nurl_print_int ( tcp_tls_sig_scheme c ) )
    ( nurl_println `` )
    : String req ( string_from `GET ` )
    ( string_append req ( vec_at [String] av 1 ) )
    ( string_push_str req ` HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n` )
    ?? ( tcp_write_str c ( string_data req ) ) { T _ → {} F _ → { ( nurl_eprintln `tls_probe: write failed` ) ^ 1 } }
    // read until the status line has come whole (CR LF), no further
    : ( Vec u ) got ( vec_new [u] )
    : ~ i k 0
    : ~ b whole F
    ~ ! whole {
        ?? ( tcp_read_chunk_async c 16384 ) {
            T ch → { ( bytes_extend_bytes got ch ) }
            F _ → { break }
        }
        : i n ( vec_len [u] got )
        ~ & < k n != ( vec_at [u] got k ) 13 { = k + k 1 }
        ? & < + k 1 n == ( vec_at [u] got + k 1 ) 10 { = whole T } {}
        ? & < + k 1 n ! whole { break } {}
    }
    ? | ! whole < k 12 {
        ( nurl_eprintln `tls_probe: no complete status line` )
        ^ 1
    } {}
    : String line ( string_new )
    ( string_push_window line ( slice_from_vec [u] got ) 0 k )
    ( nurl_println ( string_data line ) )
    ^ 0
}
