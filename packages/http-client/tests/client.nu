// tests/client.nu — drive the HttpClient facade against the test server
// (tests/server.nu) and print one PASS/FAIL line per behaviour. The shell
// harness (client_test.sh) starts the server on a plaintext and a TLS
// port and passes both here; this program does every assertion itself.
//
//   client --http-port N --https-port N --cert PATH --key PATH

$ `stdlib/std/args.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `../src/http_client.nu`

: ~ i pass 0
: ~ i fail 0

@ ok s name → v { ( nurl_print `  PASS ` ) ( nurl_println name ) = pass + pass 1 }

@ bad s name s detail → v {
    ( nurl_print `  FAIL ` ) ( nurl_print name ) ( nurl_print ` — ` ) ( nurl_println detail )
    = fail + fail 1
}

@ base s scheme i port s path → String {
    : String u ( string_from scheme )
    ( string_push_str u `://127.0.0.1:` )
    ( string_push_int u port )
    ( string_push_str u path )
    ^ u
}

// GET `path`, assert status and that the body contains `want` (or "" to
// skip the body check). `proto_want` 0 = any, else 1 h1 / 2 h2 / 3 h3.
@ check_get HttpClient c s name s scheme i port s path i status_want s want i proto_want → v {
    : String url ( base scheme port path )
    ?? ( http_client_get c ( string_data url ) ) {
        T r → {
            : String body ( http_client_body_str r )
            : b st == . r status status_want
            : b bm | == ( nurl_str_len want ) 0 >= ( nurl_str_find ( string_data body ) want ) 0
            : b pm | == proto_want 0 == ( http_client_last_proto c ) proto_want
            ? & & st bm pm { ( ok name ) } {
                : String d ( string_new )
                ( string_push_str d `status=` ) ( string_push_int d . r status )
                ( string_push_str d ` proto=` ) ( string_push_int d ( http_client_last_proto c ) )
                ( string_push_str d ` body=[` ) ( string_push_str d ( string_data body ) ) ( string_push_str d `]` )
                ( bad name ( string_data d ) )
            }
            ( string_free body )
            ( http_response_free r )
        }
        F e → { ( bad name ( http_client_err_name e ) ) }
    }
    ( string_free url )
}

// POST with credentials to a path that redirects; the last answer says what
// came along.
@ check_redirected HttpClient c s name String url s want → v {
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `Authorization` `Bearer secret` ) )
    ( vec_push [Header] hs ( header_new `Proxy-Authorization` `Basic secret` ) )
    ( vec_push [Header] hs ( header_new `X-Kept` `1` ) )
    ( vec_push [Header] hs ( header_new `Content-Type` `text/plain` ) )
    ?? ( http_client_request c `POST` ( string_data url ) hs ( bytes_from_str `form` ) ) {
        T r → {
            : String got ( http_client_body_str r )
            ? ( seen_same got want ) { ( ok name ) } { ( bad name ( string_data got ) ) }
        }
        F e → { ( bad name ( http_client_err_name e ) ) }
    }
}

// A header that would be two, or none, on the wire goes nowhere.
@ check_refused_header HttpClient c String url s name s value → v {
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new name value ) )
    ?? ( http_client_request c `GET` ( string_data url ) hs ( vec_new [u] ) ) {
        T r → { ( bad `refused_header` `it was sent` ) }
        F e → { ?? e { HcOther → { ( ok `refused_header` ) } _ → { ( bad `refused_header` ( http_client_err_name e ) ) } } }
    }
}

// The same words, in any order.
@ seen_same String got s want → b {
    : ( Vec String ) words ( string_split ( string_from want ) ` ` )
    ~ w words { ? < ( nurl_str_find ( string_data got ) ( string_data w ) ) 0 { ^ F } {} }
    ^ == ( string_len got ) ( nurl_str_len want )
}

@ check_compressed_error HttpClient c s name s scheme i port s path b limit i proto → v {
    : String url ( base scheme port path )
    ?? ( http_client_get c ( string_data url ) ) {
        T r → { ( bad name `returned encoded content as success` ) ( http_response_free r ) }
        F error → {
            : b expected ?? error { HcTooLarge → limit HcProtocol → ! limit _ → F }
            ? & expected == ( http_client_last_proto c ) proto { ( ok name ) }
            { ( bad name ( http_client_err_name error ) ) }
        }
    }
    ( string_free url )
}

