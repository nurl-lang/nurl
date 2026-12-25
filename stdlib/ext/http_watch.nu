// stdlib/ext/http_watch.nu — who hears of the requests that HTTP clients send
// and HTTP servers answer.
//
// Nobody, unless a program asks for it: then a request pays a test or two, and
// the program holds nothing more. The clients (http_pure.nu, and
// packages/http-client) and the servers (http_server.nu, http2_conn.nu,
// http3_conn.nu, by http_watch_server.nu) say what happens. A listener puts
// itself here: stdlib/ext/http_telemetry.nu, which makes spans of it, is one.
//
//   ( http_watch listener )   → b     it hears of what begins from now on, for
//                                     good; F: another one does already
//
// For whoever writes a client:
//
//   : HttpWatched w ( http_sends method scheme host port target resend )
//   …                                       // the headers it sends: ( http_along w lines )
//   ( http_came w status protocol )         // or
//   ( http_failed w error )
//
// A request is over when `w` goes. A redirect or another attempt is a request
// of its own: `resend` counts them, 0 for the first.
//
// (Few and plain on purpose: every program that speaks HTTP compiles this. The
// closures have long names, for a program's own functions may be called `tell`.)

$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

& `c` @ nurl_atomic_i64_cas sync *u p i expect i desired → i

: HttpWatch {
    // A client sends a request: method, scheme, host, port, target, `resend`.
    // The answer is the listener's number for it, 0 for none.
    ( @ i s s s i s i ) sends
    // The header lines of request `i` as they are to be sent, each with its
    // end; empty: as they are.
    ( @ String i s ) along
    // Something has happened: what, to which request, a number, a word.
    ( @ v i i i s ) tell
}

: i HTTP_CAME 1  // a client's request is answered: the status, and 1.1, 2 or 3
: i HTTP_FAILED 2  // …or not: a NURL_HTTP_ERR_* number, 9 where a body could not
// be decoded, 10 where the other side broke the protocol
: i HTTP_OVER 3  // a request is over, a client's or a server's
: i HTTP_ANSWERS 4  // a server's handler wrote the head of its answer itself: the status
: i HTTP_ROUTED 5  // the router's pattern for the request the running code works for

// 0, or where the listener is, in an Arc nobody drops: any thread calls it.
: ~ i g_http_watch 0

@ http_watch sink HttpWatch listener → b {
    : ( Arc HttpWatch ) kept ( arc_new [HttpWatch] listener )
    ? != 0 ( nurl_atomic_i64_cas # *u ( mem_addr g_http_watch ) 0 # i . kept ctl ) { ^ F } {}
    ( mem_forget kept )
    ^ T
}

@ __tell i what i at i n s word → v {
    : ( @ v i i i s ) http_watch_tell . . # *( ArcImpl HttpWatch ) g_http_watch value tell
    ( http_watch_tell what at n word )
}

// A request somebody hears of; `at` 0: nobody does.
: HttpWatched { i at }

@ HttpWatched_drop sink HttpWatched w → v { ? != . w at 0 { ( __tell HTTP_OVER . w at 0 `` ) } {} }

inline @ http_unwatched → HttpWatched { ^ @ HttpWatched { 0 } }

inline @ http_sends s method s scheme s host i port s target i resend → HttpWatched {
    ^ ? == 0 g_http_watch ( http_unwatched ) ( __sends method scheme host port target resend )
}

@ __sends s method s scheme s host i port s target i resend → HttpWatched {
    : ( @ i s s s i s i ) http_watch_sends . . # *( ArcImpl HttpWatch ) g_http_watch value sends
    ^ @ HttpWatched { ( http_watch_sends method scheme host port target resend ) }
}

@ http_along HttpWatched w s lines → String {
    ? == 0 g_http_watch { ^ ( string_new ) } {}
    : ( @ String i s ) http_watch_along . . # *( ArcImpl HttpWatch ) g_http_watch value along
    ^ ( http_watch_along . w at lines )
}

inline @ http_came HttpWatched w i status s protocol → v { ? != . w at 0 { ( __tell HTTP_CAME . w at status protocol ) } {} }

inline @ http_failed HttpWatched w i error → v { ? != . w at 0 { ( __tell HTTP_FAILED . w at error `` ) } {} }

// Whoever writes an answer's head to the connection itself (a chunked
// response, a WebSocket's handshake) says its status here.
inline @ http_answers i status → v { ? != 0 g_http_watch { ( __tell HTTP_ANSWERS 0 status `` ) } {} }

inline @ http_routed s pattern → v { ? != 0 g_http_watch { ( __tell HTTP_ROUTED 0 0 pattern ) } {} }
