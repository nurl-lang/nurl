// packages/nproxy/src/proxy.nu — one request forwarded to an upstream and
// its response streamed back.
//
// The exchange, in the order the bytes move:
//
//   1. The request head is rewritten into `out`: the request line and the
//      end-to-end fields as they came, hop-by-hop fields dropped (RFC 9110
//      §7.6.1), X-Forwarded-For / X-Real-IP / X-Forwarded-Proto set, the
//      body's framing restated. The body bytes that arrived with the head
//      follow it, so a small request leaves in one write.
//   2. A server is picked (round robin or least connections, resting
//      servers passed over) and an idle connection to it reused, or one
//      opened. A reused connection the upstream closed meanwhile is the
//      common failure of a keep-alive pool: if it fails before anything
//      came back and no body has been streamed yet, the request is sent
//      again — on a fresh connection, without counting it against the
//      server. A connect failure counts, and the next server is tried.
//   3. The rest of the body is pumped from the client through `ub`, never
//      gathered: Content-Length bytes, or chunked framing scanned in
//      passing (chunked.nu) so the end is known.
//   4. The response head is read into `ub`, interim 1xx responses
//      skipped, and rewritten into `out` the same way; the body pumped
//      back as it arrives — by length, by chunked framing, or until the
//      upstream closes. A chunked body goes to an HTTP/1.0 client decoded,
//      a read-to-close one to an HTTP/1.1 client in chunks (its end then
//      told from a failure: the last chunk goes only on a clean close).
//   5. The upstream connection goes back to the pool when the response
//      ended where its framing said and nobody asked to close; before it
//      is used again it is checked for a close or stray bytes.
//
// Returns T when the client connection must close afterwards.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `head.nu`
$ `chunked.nu`
$ `config.nu`
$ `upstream.nu`
$ `ctx.nu`
$ `stdlib/ext/tunnel.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/encode.nu`
$ `cache.nu`
$ `proxy_cache.nu`

// ── the request head for the upstream ──────────────────────────────

// F: the head names more fields in Connection than hd_conn_tokens takes.
// `upg`: the request's upgrade goes on (its Upgrade field, and
// `Connection: upgrade`, the one Connection token kept).
@ __px_request_head inout Cx cx ( Slice u ) b ReqHead h Upstream cfg b upg → b {
    : ( Vec i ) hs . cx hs
    : i n . h nhdr
    ? ! ( hd_conn_tokens b hs n . cx cn ) { ^ F } {}
    : ( Vec u ) o . cx out
    ( vec_clear [u] o )
    ( bytes_extend_slice o ( slice_window [u] b . h m_off . h m_len ) )
    ( vec_push [u] o 32 )
    // the target in origin form (an absolute-form one's path and query;
    // its authority goes as Host below)
    : i te + . h t_off . h t_len
    ? & != . h p_off . h t_off | == . h p_off te != ( slice_byte b . h p_off ) 47 { ( vec_push [u] o 47 ) } {}
    ( bytes_extend_slice o ( slice_window [u] b . h p_off - te . h p_off ) )
    ( bytes_extend_str o ` HTTP/1.1\r\n` )
    : ~ i xff -1
    : b traced ( tel_rewrites . cx tel )
    : ~ i k 0
    ~ < k n {
        : i kind ( hd_kind hs k )
        : b listed ( hd_conn_listed b hs . cx cn k )
        // Host is written once below, from the request's authority
        ? | | | ( hd_is_hop_by_hop kind ) & >= kind 10 <= kind 13 listed == kind ( hd_kind_host ) {
            // X-Forwarded-For is rebuilt below, with this hop appended
            // (to what the client sent, unless it named the field as its
            // hop's own)
            ? & == kind 11 ! listed { ? < xff 0 { = xff k } {} } {}
            ? & upg == kind ( hd_kind_upgrade ) {
                ( bytes_extend_str o `Upgrade: ` )
                ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
                ( bytes_extend_str o `\r\n` )
            } {}
        } {
            ? && && traced == kind 0 ( tel_drops . cx tel b hs k ) {} {
                ( bytes_extend_slice o ( slice_window [u] b ( hd_name_off hs k ) ( hd_name_len hs k ) ) )
                ( bytes_extend_str o `: ` )
                ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
                ( bytes_extend_str o `\r\n` )
            }
        }
        = k + k 1
    }
    ? traced { ( tel_head_fields . cx tel o ) } {}
    // the request's authority (an absolute-form target's, else its
    // Host); an HTTP/1.0 request may have none, and HTTP/1.1, which it
    // goes on as, needs one: the upstream's name then, as nginx's
    // $proxy_host (config.nu keeps that a valid host)
    ( bytes_extend_str o `Host: ` )
    ? >= . h host_off 0 {
        ( bytes_extend_slice o ( slice_window [u] b . h host_off . h host_len ) )
    } { ( bytes_extend_slice o ( string_bytes . cfg name ) ) }
    ( bytes_extend_str o `\r\n` )
    ( bytes_extend_str o `X-Real-IP: ` )
    ( bytes_extend_bytes o . cx ip )
    ( bytes_extend_str o `\r\nX-Forwarded-For: ` )
    ? >= xff 0 {
        // every X-Forwarded-For value the client sent, in order
        : ~ i j xff
        ~ < j n {
            ? == ( hd_kind hs j ) 11 {
                ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs j ) ( hd_value_len hs j ) ) )
                ( bytes_extend_str o `, ` )
            } {}
            = j + j 1
        }
    } {}
    ( bytes_extend_bytes o . cx ip )
    ( bytes_extend_str o ? . cx tls `\r\nX-Forwarded-Proto: https\r\n` `\r\nX-Forwarded-Proto: http\r\n` )
    ? upg { ( bytes_extend_str o `Connection: upgrade\r\n` ) } {}
    ? . h chunked { ( bytes_extend_str o `Transfer-Encoding: chunked\r\n` ) } {
        ? >= . h clen 0 {
            ( bytes_extend_str o `Content-Length: ` )
            ( bytes_push_int o . h clen )
            ( bytes_extend_str o `\r\n` )
        } {}
    }
    ( bytes_extend_str o `\r\n` )
    ^ T
}

