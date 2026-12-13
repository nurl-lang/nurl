// tests/support/conformance_origin.nu — the origin behind
// tests/cache_conformance.sh (RFC 9111 conformance through nproxy's
// response cache).
//
//   conformance_origin PORT
//
// A test drives it through the request target alone, so the origin keeps
// no per-test state but counters:
//
//   /t/ID[/anything]?SPEC   a test's resource. SPEC (percent-encoded) is
//                           the responses the origin gives, one per
//                           request to ID, separated by `|`: the n-th
//                           request (counting every method) gets block
//                           n, the last block once the list runs out.
//                           A block is lines (`\n`): its status code, then
//                           header field lines as they are sent. Two
//                           pseudo-fields are checked, not sent:
//                             X-Origin-Expect: name: value
//                               the request carries `name` (lower case)
//                               with this value (whitespace trimmed)
//                             X-Origin-Absent: name
//                               the request carries no `name`
//                           The body is `rN` (N: the request's number)
//                           but for HEAD, 204 and 304.
//   /s/ID                   `count C cond K bad B`: the requests to ID,
//                           those with If-None-Match or If-Modified-Since,
//                           and those that failed a check.
// IDs are 0 to 1023; anything else is a 404.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `../../src/head.nu`

@ __ids → i { ^ 1024 }

@ __hexval i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    ? & >= c 65 <= c 70 { ^ - c 55 } {}
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ^ -1
}