@ check_compressed_responses HttpClient c s scheme i port i proto → v {
    ( check_get c `deflate_decode` scheme port `/deflate` 200 `lazy dog` proto )
    ( check_compressed_error c `gzip_checksum_rejected` scheme port `/gzip-bad` F proto )
    ( check_compressed_error c `gzip_format_rejected` scheme port `/gzip-wrong-format` F proto )
    ( http_client_set_body_max c 256 )
    ( check_compressed_error c `gzip_expansion_capped` scheme port `/gzip-large` T proto )
    ( http_client_set_body_max c 0 )
    ( check_get c `after_compression_error` scheme port `/gzip` 200 `lazy dog` proto )
}

// ── a kept connection that ends ──────────────────────────────────────
//
// A server that plays a script: a word per connection, a letter per thing it
// does there, then it closes. `a`: it answers a request; `x`: it reads one
// and says nothing; `s`: it sends something nobody asked for and waits for
// the client to leave. It hands back how many requests it was sent.

@ play TcpListener l String script → i {
    : ~ i requests 0
    : ( Vec String ) words ( string_split script ` ` )
    ~ word words {
        : TcpConn c ?? ( tcp_accept l ) { T x → x F _ → { ^ -1 } }
        ( tcp_set_timeout c 5000 )
        : ( Vec u ) steps ( bytes_from_str ( string_data word ) )
        ~ step steps {
            ? == step 115 {
                ?? ( tcp_write_str c `HTTP/1.1 408 Request Timeout\r\nContent-Length: 0\r\n\r\n` ) { T _ → {} F _ → {} }
                : ( Vec u ) rest ( vec_new [u] )
                ?? ( tcp_read_into c rest 4096 ) { T _ → { = requests + requests 1 } F _ → {} }
            } {
                : ( Vec u ) request ( vec_new [u] )
                ~ < ( nurl_str_find ( string_data ( bytes_to_str request ) ) `\r\n\r\n` ) 0 {
                    ?? ( tcp_read_into c request 4096 ) { T _ → {} F _ → { ^ requests } }
                }
                = requests + requests 1
                ? == step 97 { ?? ( tcp_write_str c `HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nhere` ) { T _ → {} F _ → {} } } {}
            }
        }
        ( tcp_close_conn c )
    }
    ^ requests
}

// `asks` against the script, a method a letter (g, p for POST), a moment
// apart: what each got (`.` an answer, `!` an error), then how many requests
// the server saw.
@ check_kept s name b tls s cert s key s script s asks s want → v {
    : !TcpListener NetErr made ? tls ( tcp_listen_tls `127.0.0.1` 0 cert key ) ( tcp_listen `127.0.0.1` 0 )
    : TcpListener l ?? made { T x → x F _ → { ( bad name `no listener` ) ^ } }
    : TcpListener served ( TcpListener_share l )
    : String part ( string_from script )
    : Atomic seen ( atomic_new 0 )
    : !Thread ThreadErr th ( thread_spawn \ → v { ( atomic_store seen ( play served part ) ) } )
    : HttpClient c ( http_client_new )
    ( http_client_set_verify c F )
    ( http_client_set_h3 c 2 )
    : String url ( base ? tls `https` `http` ( tcp_local_port l ) `/` )
    : String got ( string_new )
    : ( Vec u ) each ( bytes_from_str asks )
    ~ ask each {
        : !HttpResponse HttpClientErr r ( http_client_request c ? == ask 103 `GET` `POST` ( string_data url ) ( vec_new [Header] ) ( vec_new [u] ) )
        ( string_push_str got ?? r { T _ → `.` F _ → `!` } )
        ( sleep_ms 100 )
    }
    ( http_client_free c )
    // (A server that waits for a connection which never comes stops here.)
    ( tcp_close_listener l )
    ?? th { T h → { : i _j ( thread_join h ) } F _ → {} }
    ( string_push_int got ( atomic_load seen ) )
    ? ( string_eq got ( string_from want ) ) { ( ok name ) } { ( bad name ( string_data got ) ) }
}

@ run_kept b tls s cert s key → v {
    ( check_kept `kept_connection_is_used_again` tls cert key `aa` `gg` `..2` )
    ( check_kept `closed_while_idle` tls cert key `a a a` `gpg` `...3` )
    ( check_kept `bytes_nobody_asked_for` tls cert key `as a` `gg` `..2` )
    ( check_kept `ends_under_a_get_which_goes_again` tls cert key `ax a` `gg` `..3` )
    ( check_kept `ends_under_a_post_which_does_not` tls cert key `ax a` `gpg` `.!.3` )
    ( check_kept `a_new_connection_that_ends_is_an_error` tls cert key `x a` `gg` `!.2` )
}