// ── the response head for the client ───────────────────────────────

// What the response's body framing is.
@ px_body_none → i { ^ 0 }

@ px_body_length → i { ^ 1 }

@ px_body_chunked → i { ^ 2 }

@ px_body_close → i { ^ 3 }

// `recode`: 0 the body goes as it came, 1 decoded (chunked framing an
// HTTP/1.0 client cannot read), 2 framed in chunks (a close-delimited
// body to an HTTP/1.1 client: the last chunk then tells its end from a
// failure, and the connection can stay open). `cx.cn` holds the head's
// Connection names (hd_conn_tokens).
@ __px_response_head inout Cx cx ( Slice u ) b RespHead r i framing i recode b close b client10 → v {
    : b switching == . r status 101
    : ( Vec i ) hs . cx uhs
    : i n . r nhdr
    : ( Vec u ) o . cx out
    ( vec_clear [u] o )
    // status line: always HTTP/1.1 from here, the upstream's code and
    // reason phrase as sent
    ( bytes_extend_str o `HTTP/1.1` )
    : ~ i e 8
    ~ != ( slice_byte b e ) 13 { = e + e 1 }
    ( bytes_extend_slice o ( slice_window [u] b 8 - e 8 ) )
    // `HTTP/1.1 204` with no reason is read, but the SP after the code
    // is the grammar's (RFC 9112 4)
    ? == e 12 { ( vec_push [u] o 32 ) } {}
    ( bytes_extend_str o `\r\n` )
    : ~ i k 0
    ~ < k n {
        : i kind ( hd_kind hs k )
        // a switch's Upgrade names the protocol taken up: it goes on
        ? | ! | ( hd_is_hop_by_hop kind ) ( hd_conn_listed b hs . cx cn k ) & switching == kind ( hd_kind_upgrade ) {
            ( bytes_extend_slice o ( slice_window [u] b ( hd_name_off hs k ) ( hd_name_len hs k ) ) )
            ( bytes_extend_str o `: ` )
            ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
            ( bytes_extend_str o `\r\n` )
        } {}
        = k + k 1
    }
    ? switching {
        ( bytes_extend_str o `Connection: upgrade\r\n\r\n` )
        ^
    } {}
    ( bytes_extend_bytes o . cx altsvc )
    ? == framing 1 {
        ( bytes_extend_str o `Content-Length: ` )
        ( bytes_push_int o . r clen )
        ( bytes_extend_str o `\r\n` )
    } {}
    // chunked as it came, or chunked by this hop; an HTTP/1.0 client gets
    // the data alone and the connection's end ends it
    ? | & == framing 2 == recode 0 == recode 2 { ( bytes_extend_str o `Transfer-Encoding: chunked\r\n` ) } {}
    ? close { ( bytes_extend_str o `Connection: close\r\n` ) } {
        ? client10 { ( bytes_extend_str o `Connection: keep-alive\r\n` ) } {}
    }
    ( bytes_extend_str o `\r\n` )
}

