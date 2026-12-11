// stdlib/ext/tunnel.nu — two connections joined into one byte tunnel,
// both ways at once: what a WebSocket (or any HTTP Upgrade) needs once a
// proxy has seen its `101`, or an HTTP/2 or HTTP/3 extended CONNECT stream
// once it has its `200`.
//
//   ( tunnel_tcp a b idle_ms to_b to_a )        → TunnelStats
//       `a` and `b` (plain or TLS) joined until one ends or neither moves
//       for `idle_ms`. `to_b` / `to_a`: bytes already read off one side
//       for the other (what came with a head), sent first.
//   ( tunnel_stream st up idle_ms to_up )        → TunnelStats
//       a request stream of a multiplexed connection (ext/server_stream.nu)
//       joined to a connection: its body goes up, the connection's bytes
//       come back as its answer's body. `a` is the stream, `b` the
//       connection.
//   ( tunnel_end_name end )                      → s
//
// One fiber does all of a tunnel's I/O, so a TLS connection is never read
// and written from two places at once. It reads either side as far as it
// can without waiting (`tcp_try_read_into`), keeps what the other side
// has not taken in a buffer of its own (one buffer per direction: a side
// is read again only once its last read has gone out, so a slow reader
// holds back its writer, and memory stays bounded), and writes without
// waiting (`tcp_try_write_wire`). When nothing moves it waits on one side
// and a Waker: for two connections, a watcher fiber waits on the other
// side's descriptor (only its readiness — it never touches the
// connection) and wakes the tunnel; a stream wakes its Waker itself when
// bytes come or room frees.
//
// A tunnel ends when a side ends and what it sent has gone out to the
// other, when a side fails, or when nothing moved for `idle_ms` (≤ 0: no
// bound). Closing the connections is the caller's.
//
// TLS records a side owes its peer on its own (a KeyUpdate's answer) go
// out with nothing to carry them: a peer that asked for one waits for it
// before it sends more.
//
// Both run on a fiber (the runtime's waits are what let one fiber wait
// on two things); called anywhere else they end at once, `failed`.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/waker.nu`
$ `stdlib/ext/server_stream.nu`

// How a tunnel ended, and the bytes it carried each way.
: TunnelStats {
    i a_to_b
    i b_to_a
    i end  // tunnel_end_*
}

@ tunnel_end_a_closed → i { ^ 1 }

@ tunnel_end_b_closed → i { ^ 2 }

@ tunnel_end_idle → i { ^ 3 }

@ tunnel_end_failed → i { ^ 4 }

@ tunnel_end_name i end → s {
    ? == end 1 { ^ `a closed` } {}
    ? == end 2 { ^ `b closed` } {}
    ? == end 3 { ^ `idle` } {}
    ^ `failed`
}

// The read size: one TLS record's plaintext.
@ __tn_chunk → i { ^ 16384 }

// The watcher's mask: what the tunnel waits for on `b`; `stop` ends it.
@ __tn_rd → i { ^ 1 }

@ __tn_wr → i { ^ 2 }

@ __tn_stop → i { ^ 4 }

// The watcher: waits for `b`'s descriptor as the mask says and wakes the
// tunnel. After a wake it waits to be armed again, so a side that stays
// ready while the tunnel is busy does not spin it. Its own Waker ends any
// wait at once when the tunnel re-arms it (a new mask) or stops it.
@ __tn_watch i fd Waker ww Waker wm Atomic mask i idle_ms → v {
    : i slice ? > idle_ms 0 idle_ms 60000
    ~ T {
        : i m ( atomic_load mask )
        ? != & m ( __tn_stop ) 0 { break } {}
        : i ev & m 3
        ? == ev 0 {
            : i _w ( waker_wait_fd ww -1 0 slice )
            continue
        } {}
        : i r ( waker_wait_fd ww fd ev slice )
        ? == r 1 {
            ( waker_wake wm )
            : i _a ( waker_wait_fd ww -1 0 slice )
        } {}
    }
}

