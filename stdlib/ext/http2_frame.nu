// stdlib/ext/http2_frame.nu — RFC 9113 HTTP/2 frame protocol.
//
// Server-side. Covers the binary framing layer that sits between the
// TCP/TLS bytes and the per-stream HEADERS/DATA semantics:
//
//   - 9-byte frame header (Length:24 + Type:8 + Flags:8 + R:1 + StreamID:31)
//   - All 10 frame types as constants (§11.1)
//   - All common flag bits as constants
//   - Connection preface "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n" (§3.4)
//   - Round-trippable pure builders (h2_serialize_frame, h2_parse_frame)
//   - Socket-bound I/O (h2_read_frame, h2_write_frame, h2_read_preface)
//   - One-shot helpers for connection-level frames (SETTINGS / PING /
//     GOAWAY / WINDOW_UPDATE / RST_STREAM)
//
// The frame layer is intentionally validation-light — only structural
// invariants enforced here. Stream-state, flow-control and HPACK
// validation live in `stdlib/ext/http2_conn.nu` because they depend on
// per-connection state the framer doesn't have visibility into.
//
// Memory model: H2Frame.payload is OWNED. Caller frees via h2_frame_free.
// h2_write_frame BORROWS the payload (TCP write semantics).
//
// RFC references throughout. Section numbers are RFC 9113 (the
// HTTP/2 update that obsoletes RFC 7540 — same wire format).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/core/slice.nu`

// ── Constants ─────────────────────────────────────────────────────────

// RFC 9113 §11.1 — frame type registry.
@ h2_type_data → i { ^ 0 }

@ h2_type_headers → i { ^ 1 }

@ h2_type_priority → i { ^ 2 }  // deprecated (RFC 9218); ignored
@ h2_type_rst_stream → i { ^ 3 }

@ h2_type_settings → i { ^ 4 }

@ h2_type_push_promise → i { ^ 5 }  // deprecated; we never send
@ h2_type_ping → i { ^ 6 }

@ h2_type_goaway → i { ^ 7 }

@ h2_type_window_update → i { ^ 8 }

@ h2_type_continuation → i { ^ 9 }

// RFC 9113 §6 — flag bit registry (positions; combine via |).
@ h2_flag_end_stream → i { ^ 1 }  // DATA, HEADERS
@ h2_flag_ack → i { ^ 1 }  // SETTINGS, PING (same bit, different mnemonic)
@ h2_flag_end_headers → i { ^ 4 }  // HEADERS, PUSH_PROMISE, CONTINUATION
@ h2_flag_padded → i { ^ 8 }  // DATA, HEADERS, PUSH_PROMISE
@ h2_flag_priority → i { ^ 32 }  // HEADERS

// RFC 9113 §3.4 — connection preface. Exact 24-byte ASCII string the
// client MUST send before any frame.
@ h2_conn_preface → s { ^ `PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n` }

@ h2_conn_preface_len → i { ^ 24 }

// RFC 9113 §6.5.2 — SETTINGS parameter identifiers.
@ h2_settings_header_table_size → i { ^ 1 }

@ h2_settings_enable_push → i { ^ 2 }

@ h2_settings_max_concurrent_streams → i { ^ 3 }

@ h2_settings_initial_window_size → i { ^ 4 }

@ h2_settings_max_frame_size → i { ^ 5 }

@ h2_settings_max_header_list_size → i { ^ 6 }

// RFC 8441 §3 — the server takes extended CONNECT (`:protocol`).
@ h2_settings_enable_connect_protocol → i { ^ 8 }

// RFC 9113 §7 — error code registry.
@ h2_err_no_error → i { ^ 0 }

@ h2_err_protocol_error → i { ^ 1 }

@ h2_err_internal_error → i { ^ 2 }

@ h2_err_flow_control_error → i { ^ 3 }

@ h2_err_settings_timeout → i { ^ 4 }

@ h2_err_stream_closed → i { ^ 5 }

@ h2_err_frame_size_error → i { ^ 6 }

@ h2_err_refused_stream → i { ^ 7 }

@ h2_err_cancel → i { ^ 8 }

@ h2_err_compression_error → i { ^ 9 }

@ h2_err_connect_error → i { ^ 10 }

@ h2_err_enhance_your_calm → i { ^ 11 }