// Each client below belongs to its own function and closes its pooled
// connections when that returns — before the next one dials the
// (single-threaded) test servers.
@ run_tcp i http_port i https_port → v {
    // ── what a redirect takes along ──
    : HttpClient r ( http_client_new )
    ( check_redirected r `303_is_a_get_without_the_body` ( base `http` http_port `/seen303` ) `GET authorization proxy-authorization x-kept body 0` )
    ( check_redirected r `307_is_the_same_again` ( base `http` http_port `/seen307` ) `POST authorization proxy-authorization x-kept content-type content-length body 4` )
    : String away ( base `http` http_port `/away?` )
    ( string_push_int away http_port )
    ( check_redirected r `no_credentials_for_another_origin` away `POST x-kept content-type content-length body 4` )

    : HttpClient c ( http_client_new )
    ( http_client_set_verify c F )  // self-signed test cert
    // TCP only for this client: the TLS server advertises HTTP/3 with
    // Alt-Svc, and these checks are about h1 / h2
    ( http_client_set_h3 c 2 )

    // ── plaintext HTTP/1.1 ──
    ( check_get c `h1_root` `http` http_port `/` 200 `root` 1 )
    ( check_get c `h1_reuse` `http` http_port `/dest` 200 `arrived` 1 )  // second req, pooled conn

    // ── User-Agent default ──
    : String uurl ( base `http` http_port `/ua` )
    ?? ( http_client_get c ( string_data uurl ) ) {
        T r → {
            : String b ( http_client_body_str r )
            ? >= ( nurl_str_find ( string_data b ) `nurl-http-client` ) 0 { ( ok `default_user_agent` ) } { ( bad `default_user_agent` ( string_data b ) ) }
            ( string_free b ) ( http_response_free r )
        }
        F e → { ( bad `default_user_agent` ( http_client_err_name e ) ) }
    }
    ( string_free uurl )

    // ── redirect chain (302 → 302 → 200) ──
    ( check_get c `redirect_chain` `http` http_port `/redir1` 200 `arrived` 0 )
    // relative redirect from a subpath merges against the base directory
    ( check_get c `relative_redirect` `http` http_port `/a/b/deep` 200 `sibling` 0 )

    // ── headers that are none ──
    ( check_refused_header c ( base `http` http_port `/` ) `X-Name` `a\r\nEvil: 1` )
    ( check_refused_header c ( base `http` http_port `/` ) `X-Name` `a\nEvil: 1` )
    ( check_refused_header c ( base `http` http_port `/` ) `X: 1\r\nEvil` `1` )

    // ── redirect cap ──
    ( http_client_set_max_redirects c 0 )
    : String rurl ( base `http` http_port `/redir1` )
    ?? ( http_client_get c ( string_data rurl ) ) {
        T r → { ( bad `redirect_cap` `expected error` ) ( http_response_free r ) }
        F e → { ?? e { HcTooManyRedirects → { ( ok `redirect_cap` ) } _ → { ( bad `redirect_cap` ( http_client_err_name e ) ) } } }
    }
    ( string_free rurl )
    ( http_client_set_max_redirects c 10 )

    // ── cookies: set on one request, sent on the next ──
    : String surl ( base `http` http_port `/setcookie` )
    ?? ( http_client_get c ( string_data surl ) ) { T r → ( http_response_free r ) F _ → {} }
    ( string_free surl )
    ( check_get c `cookie_roundtrip` `http` http_port `/readcookie` 200 `sid=abc123` 0 )

    // ── gzip body decoded transparently ──
    ( check_get c `gzip_decode` `http` http_port `/gzip` 200 `lazy dog` 0 )
    ( check_compressed_responses c `http` http_port 1 )

    // ── POST body echo (h1) ──
    : String eurl ( base `http` http_port `/echo` )
    : ( Vec u ) body ( bytes_from_str `hello-post` )
    ?? ( http_client_post c ( string_data eurl ) body `text/plain` ) {
        T r → {
            : String b ( http_client_body_str r )
            ? ( nurl_str_eq ( string_data b ) `hello-post` ) { ( ok `post_echo` ) } { ( bad `post_echo` ( string_data b ) ) }
            ( string_free b ) ( http_response_free r )
        }
        F e → { ( bad `post_echo` ( http_client_err_name e ) ) }
    }
    ( vec_free [u] body )
    ( string_free eurl )

    // ── TLS: ALPN picks HTTP/2, PQ key exchange, then h2 features ──
    ? > https_port 0 {
        ( check_get c `h2_root` `https` https_port `/` 200 `root` 2 )
        ? ( http_client_last_pq c ) { ( ok `h2_post_quantum` ) } { ( bad `h2_post_quantum` `classical kx` ) }
        ( check_get c `h2_reuse` `https` https_port `/dest` 200 `arrived` 2 )  // multiplexed reuse
        ( check_get c `h2_gzip` `https` https_port `/gzip` 200 `lazy dog` 2 )
        ( check_compressed_responses c `https` https_port 2 )
        // cookies over h2
        : String s2 ( base `https` https_port `/setcookie` )
        ?? ( http_client_get c ( string_data s2 ) ) { T r → ( http_response_free r ) F _ → {} }
        ( string_free s2 )
        ( check_get c `h2_cookie` `https` https_port `/readcookie` 200 `sid=abc123` 2 )
    } {}
}