// Move the bytes `a` has for `b` as far as they go now. A side is read
// only once what it sent last has gone out. T: something moved.
// `wire`/`off`: what waits to be written to `b`, sealed for it.
// `held`: the plaintext bytes `wire` carries, counted into `moved` once
// all of it has gone out (bytes read but never sent are not "moved").
@ __tn_move TcpConn a TcpConn b ( Vec u ) buf ( Vec u ) wire inout i off inout i held inout b a_eof inout i moved inout b failed → b {
    : ~ b progress F
    // what `b`'s TLS owes its peer first (nothing on a plain connection)
    ? == off ( vec_len [u] wire ) {
        ( vec_clear [u] wire )
        = off 0
        ? > ( tcp_prepare_control_to b wire ) 0 { = progress T } {}
    } {}
    ? & == off ( vec_len [u] wire ) ! a_eof {
        ( vec_clear [u] buf )
        ?? ( tcp_try_read_into a buf ( __tn_chunk ) ) {
            T n → {
                ? > n 0 {
                    ( vec_clear [u] wire )
                    = off 0
                    : ( Vec u ) none ( vec_new [u] )
                    ?? ( tcp_prepare_write2_to b wire none buf ) { T _ → {} F _ → { = failed T ^ T } }
                    = held n
                    = progress T
                } {}
            }
            F e → {
                ?? e { NetClosed → { = a_eof T } _ → { = failed T } }
                ^ T
            }
        }
    } {}
    ? < off ( vec_len [u] wire ) {
        ?? ( tcp_try_write_wire b wire off ) {
            T w → {
                ? > w 0 { = off + off w = progress T } {}
                ? == off ( vec_len [u] wire ) { = moved + moved held = held 0 } {}
            }
            F _ → { = failed T ^ T }
        }
    } {}
    ^ progress
}

@ tunnel_tcp TcpConn a TcpConn b i idle_ms ( Vec u ) to_b ( Vec u ) to_a → TunnelStats {
    // Both sockets non-blocking for good: every read and write here is a
    // try, and a socket left blocking has its mode flipped around each
    // one — on Windows the flip back to blocking unhooks the socket's
    // readiness notifications, and the tunnel waited for an edge that
    // never came (CI: a 4 MB echo stalled after 130 KB and hit the idle
    // bound).
    ? == ( nurl_fiber_current ) 0 { ^ @ TunnelStats { 0 0 ( tunnel_end_failed ) } } {}
    ( tcp_set_nonblock_conn a 1 )
    ( tcp_set_nonblock_conn b 1 )
    : ( Vec u ) buf ( vec_with_cap [u] ( __tn_chunk ) )
    : ( Vec u ) abw ( vec_new [u] )
    : ( Vec u ) baw ( vec_new [u] )
    : ( Vec u ) none ( vec_new [u] )
    : ~ TunnelStats st @ TunnelStats { 0 0 0 }
    ?? ( tcp_prepare_write2_to b abw none to_b ) { T _ → {} F _ → { = . st end ( tunnel_end_failed ) ^ st } }
    ?? ( tcp_prepare_write2_to a baw none to_a ) { T _ → {} F _ → { = . st end ( tunnel_end_failed ) ^ st } }
    : ~ i abo 0
    : ~ i bao 0
    : ~ i abh 0
    : ~ i bah 0
    : ~ b a_eof F
    : ~ b b_eof F
    : ~ b failed F
    : ~ i ab 0
    : ~ i ba 0
    // `b` is waited on by a watcher fiber (its descriptor only); with no
    // descriptor to wait on (another transport), in short slices
    : i fd ( tcp_conn_wait_fd b )
    : Waker wm ( waker_new )
    : Waker ww ( waker_new )
    : Atomic mask ( atomic_new 0 )
    ? >= fd 0 {
        : Waker ww2 ( Waker_share ww )
        : Waker wm2 ( Waker_share wm )
        : Atomic mask2 ( Atomic_share mask )
        ( spawn_owned \ → v { ( __tn_watch fd ww2 wm2 mask2 idle_ms ) } )
    } {}
    : ~ i last ( monotonic_ms )
    ~ T {
        : b p1 ( __tn_move a b buf abw abo abh a_eof ab failed )
        ? failed { = . st end ( tunnel_end_failed ) break } {}
        : b p2 ( __tn_move b a buf baw bao bah b_eof ba failed )
        ? failed { = . st end ( tunnel_end_failed ) break } {}
        // a side has ended and all it sent is out: the tunnel is over
        ? & a_eof == abo ( vec_len [u] abw ) { = . st end ( tunnel_end_a_closed ) break } {}
        ? & b_eof == bao ( vec_len [u] baw ) { = . st end ( tunnel_end_b_closed ) break } {}
        : i now ( monotonic_ms )
        ? | p1 p2 { = last now continue } {}
        : ~ i wait -1
        ? > idle_ms 0 {
            = wait - idle_ms - now last
            ? <= wait 0 { = . st end ( tunnel_end_idle ) break } {}
        } {}
        // what `b` must be ready for, then wait on `a` and that
        : i mb | ? & ! b_eof == bao ( vec_len [u] baw ) ( __tn_rd ) 0 ? < abo ( vec_len [u] abw ) ( __tn_wr ) 0
        : b ra & ! a_eof == abo ( vec_len [u] abw )
        : b wa < bao ( vec_len [u] baw )
        ? >= fd 0 {
            ( atomic_store mask mb )
            ( waker_wake ww )
        } {
            // no descriptor for `b`: a short wait, then look again
            ? | < wait 0 > wait 10 { = wait 10 } {}
        }
        : i r ( tcp_wait_io_wake a ra wa wm wait )
        ? < r 0 { = . st end ( tunnel_end_failed ) break } {}
    }
    // the watcher stops before the caller closes anything
    ( atomic_store mask ( __tn_stop ) )
    ( waker_wake ww )
    = . st a_to_b ab
    = . st b_to_a ba
    ^ st
}

