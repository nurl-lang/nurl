// stdlib/ext/http_watch_server.nu — what HTTP servers tell of the requests they
// answer (see http_watch.nu).
//
// For whoever writes a server; a program that uses one has nothing to do.
//
//   : ~ HttpPeer peer ( http_peer_none )                    // a connection's
//   : HttpWatched w ( http_asked peer conn `1.1` req )      // a request has been read
//   ( http_panicked w message )                             // its handler fell over
//   ( http_answered w resp )                                // what it is answered
//
// The request is over when `w` goes: once the answer is written. What the
// handler does belongs to the request, so `w` stands around it.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_watch.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/net.nu`

: HttpServerWatch {
    // A connection asks for the first time: over TLS?, the protocol, and the
    // other side as tcp_peer_addr says it. The answer is the listener's number
    // for it.
    ( @ i b s String ) met
    // The connection of that number is no more.
    ( @ v i ) left
    // A request on it; the answer is the listener's number for that.
    ( @ i i HttpRequest ) asked
    ( @ v i s ) panicked
    ( @ v i HttpResponse ) answered
}

// (As http_watch.nu's: the first one listens, for good.)
: ~ i g_http_server_watch 0

@ http_watch_servers sink HttpServerWatch listener → b {
    : ( Arc HttpServerWatch ) kept ( arc_new [HttpServerWatch] listener )
    ? != 0 ( nurl_atomic_i64_cas # *u ( mem_addr g_http_server_watch ) 0 # i . kept ctl ) { ^ F } {}
    ( mem_forget kept )
    ^ T
}

inline @ __listener → HttpServerWatch { ^ . # *( ArcImpl HttpServerWatch ) g_http_server_watch value }

// A connection somebody hears of, by the listener's number: none until it asks
// for the first time. Its copies are one.
: HttpPeerCell { i at }

@ HttpPeerCell_drop sink HttpPeerCell p → v {
    : ( @ v i ) http_server_tell . ( __listener ) left
    ( http_server_tell . p at )
}

: HttpPeer { ( Shared HttpPeerCell ) ctl }

@ HttpPeer_share HttpPeer p → HttpPeer { ^ @ HttpPeer { ( shared_clone [HttpPeerCell] . p ctl ) } }

@ HttpPeer_drop sink HttpPeer p → v {}

@ http_peer_none → HttpPeer { ^ @ HttpPeer { ( shared_null [HttpPeerCell] ) } }

inline @ http_peer_is_none HttpPeer p → b { ^ == 0 ( shared_addr [HttpPeerCell] . p ctl ) }

inline @ http_asked inout HttpPeer peer TcpConn conn s protocol HttpRequest req → HttpWatched {
    ^ ? == 0 g_http_server_watch ( http_unwatched ) ( __asked_over peer conn protocol req )
}

@ __asked_over inout HttpPeer peer TcpConn conn s protocol HttpRequest req → HttpWatched {
    ? ( http_peer_is_none peer ) { ( http_met peer ( tcp_is_tls conn ) protocol ( tcp_peer_addr conn ) ) } {}
    ^ ( http_asked_by peer req )
}

@ http_servers_watched → b { ^ != 0 g_http_server_watch }

@ http_met inout HttpPeer peer b tls s protocol s address → v {
    : ( @ i b s String ) http_server_tell . ( __listener ) met
    = . peer ctl ( shared_new [HttpPeerCell] @ HttpPeerCell { ( http_server_tell tls protocol ( string_from address ) ) } )
}

@ http_asked_by HttpPeer peer HttpRequest req → HttpWatched {
    : ( @ i i HttpRequest ) http_server_tell . ( __listener ) asked
    ^ @ HttpWatched { ( http_server_tell . ( shared_ptr [HttpPeerCell] . peer ctl ) at req ) }
}

@ http_panicked HttpWatched w s message → v {
    ? == . w at 0 { ^ } {}
    : ( @ v i s ) http_server_tell . ( __listener ) panicked
    ( http_server_tell . w at message )
}

inline @ http_answered HttpWatched w HttpResponse resp → v { ? != . w at 0 { ( __answered . w at resp ) } {} }

@ __answered i at HttpResponse resp → v {
    : ( @ v i HttpResponse ) http_server_tell . ( __listener ) answered
    ( http_server_tell at resp )
}
