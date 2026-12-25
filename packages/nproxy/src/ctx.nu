// packages/nproxy/src/ctx.nu — what a connection carries, and the pieces
// every handler shares: the canned responses, the Date field, the
// normalised path a location is chosen by.
//
// A connection's buffers are made once, when it opens, and reused for
// every request it carries: `rb` (beside it, not in it: the request's
// bytes are read while the connection's scratch buffers are written)
// holds what the client sent — a head, then whatever body or pipelined
// request rode with it — `out` the head
// about to be written, `ub` what comes back from an upstream and the
// body bytes pumped either way. Nothing here allocates per request.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/ext/http_range.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_frame.nu`
$ `stdlib/ext/http3_frame.nu`
$ `stdlib/ext/http2_mux.nu`
$ `head.nu`
$ `chunked.nu`
$ `config.nu`
$ `upstream.nu`
$ `log.nu`
$ `cache.nu`
$ `telemetry.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/waker.nu`
$ `stdlib/std/atomic.nu`

// ── stopping ───────────────────────────────────────────────────────
//
// No registry of connections: a stop closes the listeners, waits for the
// requests under way (`busy`) and ends the process, and the kernel closes
// the connections that were waiting for their next request — what an
// explicit close would have sent them. The handshake between a request
// that starts and the stop is two sequentially consistent atomics: a
// connection counts itself busy, then reads `phase`; the stop sets
// `phase`, then reads `busy`. A request either is counted before the stop
// looks (and finishes, answered with Connection: close) or sees the stop
// and closes unanswered — the race RFC 9112 §9.6 has every client retry.

: Drain {
    Atomic phase  // 0 serving, 1 stopping
    Atomic busy  // requests under way
    Atomic h3_wait  // HTTP/3 listeners whose GOAWAYs have not gone out yet
}

@ drain_new → Drain { ^ @ Drain { ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) } }

// Everything the connections share: read-only configuration, the live
// upstream state, the listeners and the access log.
: Rt {
    Config cfg
    ( Vec UpRt ) ups
    ( Vec TcpListener ) listeners
    AccessLog log
    Drain drain
    ( Vec String ) altsvc  // per listener: its Alt-Svc field line, "" when it offers no HTTP/3
    // the loops of the HTTP/2 connections open now: a stop wakes them, so
    // an idle one says GOAWAY at once
    ( Locked ( Vec Waker ) ) h2loops
    ( Vec Cache ) caches  // the response cache zones, as Config.caches
    ( Locked ( Vec String ) ) acme_answers  // http-01 key authorizations an order waits on (autocert.nu)
}

: Cx {
    TcpConn c
    ( Vec i ) hs  // the request's field table (head.nu)
    ( Vec i ) uhs  // the upstream response's field table
    ( Vec i ) cn  // the names Connection lists, in the head at hand
    ( Vec u ) out  // the head being written
    ( Vec u ) ub  // upstream bytes; the body pump
    ( Vec u ) npath  // the request's path, decoded and normalised
    ( Vec u ) ip  // the client's address
    ( Vec u ) date  // the Date value, renewed once a second
    ( Vec u ) line  // the access-log line
    ( Vec ByteRange ) rg  // the ranges a static answer sends (static.nu)
    i date_sec
    b tls
    i li  // the listener
    i status  // what the last response said, for the log
    i sent  // body bytes it carried
    // ── the client's protocol ──
    i proto  // 1 HTTP/1.x on the socket `c`, 2 one HTTP/2 stream `st`
    ? ServerStream st
    b h2head  // the stream's request is a HEAD: its answer has no body
    i h2wait  // how long a stream waits on its peer (the idle timeout)
    // the HTTP/2 sink (__cx_h2_write): what the handler writes in HTTP/1.1
    // form becomes the stream's HEADERS and DATA
    i h2state  // 0 no head yet · 1 body by length · 2 chunked · 3 to the end · 4 ended
    i h2left  // 1: body bytes still due
    ChunkScan h2cs  // 2: the framing being decoded
    ( Vec i ) h2hs  // the head's field table
    ( Vec u ) h2b  // decoded body bytes; a request body's chunk framing
    b h2rq_chunked  // the request body reaches the handlers chunked (no length)
    b h2rq_done  // …and its last chunk was handed out
    ( Vec u ) altsvc  // an Alt-Svc field line every answer carries (HTTP/3 offered), or empty
    ( Vec u ) logdate  // the access log's `[dd/Mon/yyyy:hh:mm:ss +0000]` for date_sec
    Tel tel  // what is told of the request at hand (telemetry.nu)
}

