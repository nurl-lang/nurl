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
$ `stdlib/ext/http_range.nu`
$ `head.nu`
$ `config.nu`
$ `upstream.nu`
$ `log.nu`
$ `stdlib/std/thread.nu`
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
}

@ drain_new → Drain { ^ @ Drain { ( atomic_new 0 ) ( atomic_new 0 ) } }

// Everything the connections share: read-only configuration, the live
// upstream state, the listeners and the access log.
: Rt {
    Config cfg
    ( Vec UpRt ) ups
    ( Vec TcpListener ) listeners
    AccessLog log
    Drain drain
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
    : ( Slice u ) a ( slice_of_str ( tcp_peer_addr c ) )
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
    ^ @ Cx {
        c ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [u] ) ( vec_new [u] ) ( vec_new [u] ) ip
        ( vec_with_cap [u] 32 ) ( vec_new [u] ) ( vec_new [ByteRange] ) 0 tls li 0 0
    }
}

// The Date value for this second.
@ cx_date inout Cx cx → v {
    : i now ( now_seconds )
    ? == now . cx date_sec { ^ v } {}
    = . cx date_sec now
    ( vec_clear [u] . cx date )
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
    ?? ( tcp_write_all . cx c o ) {
        T _ → {
            = . cx sent ? head_only 0 blen
            ^ T
        }
        F _ → { ^ F }
    }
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

// `name` (lower case, maybe "*.suffix") matches host b[off..off+len).
@ __sv_name_match String name ( Slice u ) b i off i len → b {
    : ( Slice u ) nb ( string_bytes name )
    : i nl ( slice_len [u] nb )
    ? & > nl 2 & == ( slice_byte nb 0 ) 42 == ( slice_byte nb 1 ) 46 {
        // *.example.com: any name ending in .example.com
        : i sl - nl 1
        ? <= len sl { ^ F } {}
        : i from - + off len sl
        : ~ i k 0
        ~ < k sl {
            ? != ( __sv_lower ( slice_byte b + from k ) ) ( slice_byte nb + k 1 ) { ^ F } {}
            = k + k 1
        }
        ^ T
    } {}
    ? != nl len { ^ F } {}
    : ~ i k 0
    ~ < k len {
        ? != ( __sv_lower ( slice_byte b + off k ) ) ( slice_byte nb k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The server for a request on listener `li`: the one whose name matches
// Host (its port dropped), else the address's first.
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
    : ~ i j 0
    ~ < j ns {
        : i si ( vec_at [i] . lst servers j )
        : ( Vec String ) names . ( vec_at [VServer] . . rt cfg servers si ) names
        : i nn ( vec_len [String] names )
        : ~ i q 0
        ~ < q nn {
            ? ( __sv_name_match ( vec_at [String] names q ) b off len ) { ^ si } {}
            = q + q 1
        }
        = j + j 1
    }
    ^ first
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
    ( bytes_extend_str o ` - - [` )
    : Time t ( time_from_unix . cx date_sec )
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
    ( bytes_extend_str o ` +0000] "` )
    ( bytes_extend_slice o ( slice_window [u] b . h m_off . h m_len ) )
    ( vec_push [u] o 32 )
    ( __sv_log_esc o b . h t_off . h t_len )
    ( bytes_extend_str o ? == . h minor 0 ` HTTP/1.0" ` ` HTTP/1.1" ` )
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