// ── HTTP/3 by Alt-Svc (the default): the first request goes over TCP (h2)
// and brings `Alt-Svc: h3=":port"`; the next one is QUIC ──
@ run_altsvc i https_port → v {
    : HttpClient a ( http_client_new )
    ( http_client_set_verify a F )
    ( check_get a `altsvc_first_h2` `https` https_port `/` 200 `root` 2 )
    ( check_get a `altsvc_then_h3` `https` https_port `/dest` 200 `arrived` 3 )
    ? ( http_client_last_pq a ) { ( ok `h3_post_quantum` ) } { ( bad `h3_post_quantum` `classical kx` ) }
    ( check_get a `h3_reuse` `https` https_port `/` 200 `root` 3 )
    ( check_get a `h3_gzip` `https` https_port `/gzip` 200 `lazy dog` 3 )
    ( check_compressed_responses a `https` https_port 3 )
    ( check_get a `h3_redirect` `https` https_port `/redir1` 200 `arrived` 3 )
    : String s3 ( base `https` https_port `/setcookie` )
    ?? ( http_client_get a ( string_data s3 ) ) { T r → ( http_response_free r ) F _ → {} }
    ( string_free s3 )
    ( check_get a `h3_cookie` `https` https_port `/readcookie` 200 `sid=abc123` 3 )
    ( check_get a `h3_user_agent` `https` https_port `/ua` 200 `nurl-http-client` 3 )
    : String e3 ( base `https` https_port `/echo` )
    : ( Vec u ) b3 ( bytes_from_str `hello-h3-post` )
    ?? ( http_client_post a ( string_data e3 ) b3 `text/plain` ) {
        T r → {
            : String b ( http_client_body_str r )
            ? & != 0 ( nurl_str_eq ( string_data b ) `hello-h3-post` ) == ( http_client_last_proto a ) 3 { ( ok `h3_post_echo` ) } { ( bad `h3_post_echo` ( string_data b ) ) }
            ( string_free b ) ( http_response_free r )
        }
        F e → { ( bad `h3_post_echo` ( http_client_err_name e ) ) }
    }
}

// ── QUIC first: no Alt-Svc needed, the first request is HTTP/3 ──
@ run_quic_first i https_port → v {
    : HttpClient q ( http_client_new )
    ( http_client_set_verify q F )
    ( http_client_set_h3 q 1 )
    ( check_get q `quic_first_h3` `https` https_port `/` 200 `root` 3 )
}

// ── QUIC first against a port with no UDP listener: falls back to TCP and
// stays there ──
@ run_quic_fallback i http_port → v {
    : HttpClient f ( http_client_new )
    ( http_client_set_verify f F )
    ( http_client_set_h3 f 1 )
    ( http_client_set_timeout f 1500 )
    ( check_get f `quic_fallback_plain` `http` http_port `/` 200 `root` 1 )
}

// ── the time a whole request may take: over is over, and the next request
// starts on its own time ──
@ run_total s scheme i port i h3 i proto s name → v {
    : HttpClient c ( http_client_new )
    ( http_client_set_verify c F )
    ( http_client_set_h3 c h3 )
    ( http_client_set_total_timeout c 500 )
    : String url ( base scheme port `/slow` )
    : i began ( monotonic_ms )
    ?? ( http_client_get c ( string_data url ) ) {
        T r → { ( bad name `an answer that took longer` ) }
        F e → {
            : i took - ( monotonic_ms ) began
            ? & ?? e { HcTimeout → T _ → F } & >= took 450 < took 1400 { ( ok name ) } { ( bad name ( http_client_err_name e ) ) }
        }
    }
    ( http_client_set_total_timeout c 0 )
    ( check_get c `after_total_timeout` scheme port `/` 200 `root` proto )
}