@ cx_ub_cap → i { ^ 65536 }

// What the next read into `ub` asks for, after one that asked `asked` and
// got `got`: reads start at 4 KiB and double while each fills what it
// asked (a large body), up to cx_ub_cap — so a small exchange keeps the
// buffer small, and the buffer an idle connection gives back is too.
@ cx_ub_first → i { ^ 4096 }

@ cx_ub_next i asked i got → i {
    ? & == got asked < asked ( cx_ub_cap ) { ^ * asked 2 } {}
    ^ asked
}

@ cx_new TcpConn c b tls i li → Cx {
    : ( Vec u ) ip ( vec_with_cap [u] 48 )
    ( cx_host_of ( slice_of_str ( tcp_peer_addr c ) ) ip )
    ^ @ Cx {
        c ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [u] ) ( vec_new [u] ) ( vec_new [u] ) ip
        ( vec_with_cap [u] 32 ) ( vec_new [u] ) ( vec_new [ByteRange] ) 0 tls li 0 0
        1 @ ?ServerStream { F } F 0 0 0 ( ck_new ) ( vec_new [i] ) ( vec_new [u] ) F F ( vec_new [u] ) ( vec_new [u] ) ( tel_none )
    }
}

// The address alone of "ip:port" / "[v6]:port", into `ip`.
@ cx_host_of ( Slice u ) a ( Vec u ) ip → v {
    : i n ( slice_len [u] a )
    // "ip:port" / "[v6]:port" → the address alone
    : ~ i e n
    : ~ i k - n 1
    ~ >= k 0 {
        ? == ( slice_byte a k ) 58 { = e k break } {}
        ? == ( slice_byte a k ) 93 { break } {}
        = k - k 1
    }
    : ~ i s 0
    ? & > e 1 & == ( slice_byte a 0 ) 91 == ( slice_byte a - e 1 ) 93 { = s 1 = e - e 1 } {}
    ? > e s { ( bytes_extend_slice ip ( slice_window [u] a s - e s ) ) } {}
}

// The context of one HTTP/2 or HTTP/3 stream (`proto` 2 or 3): the client address,
// listener and TLS, and buffers of its own. It has no socket: every read
// and write goes through the stream (cx_write, cx_read_into), and `c` is
// tcp_conn_none, closed from the start, so nothing written past those
// could reach another connection's.
@ cx_new_mux ( Vec u ) ip b tls i li sink ServerStream st i proto b head_req b body_chunked i wait ( Vec u ) altsvc → Cx {
    ^ @ Cx {
        ( tcp_conn_none ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [u] ) ( vec_new [u] ) ( vec_new [u] ) ( vec_clone [u] ip )
        ( vec_with_cap [u] 32 ) ( vec_new [u] ) ( vec_new [ByteRange] ) 0 tls li 0 0
        proto @ ?ServerStream { T st } head_req wait 0 0 ( ck_new ) ( vec_new [i] ) ( vec_new [u] ) body_chunked F ( vec_clone [u] altsvc ) ( vec_new [u] ) ( tel_none )
    }
}

// ── the client's side of an exchange ───────────────────────────────
//
// Handlers write what HTTP/1.1 would carry — a head, then the body in
// the framing that head states — and read the request body likewise.
// Over HTTP/1.x that is the socket. Over HTTP/2 the head becomes the
// stream's HEADERS (its connection-specific fields dropped, RFC 9113
// §8.2.2), a chunked body is decoded into DATA, and the end of the body
// where its framing says becomes END_STREAM. A body that ends anywhere
// else — an upstream that failed half way — is a RST_STREAM, so a
// truncated body is never passed off as a whole one (cx_h2_finish).

@ cx_write inout Cx cx ( Vec u ) o → b {
    ? == . cx proto 1 { ?? ( tcp_write_all . cx c o ) { T _ → { ^ T } F _ → { ^ F } } } {}
    ^ ( __cx_h2_write cx ( slice_from_vec [u] o ) )
}

