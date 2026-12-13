// tests/support/cache_upstream.nu — the backend tests/cache_test.sh
// proxies to through nproxy's response cache.
//
//   cache_upstream PORT
//
// Every route counts the requests that reached it, and puts the count in
// its body, so a test reads off whether an answer came from the cache:
//   /c/fresh     max-age=60, ETag "f"
//   /c/etag      max-age=0 with ETag "e1": If-None-Match "e1" gets a 304
//   /c/vary      Vary: Accept-Encoding; the body names the value it got
//   /c/slow      max-age=60 after 300 ms (coalescing)
//   /c/nostore   no-store
//   /c/sie       the first request: max-age=1, stale-if-error=60; then 500s
//   /c/chunked   max-age=60, chunked
//   /c/private   private, max-age=60
//   /c/cookie    max-age=60 with Set-Cookie
//   /c/big       max-age=60, 300 000 bytes (over the test zone's max_object)
//   /c/swr       max-age=1, stale-while-revalidate=30, ETag "s" (never 304)
//   /c/mid       max-age=60, 1 000 bytes: `0123456789` a hundred times (multipart ranges)
//   /c/nocache   no-cache, max-age=60, ETag "n": If-None-Match "n" gets a 304
//   /c/k/…       any path under it: max-age=60, 4 096 bytes (a key per path: the soak test); counted as route 13
//   /stats/N     the count of route N (in the order above, from 0)
// Any other path: 404.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `../../src/head.nu`
$ `../../src/chunked.nu`

@ __routes → s { ^ `/c/fresh /c/etag /c/vary /c/slow /c/nostore /c/sie /c/chunked /c/private /c/cookie /c/big /c/swr /c/mid /c/nocache ` }

// The route the target names, or -1.
@ __route ( Slice u ) t → i {
    : ( Slice u ) rs ( slice_of_str ( __routes ) )
    : i n ( slice_len [u] rs )
    : ~ i p 0
    : ~ i k 0
    ~ < p n {
        : ~ i e p
        ~ != ( slice_byte rs e ) 32 { = e + e 1 }
        : i len - e p
        ? == len ( slice_len [u] t ) {
            : ~ b same T
            : ~ i j 0
            ~ < j len {
                ? != ( slice_byte rs + p j ) ( slice_byte t j ) { = same F } {}
                = j + j 1
            }
            ? same { ^ k } {}
        } {}
        = p + e 1
        = k + k 1
    }
    ^ -1
}

@ __field ( Slice u ) b ( Vec i ) hs i n s name → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k 0
    ~ < k n {
        ? ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) name ) {
            ( bytes_extend_slice out ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
        } {}
        = k + k 1
    }
    ^ out
}

@ __send TcpConn c i status s fields ( Vec u ) body b nobody → b {
    : ( Vec u ) out ( vec_with_cap [u] + 256 ( vec_len [u] body ) )
    ( bytes_extend_str out `HTTP/1.1 ` )
    ( bytes_push_int out status )
    ( bytes_extend_str out ` X\r\n` )
    ( bytes_extend_str out fields )
    ? ! nobody {
        ( bytes_extend_str out `Content-Length: ` )
        ( bytes_push_int out ( vec_len [u] body ) )
        ( bytes_extend_str out `\r\n` )
    } {}
    ( bytes_extend_str out `\r\n` )
    // (a HEAD's answer, and a 304's, end with the head)
    ? ! nobody { ( bytes_extend_bytes out body ) } {}
    ?? ( tcp_write_all c out ) { T _ → { ^ T } F _ → { ^ F } }
}

@ __body s what i count → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_extend_str b what )
    ( vec_push [u] b 32 )
    ( bytes_push_int b count )
    ( vec_push [u] b 10 )
    ^ b
}

