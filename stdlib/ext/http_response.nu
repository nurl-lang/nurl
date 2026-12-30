// stdlib/ext/http_response.nu — HTTP/1.1 response writer. Pure NURL.
// `response_serialize` produces an owned `( Vec u )` wire-payload;
// `response_begin_chunked` / `response_write_chunk` /
// `response_end_chunked` stream directly to a TcpConn for SSE /
// Server-Sent Events use.
//
// API (this revision):
//
//   ( response_new i status )                     → HttpResponse
//   ( http_response_free HttpResponse r )              → v   early release (optional)
//   ( response_recycle HttpResponse r )                 → v   release into the per-thread stash
//   ( response_set_header  HttpResponse r s name s value ) → v
//   ( response_add_header  HttpResponse r s name s value ) → v
//   ( response_set_body_str   HttpResponse r s text )      → v
//   ( response_set_body_bytes HttpResponse r ( Vec u ) )   → v
//   ( response_set_body_borrowed HttpResponse r *u p i n )  → v   no copy; p outlives the write
//   ( response_set_body_borrowed_bytes HttpResponse r ( Vec u ) ) → v   no copy; Vec outlives the write (raw)
//   ( response_set_body_json  HttpResponse r Json j )      → v
//
//   ( response_text     i status s text )          → HttpResponse
//   ( response_json     i status Json j )          → HttpResponse
//   ( response_redirect i status s location )      → HttpResponse
//   ( response_status_only i status )              → HttpResponse
//   ( response_error    i status s msg )           → HttpResponse
//
//   ( response_serialize HttpResponse r )          → ( Vec u )
//   ( status_reason i code )                       → s     (borrowed)
//
//   ( response_begin_chunked TcpConn c i status ( Vec Header ) hs ) → ! v NetErr
//   ( response_write_chunk   TcpConn c ( Vec u ) chunk ) → ! v NetErr
//   ( response_end_chunked   TcpConn c )                 → ! v NetErr
//
// Memory model:
//
//   * `response_new` returns a fresh HttpResponse with empty headers
//     and empty body. Its owner drops it — every Header (name + value)
//     and the body Vec with it; `http_response_free` is an optional
//     early release. `response_recycle` releases it into a per-thread
//     stash instead (stdlib/runtime_core.c §9a′): the next response_new
//     and response_set_header on that thread reuse its header Vec,
//     header Strings and body buffer. The servers recycle every
//     response they have written, so a keep-alive connection's
//     responses allocate nothing in steady state.
//   * `response_set_header` REPLACES any existing header with the same
//     name (case-insensitive ASCII match per RFC 7230 §3.2). If no
//     match exists, a fresh entry is appended. This is the right
//     default for single-valued headers like Content-Type, Location,
//     Cache-Control, etc. — which is the vast majority of headers.
//     Both `name` and `value` are copied; the caller keeps ownership
//     of the input raw `s`.
//   * `response_add_header` always APPENDS a new header line without
//     checking for existing entries. Use this for response headers
//     that legitimately repeat — primarily `Set-Cookie` (RFC 6265
//     §3) and `WWW-Authenticate` challenges.
//   * `response_set_body_*` BORROW their inputs (raw `s`, `( Vec u )`
//     bytes, Json) — the source is not moved. The body Vec is
//     overwritten (existing contents freed first).
//   * `response_serialize` returns an OWNED `( Vec u )` containing the
//     full HTTP/1.1 wire payload (status line + headers + blank line +
//     body). It does NOT consume the response — caller still owns the
//     HttpResponse. Auto-prepends
//     `Content-Length` (computed from the body Vec) UNLESS a
//     `Transfer-Encoding` header is present (RFC 7230 §3.3.2 forbids
//     both at once).
//   * Convenience helpers (`response_text` etc.) all return a fresh
//     OWNED HttpResponse.
//   * The chunked-streaming helpers BORROW the TcpConn and the chunk
//     bytes; nothing is moved. The transition Connection: close is
//     not implied — caller manages keep-alive separately.
//
// Notes on formerly-inherited language gaps (fixed 2026-05-14 by the
// multi-field payload boxing fix; `compiler/tests/vec_get_multifield.nu`
// pins both):
//
//   * Multi-field structs ride `! T E` Ok arms fine now. `response_*`
//     constructors still return HttpResponse directly because it's a
//     pure allocation with no failure mode, not because the encoding
//     couldn't carry it. Streaming helpers use `! v NetErr` as before.
//   * `vec_get [Header]` is compiler-correct now. Iteration over
//     headers keeps `vec_data` + `*Header` direct-pointer access for
//     the zero-copy borrow (same as http_request.nu's `header_get`).