// ── a connection opened within one request's time is not held to it later ──
@ run_total_over i http_port → v {
    : HttpClient c ( http_client_new )
    ( http_client_set_total_timeout c 500 )
    ( check_get c `within_total_timeout` `http` http_port `/` 200 `root` 1 )
    ( http_client_set_total_timeout c 0 )
    ( check_get c `no_total_timeout_any_more` `http` http_port `/slow` 200 `at last` 1 )
}

// ── a server that takes a large body in small, steady helpings: each write
// gets on, and the whole still has to end in time ──
@ takes_its_time TcpListener l → v {
    ?? ( tcp_accept l ) {
        T c → {
            ~ T {
                ?? ( tcp_read_chunk c 65536 ) { T got → { ? == 0 ( vec_len [u] got ) { ^ } {} } F _ → { ^ } }
                ( sleep_ms 5 )
            }
        }
        F _ → {}
    }
}

@ run_slow_reader s scheme ! TcpListener NetErr listening s name → v {
    ?? listening {
        T l → {
            : String url ( base scheme ( tcp_local_port l ) `/` )
            ?? ( thread_spawn \ → v { ( takes_its_time l ) } ) { T t → { ( thread_detach t ) } F _ → { ( bad name `no thread` ) ^ } }
            : HttpClient c ( http_client_new )
            ( http_client_set_verify c F )
            ( http_client_set_h3 c 2 )
            ( http_client_set_timeout c 5000 )
            ( http_client_set_total_timeout c 500 )
            : i began ( monotonic_ms )
            : b in_time ?? ( http_client_request c `POST` ( string_data url ) ( vec_new [Header] ) ( vec_zeroed [u] 100000000 ) ) {
                T r → F
                F e → ?? e { HcTimeout → T _ → F }
            }
            : i took - ( monotonic_ms ) began
            ? & in_time & >= took 450 < took 1400 { ( ok name ) } { ( bad name ( nurl_str_int took ) ) }
        }
        F _ → { ( bad name `cannot listen` ) }
    }
}

@ run i http_port i https_port → v {
    ( run_tcp http_port https_port )
    ( run_total_over http_port )
    ( run_total `http` http_port 2 1 `h1_total_timeout` )
    ? > https_port 0 {
        ( run_altsvc https_port )
        ( run_quic_first https_port )
        ( run_quic_fallback http_port )
        ( run_total `https` https_port 2 2 `h2_total_timeout` )
        // (A QUIC request that ran out of time: TCP from then on.)
        ( run_total `https` https_port 1 2 `h3_total_timeout` )
    } {}
}

@ slow_readers String cert String key → v {
    ( run_slow_reader `http` ( tcp_listen `127.0.0.1` 0 ) `h1_total_timeout_while_sending` )
    ? > ( string_len cert ) 0 {
        ( run_slow_reader `https` ( tcp_listen_tls_with_alpn `127.0.0.1` 0 16 ( string_data cert ) ( string_data key ) `http/1.1` ) `h1_tls_total_timeout_while_sending` )
    } {}
}

@ main → i {
    : ArgParser ap ( args_new `client` `http-client facade test` )
    ( args_opt ap `http-port` 104 `N` `plaintext port` )
    ( args_opt ap `https-port` 115 `N` `TLS port` )
    ( args_opt ap `cert` 99 `PATH` `certificate for a server of its own` )
    ( args_opt ap `key` 107 `PATH` `its key` )
    ? ( args_parse_argv ap ) {} { ( args_free ap ) ^ 2 }
    : ~ i hp 0
    : ~ i sp 0
    ?? ( args_value ap `http-port` ) { T v → { ?? ( string_to_int v ) { T x → = hp x F _ → {} } ( string_free v ) } F _ → {} }
    ?? ( args_value ap `https-port` ) { T v → { ?? ( string_to_int v ) { T x → = sp x F _ → {} } ( string_free v ) } F _ → {} }
    : String cert ?? ( args_value ap `cert` ) { T v → v F _ → ( string_new ) }
    : String key ?? ( args_value ap `key` ) { T v → v F _ → ( string_new ) }
    ( args_free ap )
    ( run hp sp )
    ( slow_readers cert key )
    ( run_kept F `` `` )
    ( run_kept T ( string_data cert ) ( string_data key ) )
    ( nurl_print `== client tests: PASS=` ) ( nurl_print_int pass )
    ( nurl_print ` FAIL=` ) ( nurl_print_int fail ) ( nurl_print `\n` )
    ^ ? == fail 0 0 1
}
