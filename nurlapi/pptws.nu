// nurlapi/pptws.nu — WebSocket voice relay for the PTT-Chat demo.
//
// The browser cannot reach the native pubkey overlay (raw UDP/TCP), so this is
// the browser-facing leg: a WebSocket endpoint at /pptws/<channel> served on
// the SAME port as the playground via the HTTP server's upgrade hook
// (server_set_upgrade). It is the exact group-multicast shape of net/relay.nu's
// GSEND — a channel is a group, and a binary frame from one member is forwarded
// to every OTHER member of the same channel (relay-when-direct-isn't-possible,
// which is always true from a browser). Text frames carry presence (member
// count) so clients see who is on the channel.
//
// Each connection runs its frame loop synchronously on its serving worker (the
// upgrade hook took over the conn), and only that worker touches it: a
// connection is one thread's. What another member sends goes into this one's
// outbox, a channel, which the loop empties between two looks at the socket.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/http_full.nu`

// How long the loop waits for its client before it looks into the outbox: the
// most a voice frame is held up here, in ms.
: i PPT_TICK 5

// The frames an outbox holds, two seconds of voice. A client that reads slower
// loses the oldest ones, which are late anyway.
: i PPT_OUTBOX 100

// A client that has said nothing for this long is gone, in ms…
: i PPT_IDLE 30000

// …and so is one that began a frame and has not ended it in this time. While
// its frame is read, what the others send it waits.
: i PPT_FRAME 2000

// `here`: how many are on the channel, for the client to be told; 0 once it
// has been. It has a place of its own, so no voice frame pushes it out, and
// only the last count matters.
: PptMember { i id String channel ( Channel ( Vec u ) ) outbox ( Locked i ) here }

// Who is there, and the number the next one gets.
: PptReg { ( Vec PptMember ) members i next }

: ( Locked PptReg ) g_ppt_reg ( __ppt_reg0 )

@ __ppt_reg0 → ( Locked PptReg ) { ^ ( locked_new [PptReg] @ PptReg { ( vec_new [PptMember] ) 1 } ) }

// channel id from "/pptws/<id>"  ("/pptws/" is 7 chars) → "<id>", default public
@ __ppt_chan String path → String {
    : i plen ( string_len path )
    ? <= plen 7 { ^ ( string_from `public` ) } {}
    ^ ( string_substr path 7 - plen 7 )
}

// A voice frame, into the outbox of every OTHER member on the channel.
@ __ppt_post inout PptReg r PptMember from ( Vec u ) data → v {
    : ~ i k 0
    ~ < k ( vec_len [PptMember] . r members ) {
        : PptMember m ( vec_at [PptMember] . r members k )
        ? && != . m id . from id ( string_eq . m channel . from channel ) {
            ? >= ( chan_len [( Vec u )] . m outbox ) PPT_OUTBOX { ?? ( chan_try_recv [( Vec u )] . m outbox ) { T _ → {} F → {} } } {}
            : b _s ( chan_send [( Vec u )] . m outbox ( vec_clone [u] data ) )
        } {}
        = k + k 1
    }
}

// presence: everyone on `chan` is to be told the current member count
@ __ppt_presence inout PptReg r String chan → v {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [PptMember] . r members ) {
        ? ( string_eq . ( vec_at [PptMember] . r members k ) channel chan ) { = n + n 1 } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [PptMember] . r members ) {
        : PptMember m ( vec_at [PptMember] . r members k )
        ? ( string_eq . m channel chan ) { ( locked_set [i] . m here n ) } {}
        = k + k 1
    }
}

@ __ppt_join String chan → PptMember {
    ^ ( locked_apply [PptReg PptMember] g_ppt_reg \ inout PptReg r → PptMember {
        : PptMember m @ PptMember { . r next ( string_clone chan ) ( chan_new [( Vec u )] ) ( locked_new [i] 0 ) }
        = . r next + . r next 1
        ( vec_push [PptMember] . r members ( mem_dup m ) )
        ( __ppt_presence r chan )
        ^ m
    } )
}

@ __ppt_leave PptMember me → v {
    ( locked_update [PptReg] g_ppt_reg \ inout PptReg r → v {
        ( vec_retain [PptMember] . r members \ PptMember m → b { ^ != . m id . me id } )
        ( __ppt_presence r . me channel )
    } )
}

// Who is here, where that is news, and what the outbox holds, to the client -
// but no more than fits it: the others may go on filling it, and the client is
// to be heard too. F: it is gone.
@ __ppt_flush PptMember me TcpConn conn → b {
    : i here ( locked_apply [i i] . me here \ inout i n → i { : i was n = n 0 ^ was } )
    ? > here 0 {
        : String js ( string_from `{"type":"presence","count":` )
        ( string_push_int js here )
        ( string_push_str js `}` )
        ?? ( ws_send_text conn ( string_data js ) ) { T _ → {} F _ → { ^ F } }
    } {}
    : ~ i k 0
    ~ < k PPT_OUTBOX {
        ?? ( chan_try_recv [( Vec u )] . me outbox ) {
            T data → { ?? ( ws_send_binary conn data ) { T _ → {} F _ → { ^ F } } }
            F → { ^ T }
        }
        = k + k 1
    }
    ^ T
}

// One frame of the client's. F: it is the last.
@ __ppt_frame PptMember me TcpConn conn WsLimits lim → b {
    ( tcp_set_read_deadline conn + ( monotonic_ms ) PPT_FRAME )
    : !WsFrame WsErr got ( ws_read_frame conn lim )
    ( tcp_set_read_deadline conn 0 )
    ?? got {
        T f → {
            : i op . f opcode
            ? == op ( ws_opcode_close ) { ^ F } {}
            ? == op ( ws_opcode_binary ) {
                ( locked_update [PptReg] g_ppt_reg \ inout PptReg r → v { ( __ppt_post r me . f payload ) } )
            } {}
            ? == op ( ws_opcode_ping ) { ^ ?? ( ws_send_pong conn . f payload ) { T _ → T F _ → F } } {}
            ^ T
        }
        F _ → { ^ F }
    }
}

// per-connection loop: until the client closes or falls silent
@ __ppt_loop PptMember me TcpConn conn → v {
    : WsLimits lim @ WsLimits { 262144 1048576 PPT_FRAME 64 }
    : ~ i heard ( now_ms )
    ~ && ( __ppt_flush me conn ) < - ( now_ms ) heard PPT_IDLE {
        // (more to write: only a look at the socket, no wait)
        : i ready ( tcp_wait_io conn T F ? == 0 ( chan_len [( Vec u )] . me outbox ) PPT_TICK 0 )
        ? < ready 0 { ^ } {}
        ? > ready 0 {
            ? ! ( __ppt_frame me conn lim ) { ^ } {}
            = heard ( now_ms )
        } {}
    }
}

// Install the /pptws/<channel> WebSocket relay as the server's upgrade hook.
// Call once before server_run.
@ ppt_install → v {
    ( server_set_upgrade \ TcpConn conn HttpRequest req → b {
        ? ! ( string_starts_with . req path `/pptws/` ) { ^ F } {}
        ? ! ( ws_is_upgrade req ) { ^ F } {}
        ?? ( ws_perform_handshake conn req ) { T _ → {} F _ → { ^ T } }
        ( tcp_set_timeout conn PPT_IDLE )
        : PptMember me ( __ppt_join ( __ppt_chan . req path ) )
        ( __ppt_loop me conn )
        ( __ppt_leave me )
        ^ T
    } )
}