@ __pct_decode ( Slice u ) s → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : i n ( slice_len [u] s )
    : ~ i p 0
    ~ < p n {
        : i c ( slice_byte s p )
        : i hi ? < + p 2 n ( __hexval ( slice_byte s + p 1 ) ) -1
        : i lo ? < + p 2 n ( __hexval ( slice_byte s + p 2 ) ) -1
        ? & & == c 37 >= hi 0 >= lo 0 {
            ( vec_push [u] out # u + * hi 16 lo )
            = p + p 3
        } {
            ( vec_push [u] out # u c )
            = p + p 1
        }
    }
    ^ out
}

@ __ows i c → b { ^ | == c 32 == c 9 }

// v[a..e) with the whitespace around it trimmed.
@ __trim ( Slice u ) v i a0 i e0 → ( Slice u ) {
    : ~ i a a0
    : ~ i e e0
    ~ & < a e ( __ows ( slice_byte v a ) ) { = a + a 1 }
    ~ & > e a ( __ows ( slice_byte v - e 1 ) ) { = e - e 1 }
    ^ ( slice_window [u] v a - e a )
}

// Does v[a..) start with `lit`?
@ __starts ( Slice u ) v i a i e s lit → b {
    : ( Slice u ) l ( slice_of_str lit )
    : i n ( slice_len [u] l )
    ? > n - e a { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte v + a k ) ( slice_byte l k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Every line of request field `name` (lower case), joined by ", ";
// F when there is none.
@ __field ( Slice u ) b ( Vec i ) hs i n s name ( Vec u ) out → b {
    ( vec_clear [u] out )
    : ~ b found F
    : ~ i k 0
    ~ < k n {
        ? ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) name ) {
            ? found { ( bytes_extend_str out `, ` ) } {}
            ( bytes_extend_slice out ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
            = found T
        } {}
        = k + k 1
    }
    ^ found
}

// A decimal number at the start of v[a..e), or -1.
@ __num ( Slice u ) v i a i e → i {
    : ~ i x 0
    : ~ i p a
    ~ & < p e & >= ( slice_byte v p ) 48 <= ( slice_byte v p ) 57 {
        = x + * x 10 - ( slice_byte v p ) 48
        = p + p 1
    }
    ^ ? == p a -1 x
}

// Check one pseudo-field line spec[a..e) against the request; T: it holds.
@ __check ( Slice u ) sp i a i e b expect ( Slice u ) b ( Vec i ) hs i n → b {
    // past `X-Origin-Expect:` / `X-Origin-Absent:` (16 bytes)
    : ~ i p + a 16
    ~ & < p e ( __ows ( slice_byte sp p ) ) { = p + p 1 }
    : i na p
    ~ & < p e != ( slice_byte sp p ) 58 { = p + p 1 }
    : ( Slice u ) name ( __trim sp na p )
    : String names ( bytes_to_str ( slice_to_vec [u] name ) )
    : ( Vec u ) got ( vec_new [u] )
    : b has ( __field b hs n ( string_data names ) got )
    ? ! expect { ^ ! has } {}
    ? ! has { ^ F } {}
    : ( Slice u ) want ( __trim sp + p 1 e )
    : ( Slice u ) gs ( slice_from_vec [u] got )
    ^ ( slice_bytes_eq ( __trim gs 0 ( slice_len [u] gs ) ) want )
}

// The answer to request number `nr` of test `id`, from its SPEC.
// `bad` gets 1 when a check failed.
@ __answer ( Vec u ) out i id i nr ( Slice u ) sp ( Slice u ) b ( Vec i ) hs i n b head_req ( Vec Atomic ) counts → v {
    : i ns ( slice_len [u] sp )
    : ~ i blocks 1
    : ~ i k 0
    ~ < k ns {
        ? == ( slice_byte sp k ) 124 { = blocks + blocks 1 } {}
        = k + k 1
    }
    : i want ? < nr blocks - nr 1 - blocks 1
    : ~ i a 0
    : ~ i seen 0
    ~ < seen want {
        ? == ( slice_byte sp a ) 124 { = seen + seen 1 } {}
        = a + a 1
    }
    : ~ i e a
    ~ & < e ns != ( slice_byte sp e ) 124 { = e + e 1 }
    : ~ i p a
    ~ & < p e != ( slice_byte sp p ) 10 { = p + p 1 }
    : i st0 ( __num sp a p )
    : i status ? < st0 100 200 st0
    ( bytes_extend_str out `HTTP/1.1 ` )
    ( bytes_push_int out status )
    ( bytes_extend_str out ` X\r\n` )
    : ~ b ok T
    ~ < p e {
        = p + p 1
        : i la p
        ~ & < p e != ( slice_byte sp p ) 10 { = p + p 1 }
        ? > p la {
            ? ( __starts sp la p `X-Origin-Expect:` ) {
                ? ! ( __check sp la p T b hs n ) { = ok F } {}
            } {
                ? ( __starts sp la p `X-Origin-Absent:` ) {
                    ? ! ( __check sp la p F b hs n ) { = ok F } {}
                } {
                    ( bytes_extend_slice out ( slice_window [u] sp la - p la ) )
                    ( bytes_extend_str out `\r\n` )
                }
            }
        } {}
    }
    ? ! ok {
        : i _b ( atomic_add ( vec_at [Atomic] counts + * id 3 2 ) 1 )
        : ( Vec u ) msg ( vec_new [u] )
        ( bytes_extend_str msg `conformance_origin: a check failed for test ` )
        ( bytes_push_int msg id )
        ( nurl_eprintln ( string_data ( bytes_to_str msg ) ) )
    } {}
    : b nobody | | head_req == status 204 == status 304
    : ( Vec u ) body ( vec_new [u] )
    ( vec_push [u] body 114 )
    ( bytes_push_int body nr )
    ? ! | == status 204 == status 304 {
        ( bytes_extend_str out `Content-Length: ` )
        ( bytes_push_int out ( vec_len [u] body ) )
        ( bytes_extend_str out `\r\n` )
    } {}
    ( bytes_extend_str out `\r\n` )
    ? ! nobody { ( bytes_extend_bytes out body ) } {}
}

@ __send_simple TcpConn c i status ( Vec u ) body → b {
    : ( Vec u ) out ( vec_new [u] )
    ( bytes_extend_str out `HTTP/1.1 ` )
    ( bytes_push_int out status )
    ( bytes_extend_str out ` X\r\nContent-Length: ` )
    ( bytes_push_int out ( vec_len [u] body ) )
    ( bytes_extend_str out `\r\n\r\n` )
    ( bytes_extend_bytes out body )
    ?? ( tcp_write_all c out ) { T _ → { ^ T } F _ → { ^ F } }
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
        : i tl ( slice_len [u] t )
        : b head_req == . h method ( hd_method_head )
        : b test ( __starts t 0 tl `/t/` )
        : b stats ( __starts t 0 tl `/s/` )
        : i id0 ? | test stats ( __num t 3 tl ) -1
        : i id ? < id0 ( __ids ) id0 -1
        : ~ b ok T
        ? < id 0 {
            = ok ( __send_simple c 404 ( vec_new [u] ) )
        } {
            ? stats {
                : ( Vec u ) body ( vec_new [u] )
                ( bytes_extend_str body `count ` )
                ( bytes_push_int body ( atomic_load ( vec_at [Atomic] counts * id 3 ) ) )
                ( bytes_extend_str body ` cond ` )
                ( bytes_push_int body ( atomic_load ( vec_at [Atomic] counts + * id 3 1 ) ) )
                ( bytes_extend_str body ` bad ` )
                ( bytes_push_int body ( atomic_load ( vec_at [Atomic] counts + * id 3 2 ) ) )
                = ok ( __send_simple c 200 body )
            } {
                : i nr + 1 ( atomic_add ( vec_at [Atomic] counts * id 3 ) 1 )
                : b cond | >= ( hd_find hs ( hd_kind_if_none_match ) ) 0 >= ( hd_find hs ( hd_kind_if_modified_since ) ) 0
                ? cond { : i _c ( atomic_add ( vec_at [Atomic] counts + * id 3 1 ) 1 ) } {}
                : ~ i q 0
                ~ & < q tl != ( slice_byte t q ) 63 { = q + q 1 }
                : ( Vec u ) spec ? < q tl ( __pct_decode ( slice_window [u] t + q 1 - tl + q 1 ) ) ( vec_new [u] )
                : ( Vec u ) out ( vec_new [u] )
                ( __answer out id nr ( slice_from_vec [u] spec ) b2 hs . h nhdr head_req counts )
                ?? ( tcp_write_all c out ) { T _ → {} F _ → { = ok F } }
            }
        }
        ? ! ok { ^ v } {}
        ( bytes_drop_front rb bend )
    }
}

@ main → i {
    : ArgParser p ( args_new `conformance_origin` `the origin of nproxy's RFC 9111 conformance suite` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 1 { ( nurl_eprintln `usage: conformance_origin PORT` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen_with `127.0.0.1` port ( tcp_listen_opts_default ) ) {
        T x → x
        F e → { ( nurl_eprint `conformance_origin: listen: ` ) ( nurl_eprintln ( net_err_name e ) ) ^ 1 }
    }
    : ( Vec Atomic ) counts ( vec_new [Atomic] )
    : ~ i k 0
    ~ < k * 3 ( __ids ) { ( vec_push [Atomic] counts ( atomic_new 0 ) ) = k + k 1 }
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