@ tunnel_stream ServerStream s TcpConn up i idle_ms ( Vec u ) to_up → TunnelStats {
    ? == ( nurl_fiber_current ) 0 { ^ @ TunnelStats { 0 0 ( tunnel_end_failed ) } } {}
    // (non-blocking for good: see tunnel_tcp)
    ( tcp_set_nonblock_conn up 1 )
    : ( Vec u ) buf ( vec_with_cap [u] ( __tn_chunk ) )
    : ( Vec u ) upw ( vec_new [u] )
    : ( Vec u ) back ( vec_new [u] )
    : ( Vec u ) none ( vec_new [u] )
    : ~ TunnelStats st @ TunnelStats { 0 0 0 }
    ?? ( tcp_prepare_write2_to up upw none to_up ) { T _ → {} F _ → { = . st end ( tunnel_end_failed ) ^ st } }
    : ~ i upo 0
    : ~ i uph 0  // the stream's bytes `upw` carries, counted once sent
    : ~ i backo 0
    : ~ b s_eof F
    : ~ b up_eof F
    : Waker w ( sstream_waker s )
    : ~ i last ( monotonic_ms )
    ~ T {
        : ~ b progress F
        // a stream the client reset (or whose connection went) is over,
        // whatever either side still holds
        ? ( sstream_gone s ) { = . st end ( tunnel_end_failed ) break } {}
        // what the connection's TLS owes its peer first
        ? == upo ( vec_len [u] upw ) {
            ( vec_clear [u] upw )
            = upo 0
            ? > ( tcp_prepare_control_to up upw ) 0 { = progress T } {}
        } {}
        // the stream's body to the connection
        ? & == upo ( vec_len [u] upw ) ! s_eof {
            ( vec_clear [u] buf )
            : i n ( sstream_read s buf ( __tn_chunk ) 0 )
            ? > n 0 {
                ( vec_clear [u] upw )
                = upo 0
                ?? ( tcp_prepare_write2_to up upw none buf ) { T _ → {} F _ → { = . st end ( tunnel_end_failed ) break } }
                = uph n
                = progress T
            } {}
            ? == n 0 { = s_eof T = progress T } {}
            ? == n -1 { = . st end ( tunnel_end_failed ) break } {}
        } {}
        ? < upo ( vec_len [u] upw ) {
            ?? ( tcp_try_write_wire up upw upo ) {
                T k → {
                    ? > k 0 { = upo + upo k = progress T } {}
                    ? == upo ( vec_len [u] upw ) { = . st a_to_b + . st a_to_b uph = uph 0 } {}
                }
                F _ → { = . st end ( tunnel_end_failed ) break }
            }
        } {}
        // the connection's bytes to the stream
        ? & == backo ( vec_len [u] back ) ! up_eof {
            ( vec_clear [u] back )
            = backo 0
            ?? ( tcp_try_read_into up back ( __tn_chunk ) ) {
                T n → { ? > n 0 { = progress T } {} }
                F e → {
                    ?? e { NetClosed → { = up_eof T = progress T } _ → { = . st end ( tunnel_end_failed ) break } }
                }
            }
        } {}
        ? < backo ( vec_len [u] back ) {
            : i k ( sstream_try_write s ( slice_window [u] ( slice_from_vec [u] back ) backo - ( vec_len [u] back ) backo ) )
            // (counted as the stream takes them)
            ? > k 0 { = . st b_to_a + . st b_to_a k } {}
            ? < k 0 { = . st end ( tunnel_end_failed ) break } {}
            ? > k 0 { = backo + backo k = progress T } {}
        } {}
        ? & s_eof == upo ( vec_len [u] upw ) { = . st end ( tunnel_end_a_closed ) break } {}
        ? & up_eof == backo ( vec_len [u] back ) {
            // the connection's end is the answer's end
            : b _e ( sstream_end s )
            = . st end ( tunnel_end_b_closed )
            break
        } {}
        : i now ( monotonic_ms )
        ? progress { = last now continue } {}
        : ~ i wait -1
        ? > idle_ms 0 {
            = wait - idle_ms - now last
            ? <= wait 0 { = . st end ( tunnel_end_idle ) break } {}
        } {}
        // the stream's Waker comes with its bytes and its room
        : i r ( tcp_wait_io_wake up & ! up_eof == backo ( vec_len [u] back ) < upo ( vec_len [u] upw ) w wait )
        ? < r 0 { = . st end ( tunnel_end_failed ) break } {}
    }
    ^ st
}