@ h2_err_inadequate_security → i { ^ 12 }

@ h2_err_http_1_1_required → i { ^ 13 }

// Default + spec-mandated SETTINGS values (RFC 9113 §6.5.2).
@ h2_default_max_frame_size → i { ^ 16384 }  // 2^14
@ h2_max_frame_size_upper_bound → i { ^ 16777215 }  // 2^24 - 1
@ h2_default_initial_window_size → i { ^ 65535 }  // 2^16 - 1
@ h2_default_header_table_size → i { ^ 4096 }  // §6.5.2 default
@ h2_max_window_size → i { ^ 2147483647 }  // 2^31 - 1
@ h2_max_stream_id → i { ^ 2147483647 }  // 2^31 - 1 (R bit excluded)

// ── Types ─────────────────────────────────────────────────────────────

: H2Frame {
    i frame_type  // 0..9 per h2_type_*
    i flags  // bit field; meaning depends on type
    i stream_id  // 0 for connection frames, odd for client-initiated
    ( Vec u ) payload  // OWNED; serialized payload bytes (post-padding-strip)
}

: | H2FrameErr {
    H2FrameBadPreface  // connection preface didn't match
    H2FrameReadIo  // socket read failed
    H2FrameReadShort  // peer closed mid-frame
    H2FrameReadTimeout  // the socket's receive deadline fired (idle connection)
    H2FrameWriteIo  // socket write failed
    H2FrameOversized  // length > MAX_FRAME_SIZE
    H2FrameBadStreamId  // reserved bit set or zero where positive required
    H2FrameBadPadding  // pad length > payload length
    H2FrameWouldBlock  // bounded queued writer has no room yet
    H2FrameOther
}

@ h2_frame_err_name H2FrameErr e → s {
    ^ ?? e {
        H2FrameBadPreface → `H2FrameBadPreface`
        H2FrameReadIo → `H2FrameReadIo`
        H2FrameReadShort → `H2FrameReadShort`
        H2FrameReadTimeout → `H2FrameReadTimeout`
        H2FrameWriteIo → `H2FrameWriteIo`
        H2FrameOversized → `H2FrameOversized`
        H2FrameBadStreamId → `H2FrameBadStreamId`
        H2FrameBadPadding → `H2FrameBadPadding`
        H2FrameWouldBlock → `H2FrameWouldBlock`
        H2FrameOther → `H2FrameOther`
    }
}

@ h2_frame_free sink H2Frame f → v {}

// ── Pure serializer ───────────────────────────────────────────────────

