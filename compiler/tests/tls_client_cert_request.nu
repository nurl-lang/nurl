// tls_client_cert_request.nu — a server that asks the TLS client for a
// certificate gets the client's, with a signature made for this handshake; or
// an empty Certificate message, not silence, when the client has none, or none
// that the server can check: RFC 8446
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
//        Certificate, then the ClientKeyExchange; or the certificate, the
//        ClientKeyExchange and the CertificateVerify. It ends there, so the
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
$ `stdlib/std/arc.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/x509_gen.nu`

// An RSA certificate of a client, and an EC one.
: s RSA_PEM `-----BEGIN CERTIFICATE-----
MIIDBTCCAe2gAwIBAgIUf78XDpjrQ68mxehDQXJP459aMoQwDQYJKoZIhvcNAQEL
BQAwETEPMA0GA1UEAwwGY2xpZW50MCAXDTI2MTIyNDA2MjU1NloYDzIxMjYxMTMw
MDYyNTU2WjARMQ8wDQYDVQQDDAZjbGllbnQwggEiMA0GCSqGSIb3DQEBAQUAA4IB
DwAwggEKAoIBAQCYPu/bi/MdvIRjGB5R1OvUF3EU6Hvck8jxVr5CsReMz3lS5YJE
UK/QjibdC2tmtDYBQtcA2KQR2f9nsbo/mjmaiU8Z1Zmja8hNMY+edUTti10kaoLo
5RIzfLwzAOPnn5M9yvEVoXs1EmwyH6lghvd7KQWiZHLX1jWkMXYkfwiNl6FgaOsU
PWeJaCbGABiw9TTiMQ3LjfXMnMKW+HdEnAqP9IcJI0Ep+MbRoz1WN1RZtfqA1FnR
NbfwmykVvkonEtg9elXDX22jB7VqOxPzrD4HtALu5vl0qeZnwSPUGMqgTi8TFwOA
Fx7sdeFWGBynQ6yDGzS4JFIiEqM8OtSz1cbBAgMBAAGjUzBRMB0GA1UdDgQWBBSN
Rmaw+hLG3v1xktYsGByjlLouKTAfBgNVHSMEGDAWgBSNRmaw+hLG3v1xktYsGByj
lLouKTAPBgNVHRMBAf8EBTADAQH/MA0GCSqGSIb3DQEBCwUAA4IBAQBnHQeagR9Y
AirLwkSNnvxKCuXHK8rNDCzcUjbc2QYHpCCVQKfru3Z4sbA8Oqfl12RgHldVIFak
EQajqbfE5Bezd/KPJZ+hHEjQAsMEM9sI2ZyaFtJRIUifomUjquMgERNACJ05Q2np
7uj5VaeQ1ZXlpDWcZl1EGpwMHaUpKGlv8kuh26nogrAVPYOga75la8bYjOgUQhAC
I1XlKnHIbjSi1Dd9BlXphoAbpfmw92XRampy9oS0HWdPYQGJx+eesUUyNBTIySKh
ZBs82uK5TyAU7ebMKgmxK4ztw38A5pWWiX/3wQVDhUDyFhkJGfKLob5upN/DY5QD
VWMRAgf9mTQ0
-----END CERTIFICATE-----
`

