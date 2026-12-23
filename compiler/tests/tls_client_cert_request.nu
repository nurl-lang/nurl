// tls_client_cert_request.nu — a server that asks the TLS client for a
// certificate gets an empty Certificate message, not silence: RFC 8446
// §4.4.2 (TLS 1.3) and RFC 5246 §7.4.6 (TLS 1.2). PostgreSQL asks whenever
// ssl_ca_file is set, PgBouncer whenever client TLS is on, and each ends
// the handshake with unexpected_message when the answer is missing.
//
// Both servers here are scripts, not TLS stacks:
//
//   1.3  the client's handshake machine is fed a flight made by hand. The
//        server's Finished is computed from the machine's own handshake
//        secret, so the flight is a valid one; the client's last flight is
//        then checked byte for byte: the request's context echoed, no
//        certificate, and a Finished whose MAC covers the Certificate.
//   1.2  a socket server says ServerHello … CertificateRequest …
//        ServerHelloDone in the clear and reads what comes back: the empty
//        Certificate, then the ClientKeyExchange. It ends there, so the
//        connect itself fails.
//
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/tls.nu`

@ say s label b v → v {
    ( nurl_print label )
    ( nurl_print ? v `=T\n` `=F\n` )
}

// A handshake message: its type, a 24-bit length, the body.
@ hs_msg i t ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) m ( vec_new [u] )
    ( vec_push [u] m # u t )
    ( _u24 m ( vec_len [u] body ) )
    ( bytes_extend_bytes m body )
    ^ m
}

@ fill ( Vec u ) v i x i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u x ) = k + k 1 }
}

// The x25519 base point: a public key like any other.
@ push_pub ( Vec u ) v → v {
    ( vec_push [u] v # u 9 )
    ( fill v 0 31 )
}

// ServerHello for `suite`; TLS 1.3 when `tls13` (supported_versions and an
// x25519 key_share), TLS 1.2 otherwise.
@ server_hello i suite b tls13 → ( Vec u ) {
    : ( Vec u ) b0 ( vec_new [u] )
    ( _tls_u16 b0 771 )
    ( fill b0 7 32 )  // random
    ( vec_push [u] b0 # u 0 )  // session id
    ( _tls_u16 b0 suite )
    ( vec_push [u] b0 # u 0 )  // compression
    ? tls13 {
        ( _tls_u16 b0 46 )
        ( _tls_u16 b0 43 ) ( _tls_u16 b0 2 ) ( _tls_u16 b0 772 )
        ( _tls_u16 b0 51 ) ( _tls_u16 b0 36 ) ( _tls_u16 b0 29 ) ( _tls_u16 b0 32 )
        ( push_pub b0 )
    } { ( _tls_u16 b0 0 ) }
    ^ ( hs_msg 2 b0 )
}

// CertificateRequest (TLS 1.3): a context of `n` bytes, and the
// signature_algorithms extension it must carry.
@ cert_request i n → ( Vec u ) {
    : ( Vec u ) b0 ( vec_new [u] )
    ( vec_push [u] b0 # u n )
    ( fill b0 170 n )
    ( _tls_u16 b0 8 )
    ( _tls_u16 b0 13 ) ( _tls_u16 b0 4 ) ( _tls_u16 b0 2 ) ( _tls_u16 b0 2052 )
    ^ ( hs_msg 13 b0 )
}

@ empty_certificate i n → ( Vec u ) {
    : ( Vec u ) b0 ( vec_new [u] )
    ( vec_push [u] b0 # u n )
    ( fill b0 170 n )
    ( _u24 b0 0 )
    ^ ( hs_msg 11 b0 )
}

// Run the machine through a flight, with a CertificateRequest whose context
// is `ctx` bytes long (none when ctx < 0), and compare what it sends last.
@ flight13 i ctx → b {
    : ( Vec u ) nosess ( vec_new [u] )
    : CliHs h ( _cli_hs_new `localhost` `` nosess )
    ( _cli_hs_start h )
    : ( Vec u ) sh ( server_hello 4867 T )
    ? != ( _cli_hs_server_hello h sh ) 0 { ^ F } {}
    // The transcript, kept beside the machine's.
    : ( Vec u ) tr ( vec_new [u] )
    ( bytes_extend_bytes tr ( _cli_hs_out_ch h ) )
    ( bytes_extend_bytes tr sh )
    : ( Vec ( Vec u ) ) msgs ( vec_new [( Vec u )] )
    : ( Vec u ) ee ( vec_new [u] )
    ( _tls_u16 ee 0 )
    ( vec_push [( Vec u )] msgs ( hs_msg 8 ee ) )
    ? >= ctx 0 { ( vec_push [( Vec u )] msgs ( cert_request ctx ) ) } {}
    : ( Vec u ) cert ( vec_new [u] )
    ( fill cert 0 4 )
    ( vec_push [( Vec u )] msgs ( hs_msg 11 cert ) )
    : ( Vec u ) cv ( vec_new [u] )
    ( _tls_u16 cv 2052 ) ( _tls_u16 cv 0 )
    ( vec_push [( Vec u )] msgs ( hs_msg 15 cv ) )
    : ~ b ok T
    ~ m msgs {
        ? != ( _cli_hs_message h m ) 0 { = ok F } {}
        ( bytes_extend_bytes tr m )
    }
    : ( Vec u ) sfin ( hs_msg 20 ( _finished_mac ( _cli_hs_s_hs h ) ( sha256_pure tr ) ) )
    ? != ( _cli_hs_message h sfin ) 0 { = ok F } {}
    ( bytes_extend_bytes tr sfin )
    : ( Vec u ) want ( vec_new [u] )
    ? >= ctx 0 {
        : ( Vec u ) answer ( empty_certificate ctx )
        ( bytes_extend_bytes want answer )
        ( bytes_extend_bytes tr answer )
    } {}
    ( bytes_extend_bytes want ( hs_msg 20 ( _finished_mac ( _cli_hs_c_hs h ) ( sha256_pure tr ) ) ) )
    ^ & ok & == ( _cli_hs_state h ) 3 ( bytes_eq ( _cli_hs_out_fin h ) want )
}

// The alert a CertificateRequest in the wrong place, or a broken one, gets;
// the flight's EncryptedExtensions go first when `ee`.
@ refused13 ( Vec u ) request b ee b twice → i {
    : ( Vec u ) nosess ( vec_new [u] )
    : CliHs h ( _cli_hs_new `localhost` `` nosess )
    ( _cli_hs_start h )
    ? != ( _cli_hs_server_hello h ( server_hello 4867 T ) ) 0 { ^ -1 } {}
    ? ee {
        : ( Vec u ) none ( vec_new [u] )
        ( _tls_u16 none 0 )
        ? != ( _cli_hs_message h ( hs_msg 8 none ) ) 0 { ^ -2 } {}
    } {}
    : i first ( _cli_hs_message h request )
    ? ! twice { ^ first } {}
    ^ ( _cli_hs_message h request )
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len a ) {
        : i ch ( string_get a k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

// Read until `in` holds `n` whole records; F when the peer stops short.
@ read_records TcpConn c ( Vec u ) in i n → b {
    ~ T {
        : ~ i at 0
        : ~ i got 0
        ~ <= + at 5 ( vec_len [u] in ) {
            : i len + 5 ( _rdint in + at 3 2 )
            ? > + at len ( vec_len [u] in ) { break } {}
            = at + at len
            = got + got 1
        }
        ? >= got n { ^ T } {}
        ?? ( tcp_read_chunk c 4096 ) {
            T v → { ? == ( vec_len [u] v ) 0 { ^ F } {} ( bytes_extend_bytes in v ) }
            F _ → { ^ F }
        }
    }
    ^ F
}

// The TLS 1.2 script. Bit 1: the client's first message after the flight is
// a Certificate with an empty list; bit 2: the ClientKeyExchange follows.
@ serve12 TcpListener l → i {
    : TcpConn c ?? ( tcp_accept l ) { T x → x F _ → { ^ -1 } }
    : ( Vec u ) hello ( vec_new [u] )
    ? ! ( read_records c hello 1 ) { ^ -2 } {}
    : ( Vec u ) fl ( vec_new [u] )
    ( bytes_extend_bytes fl ( server_hello 49199 F ) )
    : ( Vec u ) nocert ( vec_new [u] )
    ( _u24 nocert 0 )
    ( bytes_extend_bytes fl ( hs_msg 11 nocert ) )
    : ( Vec u ) ske ( vec_new [u] )
    ( vec_push [u] ske # u 3 ) ( _tls_u16 ske 29 ) ( vec_push [u] ske # u 32 )
    ( push_pub ske )
    ( _tls_u16 ske 2052 ) ( _tls_u16 ske 0 )
    ( bytes_extend_bytes fl ( hs_msg 12 ske ) )
    : ( Vec u ) req ( vec_new [u] )
    ( vec_push [u] req # u 1 ) ( vec_push [u] req # u 1 )  // rsa_sign
    ( _tls_u16 req 2 ) ( _tls_u16 req 2052 )
    ( _tls_u16 req 0 )  // no authorities named
    ( bytes_extend_bytes fl ( hs_msg 13 req ) )
    ( bytes_extend_bytes fl ( hs_msg 14 ( vec_new [u] ) ) )
    : ( Vec u ) rec ( vec_new [u] )
    ( vec_push [u] rec # u 22 ) ( _tls_u16 rec 771 ) ( _tls_u16 rec ( vec_len [u] fl ) )
    ( bytes_extend_bytes rec fl )
    ?? ( tcp_write_all c rec ) { T _ → {} F _ → { ^ -3 } }
    : ( Vec u ) in ( vec_new [u] )
    ? ! ( read_records c in 2 ) { ^ -4 } {}
    : ( Vec u ) want ( vec_new [u] )
    ( vec_push [u] want # u 22 ) ( _tls_u16 want 771 ) ( _tls_u16 want 7 )
    ( bytes_extend_bytes want ( hs_msg 11 nocert ) )
    : i cert ? ( bytes_eq ( bytes_slice in 0 12 ) want ) 1 0
    : i cke ? & == ( _t_bget in 12 ) 22 == ( _t_bget in 17 ) 16 2 0
    ^ + cert cke
}

: ~ i g_seen12 0

@ main → i {
    ( say `tls13_no_request` ( flight13 -1 ) )
    ( say `tls13_empty_context` ( flight13 0 ) )
    ( say `tls13_context_echoed` ( flight13 5 ) )
    ( say `tls13_twice_is_unexpected` == ( refused13 ( cert_request 0 ) T T ) 10 )
    ( say `tls13_first_is_unexpected` == ( refused13 ( cert_request 0 ) F F ) 10 )
    : ( Vec u ) short ( vec_new [u] )
    ( vec_push [u] short # u 200 ) ( _tls_u16 short 0 )
    ( say `tls13_context_past_the_end` == ( refused13 ( hs_msg 13 short ) T F ) 50 )
    : ( Vec u ) long ( vec_new [u] )
    ( vec_push [u] long # u 0 ) ( _tls_u16 long 9 ) ( fill long 0 8 )
    ( say `tls13_extensions_past_the_end` == ( refused13 ( hs_msg 13 long ) T F ) 50 )

    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_print `listen failed\n` ) ^ 1 } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v { = g_seen12 ( serve12 l ) } ) { T x → x F _ → { ( nurl_print `spawn failed\n` ) ^ 1 } }
    ?? ( tls_connect_insecure `127.0.0.1` port `localhost` ) { T _ → { ( say `tls12_script_completed` T ) } F _ → {} }
    ( thread_join th )
    ( say `tls12_empty_certificate` & >= g_seen12 0 == & g_seen12 1 1 )
    ( say `tls12_then_key_exchange` & >= g_seen12 0 == & g_seen12 2 2 )
    ^ 0
}