// Encode a frame to its 9+payload byte form. Caller-side cap on
// payload length (`max_frame_size`) prevents an accidental oversend.
// Stream ID is masked to 31 bits — caller-supplied negative or
// over-2^31 values silently clip rather than emit garbage R bit.
// Append one 9-byte frame header (RFC 9113 §4.1): 24-bit big-endian
// length, type, flags, 31-bit big-endian stream id with the reserved bit
// clear. The one place the header layout is spelled out —
// h2_serialize_frame and the server's coalesced HEADERS+DATA write both
// go through it.
@ h2_push_frame_header ( Vec u ) out i length i ftype i flags i stream_id → v {
    ( vec_push [u] out # u & 255 >> length 16 )
    ( vec_push [u] out # u & 255 >> length 8 )
    ( vec_push [u] out # u & 255 length )
    ( vec_push [u] out # u & 255 ftype )
    ( vec_push [u] out # u & 255 flags )
    ( bytes_push_u32_be out # u32 & 2147483647 stream_id )
}

@ h2_serialize_frame H2Frame f i max_frame_size → !( Vec u ) H2FrameErr {
    : i n ( vec_len [u] . f payload )
    ? > n max_frame_size {
        ^ @ !( Vec u ) H2FrameErr { F H2FrameOversized }
    } {}
    : ( Vec u ) out ( vec_with_cap [u] + 9 n )
    ( h2_push_frame_header out n . f frame_type . f flags . f stream_id )
    ? > n 0 { ( vec_extend [u] out . f payload ) } {}
    ^ @ !( Vec u ) H2FrameErr { T out }
}

// ── Pure parser (for offline tests + buffer-based servers) ────────────

: H2ParsedFrame {
    H2Frame frame
    i consumed  // bytes consumed from input (9 + payload_len)
}

@ h2_parsed_frame_free sink H2ParsedFrame p → v {}

// Parse one frame from a byte buffer starting at `from`. Returns
// H2FrameReadShort when fewer than 9+payload_len bytes are available
// (caller fills the buffer further and retries). Pure — no I/O. A
// negative `from` is no offset into the buffer: H2FrameOther.
@ h2_parse_frame ( Vec u ) buf i from → !H2ParsedFrame H2FrameErr {
    : i n ( vec_len [u] buf )
    ? < from 0 { ^ @ !H2ParsedFrame H2FrameErr { F H2FrameOther } } {}
    ? < - n from 9 {
        ^ @ !H2ParsedFrame H2FrameErr { F H2FrameReadShort }
    } {}
    : *u p ( vec_data [u] buf )
    : i l0 # i . p + from 0
    : i l1 # i . p + from 1
    : i l2 # i . p + from 2
    : i length + + << l0 16 << l1 8 l2
    : i ftype # i . p + from 3
    : i fflags # i . p + from 4
    : i s0 # i . p + from 5
    : i s1 # i . p + from 6
    : i s2 # i . p + from 7
    : i s3 # i . p + from 8
    // Mask off the reserved bit (top bit of s0).
    : i stream_id + + + << & s0 127 24 << s1 16 << s2 8 s3
    ? < - n + from 9 length {
        ^ @ !H2ParsedFrame H2FrameErr { F H2FrameReadShort }
    } {}
    // The payload is one copy of its bytes (checked in range above).
    : ( Vec u ) payload ( vec_with_cap [u] length )
    ? > length 0 {
        ( nurl_memcpy ( vec_data [u] payload ) # *u + # i p + from 9 length )
        : b _ok ( vec_set_len [u] payload length )
    } {}
    ^ @ !H2ParsedFrame H2FrameErr {
        T @ H2ParsedFrame {
            @ H2Frame { ftype fflags stream_id payload }
            + 9 length
        }
    }
}

// ── Socket I/O ────────────────────────────────────────────────────────

// Read exactly N bytes from `conn`. Mirrors __ws_read_exact's shape.
@ __h2_read_exact TcpConn conn i n → !( Vec u ) H2FrameErr {
    ? <= n 0 {
        ^ @ !( Vec u ) H2FrameErr { T ( vec_new [u] ) }
    } {}
    : ( Vec u ) buf ( vec_with_cap [u] n )
    : ~ i remaining n
    : ~ i status 1
    : ~ H2FrameErr last H2FrameReadIo
    ~ & == status 1 > remaining 0 {
        : i want ? > remaining 4096 4096 remaining
        : !( Vec u ) NetErr r ( tcp_read_chunk conn want )
        ?? r {
            T chunk → {
                : i got ( vec_len [u] chunk )
                ( vec_extend [u] buf chunk )
                = remaining - remaining got
            }
            F e → {
                : s nm ( net_err_name e )
                ? != 0 ( nurl_str_eq nm `NetClosed` )
                { = last H2FrameReadShort }
                { = last H2FrameReadIo }
                = status 0
            }
        }
    }
    ? == status 0 {
        ^ @ !( Vec u ) H2FrameErr { F last }
    } {}
    ^ @ !( Vec u ) H2FrameErr { T buf }
}

// Validate the 24-byte client connection preface. Caller invokes this
// before any other read. Returns H2FrameBadPreface on mismatch — the
// server SHOULD reply with a GOAWAY+protocol_error and close.
@ h2_read_preface TcpConn conn → !v H2FrameErr {
    : !( Vec u ) H2FrameErr r ( __h2_read_exact conn ( h2_conn_preface_len ) )
    ?? r {
        T buf → {
            : i n ( vec_len [u] buf )
            : *u p ( vec_data [u] buf )
            : s want ( h2_conn_preface )
            : ( Slice u ) want_v ( slice_of_str want )
            : ~ b ok T
            : ~ i k 0
            ~ & ok < k n {
                ? != # i . p k ( slice_byte want_v k ) { = ok F } {}
                = k + k 1
            }
            ? ok {
                ^ @ !v H2FrameErr { T 0 }
            } {
                ^ @ !v H2FrameErr { F H2FrameBadPreface }
            }
        }
        F e → { ^ @ !v H2FrameErr { F e } }
    }
}

// Client-side counterpart to h2_read_preface: write the 24-byte
// connection preface. A client MUST send this (RFC 9113 §3.4) as the
// very first bytes on the connection, before its SETTINGS frame.
@ h2_write_preface TcpConn conn → !v H2FrameErr {
    : ( Vec u ) buf ( bytes_from_str ( h2_conn_preface ) )
    : !v NetErr wr ( tcp_write_all conn buf )
    ?? wr {
        T _ → { ^ @ !v H2FrameErr { T 0 } }
        F _ → { ^ @ !v H2FrameErr { F H2FrameWriteIo } }
    }
}

// Read one frame off `conn`. Honours `max_frame_size` (peer SETTINGS) —
// frames larger than that MUST be rejected with FRAME_SIZE_ERROR per
// RFC 9113 §4.2.
@ h2_read_frame TcpConn conn i max_frame_size → !H2Frame H2FrameErr {
    : !( Vec u ) H2FrameErr hr ( __h2_read_exact conn 9 )
    : ~ i length 0
    : ~ i ftype 0
    : ~ i fflags 0
    : ~ i stream_id 0
    ?? hr {
        T hdr → {
            : *u p ( vec_data [u] hdr )
            : i l0 # i . p 0
            : i l1 # i . p 1
            : i l2 # i . p 2
            = length + + << l0 16 << l1 8 l2
            = ftype # i . p 3
            = fflags # i . p 4
            : i s0 # i . p 5
            : i s1 # i . p 6
            : i s2 # i . p 7
            : i s3 # i . p 8
            = stream_id + + + << & s0 127 24 << s1 16 << s2 8 s3
        }
        F e → { ^ @ !H2Frame H2FrameErr { F e } }
    }
    ? > length max_frame_size {
        ^ @ !H2Frame H2FrameErr { F H2FrameOversized }
    } {}
    : !( Vec u ) H2FrameErr pr ( __h2_read_exact conn length )
    ?? pr {
        T payload → {
            ^ @ !H2Frame H2FrameErr {
                T @ H2Frame { ftype fflags stream_id payload }
            }
        }
        F e → { ^ @ !H2Frame H2FrameErr { F e } }
    }
}

// ── Buffered reads ────────────────────────────────────────────────────
//
// `rx` is a connection-level receive buffer owned by the caller (the
// server's H2Connection). Bytes land in it with tcp_read_into — one
// recv(2) straight into spare capacity, up to 16 KB at a time — so a
// frame that arrived together with its predecessors costs no syscall at
// all, where h2_read_frame above pays a 9-byte header read plus a payload
// read for every frame. It is also what lets the HTTP/1.1 keep-alive
// loop hand a connection over to HTTP/2 (RFC 9113 §3.4 prior knowledge)
// after it has already read the first bytes: the preface and whatever
// followed it are simply the initial contents of `rx`.

// Top `rx` up to at least `n` bytes. ReadShort = the peer closed first,
// ReadTimeout = the socket's receive deadline fired with the buffer still
// short (an idle connection), ReadIo = anything else.
@ __h2_rx_ensure TcpConn conn ( Vec u ) rx i n → !v H2FrameErr {
    ~ < ( vec_len [u] rx ) n {
        : !i NetErr r ( tcp_read_into conn rx 16384 )
        ?? r {
            T got → {
                ? <= got 0 { ^ @ !v H2FrameErr { F H2FrameReadIo } } {}
            }
            F e → {
                : s nm ( net_err_name e )
                ? != 0 ( nurl_str_eq nm `NetClosed` ) {
                    ^ @ !v H2FrameErr { F H2FrameReadShort }
                } {}
                ? != 0 ( nurl_str_eq nm `NetTimeout` ) {
                    ^ @ !v H2FrameErr { F H2FrameReadTimeout }
                } {}
                ^ @ !v H2FrameErr { F H2FrameReadIo }
            }
        }
    }
    ^ @ !v H2FrameErr { T 0 }
}

// Drop the first `n` bytes of rx (the tail moves down in place); n <= 0
// drops nothing.
@ h2_rx_consume ( Vec u ) rx i n → v {
    ? <= n 0 { ^ } {}
    : i total ( vec_len [u] rx )
    ? >= n total { ( vec_clear [u] rx ) } {
        : i remaining - total n
        : *u p ( vec_data [u] rx )
        ( nurl_memmove # s p # s # *u + # i p n remaining )
        ( vec_set_len [u] rx remaining )
    }
}

// Validate and consume the 24-byte client connection preface at the
// front of rx (RFC 9113 §3.4), reading more if it is not all there yet.
@ h2_read_preface_buf TcpConn conn ( Vec u ) rx → !v H2FrameErr {
    : !v H2FrameErr er ( __h2_rx_ensure conn rx ( h2_conn_preface_len ) )
    ?? er { T _ → {} F e → { ^ @ !v H2FrameErr { F e } } }
    : *u p ( vec_data [u] rx )
    : s want ( h2_conn_preface )
    : ( Slice u ) want_v ( slice_of_str want )
    : ~ b ok T
    : ~ i k 0
    ~ & ok < k ( h2_conn_preface_len ) {
        ? != # i . p k ( slice_byte want_v k ) { = ok F } {}
        = k + k 1
    }
    ? ok {} { ^ @ !v H2FrameErr { F H2FrameBadPreface } }
    ( h2_rx_consume rx ( h2_conn_preface_len ) )
    ^ @ !v H2FrameErr { T 0 }
}

// Read one frame through rx. Same contract as h2_read_frame: the payload
// is a fresh owned Vec, padding not yet stripped.
@ h2_read_frame_buf TcpConn conn ( Vec u ) rx i max_frame_size → !H2Frame H2FrameErr {
    : !v H2FrameErr hr ( __h2_rx_ensure conn rx 9 )
    ?? hr { T _ → {} F e → { ^ @ !H2Frame H2FrameErr { F e } } }
    : *u p ( vec_data [u] rx )
    : i l0 # i . p 0
    : i l1 # i . p 1
    : i l2 # i . p 2
    : i length + + << l0 16 << l1 8 l2
    : i ftype # i . p 3
    : i fflags # i . p 4
    : i s0 # i . p 5
    : i s1 # i . p 6
    : i s2 # i . p 7
    : i s3 # i . p 8
    : i stream_id + + + << & s0 127 24 << s1 16 << s2 8 s3
    ? > length max_frame_size {
        ^ @ !H2Frame H2FrameErr { F H2FrameOversized }
    } {}
    : !v H2FrameErr pr ( __h2_rx_ensure conn rx + 9 length )
    ?? pr { T _ → {} F e → { ^ @ !H2Frame H2FrameErr { F e } } }
    : ( Vec u ) payload ( vec_with_cap [u] ? > length 0 length 1 )
    ? > length 0 {
        // Re-read the data pointer: the top-up above may have reallocated.
        : *u q ( vec_data [u] rx )
        ( nurl_memcpy ( vec_data [u] payload ) # *u + # i q 9 length )
        ( vec_set_len [u] payload length )
    } {}
    ( h2_rx_consume rx + 9 length )
    ^ @ !H2Frame H2FrameErr { T @ H2Frame { ftype fflags stream_id payload } }
}

// Write a frame. Borrows the payload; caller still owns it.
@ h2_write_frame TcpConn conn H2Frame f i max_frame_size → !v H2FrameErr {
    : !( Vec u ) H2FrameErr sr ( h2_serialize_frame f max_frame_size )
    ?? sr {
        T wire → {
            : !v NetErr wr ( tcp_write_all conn wire )
            ?? wr {
                T _ → { ^ @ !v H2FrameErr { T 0 } }
                F _ → { ^ @ !v H2FrameErr { F H2FrameWriteIo } }
            }
        }
        F e → { ^ @ !v H2FrameErr { F e } }
    }
}

// ── One-shot connection-level senders ────────────────────────────────

: H2Setting { i id i value }

// SETTINGS frame with N (id,value) pairs. Stream ID is always 0
// (RFC 9113 §6.5).
@ h2_send_settings TcpConn conn ( Vec H2Setting ) settings → !v H2FrameErr {
    : i n ( vec_len [H2Setting] settings )
    : ( Vec u ) payload ( vec_with_cap [u] * n 6 )
    : *H2Setting sp ( vec_data [H2Setting] settings )
    : ~ i k 0
    ~ < k n {
        : H2Setting s . sp k
        ( bytes_push_u16_be payload # u16 . s id )
        ( bytes_push_u32_be payload # u32 . s value )
        = k + k 1
    }
    : H2Frame f @ H2Frame { ( h2_type_settings ) 0 0 payload }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// SETTINGS ACK — empty payload, ACK flag set.
@ h2_send_settings_ack TcpConn conn → !v H2FrameErr {
    : H2Frame f @ H2Frame {
        ( h2_type_settings ) ( h2_flag_ack ) 0 ( vec_new [u] )
    }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// PING with opaque 8-byte payload — peer responds with same payload +
// ACK flag. Used for RTT measurement and idle-connection keepalive.
@ h2_send_ping TcpConn conn ( Vec u ) opaque → !v H2FrameErr {
    ? != 8 ( vec_len [u] opaque ) {
        ^ @ !v H2FrameErr { F H2FrameOther }
    } {}
    : ( Vec u ) p ( vec_with_cap [u] 8 )
    ( vec_extend [u] p opaque )
    : H2Frame f @ H2Frame { ( h2_type_ping ) 0 0 p }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// PING ACK — same 8-byte payload as the inbound PING, ACK flag set.
@ h2_send_ping_ack TcpConn conn ( Vec u ) opaque → !v H2FrameErr {
    ? != 8 ( vec_len [u] opaque ) {
        ^ @ !v H2FrameErr { F H2FrameOther }
    } {}
    : ( Vec u ) p ( vec_with_cap [u] 8 )
    ( vec_extend [u] p opaque )
    : H2Frame f @ H2Frame {
        ( h2_type_ping ) ( h2_flag_ack ) 0 p
    }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// GOAWAY — signal graceful shutdown. last_stream_id is the highest
// stream the server PROMISES to process; streams above will be
// refused. Debug info is borrowed.
@ h2_send_goaway TcpConn conn i last_stream_id i error_code s debug → !v H2FrameErr {
    : i dn ( nurl_str_len debug )
    : ( Vec u ) p ( vec_with_cap [u] + 8 dn )
    : i lsid & 2147483647 last_stream_id
    ( bytes_push_u32_be p # u32 lsid )
    ( bytes_push_u32_be p # u32 error_code )
    ? > dn 0 { ( bytes_extend_str p debug ) } {}
    : H2Frame f @ H2Frame { ( h2_type_goaway ) 0 0 p }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// WINDOW_UPDATE — grant flow-control credit. stream_id=0 means
// connection-level; non-zero targets a specific stream.
@ h2_send_window_update TcpConn conn i stream_id i increment → !v H2FrameErr {
    : ( Vec u ) p ( vec_with_cap [u] 4 )
    : i inc & 2147483647 increment
    ( bytes_push_u32_be p # u32 inc )
    : H2Frame f @ H2Frame { ( h2_type_window_update ) 0 stream_id p }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// RST_STREAM — abort a single stream with an error code.
@ h2_send_rst_stream TcpConn conn i stream_id i error_code → !v H2FrameErr {
    : ( Vec u ) p ( vec_with_cap [u] 4 )
    ( bytes_push_u32_be p # u32 error_code )
    : H2Frame f @ H2Frame { ( h2_type_rst_stream ) 0 stream_id p }
    : !v H2FrameErr r ( h2_write_frame conn f ( h2_max_frame_size_upper_bound ) )
    ^ r
}

// ── DATA payload helpers ─────────────────────────────────────────────

// DATA frame can carry an optional pad-length byte + padding bytes when
// PADDED flag is set (§6.1). This helper strips padding from a freshly
// read DATA payload, returning just the application data range.
//
// Returns H2FrameBadPadding if pad_length > payload_length - 1.
@ h2_data_strip_padding H2Frame f → !( Vec u ) H2FrameErr {
    : i n ( vec_len [u] . f payload )
    : b padded != 0 & . f flags ( h2_flag_padded )
    ? ! padded {
        : ( Vec u ) copy ( vec_with_cap [u] n )
        ( vec_extend [u] copy . f payload )
        ^ @ !( Vec u ) H2FrameErr { T copy }
    } {}
    ? < n 1 {
        ^ @ !( Vec u ) H2FrameErr { F H2FrameBadPadding }
    } {}
    : *u p ( vec_data [u] . f payload )
    : i pad_len # i . p 0
    ? > + pad_len 1 n {
        ^ @ !( Vec u ) H2FrameErr { F H2FrameBadPadding }
    } {}
    : i data_len - - n 1 pad_len
    : ( Vec u ) out ( vec_with_cap [u] data_len )
    ? > data_len 0 {
        ( nurl_memcpy ( vec_data [u] out ) # *u + # i p 1 data_len )
        : b _ok ( vec_set_len [u] out data_len )
    } {}
    ^ @ !( Vec u ) H2FrameErr { T out }
}

// A bounded ordered HTTP/2 wire writer. A queued frame is serialized and TLS
// sealed exactly once, straight onto the tail of `pending`: the 9-byte header
// goes through the writer's own scratch `head`, the payload is read from the
// caller's buffer — no per-frame wire Vec, no second copy. Partial socket
// writes retain their offset. All frames on a connection (including control
// frames) must share this writer so neither HTTP/2 bytes nor TLS record
// sequence numbers can interleave on backpressure. queue borrows its frame and
// never touches the socket; flush never waits for writability or reads a
// socket. The owner flushes once per read attempt, so every frame queued
// while handling one batch of peer frames — the HEADERS and DATA of every
// response, every WINDOW_UPDATE and ACK — leaves in ONE send, and waits for
// read OR write readiness through tcp_wait_io when both sides need progress.
// A failed write is fatal.
//
// state: [0] flushed offset into pending, [1] failed, [2] starved — a queue
// was refused for lack of room, so the owner owes the application a control
// event once a flush frees some, [3] wire bytes ever queued, [4] wire bytes
// ever written (so an owner can tell when a frame it queued has left:
// h2_frame_writer_mark, h2_frame_writer_written).
: H2FrameWriter { TcpConn tcp ( Vec u ) pending ( Vec u ) head ( Vec i ) state i max_pending }

@ h2_frame_writer TcpConn tcp i max_pending → H2FrameWriter {
    ^ @ H2FrameWriter { tcp ( vec_new [u] ) ( vec_with_cap [u] 9 ) ( vec_zeroed [i] 5 ) max_pending }
}

// The state words, in place (a Vec so that every copy of the writer shares
// them and the writer's owner releases them). Read and written through the
// Vec's checked accessors: the writer is a plain struct, so its `state` is
// whatever Vec it was built with — a missing word reads as 0.
@ __h2w_get H2FrameWriter writer i k → i {
    ?? ( vec_get [i] . writer state k ) { T x → ^ x F → ^ 0 }
}

@ __h2w_set H2FrameWriter writer i k i x → v { : b _s ( vec_set [i] . writer state k x ) }

// Let go of `writer` now rather than at the end of its owner's scope.
@ h2_frame_writer_free sink H2FrameWriter writer → v {}

@ h2_frame_writer_pending H2FrameWriter writer → i {
    ^ - ( vec_len [u] . writer pending ) ( __h2w_get writer 0 )
}

// Conservative TLS overhead reservation (covers TLS1.2 AES explicit nonces as
// well as TLS1.3). Check before sealing: rejected data must not consume a nonce.
@ h2_frame_writer_room H2FrameWriter writer i plaintext_bytes → b {
    ^ <= ( __h2w_reserve plaintext_bytes ) - . writer max_pending ( h2_frame_writer_pending writer )
}

// Would `plaintext_bytes` fit once everything queued has left?
@ h2_frame_writer_fits H2FrameWriter writer i plaintext_bytes → b {
    ^ <= ( __h2w_reserve plaintext_bytes ) . writer max_pending
}

@ __h2w_reserve i plaintext_bytes → i {
    : i records + / plaintext_bytes 16384 1
    // Also reserve one TLS KeyUpdate response that prepare_write may prepend.
    ^ + 64 + plaintext_bytes * records 40
}

// The application asked for room and was refused: remember to tell it when
// a flush makes some.
@ h2_frame_writer_starve H2FrameWriter writer → v { ( __h2w_set writer 2 1 ) }

// Where the writer's output stands: everything queued so far has left
// once h2_frame_writer_written reaches this.
@ h2_frame_writer_mark H2FrameWriter writer → i { ^ ( __h2w_get writer 3 ) }

// Wire bytes the socket has taken, ever.
@ h2_frame_writer_written H2FrameWriter writer → i { ^ ( __h2w_get writer 4 ) }

@ h2_frame_writer_take_starved H2FrameWriter writer → b {
    : i starved ( __h2w_get writer 2 )
    ? != starved 0 { ( __h2w_set writer 2 0 ) } {}
    ^ != starved 0
}

@ h2_frame_writer_queue H2FrameWriter writer H2Frame frame i max_frame_size → !v H2FrameErr {
    ? != 0 ( __h2w_get writer 1 ) { ^ @ !v H2FrameErr { F H2FrameWriteIo } } {}
    : i n ( vec_len [u] . frame payload )
    ? > n max_frame_size { ^ @ !v H2FrameErr { F H2FrameOversized } } {}
    // A control frame (RST_STREAM, WINDOW_UPDATE, GOAWAY, a PING or
    // SETTINGS answer) gets 64 KiB more than the bound: it is small, the
    // peer's own frames pace it (its floods are refused elsewhere), and
    // held back behind a full queue of DATA it would stall what that
    // queue waits for.
    : i ft . frame frame_type
    : b control & & & != ft 0 != ft 1 != ft 9 != ft 5
    : i slack ? control 65536 0
    ? < - + . writer max_pending slack ( h2_frame_writer_pending writer ) ( __h2w_reserve + 9 n ) {
        ( h2_frame_writer_starve writer )
        ^ @ !v H2FrameErr { F H2FrameWouldBlock }
    } {}
    : i offset ( __h2w_get writer 0 )
    ? > offset 0 { ( h2_rx_consume . writer pending offset ) ( __h2w_set writer 0 0 ) } {}
    ( vec_clear [u] . writer head )
    ( h2_push_frame_header . writer head n . frame frame_type . frame flags . frame stream_id )
    : i before ( vec_len [u] . writer pending )
    : !v NetErr encoded ( tcp_prepare_write2_to . writer tcp . writer pending . writer head . frame payload )
    ?? encoded {
        T _ → {
            ( __h2w_set writer 3 + ( __h2w_get writer 3 ) - ( vec_len [u] . writer pending ) before )
            ^ @ !v H2FrameErr { T 0 }
        }
        F _ → {
            ( __h2w_set writer 1 1 )
            ^ @ !v H2FrameErr { F H2FrameWriteIo }
        }
    }
}

@ h2_frame_writer_flush H2FrameWriter writer → !i H2FrameErr {
    ? != 0 ( __h2w_get writer 1 ) { ^ @ !i H2FrameErr { F H2FrameWriteIo } } {}
    ( h2_frame_writer_controls writer )
    ? == ( h2_frame_writer_pending writer ) 0 { ^ @ !i H2FrameErr { T 0 } } {}
    : i offset ( __h2w_get writer 0 )
    : !i NetErr sent ( tcp_try_write_wire . writer tcp . writer pending offset )
    ?? sent {
        T count → {
            ( __h2w_set writer 4 + ( __h2w_get writer 4 ) count )
            : i next + offset count
            ? == next ( vec_len [u] . writer pending ) {
                ( vec_clear [u] . writer pending ) ( __h2w_set writer 0 0 )
            } { ( __h2w_set writer 0 next ) }
            ^ @ !i H2FrameErr { T count }
        }
        F _ → {
            ( __h2w_set writer 1 1 )
            ^ @ !i H2FrameErr { F H2FrameWriteIo }
        }
    }
}

// TLS control records belong to the same ciphertext FIFO as application data.
// A read can request a KeyUpdate reply even when no new HTTP/2 frame is queued.
// Leave its encoding pending until capacity exists; already queued bytes must
// retain both their order and their original TLS key generation. Appending
// behind the flushed prefix is fine: only pending[offset..) is ever sent.
@ h2_frame_writer_controls H2FrameWriter writer → v {
    ? < - . writer max_pending ( h2_frame_writer_pending writer ) 64 { ^ } {}
    : i appended ( tcp_prepare_control_to . writer tcp . writer pending )
    ? > appended 0 { ( __h2w_set writer 3 + ( __h2w_get writer 3 ) appended ) } {}
}