: s RSA_KEY `-----BEGIN PRIVATE KEY-----
MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQCYPu/bi/MdvIRj
GB5R1OvUF3EU6Hvck8jxVr5CsReMz3lS5YJEUK/QjibdC2tmtDYBQtcA2KQR2f9n
sbo/mjmaiU8Z1Zmja8hNMY+edUTti10kaoLo5RIzfLwzAOPnn5M9yvEVoXs1Emwy
H6lghvd7KQWiZHLX1jWkMXYkfwiNl6FgaOsUPWeJaCbGABiw9TTiMQ3LjfXMnMKW
+HdEnAqP9IcJI0Ep+MbRoz1WN1RZtfqA1FnRNbfwmykVvkonEtg9elXDX22jB7Vq
OxPzrD4HtALu5vl0qeZnwSPUGMqgTi8TFwOAFx7sdeFWGBynQ6yDGzS4JFIiEqM8
OtSz1cbBAgMBAAECggEAHf3kBYWT3qtJDzZsnqVJ0e3ORpan8+OfJb/3Wi8F2yTy
Gx0AZRHaGMUwLcJ2pXRh4Sy4K0ACTkv6LwTJkocAyws6rHWyPwnYGzDkwIwMiJk4
P5jF8jhSNhdgAdIuk24RtQ4aIS8/FMzsyJEJLm1YKoiBxiRwpUlbJt3hjr4Bwtaq
pyFK3xFJp8A3vjAxSuQowGnlxl0KIED+W2SzxPrCzK6QdNlW7r8yY2A6UC6jvCMY
xgMpeVuhXeL4qWAoLFB3Ol2aypguMvFrArG/5UEtTSHoC3NdITMDMrt9ykywVO/U
yvDdWx7Jh3BdxTs9FYUXRmiHex09zOM3V+eggIXd+wKBgQDT3nGu7vgwcgSkEaJm
EtT6jQhX6pirk/WU6eEC6BAtQ5FJOFZxM2pPXGavxpHvwy5ka22cMXTAPexMj7XA
XBUxv9hUVXNKfNdnIg6pQwXyLMzMkk4UAr4Svc9u/KZcOZNjdeGkkRnDm8CtuaU3
bTG5biXVgBcmEeb75hED01tOzwKBgQC39TEvRQDUwmy7KLkKIWnZdR7AriaGbPqb
Iity3F9LK8goUqm9T/jV7lGlp6jiao16KZaeICSxMj69B00Q0V95mgVng52eiBTN
27wD6svSPSGLlDL28VQWut/M8BCc8muk4g0QGC5j8jxIA1cjg5J0S+DXZgo9OPK6
/pR8pqZ1bwKBgGdJAOjD7NBJNUP6qM3UDmnaiR+66RRz+/vNjHkLQp+eWdx1D4b+
BqyLoi+8wPY+k4Y27OeBIKZ7SZAFWxhci6SGHuL2CU9dzvCjJLyVRPfLqUdtZ4zP
zXN7fv1fQ4agNt7837SHXCUE8AiBAS8lF2GLdfxABojzn0Rb4x2XUuL3AoGADhLu
PmWTGLP/SZpl/cZsqLxzK96nB+XSjofgtxrxF3k0CRG59sfli8h96qSXIStxw4Tn
BxYCeKQVdLTYSo8aNN15yF+jcXuLy+whyFLwYRdYN6uQ8p+oBU0qzi0XuEo7vhOl
WDPhaLghsIjA4/CvBcLAYvplkiWHPJM5nQfK+HUCgYEAhWeKpXz/IjzqZkP6A7si
g8T6p+zjTbb941MHgeITAjakh4VaFDhW2iv6l9xjkMn4MPKU1HJVXjrcAewn/9V/
YDbct+Sd1NXmdmwsre5BGNG9TW3ZdlASGb676lzxqKnRgXMkajmQqQyY/qUfHOxD
yRtjLOKhLrwV2ofZzZGGbqQ=
-----END PRIVATE KEY-----
`

