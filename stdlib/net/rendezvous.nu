// stdlib/net/rendezvous.nu — signaling-only control plane (§7.4 Phase 3).
//
// Peers are addressed by static public key, but to open a DIRECT path a peer
// must learn WHERE another peer currently is (its gathered candidates from
// net/nat) and which relay it falls back to. The rendezvous service is that
// directory: a peer REGISTERs (pubkey → candidate endpoints + chosen relay),
// and any peer can LOOKUP another's record by pubkey. The looked-up endpoints
// feed transport_try_direct (hole punch + securedgram handshake); the relay
// is the guaranteed fallback.
//
// This is CONTROL plane only — NO application data, NO media ever flows here.
// It is the offer/answer of endpoints (not SDP); the data plane is
// net/transport (direct via securedgram, relayed via net/relay).
//
// Wire framing (length-prefixed, binary):
//   [type:1][len:4 BE][body]
//     1 REGISTER  body = record                 peer → server
//     2 LOOKUP    body = pubkey(32)             peer → server
//     3 OK        body = (empty)                server → peer   (register ack)
//     4 RECORD    body = found(1) [++ record]   server → peer   (lookup reply)
//
//   record = pubkey(32)
//            ++ str(relay_host) ++ u16(relay_port)
//            ++ u16(n_endpoints) ++ [ str(host) ++ u16(port) ]*
//   str    = u16(len) ++ bytes
//
// The record codec is pure and deterministic (offline-testable); the
// server/client add TCP I/O (the per-conn handler runs as a fiber, like
// ext/http_server's server_run_async).
//
// Memory: a PeerRecord and an RzServer are handles — every copy is the same
// record / server, and the last owner releases it (peer_record_free /
// rz_server_free are early releases, optional). An Endpoint is a plain
// value the record's Vec owns. The server does not close its listener on
// release: rz_server_stop does.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/lru.nu`
$ `stdlib/core/rcbox.nu`

& `libc` @ nurl_tcp_connect in s host i port → i

@ rz_register → i { ^ 1 }

@ rz_lookup → i { ^ 2 }

@ rz_ok → i { ^ 3 }

@ rz_record → i { ^ 4 }

@ __rz_max → i { ^ 65536 }

// What a record may hold, and how many the server keeps. Anyone who can
// reach the port can register, so a full directory forgets the record that
// was registered or looked up longest ago.
: i RZ_PK_LEN 32

: i RZ_MAX_ENDPOINTS 64

: i RZ_MAX_HOST 255

: i RZ_MAX_RECORDS 16384

// ── data model ───────────────────────────────────────────────────

: Endpoint {
    String host
    i port
}

: PeerRecordImpl {
    ( Vec u ) pubkey
    ( Vec Endpoint ) endpoints
    String relay_host
    i relay_port
}

// A PeerRecord is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same record, and the last owner releases it.
: PeerRecord { ( Shared PeerRecordImpl ) ctl }

@ PeerRecord_share PeerRecord h → PeerRecord { ^ @ PeerRecord { ( shared_clone [PeerRecordImpl] . h ctl ) } }

@ PeerRecord_drop sink PeerRecord h → v {}

@ __PeerRecord_ptr PeerRecord h → *PeerRecordImpl { ^ ( shared_ptr [PeerRecordImpl] . h ctl ) }

// Let go of `e` now rather than at the end of its owner's scope.
@ endpoint_free sink Endpoint e → v {}

@ peer_record_new ( Vec u ) pubkey s relay_host i relay_port → PeerRecord {
    : ( Shared PeerRecordImpl ) r__box ( shared_zero [PeerRecordImpl] )
    : *PeerRecordImpl r ( shared_ptr [PeerRecordImpl] r__box )
    : ( Vec u ) pk ( vec_with_cap [u] ( vec_len [u] pubkey ) )
    ( vec_extend [u] pk pubkey )
    = . r pubkey pk
    = . r endpoints ( vec_new [Endpoint] )
    = . r relay_host ( string_from relay_host )
    = . r relay_port relay_port
    ^ @ PeerRecord { r__box }
}

