// rendezvous_server_live.nu — stdlib/net/rendezvous.nu with real connections.
//
//   * a peer finds another's record; a second registration replaces the
//     first; an unknown name is not found;
//   * a record that ends early, or holds more than a record may, ends the
//     connection and leaves nothing in the directory;
//   * a frame that is neither question ends the connection.
//
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/net/rendezvous.nu`

@ key i seed → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k 32 { ( vec_push [u] v # u + seed k ) = k + k 1 }
    ^ v
}

@ record i seed s relay i endpoints → PeerRecord {
    : PeerRecord r ( peer_record_new ( key seed ) relay 443 )
    : ~ i k 0
    ~ < k endpoints { ( peer_record_add_endpoint r `192.0.2.1` + 5000 k ) = k + k 1 }
    ^ r
}

@ client i port → RzClient {
    ?? ( rz_client_connect `127.0.0.1` port ) {
        T c → { ( tcp_set_timeout . c conn 3000 ) ^ c }
        F _ → { ( nurl_println `no connection` ) ^ @ RzClient { ( tcp_conn_none ) } }
    }
}

@ register RzClient c PeerRecord r s label → v {
    ( nurl_print label )
    ( nurl_println ?? ( rz_register_self c r ) { T _ → `: registered` F _ → `: refused` } )
}

@ look RzClient c i seed s label → v {
    ( nurl_print label )
    ?? ( rz_lookup_peer c ( key seed ) ) {
        T r → {
            ( nurl_print `: ` ) ( nurl_print ( string_data ( peer_record_relay_host r ) ) )
            ( nurl_print `, endpoints ` ) ( nurl_println_int ( vec_len [Endpoint] ( peer_record_endpoints r ) ) )
        }
        F → ( nurl_println `: not found` )
    }
}

// The bytes of `f` on a new connection: whether the server answers.
@ raw_frame i port ( Vec u ) f s label → v {
    : RzClient c ( client port )
    ?? ( tcp_write_all . c conn f ) { T _ → {} F _ → {} }
    ( nurl_print label )
    ( nurl_println ?? ( tcp_read_chunk . c conn 1 ) {
        T b → ? == 0 ( vec_len [u] b ) `: closed` `: ANSWERED`
        F e → ?? # NetErr e { NetTimeout → `: STILL OPEN` _ → `: closed` }
    } )
}

@ rounds RzServer rs → v {
    : i port ( rz_server_port rs )
    : RzClient a ( client port )
    : RzClient b ( client port )
    ( register a ( record 1 `relay-one` 2 ) `a` )
    ( look b 1 `b finds a` )
    ( look b 9 `b finds nobody` )
    ( register a ( record 1 `relay-two` 0 ) `a again` )
    ( look b 1 `b finds a` )
    ( register b ( record 50 `relay-one` RZ_MAX_ENDPOINTS ) `b, as many endpoints as may be` )
    ( nurl_print `records: ` ) ( nurl_println_int ( rz_server_records rs ) )

    ( register ( client port ) ( record 90 `relay-one` + 1 RZ_MAX_ENDPOINTS ) `one endpoint too many` )
    : String long ( string_new )
    : ~ i k 0
    ~ <= k RZ_MAX_HOST { ( string_push_char long 120 ) = k + k 1 }
    ( register ( client port ) ( record 91 ( string_data long ) 1 ) `a host name too long` )
    : ( Vec u ) whole ( rz_record_encode ( record 92 `relay-one` 3 ) )
    : ( Vec u ) f ( vec_new [u] )
    ( vec_push [u] f # u ( rz_register ) )
    ( bytes_push_u32_be f # u32 - ( vec_len [u] whole ) 1 )
    ( vec_extend [u] f ( bytes_slice whole 0 - ( vec_len [u] whole ) 1 ) )
    ( raw_frame port f `a record cut short` )
    ( raw_frame port ( rz_build_lookup ( bytes_from_str `short` ) ) `a lookup of a short name` )
    ( raw_frame port ( rz_build_ok ) `an answer instead of a question` )
    ( nurl_print `records: ` ) ( nurl_println_int ( rz_server_records rs ) )
    ( look b 1 `b still finds a` )
    ( rz_client_close a )
    ( rz_client_close b )
}

@ main → i {
    ?? ( rz_server_start `127.0.0.1` 0 ) {
        T rs → {
            : RzServer served ( RzServer_share rs )
            ?? ( thread_spawn \ → v { ( rz_server_run served ) } ) {
                T th → {
                    ( rounds rs )
                    ( rz_server_stop rs )
                    ( thread_join th )
                    ( nurl_println `stopped` )
                }
                F _ → ( nurl_println `no thread` )
            }
        }
        F _ → ( nurl_println `cannot listen` )
    }
    ^ 0
}