: s EC_PEM `-----BEGIN CERTIFICATE-----
MIIBkTCCATegAwIBAgIUG0jbTdKlZGlwpc+Q07SdgKV4rK0wCgYIKoZIzj0EAwIw
EjEQMA4GA1UEAwwHVGVzdCBDQTAgFw0yNjEyMjQwNjI1NTZaGA8yMTI2MTEzMDA2
MjU1NlowFjEUMBIGA1UEAwwLZGIuaW50ZXJuYWwwWTATBgcqhkjOPQIBBggqhkjO
PQMBBwNCAASVA3NtdXt0P1GpKkfg8UfL6WnDZEtI7VIBatJ7yrN54U2WKJvLQ9Cl
LkM1bNsZQsvuCTvBFKTo4KJdoRmrTgI3o2UwYzAWBgNVHREEDzANggtkYi5pbnRl
cm5hbDAJBgNVHRMEAjAAMB0GA1UdDgQWBBTR34/r4qkdLiS5QIbxj57UOS0TxDAf
BgNVHSMEGDAWgBQZ/WHTEvMm4PDNykRd2MQsYpWqcTAKBggqhkjOPQQDAgNIADBF
AiEArqyrNzcE61oMqKc3KJUCKF1zgV/CSYEbFOTGAyQKycYCICNHm8K80JKNEfQ0
A/cejtIiCq3XTGtvqVSz/bOzX5t2
-----END CERTIFICATE-----
`

: s EC_KEY `-----BEGIN EC PRIVATE KEY-----
MHcCAQEEIIVDYrdd1Z9I3nfcb3TP8QXb90fxdFdbsTpxoTibMCj3oAoGCCqGSM49
AwEHoUQDQgAElQNzbXV7dD9RqSpH4PFHy+lpw2RLSO1SAWrSe8qzeeFNliiby0PQ
pS5DNWzbGULL7gk7wRSk6OCiXaEZq04CNw==
-----END EC PRIVATE KEY-----
`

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
@ cert_request i n → ( Vec u ) { ^ ( cert_request_of n 2052 ) }