$ `stdlib/std/net.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_watch.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/simd.nu`

// ── HttpResponse struct + lifecycle ───────────────────────────────────

: HttpResponse {
    i status
    ( Vec Header ) headers
    ( Vec u ) body
}

// Stash kinds (core/vec.nu, "Recycling") and the largest buffer each
// gives back: a body past 16 KiB, a header past 1 KiB is released rather
// than kept per thread.
@ __resp_kind_headers → i { ^ 0 }

@ __resp_kind_body → i { ^ 1 }

@ __resp_kind_hstr → i { ^ 2 }

@ __resp_body_keep_max → i { ^ 16384 }

@ __resp_hstr_keep_max → i { ^ 1024 }

@ __resp_headers_keep_max → i { ^ 4096 }

// A fresh response — on a thread that has recycled one before
// (`response_recycle`, which the server does with every response it has
// written), built from that one's header Vec and body buffer, capacity
// and all, so the steady state of a keep-alive server allocates nothing
// here.
@ response_new i status → HttpResponse {
    ^ @ HttpResponse {
        status
        // Content-Type, Content-Length, Connection and one more fit
        // without a regrow on the first push.
        ( vec_unstash [Header] ( __resp_kind_headers ) 4 )
        ( vec_unstash [u] ( __resp_kind_body ) 0 )
    }
}

// Let go of `r` now rather than at the end of its owner's scope.
@ http_response_free sink HttpResponse r → v {}

// Release `r` into this thread's stash instead (stdlib/runtime_core.c
// §9a′): its header Vec, every header name and value String and its body
// buffer stay allocated, emptied, for the next `response_new` /
// `response_set_header` on the thread. What the stash refuses (it is
// bounded; large buffers are given back) is released as dropping `r`
// releases it. The HTTP servers call this on every response they have
// written; a handler or middleware that discards a response may too.
@ response_recycle sink HttpResponse r → v {
    : i n ( vec_len [Header] . r headers )
    : *Header hd ( vec_data [Header] . r headers )
    // The headers leave with the length; each one's Strings are parked.
    ( vec_set_len [Header] . r headers 0 )
    : ~ i k 0
    ~ < k n {
        : Header h . hd k
        ( mem_take h )
        ( string_stash ( __resp_kind_hstr ) . h name ( __resp_hstr_keep_max ) )
        ( string_stash ( __resp_kind_hstr ) . h value ( __resp_hstr_keep_max ) )
        = k + k 1
    }
    ( vec_stash [Header] ( __resp_kind_headers ) . r headers ( __resp_headers_keep_max ) )
    ( vec_stash [u] ( __resp_kind_body ) . r body ( __resp_body_keep_max ) )
}