@ cx_write_str inout Cx cx s t → b {
    ? == . cx proto 1 { ?? ( tcp_write_str . cx c t ) { T _ → { ^ T } F _ → { ^ F } } } {}
    ^ ( __cx_h2_write cx ( slice_of_str t ) )
}

// The body's next bytes from the client into `buf` (at most `want`): the
// count, or NetClosed at its end, NetReset, NetTimeout.
@ cx_read_into inout Cx cx ( Vec u ) buf i want → !i NetErr {
    ? == . cx proto 1 { ^ ( tcp_read_into . cx c buf want ) } {}
    : ServerStream st ?? . cx st { T x → x F → { ^ @ !i NetErr { F NetClosed } } }
    ? . cx h2rq_done { ^ @ !i NetErr { F NetClosed } } {}
    ? ! . cx h2rq_chunked {
        : i r ( sstream_read st buf want . cx h2wait )
        ? > r 0 { ^ @ !i NetErr { T r } } {}
        ^ @ !i NetErr { F ? == r -2 NetTimeout ? == r 0 NetClosed NetReset }
    } {}
    // no length was given: the body goes to the handlers chunked, a chunk
    // per read, then the last chunk
    ( vec_clear [u] . cx h2b )
    : i r ( sstream_read st . cx h2b ? > want 64 - want 32 32 . cx h2wait )
    ? > r 0 {
        : i before ( vec_len [u] buf )
        ( __cx_chunk_head buf r )
        ( bytes_extend_bytes buf . cx h2b )
        ( bytes_extend_str buf `\r\n` )
        ^ @ !i NetErr { T - ( vec_len [u] buf ) before }
    } {}
    ? == r 0 {
        = . cx h2rq_done T
        ( bytes_extend_str buf `0\r\n\r\n` )
        ^ @ !i NetErr { T 5 }
    } {}
    ^ @ !i NetErr { F ? == r -2 NetTimeout NetReset }
}

// cx_read_into into the connection's pump buffer `ub` (the proxy's
// request body pump).
@ cx_read_ub inout Cx cx i want → !i NetErr {
    ? == . cx proto 1 { ^ ( tcp_read_into . cx c . cx ub want ) } {}
    : ( Vec u ) got ( vec_new [u] )
    : !i NetErr r ( cx_read_into cx got want )
    ( bytes_extend_bytes . cx ub got )
    ^ r
}