@ cert_request_of i n i scheme → ( Vec u ) {
    : ( Vec u ) b0 ( vec_new [u] )
    ( vec_push [u] b0 # u n )
    ( fill b0 170 n )
    ( _tls_u16 b0 8 )
    ( _tls_u16 b0 13 ) ( _tls_u16 b0 4 ) ( _tls_u16 b0 2 ) ( _tls_u16 b0 scheme )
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

// The certificate of `pem`, as the last flight has to begin with it.
@ der_of s pem → ( Vec u ) { ^ ?? ( pem_to_der pem ) { T v → v F _ → ( vec_new [u] ) } }

@ ident_of s pem s key → ( Arc TlsIdent ) {
    ?? ( tls_ident_pem ( string_from pem ) ( string_from key ) ) { T x → { ^ x } F _ → { ( nurl_print `no identity\n` ) ( nurl_exit 1 ) } }
    ^ ( tls_ident_ec ( vec_new [u] ) ( vec_new [u] ) )
}

// The client's certificate in the last flight, for a request of five bytes'
// context that takes signatures of `scheme`: 1 the certificate, a signature by
// its key over this transcript, and the Finished over all of it; 0 an empty
// Certificate; -1 anything else.
@ shown13 s pem s key i scheme → i {
    : ( Vec u ) nosess ( vec_new [u] )
    : CliHs h ( _cli_hs_new `localhost` `` nosess )
    : ?TlsShown shown @ ?TlsShown { T ( tls_shown ( ident_of pem key ) ) }
    ( _cli_hs_start h )
    : ( Vec u ) sh ( server_hello 4867 T )
    ? != ( _cli_hs_server_hello h sh ) 0 { ^ -1 } {}
    : ( Vec u ) tr ( vec_new [u] )
    ( bytes_extend_bytes tr ( _cli_hs_out_ch h ) )
    ( bytes_extend_bytes tr sh )
    : ( Vec ( Vec u ) ) msgs ( vec_new [( Vec u )] )
    : ( Vec u ) none ( vec_new [u] )
    ( _tls_u16 none 0 )
    ( vec_push [( Vec u )] msgs ( hs_msg 8 none ) )
    ( vec_push [( Vec u )] msgs ( cert_request_of 5 scheme ) )
    : ( Vec u ) cert ( vec_new [u] )
    ( fill cert 0 4 )
    ( vec_push [( Vec u )] msgs ( hs_msg 11 cert ) )
    : ( Vec u ) cv ( vec_new [u] )
    ( _tls_u16 cv 2052 ) ( _tls_u16 cv 0 )
    ( vec_push [( Vec u )] msgs ( hs_msg 15 cv ) )
    ~ m msgs {
        ? != ( _cli_hs_message_as h m shown ) 0 { ^ -1 } {}
        ( bytes_extend_bytes tr m )
    }
    : ( Vec u ) sfin ( hs_msg 20 ( _finished_mac ( _cli_hs_s_hs h ) ( sha256_pure tr ) ) )
    ? != ( _cli_hs_message_as h sfin shown ) 0 { ^ -1 } {}
    ( bytes_extend_bytes tr sfin )
    : ( Vec u ) out ( _cli_hs_out_fin h )
    : ( Vec u ) nocert ( empty_certificate 5 )
    ? ( bytes_eq ( bytes_slice out 0 ( vec_len [u] nocert ) ) nocert ) {
        // …and the Finished after it, and nothing else.
        ( bytes_extend_bytes tr nocert )
        ( bytes_extend_bytes nocert ( hs_msg 20 ( _finished_mac ( _cli_hs_c_hs h ) ( sha256_pure tr ) ) ) )
        ^ ? ( bytes_eq out nocert ) 0 -1
    } {}
    // Certificate
    : ( Vec u ) der ( der_of pem )
    : ( Vec u ) body ( vec_new [u] )
    ( vec_push [u] body # u 5 )
    ( fill body 170 5 )
    ( _u24 body + ( vec_len [u] der ) 5 )
    ( _u24 body ( vec_len [u] der ) )
    ( bytes_extend_bytes body der )
    ( _tls_u16 body 0 )
    : ( Vec u ) want ( hs_msg 11 body )
    : i at ( vec_len [u] want )
    ? ! ( bytes_eq ( bytes_slice out 0 at ) want ) { ^ -1 } {}
    ( bytes_extend_bytes tr want )
    // CertificateVerify, over 64 spaces, the client's own words and the hash
    ? | != ( _t_bget out at ) 15 != ( _rdint out + at 4 2 ) scheme { ^ -1 } {}
    : i end + + at 4 ( _rdint out + at 1 3 )
    : ( Vec u ) signed ( vec_new [u] )
    ( fill signed 32 64 )
    ( bytes_extend_str signed `TLS 1.3, client CertificateVerify` )
    ( vec_push [u] signed # u 0 )
    ( bytes_extend_bytes signed ( sha256_pure tr ) )
    ? != ( tls12_ske_verify ( x509_parse der ) scheme ( bytes_slice out + at 8 end ) signed ) 0 { ^ -1 } {}
    ( bytes_extend_bytes tr ( bytes_slice out at end ) )
    // Finished
    : ( Vec u ) fin ( hs_msg 20 ( _finished_mac ( _cli_hs_c_hs h ) ( sha256_pure tr ) ) )
    ^ ? ( bytes_eq ( bytes_slice out end ( vec_len [u] out ) ) fin ) 1 -1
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

// After a request that the EC certificate fits: 7 when the client's Certificate
// is that one (bit 1), its ClientKeyExchange follows (2), and then a signature
// by the certificate's key over every message so far (4).
@ verified12 TcpConn c ( Vec u ) in ( Vec u ) hello ( Vec u ) flight i scheme → i {
    ? ! ( read_records c in 3 ) { ^ -5 } {}
    : ( Vec u ) der ( der_of EC_PEM )
    : ( Vec u ) list ( vec_new [u] )
    ( _u24 list + ( vec_len [u] der ) 3 )
    ( _u24 list ( vec_len [u] der ) )
    ( bytes_extend_bytes list der )
    : ( Vec u ) want ( hs_msg 11 list )
    : ( Vec u ) tr ( bytes_slice hello 5 ( vec_len [u] hello ) )
    ( bytes_extend_bytes tr flight )
    : ~ i at 0
    : ~ i got 0
    : ~ i k 0
    ~ < k 3 {
        : i end + + at 5 ( _rdint in + at 3 2 )
        : ( Vec u ) m ( bytes_slice in + at 5 end )
        ? & == k 0 ( bytes_eq m want ) { = got + got 1 } {}
        ? & == k 1 == ( _t_bget m 0 ) 16 { = got + got 2 } {}
        ? & & == k 2 == ( _t_bget m 0 ) 15 == ( _rdint m 4 2 ) scheme {
            ? == ( tls12_ske_verify ( x509_parse der ) scheme ( bytes_slice m 8 ( vec_len [u] m ) ) tr ) 0 { = got + got 4 } {}
        } {}
        ( bytes_extend_bytes tr m )
        = at end
        = k + k 1
    }
    ^ got
}

// The TLS 1.2 script, a server whose certificate is EC_PEM: a request for a certificate of a kind of key (`types`: 1
// RSA, 64 EC) that signs with `scheme`. What comes of it, by `wanted`:
//   0  bit 1: the client's first message after the flight is a Certificate
//      with an empty list; bit 2: the ClientKeyExchange follows
//   1  verified12's bits
//   2  1 when nothing comes but an alert
@ serve12 TcpListener l i types i scheme i wanted → i {
    : TcpConn c ?? ( tcp_accept l ) { T x → x F _ → { ^ -1 } }
    : ( Vec u ) hello ( vec_new [u] )
    ? ! ( read_records c hello 1 ) { ^ -2 } {}
    : ( Vec u ) fl ( vec_new [u] )
    ( bytes_extend_bytes fl ( server_hello 49195 F ) )
    : ( Vec u ) nocert ( vec_new [u] )
    ( _u24 nocert 0 )
    : ( Vec u ) der ( der_of EC_PEM )
    : ( Vec u ) chain ( vec_new [u] )
    ( _u24 chain + ( vec_len [u] der ) 3 )
    ( _u24 chain ( vec_len [u] der ) )
    ( bytes_extend_bytes chain der )
    ( bytes_extend_bytes fl ( hs_msg 11 chain ) )
    : ( Vec u ) ske ( vec_new [u] )
    ( vec_push [u] ske # u 3 ) ( _tls_u16 ske 29 ) ( vec_push [u] ske # u 32 )
    ( push_pub ske )
    // Signed over both randoms and the key.
    : ( Vec u ) signed ( bytes_slice hello 11 43 )
    ( fill signed 7 32 )
    ( bytes_extend_bytes signed ske )
    ( bytes_extend_bytes ske ( _tls_shown_sign ( tls_shown ( ident_of EC_PEM EC_KEY ) ) ( sha256_pure signed ) signed ) )
    ( bytes_extend_bytes fl ( hs_msg 12 ske ) )
    : ( Vec u ) req ( vec_new [u] )
    ( vec_push [u] req # u 1 ) ( vec_push [u] req # u types )
    ( _tls_u16 req 2 ) ( _tls_u16 req scheme )
    ( _tls_u16 req 0 )  // no authorities named
    ( bytes_extend_bytes fl ( hs_msg 13 req ) )
    ( bytes_extend_bytes fl ( hs_msg 14 ( vec_new [u] ) ) )
    : ( Vec u ) rec ( vec_new [u] )
    ( vec_push [u] rec # u 22 ) ( _tls_u16 rec 771 ) ( _tls_u16 rec ( vec_len [u] fl ) )
    ( bytes_extend_bytes rec fl )
    ?? ( tcp_write_all c rec ) { T _ → {} F _ → { ^ -3 } }
    : ( Vec u ) in ( vec_new [u] )
    ? == wanted 1 { ^ ( verified12 c in hello fl scheme ) } {}
    ? == wanted 2 { ^ ? & ( read_records c in 1 ) == ( _t_bget in 0 ) 21 1 0 } {}
    ? ! ( read_records c in 2 ) { ^ -4 } {}
    : ( Vec u ) want ( vec_new [u] )
    ( vec_push [u] want # u 22 ) ( _tls_u16 want 771 ) ( _tls_u16 want 7 )
    ( bytes_extend_bytes want ( hs_msg 11 nocert ) )
    : i cert ? ( bytes_eq ( bytes_slice in 0 12 ) want ) 1 0
    : i cke ? & == ( _t_bget in 12 ) 22 == ( _t_bget in 17 ) 16 2 0
    ^ + cert cke
}

: ~ i g_seen12 0
: ~ i g_shown12 0
: ~ i g_type12 0
: ~ i g_trusted12 0
: ~ i g_untrusted12 0

@ shows12 i port TlsCheck check s root → v {
    ?? ( tcp_connect `127.0.0.1` port ) {
        T c → {
            : ~ TlsClient how ( tls_client_new )
            = . how check check
            ? > ( nurl_str_len root ) 0 {
                = . how roots ?? ( tls_roots_pem ( bytes_from_str root ) ) { T r → @ ?TlsRoots { T r } F _ → @ ?TlsRoots { F } }
            } {}
            ( tls_client_show how ( ident_of EC_PEM EC_KEY ) )
            ?? ( tcp_starttls_with c `localhost` how 0 ) { T _ → { ( say `tls12_script_completed` T ) } F _ → {} }
        }
        F _ → {}
    }
}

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

    ( say `tls13_ec_certificate` == ( shown13 EC_PEM EC_KEY 1027 ) 1 )
    ( say `tls13_rsa_certificate` == ( shown13 RSA_PEM RSA_KEY 2052 ) 1 )
    ( say `tls13_ec_where_only_rsa_is_taken` == ( shown13 EC_PEM EC_KEY 2052 ) 0 )
    ( say `tls13_rsa_where_only_ec_is_taken` == ( shown13 RSA_PEM RSA_KEY 1027 ) 0 )
    : X509SelfSigned quantum ( x509_selfsigned_mldsa 44 `client` 30 )
    : s q_pem ( string_data . quantum cert_pem )
    : s q_key ( string_data . quantum key_pem )
    ( say `tls13_mldsa_certificate` == ( shown13 q_pem q_key 2308 ) 1 )
    ( say `tls13_mldsa_where_only_rsa_is_taken` == ( shown13 q_pem q_key 2052 ) 0 )

    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_print `listen failed\n` ) ^ 1 } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        = g_seen12 ( serve12 l 1 2052 0 )
        = g_shown12 ( serve12 l 64 1027 1 )
        = g_type12 ( serve12 l 1 1027 0 )
        = g_trusted12 ( serve12 l 64 1027 1 )
        = g_untrusted12 ( serve12 l 64 1027 2 )
    } ) { T x → x F _ → { ( nurl_print `spawn failed\n` ) ^ 1 } }
    ?? ( tls_connect_insecure `127.0.0.1` port `localhost` ) { T _ → { ( say `tls12_script_completed` T ) } F _ → {} }
    // Again, with a certificate that the server takes; with one whose kind of
    // key it does not; to a server that the client trusts; and to the same one
    // when it does not.
    ( shows12 port # TlsCheck TlsCheckNone `` )
    ( shows12 port # TlsCheck TlsCheckNone `` )
    ( shows12 port # TlsCheck TlsCheckChain EC_PEM )
    ( shows12 port # TlsCheck TlsCheckChain `` )
    ( thread_join th )
    ( say `tls12_empty_certificate` & >= g_seen12 0 == & g_seen12 1 1 )
    ( say `tls12_then_key_exchange` & >= g_seen12 0 == & g_seen12 2 2 )
    ( say `tls12_certificate_and_signature` == g_shown12 7 )
    ( say `tls12_another_kind_of_key` == g_type12 3 )
    ( say `tls12_shown_to_the_trusted` == g_trusted12 7 )
    ( say `tls12_nothing_shown_to_the_untrusted` == g_untrusted12 1 )
    ^ 0
}