// A chunk's size line: `n` in hex, CRLF.
@ __px_chunk_head ( Vec u ) o i n → v {
    : ~ i sh 60
    ~ & > sh 0 == & >> n sh 15 0 { = sh - sh 4 }
    ~ >= sh 0 {
        : i d & >> n sh 15
        ( vec_push [u] o # u ? < d 10 + 48 d + 87 d )
        = sh - sh 4
    }
    ( bytes_extend_str o `\r\n` )
}

// ── pumping ────────────────────────────────────────────────────────

// Pump `left` request-body bytes from the client to the upstream.
@ __px_pump_len inout Cx cx TcpConn up i left → b {
    : ~ i rest left
    : ( Vec u ) ub . cx ub
    : ~ i ask ( cx_ub_first )
    ~ > rest 0 {
        ( vec_clear [u] ub )
        : i want ? < rest ask rest ask
        ?? ( cx_read_ub cx want ) { T _ → {} F _ → { ^ F } }
        = ask ( cx_ub_next want ( vec_len [u] ub ) )
        = rest - rest ( vec_len [u] ub )
        ?? ( tcp_write_all up ub ) { T _ → {} F _ → { ^ F } }
    }
    ^ T
}

// Pump a chunked request body to its end; bytes read past it (a pipelined
// request) go back to `rb`. -1: the client failed, -2: framing error,
// -3: the upstream failed, -4: more data than `max` (0: no limit), 0 done.
@ __px_pump_chunked inout Cx cx ( Vec u ) rb TcpConn up inout ChunkScan cs i max → i {
    : ( Vec u ) ub . cx ub
    : ~ i ask ( cx_ub_first )
    ~ T {
        ( vec_clear [u] ub )
        ?? ( cx_read_ub cx ask ) { T _ → {} F _ → { ^ -1 } }
        = ask ( cx_ub_next ask ( vec_len [u] ub ) )
        : ( Slice u ) s ( slice_from_vec [u] ub )
        // (`cx.out` is not written to: only the framing is checked)
        : i r ( ck_scan_into cs s 0 F . cx out )
        ? == r -2 { ^ -2 } {}
        ? & > max 0 > . cs data max { ^ -4 } {}
        ? >= r 0 {
            : i got ( slice_len [u] s )
            ? < r got { ( bytes_extend_slice rb ( slice_window [u] s r - got r ) ) } {}
            ( vec_truncate [u] ub r )
            ?? ( tcp_write_all up ub ) { T _ → { ^ 0 } F _ → { ^ -3 } }
        } {}
        ?? ( tcp_write_all up ub ) { T _ → {} F _ → { ^ -3 } }
    }
    ^ -1
}

// Read a response head from `up` into `ub`. The head's end, or -1 when
// the upstream closed before sending anything, -2 when it closed or
// failed mid-head, -3 on a timeout, -4 when the head is too large.
@ __px_read_head inout Cx cx TcpConn up → i {
    : ( Vec u ) ub . cx ub
    : ~ i scanned 0
    : ~ i ask ( cx_ub_first )
    ~ T {
        : i have ( vec_len [u] ub )
        ? > have 0 {
            : i end ( hd_find_end ( slice_from_vec [u] ub ) scanned )
            ? >= end 0 { ^ end } {}
            = scanned ? > have 3 - have 3 0
        } {}
        : i room - ( cx_ub_cap ) have
        ? <= room 0 { ^ -4 } {}
        : i want ? < room ask room ask
        = ask ( cx_ub_next ask ask )
        ?? ( tcp_read_into up ub want ) {
            T _ → {}
            F e → {
                ? ( net_is_timeout e ) { ^ -3 } {}
                ^ ? == have 0 -1 -2
            }
        }
    }
    ^ -2
}

// ── the exchange ───────────────────────────────────────────────────

// Write `out` to `up`. F: it failed.
@ __px_send TcpConn up ( Vec u ) o → b {
    ?? ( tcp_write_all up o ) { T _ → { ^ T } F _ → { ^ F } }
}

// A pooled connection to server `k` with nothing to read on it. One with
// bytes waiting (an answer nobody asked for, which the next request would
// take for its own) or closed by the upstream is dropped and the next one
// looked at; F when none is left. (One non-blocking read: it finds a
// close before a request is sent on it, too.)
@ __px_idle inout Cx cx UpRt u i k i max_idle i now → ?TcpConn {
    : ( Vec u ) ub . cx ub
    ~ T {
        : TcpConn c ?? ( up_take_idle u k max_idle now ) { T x → x F → { ^ @ ?TcpConn { F } } }
        ( vec_clear [u] ub )
        ?? ( tcp_try_read_into c ub 1 ) {
            T got → { ? == got 0 { ^ @ ?TcpConn { T c } } {} }
            F _ → {}
        }
    }
    ^ @ ?TcpConn { F }
}

// More body than the configuration allows (0: no limit).
@ px_too_big Rt rt ReqHead h → b {
    : i mx . . rt cfg max_body
    ^ & > mx 0 > . h clen mx
}

// May this request's upgrade go on? It asked for one (Connection:
// upgrade, an Upgrade field), its location lets upgrades through, and it
// is not `h2c` — this hop's own switch, never an upstream's.
@ __px_upgrade_ok ( Slice u ) b ( Vec i ) hs ReqHead h b ws → b {
    ? ! & ws . h upgrade { ^ F } {}
    : ~ i k 0
    ~ < k . h nhdr {
        // every protocol the field offers: `websocket, h2c` names h2c too
        ? & == ( hd_kind hs k ) ( hd_kind_upgrade ) ( __px_list_has b ( hd_value_off hs k ) ( hd_value_len hs k ) `h2c` ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Does the comma-separated list at `b[off, off + len)` name protocol `p`
// (its name, case aside, with or without a `/version`)?
@ __px_list_has ( Slice u ) b i off i len s p → b {
    : i pn ( nurl_str_len p )
    : i e + off len
    : ~ i k off
    ~ < k e {
        // one item: spaces off both ends
        ~ & < k e | == ( slice_byte b k ) 32 == ( slice_byte b k ) 9 { = k + k 1 }
        : i s0 k
        ~ & < k e != ( slice_byte b k ) 44 { = k + k 1 }
        : ~ i s1 k
        ~ & > s1 s0 | == ( slice_byte b - s1 1 ) 32 == ( slice_byte b - s1 1 ) 9 { = s1 - s1 1 }
        // the name: up to a `/`
        : ~ i ne s0
        ~ & < ne s1 != ( slice_byte b ne ) 47 { = ne + ne 1 }
        ? & == - ne s0 pn ( hd_ci_eq b s0 pn p ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The request's Upgrade value (what the switch may take up), copied.
@ __px_offer ( Slice u ) b ( Vec i ) hs i n → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    : ~ i k 0
    ~ < k n {
        ? == ( hd_kind hs k ) ( hd_kind_upgrade ) {
            ? > ( vec_len [u] o ) 0 { ( vec_push [u] o 44 ) } {}
            ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
        } {}
        = k + k 1
    }
    ^ o
}

// Does the switch's Upgrade take up only what was offered (RFC 9110
// §7.8: the server names the protocol it switches to, from the client's
// list)? Each protocol it names must be in `offer`, exactly, case aside.
@ __px_switch_offered ( Vec u ) offer ( Slice u ) b ( Vec i ) hs i n → b {
    : ( Slice u ) ob ( slice_from_vec [u] offer )
    : i olen ( vec_len [u] offer )
    : ~ b named F
    : ~ i k 0
    ~ < k n {
        ? == ( hd_kind hs k ) ( hd_kind_upgrade ) {
            : i vo ( hd_value_off hs k )
            : i ve + vo ( hd_value_len hs k )
            : ~ i j vo
            ~ < j ve {
                ~ & < j ve | == ( slice_byte b j ) 32 == ( slice_byte b j ) 9 { = j + j 1 }
                : i s0 j
                ~ & < j ve != ( slice_byte b j ) 44 { = j + j 1 }
                : ~ i s1 j
                ~ & > s1 s0 | == ( slice_byte b - s1 1 ) 32 == ( slice_byte b - s1 1 ) 9 { = s1 - s1 1 }
                ? > s1 s0 {
                    ? ! ( __px_list_item ob olen b s0 - s1 s0 ) { ^ F } {}
                    = named T
                } {}
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ^ named
}

// A field's value, by its lower-case name, copied ("" when absent).
@ __px_field ( Slice u ) b ( Vec i ) hs i n s name → ( Vec u ) {
    : i nl ( nurl_str_len name )
    : ~ i k 0
    ~ < k n {
        ? & == ( hd_name_len hs k ) nl ( hd_ci_eq b ( hd_name_off hs k ) nl name ) {
            ^ ( slice_to_vec [u] ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
        } {}
        = k + k 1
    }
    ^ ( vec_new [u] )
}

// Does the switch's Sec-WebSocket-Accept answer `key` (RFC 6455 §4.2.2:
// base64 of SHA-1 over the key and the GUID)? A stream's client never
// sees the field (its handshake is the 200), so nproxy checks it there.
@ __px_ws_accept_ok ( Vec u ) key ( Slice u ) b ( Vec i ) hs i n → b {
    // exactly one (RFC 6455 §11.3.3)
    : ~ i count 0
    : ~ i k 0
    ~ < k n {
        ? & == ( hd_name_len hs k ) 20 ( hd_ci_eq b ( hd_name_off hs k ) 20 `sec-websocket-accept` ) { = count + count 1 } {}
        = k + k 1
    }
    ? != count 1 { ^ F } {}
    : ( Vec u ) got ( __px_field b hs n `sec-websocket-accept` )
    : ( Vec u ) input ( vec_clone [u] key )
    ( bytes_extend_str input `258EAFA5-E914-47DA-95CA-C5AB0DC85B11` )
    : String want ( b64_encode_vec ( sha1_bytes input ) )
    ^ ( slice_bytes_eq ( slice_from_vec [u] got ) ( string_bytes want ) )
}

// Is `b[at, at + n)` an item of the list `ob[0, olen)`, case aside?
@ __px_list_item ( Slice u ) ob i olen ( Slice u ) b i at i n → b {
    : ~ i k 0
    ~ < k olen {
        ~ & < k olen | == ( slice_byte ob k ) 32 == ( slice_byte ob k ) 9 { = k + k 1 }
        : i s0 k
        ~ & < k olen != ( slice_byte ob k ) 44 { = k + k 1 }
        : ~ i s1 k
        ~ & > s1 s0 | == ( slice_byte ob - s1 1 ) 32 == ( slice_byte ob - s1 1 ) 9 { = s1 - s1 1 }
        ? == - s1 s0 n {
            : ~ b same T
            : ~ i q 0
            ~ & same < q n {
                : ~ i x ( slice_byte ob + s0 q )
                : ~ i y ( slice_byte b + at q )
                ? & >= x 65 <= x 90 { = x + x 32 } {}
                ? & >= y 65 <= y 90 { = y + y 32 } {}
                = same == x y
                = q + q 1
            }
            ? same { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// `ui`: the location's upstream group; `ws`: the location passes an
// upgrade (a WebSocket) on. (A Content-Length over the body limit was
// answered before this, serve.nu.)
@ px_handle Rt rt inout Cx cx ( Vec u ) rb ReqHead h i ui i ci b ws → b {
    : Upstream cfg ( vec_at [Upstream] . . rt cfg upstreams ui )
    : UpRt u ( vec_at [UpRt] . rt ups ui )
    : i mx . . rt cfg max_body
    // a HEAD request's answers, the generated ones too, have no body
    : b ho == . h method ( hd_method_head )

    // The body bytes that came with the head.
    : ~ ChunkScan cs ( ck_new )
    : i hl . h len
    : ~ i have - ( vec_len [u] rb ) hl
    : ~ i body_left 0
    : ~ b body_done T
    ? >= . h clen 0 {
        ? > have . h clen { = have . h clen } {}
        = body_left - . h clen have
        = body_done == body_left 0
    } {
        ? . h chunked {
            : i r ( ck_scan_into cs ( slice_from_vec [u] rb ) hl F . cx out )
            ? == r -2 {
                ( sv_simple cx 400 `` `` T ho )
                ^ T
            } {}
            ? & > mx 0 > . cs data mx {
                ( sv_simple cx 413 `` `` T ho )
                ^ T
            } {}
            ? >= r 0 { = have - r hl } { = body_done F }
        } { = have 0 }
    }
    : ( Slice u ) rbs ( slice_from_vec [u] rb )
    : b upg ( __px_upgrade_ok rbs . cx hs h ws )
    // A stream's upgrade is an extended CONNECT: one that cannot go on
    // (`:protocol h2c`) is refused, as any 2xx would tell the client a
    // tunnel opened. (On HTTP/1.1 the request goes on without it.)
    ? & & ! upg != . cx proto 1 . h upgrade {
        ( sv_simple cx 501 `` `` T ho )
        ^ T
    } {}
    : ( Vec u ) offer ? upg ( __px_offer rbs . cx hs . h nhdr ) ( vec_new [u] )
    // a stream's WebSocket key is nproxy's own (h2.nu): its answer is
    // checked here, as the stream's client cannot
    : ( Vec u ) wskey ? & upg != . cx proto 1 ( __px_field rbs . cx hs . h nhdr `sec-websocket-key` ) ( vec_new [u] )
    // The response cache (proxy_cache.nu): a GET or HEAD with no body
    // may be answered from it, and one that misses may fill it.
    : ~ CFill fl ( pc_none )
    : ~ ? CFillD od @ ?CFillD { F }
    ? & & & >= ci 0 ! upg | == . h method ( hd_method_get ) ho & body_done == have 0 {
        = od @ ?CFillD { T ( pc_data_new ) }
        : i pl ( pc_lookup rt cx rbs h ci fl od ho )
        ? > pl 0 {
            ? > pl 2 { ( __px_bg_refresh rt cx rbs h cfg u ci fl od ) } {}
            ( bytes_drop_front rb hl )
            ^ | == pl 2 == pl 4
        } {}
    } {}
    // (whatever this request does with its key, the busy mark it took
    // goes when it is done: CGuard_drop)
    : CGuard _cg ( pc_guard rt fl od )
    // a change through an unsafe method — any but the known safe ones, a
    // method whose safety is not known (PROPPATCH) included — makes the
    // key's entries stale (RFC 9111 §4.4)
    // (when its final response head comes: __px_response, pc_invalidate)
    : i mt0 . h method
    : b unsafe_m & >= ci 0 ! | | | == mt0 ( hd_method_get ) == mt0 ( hd_method_head ) == mt0 ( hd_method_options ) == mt0 ( hd_method_trace )
    ? unsafe_m {
        = od @ ?CFillD { T ( pc_data_new ) }
        ?? od { T d → { ( ch_key . cx tls rbs h . d key ) } F → {} }
        = . fl inval T
        = . fl ci ci
    } {}
    ? ! ( __px_request_head cx rbs h cfg upg ) {
        ( sv_simple cx 400 `` `` T ho )
        ^ T
    } {}
    ? . fl reval {
        = . fl reqlen - ( vec_len [u] . cx out ) 2
        ( pc_add_validators . cx out od )
    } {}
    ( bytes_extend_slice . cx out ( slice_window [u] rbs hl have ) )
    // what the head and the body bytes used of `rb` is spent
    ( bytes_drop_front rb + hl have )
    ? & . h expect100 ! body_done {
        ? ( cx_write_str cx `HTTP/1.1 100 Continue\r\n\r\n` ) {} { ^ T }
    } {}

    // Pick, connect, send; retry what may be retried: a request whose
    // bytes are all still at hand (no body streamed yet) and whose method
    // is idempotent (RFC 9110 9.2.2) — for any other, the upstream may
    // have acted on it before it failed.
    : i mt . h method
    : b idem & != mt ( hd_method_post ) & != mt ( hd_method_patch ) & != mt ( hd_method_connect ) != mt ( hd_method_other )
    : ~ i tried 0
    : ~ i attempts 0
    : i max_attempts + + ( vec_len [UpServer] . cfg servers ) . cfg keepalive 1
    : ~ i k -1
    : ~ b streamed F
    ~ T {
        = attempts + attempts 1
        ? > attempts max_attempts {
            ( __px_fail cx fl od 502 ho )
            ^ T
        } {}
        // the time now, not the request's start: an attempt may follow
        // one that waited out a timeout
        : i now ( monotonic_ms )
        = k ( up_pick u cfg tried now )
        ? < k 0 {
            ( __px_fail cx fl od 502 ho )
            ^ T
        } {}
        : UpServer srv ( vec_at [UpServer] . cfg servers k )
        ? ( tel_on ) { ( tel_ask . cx tel . cx out srv attempts ) } {}
        : ~ b reused T
        : TcpConn up ?? ( __px_idle cx u k . cfg keepalive_ms now ) {
            T c → c
            F → {
                = reused F
                ?? ( tcp_connect_timeout ( string_data . srv host ) . srv port . cfg connect_ms ) {
                    T c → c
                    F _ → {
                        ? ( tel_on ) { ( tel_unanswered . cx tel `connect` ) } {}
                        ( up_failed u cfg k ( monotonic_ms ) )
                        = tried | tried ( up_bit k )
                        continue
                    }
                }
            }
        }
        ? ! reused { ( tcp_set_timeout up . cfg read_ms ) } {}
        ( up_begin u k )
        // (when the request went: the stored response's age counts the
        // whole exchange, RFC 9111 §4.2.3)
        = . fl req_time ( now_seconds )
        ? ! ( __px_send up . cx out ) {
            ? ( tel_on ) { ( tel_unanswered . cx tel `send` ) } {}
            ( up_end u k )
            ? ! reused {
                ( up_failed u cfg k ( monotonic_ms ) )
                = tried | tried ( up_bit k )
            } {}
            // how much of the request got out before the failure is not
            // known: only one that may be repeated goes again
            ? ! idem {
                ( __px_fail cx fl od 502 ho )
                ^ T
            } {}
            continue
        } {}
        // the rest of the body: from here on nothing can be resent
        ? ! body_done {
            : b ok ? . h chunked {
                : i pr ( __px_pump_chunked cx rb up cs mx )
                ? | == pr -2 == pr -4 {
                    ? ( tel_on ) { ( tel_unanswered . cx tel `request_body` ) } {}
                    // the upstream connection, with half a body sent on
                    // it, goes with this scope
                    ( up_end u k )
                    ( sv_simple cx ? == pr -2 400 413 `` `` T ho )
                    ^ T
                } {}
                == pr 0
            } ( __px_pump_len cx up body_left )
            ? ! ok {
                ? ( tel_on ) { ( tel_unanswered . cx tel `request_body` ) } {}
                ( up_end u k )
                ( __px_fail cx fl od 502 ho )
                ^ T
            } {}
            = body_done T
            = streamed T
        } {}
        ( vec_clear [u] . cx ub )
        : i got ( __px_read_head cx up )
        ? >= got 0 {
            : i r ( __px_response rt cx up h got rb upg offer wskey fl od )
            ? ( tel_on ) { ( tel_answered . cx tel ) } {}
            ( up_end u k )
            ? != & r 8 0 {
                // the stale entry could not be validated: the request again,
                // as it came (the validators taken back out); its answer fills
                ( vec_truncate [u] . cx out . fl reqlen )
                ( bytes_extend_str . cx out `\r\n` )
                = . fl reval F
                = . fl refuse F
                = . fl has_old F
                continue
            } {}
            // a broken response counts against the server, as a failed
            // connect does (a client that went away does not)
            ? != & r 4 0 { ( up_failed u cfg k ( monotonic_ms ) ) } {}
            ? != & r 2 0 {
                ( up_ok u k )
                ( up_put_idle u k . cfg keepalive up ( monotonic_ms ) )
            } {}
            ^ != & r 1 0
        } {
            ? ( tel_on ) { ( tel_unanswered . cx tel ? == got -1 `closed` ? == got -3 `timeout` `protocol` ) } {}
            ( up_end u k )
            : b again & idem ! streamed
            ? & & == got -1 reused again {
                // a pooled connection the upstream had closed: once more,
                // on a fresh one, without blaming the server
                continue
            } {}
            ( up_failed u cfg k ( monotonic_ms ) )
            ? | == got -3 == got -4 {
                ( __px_fail cx fl od ? == got -3 504 502 ho )
                ^ T
            } {}
            ? == got -2 {
                ( __px_fail cx fl od 502 ho )
                ^ T
            } {}
            // closed before a byte, on a fresh connection: the next
            // server, if this one may be asked again
            ? ! again {
                ( __px_fail cx fl od 502 ho )
                ^ T
            } {}
            = tried | tried ( up_bit k )
        }
    }
    ^ T
}

// A stale entry answered within stale-while-revalidate: its
// revalidation, on a fiber of its own (pc_bg_fetch), with the request's
// head as it would go up, the entry's validators, and Connection: close.
// When that cannot start, the key's busy mark goes now.
@ __px_bg_refresh Rt rt inout Cx cx ( Slice u ) b ReqHead h Upstream cfg UpRt u i ci CFill fl ? CFillD od → v {
    : i k ( up_pick u cfg 0 ( monotonic_ms ) )
    ? | < k 0 ! ( __px_request_head cx b h cfg F ) {
        : CGuard _g ( pc_guard rt fl od )
        ^
    } {}
    ( pc_add_validators . cx out od )
    : ( Vec u ) req ( vec_new [u] )
    ( bytes_extend_slice req ( slice_window [u] ( slice_from_vec [u] . cx out ) 0 - ( vec_len [u] . cx out ) 2 ) )
    ( bytes_extend_str req `Connection: close\r\n\r\n` )
    : UpServer srv ( vec_at [UpServer] . cfg servers k )
    : String host ( string_clone . srv host )
    : i port . srv port
    : i cms . cfg connect_ms
    : i rms . cfg read_ms
    : Cache c ( pc_cache_share rt ci )
    : CFill f2 fl
    ( spawn \ → v { ( pc_bg_fetch c host port cms rms req f2 od ) } )
}

// An upstream failure, answered with the request's stale entry where
// stale-if-error allows (RFC 5861 §4), else with `code`.
@ __px_fail inout Cx cx CFill fl ? CFillD od i code b ho → v {
    ? ( pc_stale_on_error cx fl od ho ) {} { : b _w ( sv_simple cx code `` `` T ho ) }
}

// The response: head rewritten, body pumped. Returns bit 1 when the
// client connection must close, bit 2 when the upstream connection may
// carry another request. `upg`: the request's upgrade went on, and a
// `101` joins the two connections into a tunnel, with `rb` — what the
// client sent past its head — first.
// `offer`: the protocols the upgrade offered (its Upgrade value).
// `wskey`: the WebSocket key a stream's upgrade carried (nproxy's own), or "".
@ __px_response Rt rt inout Cx cx TcpConn up ReqHead h i end0 ( Vec u ) rb b upg ( Vec u ) offer ( Vec u ) wskey inout CFill fl ? CFillD od → i {
    : ~ i end end0
    : b head_req == . h method ( hd_method_head )
    // interim responses (100, 103) are not forwarded
    : ~ RespHead r @ RespHead { 0 0 0 -1 F F F 0 F }
    ~ T {
        : ( Slice u ) b ( slice_from_vec [u] . cx ub )
        ?? ( hd_parse_response b end . cx uhs ) {
            T x → { = r x }
            F _ → {
                ( sv_simple cx 502 `` `` T head_req )
                ^ 5
            }
        }
        ? | >= . r status 200 == . r status 101 { = . . cx tel up_status . r status break } {}
        ( bytes_drop_front . cx ub end )
        : i got ( __px_read_head cx up )
        ? < got 0 {
            ( sv_simple cx ? == got -3 504 502 `` `` T head_req )
            ^ 5
        } {}
        = end got
    }
    // A switch: the upgrade the client asked for, taken up. Any other
    // `101` — one nobody asked for, or with no protocol named — is a
    // broken upstream.
    ? == . r status 101 {
        // …and one that takes up a protocol the client did not offer
        ? | ! & upg . r upgrade ! ( __px_switch_offered offer ( slice_from_vec [u] . cx ub ) . cx uhs . r nhdr ) {
            ( sv_simple cx 502 `` `` T head_req )
            ^ 5
        } {}
        // …and, for a stream's WebSocket, one whose accept is not the key's
        ? & > ( vec_len [u] wskey ) 0 ! ( __px_ws_accept_ok wskey ( slice_from_vec [u] . cx ub ) . cx uhs . r nhdr ) {
            ( sv_simple cx 502 `` `` T head_req )
            ^ 5
        } {}
        ^ ( __px_switch cx up r end rb . . rt cfg ws_idle_ms . rt drain )
    } {}
    // a stream's extended CONNECT is answered by a 2xx only when its
    // tunnel opens: an upstream that took the upgrade for a plain request
    // is a broken one
    ? & & upg != . cx proto 1 & >= . r status 200 < . r status 300 {
        ( sv_simple cx 502 `` `` T head_req )
        ^ 5
    } {}
    // A revalidation the upstream answered "not modified": the stale
    // entry, refreshed, answers (RFC 9111 §4.3.4).
    ? & . fl reval == . r status 304 {
        : CEntry e ( pc_refresh ( vec_at [Cache] . rt caches . fl ci ) fl od ( slice_from_vec [u] . cx ub ) r . cx uhs )
        // a 304 that did not validate the stale entry: px_handle asks again
        // without the validators (bit 8)
        ? . fl refuse { ^ 8 } {}
        : i age ( cache_age . e date . e age_value . e req_time . e resp_time ( now_seconds ) )
        : b keep_up & ! . r close == ( vec_len [u] . cx ub ) end
        ? ( pc_serve cx e age F head_req . h close ) { ^ ( __px_bits . h close keep_up ) } { ^ 1 }
    } {}
    // a server error, answered with the stale entry where stale-if-error
    // allows (its body is not read: the upstream connection goes)
    ? & . fl has_old | | | == . r status 500 == . r status 502 == . r status 503 == . r status 504 {
        ? ( pc_stale_on_error cx fl od head_req ) { ^ 1 } {}
    } {}
    : b no_body | | head_req == . r status 204 == . r status 304
    ? < . r status 400 { ( pc_invalidate rt fl od ) } {}
    // a body in a transfer coding nproxy does not decode; one with no
    // body may name it (a HEAD's, a 304's: RFC 9112 §6.1)
    ? & . r te_other ! no_body {
        ( sv_simple cx 502 `` `` T head_req )
        ^ 5
    } {}
    : i framing ? no_body 0 ? . r chunked 2 ? >= . r clen 0 1 3
    : b client10 == . h minor 0
    : i recode ? & client10 == framing 2 1 ? & ! client10 == framing 3 2 0
    // an HTTP/1.0 client knows a body of no stated length has ended only
    // by the connection's end
    : b close | . h close & client10 | == framing 2 == framing 3
    : ~ b reuse & ! . r close != framing 3
    : ( Slice u ) hb ( slice_from_vec [u] . cx ub )
    ? ! ( hd_conn_tokens hb . cx uhs . r nhdr . cx cn ) {
        ( sv_simple cx 502 `` `` T head_req )
        ^ 5
    } {}
    ( __px_response_head cx hb r framing recode close client10 )
    ? . fl on {
        : b keeping ? . fl fill ( pc_consider ( vec_at [Cache] . rt caches . fl ci ) fl od hb r . cx uhs . cx cn ) F
        // (`stored` is not said: the store happens once the body has all
        // come, which this head goes out before — RFC 9211 §2.6)
        : b _k keeping
        ( __px_cache_status . cx out fl F )
    } {}
    = . cx status . r status
    // body bytes that came with the head, after it in `out`
    : ( Vec u ) ub . cx ub
    : ( Vec u ) o . cx out
    : i hl ( vec_len [u] o )
    : i have - ( vec_len [u] ub ) end
    : ~ i left 0
    : ~ ChunkScan cs ( ck_new )
    : ~ b done T
    ? == framing 1 {
        : i take ? > have . r clen . r clen have
        ? > have . r clen { = reuse F } {}
        = left - . r clen take
        = done == left 0
        ( bytes_extend_slice o ( slice_window [u] ( slice_from_vec [u] ub ) end take ) )
        ( pc_tee fl od ( slice_window [u] ( slice_from_vec [u] ub ) end take ) F )
    } {}
    ? == framing 2 {
        : i e ( ck_scan_into cs ( slice_from_vec [u] ub ) end == recode 1 o )
        ? == e -2 {
            // nothing has gone to the client yet: it is told
            ( sv_simple cx 502 `` `` T head_req )
            ^ 5
        } {}
        : i upto ? >= e 0 e ( vec_len [u] ub )
        ( pc_tee fl od ( slice_window [u] ( slice_from_vec [u] ub ) end - upto end ) T )
        ? == recode 0 { ( bytes_extend_slice o ( slice_window [u] ( slice_from_vec [u] ub ) end - upto end ) ) } {}
        ? < upto ( vec_len [u] ub ) { = reuse F } {}
        = done >= e 0
    } {}
    ? == framing 3 {
        ? & > have 0 == recode 2 { ( __px_chunk_head o have ) } {}
        ( bytes_extend_slice o ( slice_window [u] ( slice_from_vec [u] ub ) end have ) )
        ( pc_tee fl od ( slice_window [u] ( slice_from_vec [u] ub ) end have ) F )
        ? & > have 0 == recode 2 { ( bytes_extend_str o `\r\n` ) } {}
        = done F
    } {}
    ? == framing 0 { ? > have 0 { = reuse F } {} } {}
    = . cx sent - ( vec_len [u] o ) hl
    ? ( cx_write cx o ) {} { ^ 1 }
    ? done {
        ( __px_cache_done rt fl od )
        ^ ( __px_bits close reuse )
    } {}
    // the rest of the body
    : ~ i ask ( cx_ub_first )
    ~ T {
        ( vec_clear [u] ub )
        : i want ? & == framing 1 < left ask left ask
        ?? ( tcp_read_into up ub want ) {
            T _ → {}
            F e → {
                // The upstream's close ends a close-delimited body: an
                // HTTP/1.1 client is told so by the last chunk. A timeout
                // or any other failure leaves the body unterminated and
                // the client connection closed — a truncated body is never
                // passed off as a whole one.
                : b eof ?? e { NetClosed → T _ → F }
                ? & eof == recode 2 {
                    ( __px_cache_done rt fl od )
                    ? ( cx_write_str cx `0\r\n\r\n` ) { ^ ( __px_bits close F ) } { ^ 1 }
                } {}
                // only a close-delimited body ends by a close
                ? & eof == framing 3 {
                    ( __px_cache_done rt fl od )
                    ^ 1
                } {}
                ^ 5
            }
        }
        : i n ( vec_len [u] ub )
        ( pc_tee fl od ( slice_from_vec [u] ub ) == framing 2 )
        = ask ( cx_ub_next want n )
        : ~ b fin F
        ? == framing 1 {
            = left - left n
            = fin == left 0
        } {}
        ? == recode 0 {
            ? == framing 2 {
                : i e ( ck_scan_into cs ( slice_from_vec [u] ub ) 0 F o )
                ? == e -2 { ^ 5 } {}
                ? >= e 0 {
                    ? < e n { = reuse F ( vec_truncate [u] ub e ) } {}
                    = fin T
                } {}
            } {}
            ? ( cx_write cx ub ) {} { ^ 1 }
            = . cx sent + . cx sent ( vec_len [u] ub )
        } {
            ( vec_clear [u] o )
            ? == recode 1 {
                : i e ( ck_scan_into cs ( slice_from_vec [u] ub ) 0 T o )
                ? == e -2 { ^ 5 } {}
                ? >= e 0 {
                    ? < e n { = reuse F } {}
                    = fin T
                } {}
            } {
                ( __px_chunk_head o n )
                ( bytes_extend_bytes o ub )
                ( bytes_extend_str o `\r\n` )
            }
            ? > ( vec_len [u] o ) 0 {
                ? ( cx_write cx o ) {} { ^ 1 }
            } {}
            = . cx sent + . cx sent ( vec_len [u] o )
        }
        ? fin {
            ( __px_cache_done rt fl od )
            ^ ( __px_bits close reuse )
        } {}
    }
    ^ 1
}

// The kept body has all come: into the zone.
@ __px_cache_done Rt rt inout CFill fl ? CFillD od → v {
    ? . fl keep { ( pc_finish ( vec_at [Cache] . rt caches . fl ci ) fl od ) } {}
    ? . fl retire { ( pc_retire_late ( vec_at [Cache] . rt caches . fl ci ) fl od ) } {}
}

// Cache-Status on a forwarded response (RFC 9211 §2.2): why it went to
// the upstream, and whether it is being stored. `o` ends with the head's
// blank line.
@ __px_cache_status ( Vec u ) o CFill fl b stored → v {
    ( vec_truncate [u] o - ( vec_len [u] o ) 2 )
    ( bytes_extend_str o `Cache-Status: ` )
    : s fwd ? . fl has_old `stale` ? . fl fill `uri-miss` `bypass`
    ( cache_status_fwd o `nproxy` fwd stored F )
    ( bytes_extend_str o `\r\n\r\n` )
}

// The head a stream's client gets for a switch (RFC 8441 §5, RFC 9220
// §3): a `200`, the upstream's end-to-end fields, and none of the upgrade's
// own — Upgrade and Connection are hop-by-hop, and Sec-WebSocket-Accept
// answers a key the stream's client never sent.
@ __px_stream_switch_head inout Cx cx ( Slice u ) b RespHead r → b {
    : ( Vec i ) hs . cx uhs
    // (and the fields its Connection names: hop-by-hop too)
    ? ! ( hd_conn_tokens b hs . r nhdr . cx cn ) { ^ F } {}
    ( vec_clear [u] . cx out )
    : ( Vec u ) o . cx out
    ( bytes_extend_str o `HTTP/1.1 200 OK\r\n` )
    : ~ i k 0
    ~ < k . r nhdr {
        : i no ( hd_name_off hs k )
        : i nl ( hd_name_len hs k )
        ? ! | | ( hd_is_hop_by_hop ( hd_kind hs k ) ) ( hd_conn_listed b hs . cx cn k ) ( hd_ci_eq b no nl `sec-websocket-accept` ) {
            ( bytes_extend_slice o ( slice_window [u] b no nl ) )
            ( bytes_extend_str o `: ` )
            ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
            ( bytes_extend_str o `\r\n` )
        } {}
        = k + k 1
    }
    ( bytes_extend_str o `\r\n` )
    ^ T
}

// The switch goes to the client — a `101` on HTTP/1.1, a `200` on a
// stream — then the two are one tunnel until either ends (ext/tunnel.nu).
// Neither is used again after it: the client's connection closes (bit 1)
// or its stream ends, and the upstream's is not pooled. An open tunnel is
// no request under way: a stop does not wait for it (`busy` is given back
// for its time, and taken again for the caller, who counts the request
// done), and the process's end closes it.
@ __px_switch inout Cx cx TcpConn up RespHead r i end ( Vec u ) rb i ws_idle Drain d → i {
    : Atomic busy . d busy
    : ( Slice u ) hb ( slice_from_vec [u] . cx ub )
    : b h1 == . cx proto 1
    ? h1 {
        ? ! ( hd_conn_tokens hb . cx uhs . r nhdr . cx cn ) {
            ( sv_simple cx 502 `` `` T F )
            ^ 5
        } {}
        ( __px_response_head cx hb r 0 0 F F )
        = . cx status 101
    } {
        ? ! ( __px_stream_switch_head cx hb r ) {
            ( sv_simple cx 502 `` `` T F )
            ^ 5
        } {}
        = . cx status 200
    }
    ? ( cx_write cx . cx out ) {} { ^ 1 }
    // what came after each head is the other side's first bytes
    : ( Vec u ) to_up ( bytes_slice rb 0 ( vec_len [u] rb ) )
    ( vec_clear [u] rb )
    : ( Vec u ) to_client ( bytes_slice . cx ub end ( vec_len [u] . cx ub ) )
    : i early ( vec_len [u] to_client )
    ? h1 {
        ( atomic_sub busy 1 )
        : TunnelStats st ( tunnel_tcp . cx c up ws_idle to_up to_client )
        ( atomic_add busy 1 )
        = . cx sent + early . st b_to_a
        ^ 1
    } {}
    ? > early 0 { ? ! ( cx_write cx to_client ) { ^ 1 } {} } {}
    : ServerStream s ?? . cx st { T x → x F → { ^ 1 } }
    // a stream is counted under way until it is over
    // (sstream_count_until_done): a tunnel lets go of that now, once
    ( sstream_uncount s )
    : TunnelStats st ( tunnel_stream s up ws_idle to_up )
    = . cx sent + early . st b_to_a
    // the client's end of the stream is the upstream's, and the upstream's
    // (tunnel_stream) the stream's; a tunnel cut short is a reset
    ? == . st end ( tunnel_end_a_closed ) { : b _e ( sstream_end s ) } {}
    = . cx h2state ? | == . st end ( tunnel_end_a_closed ) == . st end ( tunnel_end_b_closed ) 4 0
    ^ 1
}

@ __px_bits b close b reuse → i {
    ^ + ? close 1 0 ? reuse 2 0
}