@ __cx_chunk_head ( Vec u ) o i n → v {
    : ~ i sh 60
    ~ & > sh 0 == & >> n sh 15 0 { = sh - sh 4 }
    ~ >= sh 0 {
        : i d & >> n sh 15
        ( vec_push [u] o # u ? < d 10 + 48 d + 87 d )
        = sh - sh 4
    }
    ( bytes_extend_str o `\r\n` )
}

// `n` bytes of `f` from `off`, as the body: by sendfile on the socket,
// read and written as DATA on a stream. The count sent.
@ cx_sendfile inout Cx cx PFile f i off i n → !i NetErr {
    ? == . cx proto 1 { ^ ( tcp_sendfile . cx c f off n ) } {}
    : ( Vec u ) b ( vec_with_cap [u] 16384 )
    : ~ i done 0
    ~ < done n {
        ( vec_clear [u] b )
        : i ask ? > - n done 16384 16384 - n done
        : i got ?? ( pfile_read_vec_into f b + off done ask ) { T x → x F _ → { ^ @ !i NetErr { F NetRead } } }
        ? <= got 0 { break } {}
        ? ! ( __cx_h2_write cx ( slice_from_vec [u] b ) ) { ^ @ !i NetErr { F NetWrite } } {}
        = done + done got
    }
    ^ @ !i NetErr { T done }
}

// An ASCII letter in lower case (an HTTP/2 field name has no upper case).
@ __cx_lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

@ __cx_field ( Slice u ) b i off i len b lower → String {
    : String t ( string_new )
    : ~ i k 0
    ~ < k len {
        : i ch ( slice_byte b + off k )
        ( string_push_char t ? lower ( __cx_lower ch ) ch )
        = k + k 1
    }
    ^ t
}

// One write of the handler's, on a stream: a head (the first write
// starts with one), then body bytes in the head's framing.
@ __cx_h2_write inout Cx cx ( Slice u ) b → b {
    : ServerStream st ?? . cx st { T x → x F → { ^ F } }
    : i n ( slice_len [u] b )
    : ~ i k 0
    ~ < k n {
        : i state . cx h2state
        ? == state 0 {
            : ( Slice u ) w ( slice_window [u] b k - n k )
            : i end ( hd_find_end w 0 )
            // (every handler writes a head whole, in one write)
            ? < end 0 { ^ F } {}
            : RespHead r ?? ( hd_parse_response w end . cx h2hs ) { T x → x F _ → { ^ F } }
            = k + k end
            // an interim answer (100 Continue, 103) goes as an
            // informational head; 101 has no meaning on a stream
            ? < . r status 200 {
                ? != . r status 101 {
                    : ( Vec Header ) ih ( vec_with_cap [Header] 1 )
                    : String isv ( string_new )
                    ( string_push_int isv . r status )
                    ( vec_push [Header] ih @ Header { ( string_from `:status` ) isv } )
                    : b _i ( sstream_interim st ih )
                } {}
                continue
            } {}
            : ( Vec Header ) hd ( vec_with_cap [Header] + . r nhdr 1 )
            : String sv ( string_new )
            ( string_push_int sv . r status )
            ( vec_push [Header] hd @ Header { ( string_from `:status` ) sv } )
            : ~ i j 0
            ~ < j . r nhdr {
                : i kind ( hd_kind . cx h2hs j )
                // connection-specific fields stay behind (Content-Length,
                // kind 2, goes: it is the body's length on a stream too)
                ? | < kind 3 > kind 9 {
                    : String nm ( __cx_field w ( hd_name_off . cx h2hs j ) ( hd_name_len . cx h2hs j ) T )
                    : String vl ( __cx_field w ( hd_value_off . cx h2hs j ) ( hd_value_len . cx h2hs j ) F )
                    ( vec_push [Header] hd @ Header { nm vl } )
                } {}
                = j + j 1
            }
            : b nobody | | | . cx h2head == . r status 204 == . r status 304 & ! . r chunked == . r clen 0
            ? ! ( sstream_respond st hd nobody ) { ^ F } {}
            = . cx h2state ? nobody 4 ? . r chunked 2 ? >= . r clen 0 1 3
            = . cx h2left . r clen
        } {
            : ( Slice u ) w ( slice_window [u] b k - n k )
            ? == state 1 {
                : i take ? > ( slice_len [u] w ) . cx h2left . cx h2left ( slice_len [u] w )
                ? ! ( sstream_write st ( slice_window [u] w 0 take ) . cx h2wait ) { ^ F } {}
                = . cx h2left - . cx h2left take
                ? == . cx h2left 0 {
                    = . cx h2state 4
                    ? ! ( sstream_end st ) { ^ F } {}
                } {}
            } {}
            ? == state 2 {
                ( vec_clear [u] . cx h2b )
                : i e ( ck_scan_into . cx h2cs w 0 T . cx h2b )
                ? == e -2 { ^ F } {}
                ? > ( vec_len [u] . cx h2b ) 0 {
                    ? ! ( sstream_write st ( slice_from_vec [u] . cx h2b ) . cx h2wait ) { ^ F } {}
                } {}
                ? >= e 0 {
                    = . cx h2state 4
                    ? ! ( sstream_end st ) { ^ F } {}
                } {}
            } {}
            ? == state 3 {
                ? ! ( sstream_write st w . cx h2wait ) { ^ F } {}
            } {}
            = k n
        }
    }
    ^ T
}

// The handler is done with the stream: a body that ended where its head
// said has ended the stream already; one that runs to the end (no length,
// no chunks) ends now; anything else — no head, a body cut short — is a
// reset, never a truncated answer passed off as whole.
@ cx_h2_finish inout Cx cx → v {
    : ServerStream st ?? . cx st { T x → x F → { ^ v } }
    : i state . cx h2state
    ? == state 4 { ^ v } {}
    ? == state 3 { : b _e ( sstream_end st ) ^ v } {}
    ( sstream_reset st ? == . cx proto 3 ( h3_err_internal ) ( h2_err_internal_error ) )
}

// The Date value for this second.
// The log's time for `sec` onto `o`: `[dd/Mon/yyyy:hh:mm:ss +0000]`.
@ __sv_logdate ( Vec u ) o i sec → v {
    : Time t ( time_from_unix sec )
    ( vec_push [u] o 91 )
    ( __sv_2 o . t day )
    ( vec_push [u] o 47 )
    ( bytes_extend_str o ( __sv_month . t month ) )
    ( vec_push [u] o 47 )
    ( bytes_push_int o . t year )
    ( vec_push [u] o 58 )
    ( __sv_2 o . t hour )
    ( vec_push [u] o 58 )
    ( __sv_2 o . t min )
    ( vec_push [u] o 58 )
    ( __sv_2 o . t sec )
    ( bytes_extend_str o ` +0000]` )
}

@ cx_date inout Cx cx → v {
    : i now ( now_seconds )
    ? == now . cx date_sec { ^ v } {}
    = . cx date_sec now
    ( vec_clear [u] . cx date )
    // (the log's, made when a line first asks: sv_log_begin)
    ( vec_clear [u] . cx logdate )
    : String d ( time_format_http ( time_from_unix now ) )
    ( bytes_extend_slice . cx date ( string_bytes d ) )
}

@ sv_reason i code → s {
    ? == code 200 { ^ `OK` } {}
    ? == code 204 { ^ `No Content` } {}
    ? == code 206 { ^ `Partial Content` } {}
    ? == code 301 { ^ `Moved Permanently` } {}
    ? == code 302 { ^ `Found` } {}
    ? == code 303 { ^ `See Other` } {}
    ? == code 304 { ^ `Not Modified` } {}
    ? == code 307 { ^ `Temporary Redirect` } {}
    ? == code 308 { ^ `Permanent Redirect` } {}
    ? == code 400 { ^ `Bad Request` } {}
    ? == code 401 { ^ `Unauthorized` } {}
    ? == code 403 { ^ `Forbidden` } {}
    ? == code 404 { ^ `Not Found` } {}
    ? == code 405 { ^ `Method Not Allowed` } {}
    ? == code 408 { ^ `Request Timeout` } {}
    ? == code 411 { ^ `Length Required` } {}
    ? == code 412 { ^ `Precondition Failed` } {}
    ? == code 413 { ^ `Content Too Large` } {}
    ? == code 414 { ^ `URI Too Long` } {}
    ? == code 416 { ^ `Range Not Satisfiable` } {}
    ? == code 429 { ^ `Too Many Requests` } {}
    ? == code 431 { ^ `Request Header Fields Too Large` } {}
    ? == code 500 { ^ `Internal Server Error` } {}
    ? == code 501 { ^ `Not Implemented` } {}
    ? == code 502 { ^ `Bad Gateway` } {}
    ? == code 503 { ^ `Service Unavailable` } {}
    ? == code 504 { ^ `Gateway Timeout` } {}
    ? == code 505 { ^ `HTTP Version Not Supported` } {}
    ^ `Unknown`
}

// Status line, Server and Date into `out` (cleared first).
@ sv_head_start inout Cx cx i code → v {
    ( cx_date cx )
    : ( Vec u ) o . cx out
    ( vec_clear [u] o )
    ( bytes_extend_str o `HTTP/1.1 ` )
    ( bytes_push_int o code )
    ( vec_push [u] o 32 )
    ( bytes_extend_str o ( sv_reason code ) )
    ( bytes_extend_str o `\r\nServer: nproxy\r\nDate: ` )
    ( bytes_extend_bytes o . cx date )
    ( bytes_extend_str o `\r\n` )
    ( bytes_extend_bytes o . cx altsvc )
}

// A complete small response: `body` as text/plain (or the reason phrase
// when empty), `location` as a Location field when not empty. HEAD gets
// the head alone. Returns F when the write failed.
@ sv_simple inout Cx cx i code s body s location b close b head_only → b {
    ( sv_head_start cx code )
    : ( Vec u ) o . cx out
    : b nobody | | == code 204 == code 304 < code 200
    // 205 Reset Content has no content, but its length is still told
    // (Content-Length: 0) so the connection stays usable (RFC 9110
    // §15.3.6)
    : b empty | nobody == code 205
    : s text ? > ( nurl_str_len body ) 0 body ( sv_reason code )
    : i blen ? empty 0 + ( nurl_str_len text ) ? > ( nurl_str_len body ) 0 0 1
    ? > ( nurl_str_len location ) 0 {
        ( bytes_extend_str o `Location: ` )
        ( bytes_extend_str o location )
        ( bytes_extend_str o `\r\n` )
    } {}
    ? == code 205 { ( bytes_extend_str o `Content-Length: 0\r\n` ) } {}
    ? ! empty {
        ( bytes_extend_str o `Content-Type: text/plain; charset=utf-8\r\nContent-Length: ` )
        ( bytes_push_int o blen )
        ( bytes_extend_str o `\r\n` )
    } {}
    ? close { ( bytes_extend_str o `Connection: close\r\n` ) } {}
    ( bytes_extend_str o `\r\n` )
    ? & ! empty ! head_only {
        ( bytes_extend_str o text )
        ? == ( nurl_str_len body ) 0 { ( vec_push [u] o 10 ) } {}
    } {}
    = . cx status code
    = . cx sent 0
    ? ( cx_write cx o ) {
        = . cx sent ? head_only 0 blen
        ^ T
    } { ^ F }
}

// ── the path a location is chosen by ───────────────────────────────

@ __sv_hexval i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    : i l | c 32
    ? & >= l 97 <= l 102 { ^ - l 87 } {}
    ^ -1
}