// A header for a response: its name and value copied into Strings from
// the stash (response_recycle) when the thread has some, so a recycled
// response's headers cost a copy, not two allocations each.
@ __response_header s name s value → Header {
    ^ @ Header {
        ( string_unstash_bytes ( __resp_kind_hstr ) # *u name ( nurl_str_len name ) )
        ( string_unstash_bytes ( __resp_kind_hstr ) # *u value ( nurl_str_len value ) )
    }
}

// ── Header / body mutators ────────────────────────────────────────────

// Set-or-replace: walks the existing headers, frees the first entry
// whose name matches `name` case-insensitively, and writes the new
// (name, value) pair into that slot. If nothing matches, the new
// header is appended at the end. Insertion order is preserved for
// other headers — only the matching slot is touched.
@ response_set_header HttpResponse r s name s value → v {
    : i n ( vec_len [Header] . r headers )
    : *Header hdata ( vec_data [Header] . r headers )
    : i name_n ( nurl_str_len name )
    : ~ i k 0
    : ~ b found F
    ~ & ! found < k n {
        : Header h . hdata k
        ? ( _header_name_eq_ci_n . h name name name_n ) {
            // vec_set drops the header it replaces.
            ( vec_set [Header] . r headers k ( __response_header name value ) )
            = found T
        } {}
        = k + k 1
    }
    ? ! found {
        ( vec_push [Header] . r headers ( __response_header name value ) )
    } {}
}

// Strict-append: pushes a fresh header line without scanning for
// duplicates. Required for headers that the HTTP spec permits (or
// requires) to repeat — `Set-Cookie` (one entry per cookie) and
// `WWW-Authenticate` (one entry per supported scheme) are the
// canonical cases.
@ response_add_header HttpResponse r s name s value → v {
    ( vec_push [Header] . r headers ( __response_header name value ) )
}

// Replace the body with a copy of `text`. Existing body bytes are
// dropped first via `vec_clear` (releases length but keeps cap).
@ response_set_body_str HttpResponse r s text → v {
    ( vec_clear [u] . r body )
    ( bytes_extend_str . r body text )
}

// Replace the body with a copy of `bytes`. Source vector is BORROWED;
// this performs a bytewise copy via vec_extend.
@ response_set_body_bytes HttpResponse r ( Vec u ) bytes → v {
    ( vec_clear [u] . r body )
    ( vec_extend [u] . r body bytes )
}

// Make `p[0..n)` the body WITHOUT copying it: the body becomes a
// borrowed view (`vec_borrow_raw`) of the caller's buffer, the server
// writes it in place, and dropping the response releases only the view,
// never `p`. This is the large-body fast path — a precomputed asset, a
// cache entry, an mmap — where the copy `response_set_body_bytes` makes
// was the whole per-byte cost of the response.
//
// Contract (the borrow checker cannot see through a raw pointer, so it
// is yours): `p` stays alive and unchanged until the response has been
// written — in a handler that means a buffer that outlives the request,
// such as one owned by the app for its whole run. Anything that later
// appends to the body (a compressing middleware, say) detaches the view
// into an owned copy first; nothing ever frees `p` through the response.
@ response_set_body_borrowed HttpResponse r * u p i n → v {
    // In place, through the body's control block — `r` is a by-value
    // struct here, so a fresh handle assigned to `. r body` would reach
    // only this copy (the sanitizer run caught exactly that: the caller
    // kept a freed handle).
    ( vec_borrow_into [u] . r body p n )
}

// Same, borrowing the live range of an existing `( Vec u )`. Nothing ties
// the response to `bytes`, so the contract is the caller's to keep, and
// only an `unsafe` (or `raw`) caller may make it.
// requires: `bytes` stays alive and unchanged until the response has been
// written (a buffer that outlives every request, such as one main owns).
// SAFETY: the address and the length are of one live Vec, taken together;
// that it stays as it is until the response is written is the caller's half.
raw @ response_set_body_borrowed_bytes HttpResponse r ( Vec u ) bytes → v {
    ( response_set_body_borrowed r ( vec_data [u] bytes ) ( vec_len [u] bytes ) )
}

// JSON convenience: serialises `j` straight into the body (json_write —
// no String in between), and sets
// `Content-Type: application/json; charset=utf-8` IF no Content-Type
// header has been pinned yet (case-insensitive scan). Caller still
// owns `j` — we never consume it. A body built value by value, with no
// Json at all: json.nu's streaming writer onto `. r body`.
@ response_set_body_json HttpResponse r Json j → v {
    ( vec_clear [u] . r body )
    ( json_write . r body j )
    ? ( __has_header_ci . r headers `Content-Type` ) {} {
        ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    }
}

// ── Convenience builders ──────────────────────────────────────────────

@ response_text i status s text → HttpResponse {
    : HttpResponse r ( response_new status )
    ( response_set_header r `Content-Type` `text/plain; charset=utf-8` )
    ( response_set_body_str r text )
    ^ r
}

@ response_json i status Json j → HttpResponse {
    : HttpResponse r ( response_new status )
    ( response_set_body_json r j )
    ^ r
}

// 30x redirect. Default to 302; the caller passes whatever variant
// (301 / 303 / 307 / 308) is appropriate.
@ response_redirect i status s location → HttpResponse {
    : HttpResponse r ( response_new status )
    ( response_set_header r `Location` location )
    ( response_set_header r `Content-Length` `0` )
    ^ r
}

// 204 / 304 / etc — body-less response. Sets Content-Length: 0
// explicitly so dumb clients don't hang waiting for a body.
@ response_status_only i status → HttpResponse {
    : HttpResponse r ( response_new status )
    ( response_set_header r `Content-Length` `0` )
    ^ r
}

@ response_error i status s msg → HttpResponse {
    ^ ( response_text status msg )
}

// ── Serialisation ─────────────────────────────────────────────────────
// Build the on-the-wire byte sequence for `r`. The output is fully
// owned by the caller. Content-Length is
// auto-prepended unless the response carries a Transfer-Encoding
// header (RFC 7230 §3.3.2). Headers are emitted in insertion order.
// Append `str`'s bytes to `out`, dropping any CR (13) / LF (10). Header
// field names and values are emitted through this so a value reflected
// from untrusted input (a redirect Location, an echoed header, …) cannot
// inject `\r\n<injected-header>` and split the response (CWE-113). RFC
// 9110 §5.5 forbids CR/LF in field values anyway, so stripping them is
// lossless for any well-formed header.
// The String's own length is used, so nothing is re-measured; a NUL
// still ends the field there, as it did when this took a C string.
@ __push_header_no_crlf ( Vec u ) out String str → v {
    : i n ( string_len str )
    : *u p # *u ( string_data str )
    // Fast path — no NUL/CR/LF (every well-formed header): one vector
    // scan + one memcpy.
    : i hit ( simd_index_ctl3 p n )
    ? < hit 0 {
        ( bytes_extend_raw out # s p n )
    } {
        : ~ i k 0
        : ~ b more T
        ~ & more < k n {
            : i c & 255 # i . p k
            ? == c 0 { = more F } {
                ? | == c 13 == c 10 {} { ( vec_push [u] out # u c ) }
                = k + k 1
            }
        }
    }
}

@ response_serialize HttpResponse r → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] + 64 ( vec_len [u] . r body ) )
    ( response_serialize_to r out )
    ^ out
}

// Serialise APPENDING into a caller-owned buffer — the keep-alive
// server reuses one wire buffer across a connection's whole request
// stream instead of allocating (and freeing) a fresh Vec per response.
// Caller clears the buffer between responses; this only appends.
@ response_serialize_to HttpResponse r ( Vec u ) out → v {
    ( vec_reserve [u] out + 64 ( vec_len [u] . r body ) )
    ( response_serialize_head_to r out )
    // memcpy fast path — generic `vec_extend [u]` does a per-element
    // copy that's the dominant cost for large response bodies
    // (e.g. 330 KB base64 wasm payload). Replaced 2026-05-27 after
    // profiling nurlapi /build_wasm showed ~2.5 s of the 3 s total
    // wall-time was spent in this single byte-by-byte loop.
    ( bytes_extend_bytes out . r body )
}

// Serialise only the HEAD — status line, headers, the blank line —
// appending into `out`. The body stays where it is: the server writes
// head and body as two segments of one message (`tcp_write_all2`, a
// single sendmsg), which removes what used to be a full copy of every
// response body into the wire buffer. Content-Length still describes
// `r.body`, so the head is only valid paired with that body.
@ response_serialize_head_to HttpResponse r ( Vec u ) out → v {
    : s reason ( status_reason . r status )
    : i rlen ( nurl_str_len reason )
    : i hcount ( vec_len [Header] . r headers )
    : *Header hdata ( vec_data [Header] . r headers )
    // One pass sizes the head and spots the framing headers, one reserve,
    // then plain copies at a cursor: the head of a small response used to
    // be ~15 appends, each measuring, reserving and re-reading the Vec,
    // and two more header scans for Transfer-Encoding / Content-Length.
    // Status line, the Content-Length line and the blank line: 9 + 20 + 1
    // + 2, 16 + 20 + 2, and 2 bytes at most.
    : ~ i need + 72 rlen
    : ~ b has_te F
    : ~ b has_cl F
    : ~ i k 0
    ~ < k hcount {
        : *Header hp # *Header + # i hdata * k Z Header
        : i nl ( string_len . . hp 0 name )
        = need + + + need nl ( string_len . . hp 0 value ) 4
        ? & == nl 17 ! has_te { = has_te ( _header_name_eq_ci_n . . hp 0 name `Transfer-Encoding` 17 ) } {}
        ? & == nl 14 ! has_cl { = has_cl ( _header_name_eq_ci_n . . hp 0 name `Content-Length` 14 ) } {}
        = k + k 1
    }
    ( vec_reserve [u] out need )
    : *u base ( vec_data [u] out )
    : ~ i at ( vec_len [u] out )

    // ── Status line: "HTTP/1.1 <code> <reason>\r\n" ──
    = at ( __wire_lit base at `HTTP/1.1 ` 9 )
    = at ( __wire_int base at . r status )
    = . base at # u 32
    = at + at 1
    = at ( __wire_lit base at reason rlen )
    = at ( __wire_lit base at `\r\n` 2 )

    // ── Header lines, in insertion order ──
    = k 0
    ~ < k hcount {
        : *Header hp # *Header + # i hdata * k Z Header
        = at ( __wire_field base at . . hp 0 name )
        = at ( __wire_lit base at `: ` 2 )
        = at ( __wire_field base at . . hp 0 value )
        = at ( __wire_lit base at `\r\n` 2 )
        = k + k 1
    }

    // ── Auto-Content-Length (unless TE was set) ──
    ? & ! has_te ! has_cl {
        = at ( __wire_lit base at `Content-Length: ` 16 )
        = at ( __wire_int base at ( vec_len [u] . r body ) )
        = at ( __wire_lit base at `\r\n` 2 )
    } {}

    // ── Blank line ──
    = at ( __wire_lit base at `\r\n` 2 )
    ( vec_set_len [u] out at )
}

// The head writers: each copies into reserved room at base[at..] and
// returns the new end.
@ __wire_lit * u base i at s lit i n → i {
    ( nurl_memcpy # *u + # i base at # *u lit n )
    ^ + at n
}

// Decimal `n` (no leading zeros, '-' for negatives), as bytes_push_int
// writes it: the loop runs on the non-positive magnitude, so the minimum
// i64 needs no special case.
@ __wire_int * u base i at i n → i {
    : i m ? < n 0 n - 0 n
    : ~ i nd 1
    : ~ i t m
    ~ <= t -10 { = t / t 10 = nd + nd 1 }
    : ~ i pos at
    ? < n 0 { = . base pos # u 45 = pos + pos 1 } {}
    : ~ i q - + pos nd 1
    = t m
    ~ >= q pos {
        = . base q # u + 48 - 0 % t 10
        = t / t 10
        = q - q 1
    }
    ^ + pos nd
}

// A header field name or value, with any CR (13) / LF (10) dropped. A
// field reflected from untrusted input (a redirect Location, an echoed
// header, …) cannot inject `\r\n<injected-header>` and split the
// response (CWE-113); RFC 9110 §5.5 forbids CR/LF in field values
// anyway, so stripping them is lossless for any well-formed header. A
// NUL ends the field there. The String's own length is used, so nothing
// is re-measured.
@ __wire_field * u base i at String str → i {
    : i n ( string_len str )
    : *u p # *u ( string_data str )
    // Fast path — no NUL/CR/LF (every well-formed header): one vector
    // scan + one copy.
    ? < ( simd_index_ctl3 p n ) 0 {
        ( nurl_memcpy # *u + # i base at p n )
        ^ + at n
    } {}
    : ~ i pos at
    : ~ i k 0
    : ~ b more T
    ~ & more < k n {
        : i c & 255 # i . p k
        ? == c 0 { = more F } {
            ? | == c 13 == c 10 {} { = . base pos # u c = pos + pos 1 }
            = k + k 1
        }
    }
    ^ pos
}

// Case-insensitive header presence check. Direct *Header iteration —
// a zero-copy borrow, not a workaround; see http_request.nu's note
// (the old `vec_get [Header]` miscompile was fixed 2026-05-14).
@ __has_header_ci ( Vec Header ) hs s name → b {
    : i n ( vec_len [Header] hs )
    : *Header hdata ( vec_data [Header] hs )
    : i name_n ( nurl_str_len name )
    : ~ i k 0
    ~ < k n {
        : Header h . hdata k
        ? ( _header_name_eq_ci_n . h name name name_n ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Case-insensitive ASCII compare between an owned String and a
// NUL-terminated raw `s`.
@ _header_name_eq_ci String name s raw → b {
    ^ ( _header_name_eq_ci_n name raw ( nurl_str_len raw ) )
}

// The same with `raw`'s length already known, for the loops that test
// one name against every header: the name is measured once and most
// headers are rejected on length alone.
// requires: lb <= nurl_str_len raw (`raw` has at least `lb` bytes).
// SAFETY: the compare runs only when the name has exactly `lb` bytes, over
// `la` = `lb` of each: the name's own, and the ones the caller vouches for in
// `raw`.
raw @ _header_name_eq_ci_n String name s raw i lb → b {
    : i la ( string_len name )
    ? != la lb { ^ F } {}
    ? == la 0 { ^ T } {}
    ^ ( simd_bytes_eq_ci # *u ( string_data name ) # *u raw la )
}

// ── Status reason phrases (RFC 7231 §6) ──────────────────────────────

// Returned as a borrowed raw `s` — callers MUST NOT free. Covers the
// common 1xx/2xx/3xx/4xx/5xx codes; unknown codes get a generic
// "Unknown" placeholder so the wire bytes stay parseable.
@ status_reason i code → s {
    ? == code 100 { ^ `Continue` } {}
    ? == code 101 { ^ `Switching Protocols` } {}
    ? == code 200 { ^ `OK` } {}
    ? == code 201 { ^ `Created` } {}
    ? == code 202 { ^ `Accepted` } {}
    ? == code 204 { ^ `No Content` } {}
    ? == code 205 { ^ `Reset Content` } {}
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
    ? == code 406 { ^ `Not Acceptable` } {}
    ? == code 408 { ^ `Request Timeout` } {}
    ? == code 409 { ^ `Conflict` } {}
    ? == code 410 { ^ `Gone` } {}
    ? == code 411 { ^ `Length Required` } {}
    ? == code 413 { ^ `Payload Too Large` } {}
    ? == code 414 { ^ `URI Too Long` } {}
    ? == code 415 { ^ `Unsupported Media Type` } {}
    ? == code 418 { ^ `I'm a teapot` } {}
    ? == code 422 { ^ `Unprocessable Entity` } {}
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

// ── Chunked streaming over a live TcpConn (Phase 3.3) ─────────────────
//
// These helpers are required for SSE / MCP HTTP transport. Layering:
//
//   ( response_begin_chunked conn 200 hs )
//     → emits the status line, every header in `hs`, and forces
//       `Transfer-Encoding: chunked\r\n\r\n` (regardless of what the
//       caller's headers contain). After this returns, the wire is in
//       chunk-frame state.
//   ( response_write_chunk conn bytes )*
//     → emits `<hex-len>\r\n<bytes>\r\n`. Empty `bytes` Vecs are
//       silently skipped — sending a zero-length chunk would terminate
//       the response prematurely.
//   ( response_end_chunked conn )
//     → emits the terminator `0\r\n\r\n`. After this, no further
//       `response_write_chunk` calls are valid on `conn` for THIS
//       response.

@ response_begin_chunked TcpConn c i status ( Vec Header ) hs → !v NetErr {
    : ( Vec u ) head ( vec_with_cap [u] 128 )
    ( bytes_extend_str head `HTTP/1.1 ` )
    ( bytes_push_int head status )
    ( bytes_extend_str head ` ` )
    ( bytes_extend_str head ( status_reason status ) )
    ( bytes_extend_str head `\r\n` )

    : i hcount ( vec_len [Header] hs )
    : *Header hdata ( vec_data [Header] hs )
    : ~ i k 0
    ~ < k hcount {
        : Header h . hdata k
        : s nm ( string_data . h name )
        // Suppress any caller-supplied Transfer-Encoding / Content-Length
        // — we always force chunked, never both.
        : b is_te != 0 ( nurl_str_eq nm `Transfer-Encoding` )
        : b is_cl != 0 ( nurl_str_eq nm `Content-Length` )
        ? & ! is_te ! is_cl {
            ( __push_header_no_crlf head . h name )
            ( bytes_extend_str head `: ` )
            ( __push_header_no_crlf head . h value )
            ( bytes_extend_str head `\r\n` )
        } {}
        = k + k 1
    }

    ( bytes_extend_str head `Transfer-Encoding: chunked\r\n\r\n` )
    ( http_answers status )
    : !v NetErr wr ( tcp_write_all c head )
    ^ wr
}

@ response_write_chunk TcpConn c ( Vec u ) chunk → !v NetErr {
    : i n ( vec_len [u] chunk )
    ? <= n 0 { ^ @ !v NetErr { T 0 } } {}

    : ( Vec u ) frame ( vec_with_cap [u] + n 16 )
    ( __append_hex_size frame n )
    ( bytes_extend_str frame `\r\n` )
    ( vec_extend [u] frame chunk )
    ( bytes_extend_str frame `\r\n` )
    : !v NetErr wr ( tcp_write_all c frame )
    ^ wr
}

@ response_end_chunked TcpConn c → !v NetErr {
    ^ ( tcp_write_str c `0\r\n\r\n` )
}

// Format `n` (>=0) as lowercase hex without leading zeros and append
// onto `out`. Special-cases 0 → "0".
@ __append_hex_size ( Vec u ) out i n → v {
    ? <= n 0 {
        ( vec_push [u] out # u 48 )  // '0'
    } {
        // Walk MSB → LSB by extracting each nibble. 64-bit values fit in
        // 16 hex digits. `started` skips leading zero nibbles.
        : ~ b started F
        : ~ i shift 60
        ~ >= shift 0 {
            : i nib & 15 / n ( __pow2 shift )
            ? | started != nib 0 {
                = started T
                ? < nib 10 { ( vec_push [u] out # u + 48 nib ) } {
                    ( vec_push [u] out # u + 87 nib ) }
            } {}
            = shift - shift 4
        }
    }
}

// Cheap 2^n (n in [0..63]) — `<<` exists but spelling is `<` `<` here
// is wrong; use a multiplication-loop fallback. Only hit by hex
// formatting (≤16 iterations).
@ __pow2 i n → i {
    : ~ i v 1
    : ~ i k 0
    ~ < k n {
        = v * v 2
        = k + k 1
    }
    ^ v
}
