// stdlib/ext/rpc_watch.nu — who hears of the calls that RPC clients send and
// RPC servers answer.
//
// Nobody, unless a program asks for it (as with HTTP's, http_watch.nu): then a
// call pays a test or two, and the program holds nothing more. packages/gRPC
// tells; stdlib/ext/rpc_telemetry.nu, which makes spans of it, is a listener.
//
//   ( rpc_watch listener )    → b     it hears of what begins from now on, for
//                                     good; F: another one does already
//
// For whoever writes a client or a server:
//
//   : RpcCall c ( rpc_calls `grpc` method authority )             // a client's
//   : RpcCall c ( rpc_called `grpc` method peer metadata )        // a server's
//   ( rpc_along c metadata )                → ( Vec Header )      what a client sends
//   : RpcServing _s ( rpc_enter c )                               // the code works for it
//   ( rpc_ended c status flags )
//
// A call that ends with its last handle, unanswered, was cancelled.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/std/arc.nu`

& `c` @ nurl_atomic_i64_cas sync *u p i expect i desired → i

: RpcWatch {
    // A client calls: the system, the method, the server's host and port. The
    // answer is the listener's number for the call, 0 for none.
    ( @ i s ( Slice u ) String ) calls
    // The metadata call `i` is sent with, 0: one nobody has a number for.
    ( @ ( Vec Header ) i ( Vec Header ) ) along
    // A server is called: the system, the method, the other side as
    // tcp_peer_addr says it, the metadata.
    ( @ i s ( Slice u ) String ( Vec Header ) ) called
    // From here on the running code works for call `i`; a number for that.
    ( @ i i ) enters
    // Call `i` ended with this status and RPC_… flags. The first word holds.
    ( @ v i s i ) ended
    // What: RPC_OVER or RPC_LEFT; its number.
    ( @ v i i ) over
}

: i RPC_ERROR 1  // the status is this side's error
: i RPC_NO_METHOD 2  // the server knows no such method

: i RPC_OVER 1  // a call's last handle is gone
: i RPC_LEFT 2  // the code works for it no more

// 0, or where the listener is, in an Arc nobody drops: any thread calls it.
: ~ i g_rpc_watch 0

@ rpc_watch sink RpcWatch listener → b {
    : ( Arc RpcWatch ) kept ( arc_new [RpcWatch] listener )
    ? != 0 ( nurl_atomic_i64_cas # *u ( mem_addr g_rpc_watch ) 0 # i . kept ctl ) { ^ F } {}
    ( mem_forget kept )
    ^ T
}

inline @ __rpc_listener → RpcWatch { ^ . # *( ArcImpl RpcWatch ) g_rpc_watch value }

// A call somebody hears of. Its copies are one.
: RpcCallCell { i at }

@ RpcCallCell_drop sink RpcCallCell c → v {
    : ( @ v i i ) rpc_tell . ( __rpc_listener ) over
    ( rpc_tell RPC_OVER . c at )
}

: RpcCall { ( Shared RpcCallCell ) ctl }

@ RpcCall_share RpcCall c → RpcCall { ^ @ RpcCall { ( shared_clone [RpcCallCell] . c ctl ) } }

@ RpcCall_drop sink RpcCall c → v {}

@ rpc_unwatched → RpcCall { ^ @ RpcCall { ( shared_null [RpcCallCell] ) } }

@ __rpc_number RpcCall c → i { ^ ? == 0 ( shared_addr [RpcCallCell] . c ctl ) 0 . ( shared_ptr [RpcCallCell] . c ctl ) at }

@ __rpc_numbered i at → RpcCall { ^ ? == at 0 ( rpc_unwatched ) @ RpcCall { ( shared_new [RpcCallCell] @ RpcCallCell { at } ) } }

@ rpc_calls s system ( Slice u ) method String authority → RpcCall {
    ? == 0 g_rpc_watch { ^ ( rpc_unwatched ) } {}
    : ( @ i s ( Slice u ) String ) rpc_tell . ( __rpc_listener ) calls
    ^ ( __rpc_numbered ( rpc_tell system method authority ) )
}

@ rpc_called s system ( Slice u ) method String peer ( Vec Header ) metadata → RpcCall {
    ? == 0 g_rpc_watch { ^ ( rpc_unwatched ) } {}
    : ( @ i s ( Slice u ) String ( Vec Header ) ) rpc_tell . ( __rpc_listener ) called
    ^ ( __rpc_numbered ( rpc_tell system method peer metadata ) )
}

inline @ rpc_is_watched → b { ^ != 0 g_rpc_watch }

// (A copy even where nobody listens: rpc_is_watched says whether to ask.)
@ rpc_along RpcCall c ( Vec Header ) metadata → ( Vec Header ) {
    ? == 0 g_rpc_watch { ^ ( vec_clone [Header] metadata ) } {}
    : ( @ ( Vec Header ) i ( Vec Header ) ) rpc_ask . ( __rpc_listener ) along
    ^ ( rpc_ask ( __rpc_number c ) metadata )
}

@ rpc_ended RpcCall c s status i flags → v {
    : i at ( __rpc_number c )
    ? == at 0 { ^ } {}
    : ( @ v i s i ) rpc_tell . ( __rpc_listener ) ended
    ( rpc_tell at status flags )
}

// While this lives, the running code works for the call.
: RpcServing { i at }

% NotSend RpcServing {}

@ RpcServing_drop sink RpcServing s → v {
    ? == . s at 0 { ^ } {}
    : ( @ v i i ) rpc_tell . ( __rpc_listener ) over
    ( rpc_tell RPC_LEFT . s at )
}

@ rpc_enter RpcCall c → RpcServing {
    : i at ( __rpc_number c )
    ? == at 0 { ^ @ RpcServing { 0 } } {}
    : ( @ i i ) rpc_ask . ( __rpc_listener ) enters
    ^ @ RpcServing { ( rpc_ask at ) }
}
