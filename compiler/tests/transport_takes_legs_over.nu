// A transport takes its legs over (AGORA-1326): `transport_open` and
// `transport_open_relay` take the RelayClient they keep as `sink`, so the
// caller's binding is the transport's own and no second owner of the
// connection's state stays behind. A node bundle holding the transport then
// crosses to another thread (a Locked, a thread's closure) with every owner
// of its TcpConn — the shape swarm-mcp's MCP node takes at start, which
// panicked in locked_new while the transport shared the client instead. A
// copy the caller does keep (`mem_dup`) is still a second owner, and the
// crossing still refuses it at run time (docs/MEMORY.md 6.5).
$ `stdlib/core/string.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/net/relay.nu`
$ `stdlib/net/transport.nu`

: Node { Transport tr i id }

@ say s what ! v PanicInfo r → v {
    ?? r {
        T _ → { ( nurl_println ( nurl_str_cat what `: crossed` ) ) }
        F e → {
            : s m ( string_data . e msg )
            ( nurl_println ( nurl_str_cat3 what `: panic, ` ? >= ( nurl_str_find m `'TcpConn' crosses` ) 0 `TcpConn left behind` `other` ) )
        }
    }
}

@ port → i { ^ 47931 }

// The client goes into the transport, the transport into a Locked.
@ into_locked → v {
    ?? ( relay_dial `127.0.0.1` ( port ) ) {
        T rc → {
            : Node n @ Node { ( transport_open_relay rc ) 1 }
            : ( Locked Node ) l ( locked_new [Node] n )
            ( locked_with [Node] l \ Node m → v { ( transport_add_peer . m tr ( vec_new [u] ) ) } )
        }
        F _ → { ( nurl_println `dial failed` ) }
    }
}

// Both legs given as options, then the transport to a thread.
@ to_a_thread → v {
    ?? ( relay_dial `127.0.0.1` ( port ) ) {
        T rc → {
            : Transport t ( transport_open @ ?SecureNode { F } @ ?RelayClient { T rc } )
            ?? ( thread_spawn \ → v { ( transport_add_peer t ( vec_new [u] ) ) } ) { T th → { ( thread_join th ) } F _ → { ( panic `thread_spawn failed` ) } }
        }
        F _ → { ( nurl_println `dial failed` ) }
    }
}

// A copy kept beside the transport is a second owner: refused at the crossing.
@ copy_kept → v {
    ?? ( relay_dial `127.0.0.1` ( port ) ) {
        T rc → {
            : RelayClient keep ( mem_dup rc )
            : Node n @ Node { ( transport_open_relay rc ) 2 }
            : ( Locked Node ) l ( locked_new [Node] n )
            ( relay_set_timeout keep 10 )
        }
        F _ → { ( nurl_println `dial failed` ) }
    }
}

@ main → i {
    ?? ( tcp_listen `127.0.0.1` ( port ) ) {
        T lst → {
            ( say `into a Locked` ( recover \ → v { ( into_locked ) } ) )
            ( say `to a thread` ( recover \ → v { ( to_a_thread ) } ) )
            ( say `copy kept` ( recover \ → v { ( copy_kept ) } ) )
            ( tcp_close_listener lst )
        }
        F _ → { ( nurl_println `listen failed` ) }
    }
    ^ 0
}