@ peer_record_add_endpoint PeerRecord r__h s host i port → v {
    : *PeerRecordImpl r ( __PeerRecord_ptr r__h )
    ( vec_push [Endpoint] . r endpoints @ Endpoint { ( string_from host ) port } )
}

// Let go of `r` now rather than at the end of its owner's scope.
@ peer_record_free sink PeerRecord r → v {}

// The record's fields, lent (the record owns them).
@ peer_record_pubkey PeerRecord r__h → ( Vec u ) {
    : *PeerRecordImpl r ( __PeerRecord_ptr r__h )
    ^ . r pubkey
}

@ peer_record_endpoints PeerRecord r__h → ( Vec Endpoint ) {
    : *PeerRecordImpl r ( __PeerRecord_ptr r__h )
    ^ . r endpoints
}

@ peer_record_relay_host PeerRecord r__h → String {
    : *PeerRecordImpl r ( __PeerRecord_ptr r__h )
    ^ . r relay_host
}

@ peer_record_relay_port PeerRecord r__h → i {
    : *PeerRecordImpl r ( __PeerRecord_ptr r__h )
    ^ . r relay_port
}

// ── record codec ─────────────────────────────────────────────────

@ __rz_put_str ( Vec u ) b String s → v {
    : i n ( string_len s )
    ( bytes_push_u16_be b # u16 n )
    : s cs ( string_data s )
    : *u sp # *u cs
    : ~ i k 0
    ~ < k n { ( vec_push [u] b # u . sp k ) = k + k 1 }
}

@ rz_record_encode PeerRecord r__h → ( Vec u ) {
    : *PeerRecordImpl r ( __PeerRecord_ptr r__h )
    : ( Vec u ) b ( vec_new [u] )
    ( vec_extend [u] b . r pubkey )
    ( __rz_put_str b . r relay_host )
    ( bytes_push_u16_be b # u16 . r relay_port )
    : i n ( vec_len [Endpoint] . r endpoints )
    ( bytes_push_u16_be b # u16 n )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [Endpoint] . r endpoints k ) {
            T e → {
                ( __rz_put_str b . e host )
                ( bytes_push_u16_be b # u16 . e port )
            }
            F → {}
        }
        = k + k 1
    }
    ^ b
}

// Cursor-based reader: the buffer plus an offset the readers advance in
// place (`inout`) — nothing to allocate, nothing to release. A read past
// the end leaves the offset past the end: __rz_get_record asks once an item.
@ __rz_u16 ( Vec u ) buf inout i off → i {
    : i v ?? ( bytes_read_u16_be buf off ) { T x → # i x F → 0 }
    = off + off 2
    ^ v
}

@ __rz_take ( Vec u ) buf inout i off i n → ( Vec u ) {
    : ( Vec u ) o ( bytes_slice buf off + off n )
    = off + off n
    ^ o
}

@ __rz_str ( Vec u ) buf inout i off → String {
    : i n ( __rz_u16 buf off )
    : String s ( string_with_cap ? < n RZ_MAX_HOST n RZ_MAX_HOST )
    ? <= + off n ( vec_len [u] buf ) { ( string_push_window s ( slice_from_vec [u] buf ) off n ) } {}
    = off + off n
    ^ s
}

// Decode a record at `off` in `buf`: none when it ends early, or holds more
// than a record may.
@ __rz_get_record ( Vec u ) buf inout i off → ?PeerRecord {
    : i len ( vec_len [u] buf )
    : ( Vec u ) pk ( __rz_take buf off RZ_PK_LEN )
    : String relay ( __rz_str buf off )
    : i relay_port ( __rz_u16 buf off )
    : i n ( __rz_u16 buf off )
    ? | | > off len > n RZ_MAX_ENDPOINTS > ( string_len relay ) RZ_MAX_HOST { ^ @ ?PeerRecord { F } } {}
    : PeerRecord r ( peer_record_new pk ( string_data relay ) relay_port )
    : ~ i k 0
    ~ < k n {
        : String host ( __rz_str buf off )
        : i port ( __rz_u16 buf off )
        ? | > off len > ( string_len host ) RZ_MAX_HOST { ^ @ ?PeerRecord { F } } {}
        ( peer_record_add_endpoint r ( string_data host ) port )
        = k + k 1
    }
    ^ @ ?PeerRecord { T r }
}

// Decode a standalone record buffer (whole buffer is one record); none when
// it is not one.
@ rz_record_decode ( Vec u ) buf → ?PeerRecord {
    : ~ i off 0
    : ?PeerRecord r ( __rz_get_record buf off )
    ? != off ( vec_len [u] buf ) { ^ @ ?PeerRecord { F } } {}
    ^ r
}

// ── frame codec ──────────────────────────────────────────────────

: RzFrame {
    i ftype
    ( Vec u ) body
}

// Let go of `fr` now rather than at the end of its owner's scope.
@ rz_frame_free sink RzFrame fr → v {}

@ __rz_frame i ftype ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) f ( vec_new [u] )
    ( vec_push [u] f # u ftype )
    ( bytes_push_u32_be f # u32 ( vec_len [u] body ) )
    ( vec_extend [u] f body )
    ^ f
}

@ rz_build_register PeerRecord r → ( Vec u ) {
    : ( Vec u ) body ( rz_record_encode r )
    : ( Vec u ) f ( __rz_frame ( rz_register ) body )
    ^ f
}

@ rz_build_lookup ( Vec u ) pubkey → ( Vec u ) { ^ ( __rz_frame ( rz_lookup ) pubkey ) }

@ rz_build_ok → ( Vec u ) {
    : ( Vec u ) empty ( vec_new [u] )
    : ( Vec u ) f ( __rz_frame ( rz_ok ) empty )
    ^ f
}

@ rz_build_record_found PeerRecord r → ( Vec u ) {
    : ( Vec u ) body ( vec_new [u] )
    ( vec_push [u] body # u 1 )
    : ( Vec u ) rec ( rz_record_encode r )
    ( vec_extend [u] body rec )
    : ( Vec u ) f ( __rz_frame ( rz_record ) body )
    ^ f
}

@ rz_build_record_notfound → ( Vec u ) {
    : ( Vec u ) body ( vec_new [u] )
    ( vec_push [u] body # u 0 )
    : ( Vec u ) f ( __rz_frame ( rz_record ) body )
    ^ f
}

@ rz_parse ( Vec u ) buf → ?RzFrame {
    : i n ( vec_len [u] buf )
    ? < n 5 { ^ @ ?RzFrame { F # RzFrame 0 } } {}
    : i ftype ?? ( vec_get [u] buf 0 ) { T x → # i x F → -1 }
    : i len ?? ( bytes_read_u32_be buf 1 ) { T x → # i x F → -1 }
    ? > len ( __rz_max ) { ^ @ ?RzFrame { F # RzFrame 0 } } {}
    ? < n + 5 len { ^ @ ?RzFrame { F # RzFrame 0 } } {}
    ^ @ ?RzFrame { T @ RzFrame { ftype ( bytes_slice buf 5 + 5 len ) } }
}

// ── streaming frame reader (TcpConn) ─────────────────────────────

@ __rz_read_exact TcpConn c i n → ?( Vec u ) {
    : ( Vec u ) buf ( vec_with_cap [u] n )
    : ~ b fail F
    : ~ i got 0
    ~ & ! fail < got n {
        : !( Vec u ) NetErr r ( tcp_read_chunk c - n got )
        ?? r {
            T chunk → {
                : i cn ( vec_len [u] chunk )
                ? == cn 0 { = fail T } { ( vec_extend [u] buf chunk ) = got + got cn }
            }
            F _ → { = fail T }
        }
    }
    ? fail { ^ @ ?( Vec u ) { F # ( Vec u ) 0 } } {}
    ^ @ ?( Vec u ) { T buf }
}

@ rz_read_frame TcpConn c → ?RzFrame {
    : ~ ? RzFrame out @ ?RzFrame { F # RzFrame 0 }
    : ?( Vec u ) hdr ( __rz_read_exact c 5 )
    ?? hdr {
        T h → {
            : i ftype ?? ( vec_get [u] h 0 ) { T x → # i x F → -1 }
            : i len ?? ( bytes_read_u32_be h 1 ) { T x → # i x F → -1 }
            ? & >= len 0 <= len ( __rz_max ) {
                : ?( Vec u ) bd ( __rz_read_exact c len )
                ?? bd {
                    T body → { = out @ ?RzFrame { T @ RzFrame { ftype body } } }
                    F → {}
                }
            } {}
        }
        F → {}
    }
    ^ out
}

// ════════════════════════════════════════════════════════════════
// Rendezvous SERVER — pubkey → PeerRecord directory.
// ════════════════════════════════════════════════════════════════

// The conn fibers run on the M:N runtime — two can run at once on
// different worker threads — so the directory is read and written only
// under `lock`. Each conn writes only its own socket, outside the lock.
: RzServerImpl {
    TcpListener lst
    ( LruCache PeerRecord ) records  // by the pubkey in hex
    Mutex lock
}

// An RzServer is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same server, and the last owner releases it.
: RzServer { ( Shared RzServerImpl ) ctl }

@ RzServer_share RzServer h → RzServer { ^ @ RzServer { ( shared_clone [RzServerImpl] . h ctl ) } }

@ RzServer_drop sink RzServer h → v {}

// SAFETY: the directory is read and written under `lock`, an answer is built from
// it before the lock goes, and the listener is Sync. Not derived: the directory
// lies behind an address.
% Sync RzServer {}

@ __RzServer_ptr RzServer h → *RzServerImpl { ^ ( shared_ptr [RzServerImpl] . h ctl ) }

@ rz_server_start s host i port → !RzServer NetErr {
    : !TcpListener NetErr lr ( tcp_listen host port )
    : !RzServer NetErr out ?? lr {
        T l → @ !RzServer NetErr { T @ RzServer { ( shared_new [RzServerImpl] @ RzServerImpl { l ( lru_new [PeerRecord] RZ_MAX_RECORDS ) ( mutex_new ) } ) } }
        F e → @ !RzServer NetErr { F e }
    }
    ^ out
}

// The records it holds now, and the port it listens on (the one the system
// chose for port 0).
@ rz_server_records RzServer rs__h → i {
    : *RzServerImpl rs ( __RzServer_ptr rs__h )
    ( mutex_lock . rs lock )
    : i n ( lru_len [PeerRecord] . rs records )
    ( mutex_unlock . rs lock )
    ^ n
}

@ rz_server_port RzServer rs__h → i {
    : *RzServerImpl rs ( __RzServer_ptr rs__h )
    ^ ( tcp_local_port . rs lst )
}

// Insert or replace the record for a pubkey (latest registration wins); the
// replaced record goes with its slot.
@ __rz_register * RzServerImpl rs sink PeerRecord r → v {
    : String key ( bytes_to_hex ( peer_record_pubkey r ) )
    ( mutex_lock . rs lock )
    : ?PeerRecord _old ( lru_put [PeerRecord] . rs records ( string_data key ) r )
    ( mutex_unlock . rs lock )
}

// The answer to a LOOKUP.
@ __rz_answer * RzServerImpl rs ( Vec u ) pk → ( Vec u ) {
    : String key ( bytes_to_hex pk )
    ( mutex_lock . rs lock )
    : ( Vec u ) resp ?? ( lru_get [PeerRecord] . rs records ( string_data key ) ) {
        T r → ( rz_build_record_found r )
        F → ( rz_build_record_notfound )
    }
    ( mutex_unlock . rs lock )
    ^ resp
}

// One connection. A frame that is no REGISTER or LOOKUP of a peer's name
// ends it.
@ __rz_serve * RzServerImpl rs TcpConn c RzFrame f → b {
    ? == . f ftype ( rz_register ) {
        ?? ( rz_record_decode . f body ) {
            T r → {
                ( __rz_register rs r )
                ^ ?? ( tcp_write_all c ( rz_build_ok ) ) { T _ → T F _ → F }
            }
            F → { ^ F }
        }
    } {}
    ? & == . f ftype ( rz_lookup ) == RZ_PK_LEN ( vec_len [u] . f body ) {
        ^ ?? ( tcp_write_all c ( __rz_answer rs . f body ) ) { T _ → T F _ → F }
    } {}
    ^ F
}

@ __rz_handle_conn * RzServerImpl rs TcpConn c → v {
    : ~ b more T
    ~ more {
        = more ?? ( rz_read_frame c ) { T f → ( __rz_serve rs c f ) F → F }
    }
    ( tcp_close_conn c )
}

@ __rz_accept_loop * RzServerImpl rs → v {
    : TcpListener lst . rs lst
    : ~ b done F
    ~ ! done {
        : !TcpConn NetErr cr ( tcp_accept lst )
        ?? cr {
            T c → { ( spawn \ → v { ( __rz_handle_conn rs c ) } ) }
            F e → { = done T }
        }
    }
}

@ rz_server_run RzServer rs__h → v {
    : *RzServerImpl rs ( __RzServer_ptr rs__h )
    ( tcp_listener_retain . rs lst )
    : ( @ v ) accept_fiber \ → v { ( __rz_accept_loop rs ) }
    ( spawn accept_fiber )
    ( runtime_run )
    ( tcp_listener_release . rs lst )
}

@ rz_server_stop RzServer rs__h → v {
    : *RzServerImpl rs ( __RzServer_ptr rs__h )
    ( tcp_close_listener . rs lst )
}

// Let go of `rs` now rather than at the end of its owner's scope.
@ rz_server_free sink RzServer rs → v {}

// ════════════════════════════════════════════════════════════════
// Rendezvous CLIENT — register self, look up peers.
// ════════════════════════════════════════════════════════════════

: RzClient {
    TcpConn conn
}

@ rz_client_connect s host i port → !RzClient NetErr {
    : i raw ( nurl_tcp_connect host port )
    ? == raw 0 { ^ @ !RzClient NetErr { F # NetErr NetOther } } {}
    : i ek ( nurl_tcp_err_kind raw )
    ? != ek 0 { ( nurl_tcp_close raw ) ^ @ !RzClient NetErr { F ( _net_err_of ek ) } } {}
    : TcpConn c ( tcp_conn_adopt raw )
    ^ @ !RzClient NetErr { T @ RzClient { c } }
}

// Publish our record; waits for the server's OK.
@ rz_register_self RzClient rc PeerRecord r → !v NetErr {
    : ( Vec u ) f ( rz_build_register r )
    : !v NetErr wr ( tcp_write_all . rc conn f )
    : !v NetErr out ?? wr {
        T _ → {
            ?? ( rz_read_frame . rc conn ) {
                T fr → { : i ok ? == . fr ftype ( rz_ok ) 1 0 ? == ok 1 @ !v NetErr { T 0 } @ !v NetErr { F # NetErr NetOther } }
                F → @ !v NetErr { F # NetErr NetClosed }
            }
        }
        F e → @ !v NetErr { F e }
    }
    ^ out
}

// Look up a peer's record by pubkey; None when it is not registered (or
// the exchange failed). The caller owns the record.
@ rz_lookup_peer RzClient rc ( Vec u ) pubkey → ?PeerRecord {
    : ( Vec u ) f ( rz_build_lookup pubkey )
    : ~ ? PeerRecord out @ ?PeerRecord { F # PeerRecord 0 }
    ?? ( tcp_write_all . rc conn f ) {
        T _ → {
            ?? ( rz_read_frame . rc conn ) {
                T fr → {
                    ? == . fr ftype ( rz_record ) {
                        : i found ?? ( vec_get [u] . fr body 0 ) { T x → # i x F → 0 }
                        ? == found 1 {
                            // record body sits after the 1-byte found flag
                            : ~ i off 1
                            = out ( __rz_get_record . fr body off )
                        } {}
                    } {}
                }
                F → {}
            }
        }
        F _ → {}
    }
    ^ out
}

@ rz_client_close RzClient rc → v { ( tcp_close_conn . rc conn ) }