@ __conn TcpConn c ( Vec Atomic ) counts → v {
    : ( Vec u ) rb ( vec_with_cap [u] 4096 )
    : ( Vec i ) hs ( vec_new [i] )
    ~ T {
        : ~ i end -1
        ~ < end 0 {
            = end ( hd_find_end ( slice_from_vec [u] rb ) 0 )
            ? < end 0 {
                ?? ( tcp_read_into c rb 65536 ) { T _ → {} F _ → { ^ v } }
            } {}
        }
        : ( Slice u ) b ( slice_from_vec [u] rb )
        : ReqHead h ?? ( hd_parse_request b end hs ) { T x → x F _ → { ^ v } }
        : i bend + end ? > . h clen 0 . h clen 0
        ~ < ( vec_len [u] rb ) bend {
            ?? ( tcp_read_into c rb 65536 ) { T _ → {} F _ → { ^ v } }
        }
        : ( Slice u ) b2 ( slice_from_vec [u] rb )
        : ( Slice u ) t ( slice_window [u] b2 . h t_off . h t_len )
        : b head_req == . h method ( hd_method_head )
        : i r ( __route t )
        : ~ b ok T
        ? >= r 0 {
            : i n + 1 ( atomic_add ( vec_at [Atomic] counts r ) 1 )
            ? == r 0 { = ok ( __send c 200 `Cache-Control: max-age=60\r\nETag: "f"\r\n` ( __body `fresh` n ) head_req ) } {}
            ? == r 1 {
                : ( Vec u ) inm ( __field b2 hs . h nhdr `if-none-match` )
                : String inms ( bytes_to_str inm )
                ? != 0 ( nurl_str_eq ( string_data inms ) `"e1"` ) {
                    = ok ( __send c 304 `Cache-Control: max-age=0\r\nETag: "e1"\r\n` ( vec_new [u] ) T )
                } {
                    = ok ( __send c 200 `Cache-Control: max-age=0\r\nETag: "e1"\r\nLast-Modified: Sun, 06 Nov 1994 08:49:37 GMT\r\n` ( __body `etag` n ) head_req )
                }
            } {}
            ? == r 2 {
                : ( Vec u ) ae ( __field b2 hs . h nhdr `accept-encoding` )
                : String aes ( bytes_to_str ae )
                : ( Vec u ) body ( vec_new [u] )
                ( bytes_extend_str body `vary ` )
                ( bytes_extend_str body ( string_data aes ) )
                ( vec_push [u] body 32 )
                ( bytes_push_int body n )
                ( vec_push [u] body 10 )
                = ok ( __send c 200 `Cache-Control: max-age=60\r\nVary: Accept-Encoding\r\n` body head_req )
            } {}
            ? == r 3 {
                ( sleep_ms 300 )
                = ok ( __send c 200 `Cache-Control: max-age=60\r\n` ( __body `slow` n ) head_req )
            } {}
            ? == r 4 { = ok ( __send c 200 `Cache-Control: no-store\r\n` ( __body `nostore` n ) head_req ) } {}
            ? == r 5 {
                ? == n 1 {
                    = ok ( __send c 200 `Cache-Control: max-age=1, stale-if-error=60\r\n` ( __body `sie` n ) head_req )
                } { = ok ( __send c 500 `` ( __body `broken` n ) head_req ) }
            } {}
            ? == r 6 {
                : ( Vec u ) out ( vec_new [u] )
                ( bytes_extend_str out `HTTP/1.1 200 X\r\nCache-Control: max-age=60\r\nTransfer-Encoding: chunked\r\n\r\n` )
                // (a HEAD's answer ends with its head)
                ? ! head_req {
                    ( bytes_extend_str out `3\r\nchu\r\n4\r\nnked\r\n` )
                    : ( Vec u ) num ( __body `` n )
                    ( __hex out ( vec_len [u] num ) )
                    ( bytes_extend_str out `\r\n` )
                    ( bytes_extend_bytes out num )
                    ( bytes_extend_str out `\r\n0\r\n\r\n` )
                } {}
                ?? ( tcp_write_all c out ) { T _ → {} F _ → { = ok F } }
            } {}
            ? == r 7 { = ok ( __send c 200 `Cache-Control: private, max-age=60\r\n` ( __body `private` n ) head_req ) } {}
            ? == r 8 { = ok ( __send c 200 `Cache-Control: max-age=60\r\nSet-Cookie: a=1\r\n` ( __body `cookie` n ) head_req ) } {}
            ? == r 10 { = ok ( __send c 200 `Cache-Control: max-age=1, stale-while-revalidate=30\r\nETag: "s"\r\n` ( __body `swr` n ) head_req ) } {}
            ? == r 12 {
                : ( Vec u ) inm2 ( __field b2 hs . h nhdr `if-none-match` )
                : String inms2 ( bytes_to_str inm2 )
                ? != 0 ( nurl_str_eq ( string_data inms2 ) `"n"` ) {
                    = ok ( __send c 304 `Cache-Control: no-cache, max-age=60\r\nETag: "n"\r\n` ( vec_new [u] ) T )
                } { = ok ( __send c 200 `Cache-Control: no-cache, max-age=60\r\nETag: "n"\r\n` ( __body `nocache` n ) head_req ) }
            } {}
            ? == r 11 {
                : ( Vec u ) mid ( vec_new [u] )
                : ~ i q 0
                ~ < q 1000 { ( vec_push [u] mid # u + 48 % q 10 ) = q + q 1 }
                = ok ( __send c 200 `Cache-Control: max-age=60\r\nContent-Type: text/plain\r\n` mid head_req )
            } {}
            ? == r 9 {
                : ( Vec u ) big ( vec_new [u] )
                : ~ i k 0
                ~ < k 300000 { ( vec_push [u] big 98 ) = k + k 1 }
                = ok ( __send c 200 `Cache-Control: max-age=60\r\n` big head_req )
            } {}
        } {
            ? & > . h t_len 5 ( __is_prefix t `/c/k/` ) {
                : i _kn ( atomic_add ( vec_at [Atomic] counts 13 ) 1 )
                : ( Vec u ) kb ( vec_new [u] )
                : ~ i q 0
                ~ < q 4096 { ( vec_push [u] kb 107 ) = q + q 1 }
                = ok ( __send c 200 `Cache-Control: max-age=60\r\n` kb head_req )
            } {
                ? & > . h t_len 7 ( __is_stats t ) {
                    : ~ i which 0
                    : ~ i q 7
                    ~ & < q ( slice_len [u] t ) & >= ( slice_byte t q ) 48 <= ( slice_byte t q ) 57 {
                        = which + * which 10 - ( slice_byte t q ) 48
                        = q + q 1
                    }
                    : i got ? < which ( vec_len [Atomic] counts ) ( atomic_load ( vec_at [Atomic] counts which ) ) -1
                    = ok ( __send c 200 `` ( __body `count` got ) head_req )
                } { = ok ( __send c 404 `` ( vec_new [u] ) head_req ) }
            }
        }
        ? ! ok { ^ v } {}
        ( bytes_drop_front rb bend )
    }
}

@ __hex ( Vec u ) o i n → v {
    : ~ i sh 60
    ~ & > sh 0 == & >> n sh 15 0 { = sh - sh 4 }
    ~ >= sh 0 {
        : i d & >> n sh 15
        ( vec_push [u] o # u ? < d 10 + 48 d + 87 d )
        = sh - sh 4
    }
}

@ __is_prefix ( Slice u ) t s pre → b {
    : ( Slice u ) p ( slice_of_str pre )
    : i n ( slice_len [u] p )
    ? < ( slice_len [u] t ) n { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] t 0 n ) p )
}

@ __is_stats ( Slice u ) t → b {
    : ( Slice u ) p ( slice_of_str `/stats/` )
    : ~ i k 0
    ~ < k 7 {
        ? != ( slice_byte t k ) ( slice_byte p k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ main → i {
    : ArgParser p ( args_new `cache_upstream` `the backend of nproxy's cache test` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 1 { ( nurl_eprintln `usage: cache_upstream PORT` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen_with `127.0.0.1` port ( tcp_listen_opts_default ) ) {
        T x → x
        F e → { ( nurl_eprint `cache_upstream: listen: ` ) ( nurl_eprintln ( net_err_name e ) ) ^ 1 }
    }
    : ( Vec Atomic ) counts ( vec_new [Atomic] )
    : ~ i k 0
    ~ < k 14 { ( vec_push [Atomic] counts ( atomic_new 0 ) ) = k + k 1 }
    ( spawn_owned \ → v {
        ~ T {
            ?? ( tcp_accept_transport l ) {
                T c → {
                    : ( Vec Atomic ) cc ( vec_clone [Atomic] counts )
                    ( spawn_owned \ → v { ( __conn c cc ) } )
                }
                F _ → { ^ v }
            }
        }
    } )
    ( runtime_run )
    ^ 0
}