// The byte the escape at `k` stands for, or -1 when it is not one.
@ __sv_pct ( Slice u ) b i k i e → i {
    ? > + k 2 e { ^ -1 } {}
    : i h ( __sv_hexval ( slice_byte b + k 1 ) )
    : i l ( __sv_hexval ( slice_byte b + k 2 ) )
    ? | < h 0 < l 0 { ^ -1 } {}
    ^ + * h 16 l
}

// The request's path into `cx.npath`: b[off..off+len) is its origin form
// (ReqHead.p_off on: an absolute-form target's scheme and authority are
// already behind, `abs`), percent-escapes decoded, `//` merged and `.` /
// `..` segments resolved — what nginx matches locations against, so
// `/%61dmin` and `/static/../admin` meet the `/admin` rules. An
// absolute-form target with no path (`http://h?q`) is `/`. F: the path
// climbs above the root, decodes to a NUL or does not start with `/`
// (answered 400).
@ sv_normalize inout Cx cx ( Slice u ) b i off i len b abs → b {
    : ( Vec u ) p . cx npath
    ( vec_clear [u] p )
    : i e + off len
    : ~ i k off
    ? & abs | == len 0 != ( slice_byte b off ) 47 { ( vec_push [u] p 47 ) ^ T } {}
    ? | == len 0 != ( slice_byte b k ) 47 {
        // OPTIONS * and the like: no path
        ^ & == len 1 == ( slice_byte b off ) 42
    } {}
    ~ < k e {
        : ~ i c ( slice_byte b k )
        ? | == c 63 == c 35 { break } {}
        ? == c 37 {
            : i h ( __sv_hexval ( slice_byte b + k 1 ) )
            : i l ( __sv_hexval ( slice_byte b + k 2 ) )
            ? | | < h 0 < l 0 > + k 2 e { ^ F } {}
            = c + * h 16 l
            ? == c 0 { ^ F } {}
            = k + k 3
        } { = k + k 1 }
        ? == c 47 {
            : i pl ( vec_len [u] p )
            // `//` → `/`
            ? & > pl 0 == ( vec_at [u] p - pl 1 ) 47 { continue } {}
        } {}
        ( vec_push [u] p # u c )
        // a finished `/.` or `/..` segment: look at the next byte, as it
        // decodes (`/..%2f` ends one too); an escaped `?` or `#` is a
        // segment's byte, not the query's start
        : i pl ( vec_len [u] p )
        : i nr ? < k e ( slice_byte b k ) 47
        : i nx ? == nr 37 ( __sv_pct b k e ) nr
        : b seg_end | == nx 47 & != nr 37 | == nr 63 == nr 35
        // (one branch or the other: after the first, `p` is shorter)
        ? & seg_end & >= pl 2 & == ( vec_at [u] p - pl 1 ) 46 == ( vec_at [u] p - pl 2 ) 47 {
            ( vec_truncate [u] p - pl 1 )
        } {
            ? & seg_end & >= pl 3 & == ( vec_at [u] p - pl 1 ) 46 & == ( vec_at [u] p - pl 2 ) 46 == ( vec_at [u] p - pl 3 ) 47 {
                ? == pl 3 { ^ F } {}
                // drop `/..` and the segment before it, keep its slash
                : ~ i q - pl 4
                ~ & > q 0 != ( vec_at [u] p q ) 47 { = q - q 1 }
                ( vec_truncate [u] p + q 1 )
            } {}
        }
    }
    ? == ( vec_len [u] p ) 0 { ( vec_push [u] p 47 ) } {}
    ^ T
}

// ── choosing the server and the location ───────────────────────────

// An ASCII letter in lower case; every other byte as it is.
@ __sv_lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

// How well server name `name` matches the host b[off, off+len): 0 not at
// all, the suffix's length for a wildcard (*.example.com: any name ending
// in .example.com), and more than any suffix for the exact name.
@ __sv_name_rank String name ( Slice u ) b i off i len → i {
    : ( Slice u ) nb ( string_bytes name )
    : i nl ( slice_len [u] nb )
    ? & > nl 2 & == ( slice_byte nb 0 ) 42 == ( slice_byte nb 1 ) 46 {
        : i sl - nl 1
        ? <= len sl { ^ 0 } {}
        : i from - + off len sl
        : ~ i k 0
        ~ < k sl {
            ? != ( __sv_lower ( slice_byte b + from k ) ) ( slice_byte nb + k 1 ) { ^ 0 } {}
            = k + k 1
        }
        ^ sl
    } {}
    ? != nl len { ^ 0 } {}
    : ~ i k 0
    ~ < k len {
        ? != ( __sv_lower ( slice_byte b + off k ) ) ( slice_byte nb k ) { ^ 0 } {}
        = k + k 1
    }
    ^ 65536
}

// The server for a request on listener `li`, by Host (its port and an
// absolute name's trailing dot dropped):
// the one with that exact name, else the one with the longest wildcard
// over it, the first in the file on a tie; else the address's first. The
// same order picks a TLS client's certificate by its name (certs.nu,
// std/tls_server.nu), so a host's certificate and its content come from
// one server.
@ sv_pick_server Rt rt i li ( Slice u ) b ReqHead h → i {
    : Listen lst ( vec_at [Listen] . . rt cfg listens li )
    : i ns ( vec_len [i] . lst servers )
    : i first ( vec_at [i] . lst servers 0 )
    ? | == ns 1 < . h host_off 0 { ^ first } {}
    : i off . h host_off
    : ~ i len . h host_len
    // drop ":port" (not inside [v6])
    : ~ i k - + off len 1
    ~ >= k off {
        : i c ( slice_byte b k )
        ? == c 58 { = len - k off break } {}
        ? | < c 48 > c 57 { break } {}
        = k - k 1
    }
    // an absolute name's trailing dot: example.com. is example.com (the
    // configured names are kept without it, config.nu __cf_canon_name)
    ? & > len 1 == ( slice_byte b - + off len 1 ) 46 { = len - len 1 } {}
    : ~ i best first
    : ~ i best_rank 0
    : ~ i j 0
    ~ < j ns {
        : i si ( vec_at [i] . lst servers j )
        : ( Vec String ) names . ( vec_at [VServer] . . rt cfg servers si ) names
        : i nn ( vec_len [String] names )
        : ~ i q 0
        ~ < q nn {
            : i r ( __sv_name_rank ( vec_at [String] names q ) b off len )
            ? == r 65536 { ^ si } {}
            ? > r best_rank { = best_rank r = best si } {}
            = q + q 1
        }
        = j + j 1
    }
    ^ best
}

// The location for the normalised path, -1 when none matches.
@ sv_pick_location VServer vs ( Vec u ) path → i {
    : ( Slice u ) p ( slice_from_vec [u] path )
    : i pl ( slice_len [u] p )
    : i n ( vec_len [Location] . vs locs )
    : ~ i k 0
    ~ < k n {
        : Location loc ( vec_at [Location] . vs locs k )
        : ( Slice u ) lp ( string_bytes . loc path )
        : i ll ( slice_len [u] lp )
        ? . loc exact {
            ? & == ll pl ( slice_bytes_eq lp p ) { ^ k } {}
        } {
            ? & <= ll pl ( slice_bytes_eq lp ( slice_window [u] p 0 ll ) ) { ^ k } {}
        }
        = k + k 1
    }
    ^ -1
}

// ── the access log line ────────────────────────────────────────────

@ __sv_2 ( Vec u ) o i v → v {
    ( vec_push [u] o # u + 48 / v 10 )
    ( vec_push [u] o # u + 48 % v 10 )
}

@ __sv_month i m → s {
    ^ ? == m 1 `Jan` ? == m 2 `Feb` ? == m 3 `Mar` ? == m 4 `Apr` ? == m 5 `May` ? == m 6 `Jun`
    ? == m 7 `Jul` ? == m 8 `Aug` ? == m 9 `Sep` ? == m 10 `Oct` ? == m 11 `Nov` `Dec`
}

// The line's start — address, time, request line — written while the
// head is still in `rb`; sv_log_end adds what the response said.
@ sv_log_begin Rt rt inout Cx cx ( Slice u ) b ReqHead h → v {
    ? ! ( log_on . rt log ) { ^ v } {}
    ( cx_date cx )
    : ( Vec u ) o . cx line
    ( vec_clear [u] o )
    ( bytes_extend_bytes o . cx ip )
    ( bytes_extend_str o ` - - ` )
    // (on a connection made once a second, as the Date value is: cx_date;
    // a stream's context lives for one request, so it writes its own)
    ? == . cx proto 1 {
        ? == ( vec_len [u] . cx logdate ) 0 { ( __sv_logdate . cx logdate . cx date_sec ) } {}
        ( bytes_extend_bytes o . cx logdate )
    } { ( __sv_logdate o . cx date_sec ) }
    ( bytes_extend_str o ` "` )
    ( bytes_extend_slice o ( slice_window [u] b . h m_off . h m_len ) )
    ( vec_push [u] o 32 )
    ( __sv_log_esc o b . h t_off . h t_len )
    ( bytes_extend_str o ? == . cx proto 2 ` HTTP/2.0" ` ? == . cx proto 3 ` HTTP/3.0" ` ? == . h minor 0 ` HTTP/1.0" ` ` HTTP/1.1" ` )
}

// The target into the quoted field as nginx escapes it: `"`, `\` and any
// byte outside visible ASCII as \xHH, so a line always parses.
@ __sv_log_esc ( Vec u ) o ( Slice u ) b i off i len → v {
    : ~ i k off
    : i e + off len
    ~ < k e {
        : i c ( slice_byte b k )
        ? | | | == c 34 == c 92 < c 33 > c 126 {
            ( bytes_extend_str o `\\x` )
            : i hi / c 16
            : i lo % c 16
            ( vec_push [u] o # u ? < hi 10 + 48 hi + 55 hi )
            ( vec_push [u] o # u ? < lo 10 + 48 lo + 55 lo )
        } { ( vec_push [u] o # u c ) }
        = k + k 1
    }
}

@ sv_log_end Rt rt inout Cx cx i started_ms → v {
    ? ( tel_on ) { ( tel_end . cx tel . cx status ) } {}
    ? ! ( log_on . rt log ) { ^ v } {}
    : ( Vec u ) o . cx line
    ( bytes_push_int o . cx status )
    ( vec_push [u] o 32 )
    ( bytes_push_int o . cx sent )
    ( vec_push [u] o 32 )
    : i ms - ( monotonic_ms ) started_ms
    ( bytes_push_int o / ms 1000 )
    ( vec_push [u] o 46 )
    : i frac % ms 1000
    ( vec_push [u] o # u + 48 / frac 100 )
    ( vec_push [u] o # u + 48 % / frac 10 10 )
    ( vec_push [u] o # u + 48 % frac 10 )
    ( vec_push [u] o 10 )
    ( log_line . rt log ( nurl_fiber_worker_id ) o )
}
