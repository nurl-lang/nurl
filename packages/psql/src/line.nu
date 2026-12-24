// packages/psql/src/line.nu — bytes to the server and from it: reading, writing, and
// the time limits and stops that end a wait.

$ `state.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `err.nu`
$ `config.nu`
$ `cancel.nu`
$ `pgwire.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/async_ffi.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`

@ _bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

// ── transport ─────────────────────────────────────────────────────
// Send the request in txbuf (and empty it). F when the write failed: the
// stream is lost.
@ _pg_flush inout PgConnImpl c → b {
    // A connection a fiber used has a non-blocking socket (std/net.nu's
    // fiber paths set it), and a thread's blocking calls on it would see
    // "no data yet" as a timeout: a pooled connection passes between
    // fibers and threads, so a thread's request puts it back first
    // (memoised in the runtime: no syscall when it already is).
    ? == ( nurl_fiber_current ) 0 { ( tcp_set_nonblock_conn . c conn 0 ) } {}
    ?? ( tcp_write_all . c conn . c txbuf ) {
        T _ → { ( vec_clear [u] . c txbuf ) ^ T }
        F _ → { ( vec_clear [u] . c txbuf ) = . c broken T ^ F }
    }
}

// Send what TLS itself has to say: a peer that changes its key can ask for the
// same, and nothing more is read before that is answered.
@ __pg_answer_tls inout PgConnImpl c → b {
    ? ! . c tls { ^ T } {}
    : ( Vec u ) wire ( vec_new [u] )
    ? <= ( tcp_prepare_control_to . c conn wire ) 0 { ^ T } {}
    ^ ( __pg_wire c wire 0 )
}

// One read onto rxbuf, first dropping the bytes already read when they
// are the larger part of it. F on EOF or error, or when a request that was to
// be cut short does not end.
@ _pg_fill inout PgConnImpl c → b {
    ? > . c rpos 0 {
        ? | >= . c rpos ( vec_len [u] . c rxbuf ) >= * . c rpos 2 ( vec_len [u] . c rxbuf ) {
            ( bytes_drop_front . c rxbuf . c rpos )
            = . c rpos 0
        } {}
    } {}
    ? ( _pg_limited c ) {
        ~ T {
            : i n ?? ( tcp_try_read_into . c conn . c rxbuf 65536 ) { T k → k F _ → -1 }
            // (rows that keep coming are no reason to go on)
            ? > n 0 { ? == ( __pg_check c ) -2 { = . c broken T ^ F } {} ^ T } {}
            ? | | < n 0 ! ( __pg_answer_tls c ) ! ( _pg_await c F ) { = . c broken T ^ F } {}
        }
    } {}
    ?? ( tcp_read_into . c conn . c rxbuf 65536 ) {
        T n → { ? <= n 0 { = . c broken T ^ F } {} ^ T }
        F _ → { = . c broken T ^ F }
    }
}

// ── limits ────────────────────────────────────────────────────────
// How long the server has to end a request it was asked to end, before the
// connection is given up.
: i PG_CUT_GRACE_MS 5000

// How much of that the asking may take, so that the answer is still read.
: i PG_ASK_MS 2000

// How often a PgStop is looked at.
: i PG_STOP_LOOK_MS 20

// A call is about to send a request: its time begins. `way` 0: a request like
// any other, not sent at all when it was told to stop before (F). 1: one that
// ends something and is sent in any case. 2: one that undoes something, which
// a stop does not end either. 3: more of a COPY.
@ _pg_begin PgConn h i way → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : b go ( _pg_begin_in t way )
    ( locked_restore [PgTx] . h tx t )
    ^ go
}

// …for a caller that has the send side already.
@ _pg_begin_in inout PgTx t i way → b {
    : PgLimits l ( arc_get [PgLimits] . t limits )
    // Without limits, now or for the call before, there is nothing to say.
    ? & & == . l ms 0 ! . l watched & == . t until 0 == . t way 2 { ^ T } {}
    = . t turn + . t turn 1
    = . t until ? > . l ms 0 + ( monotonic_ms ) . l ms 0
    // (2 stands for a call that no stop ends, one without a stop too)
    = . t way ? . l watched way 2
    ? == way 3 { = . t way ? . l watched 3 4 } {}
    ^ | ! & . l watched ( pg_stopped . l stop ) != way 0
}

// The error of a call that was told to stop before it began.
@ _pg_not_begun → PgError { ^ ( pg_error # PgErrKind PgCancelled ) }

// The limits of the call that is on, for the driver.
@ _pg_turn_in inout PgConnImpl c inout PgTx t → v {
    ? == . c turn . t turn { ^ } {}
    = . c turn . t turn
    = . c until . t until
    = . c watched & != . t way 2 != . t way 4
    ? . c watched { = . c stop ( PgStop_share . ( arc_get [PgLimits] . t limits ) stop ) } {}
    ? & >= . t way 3 != . c cut 0 {
        // A COPY that is on its way out. The time between two calls is the
        // caller's, not the server's, and does not count.
        : i away - ( monotonic_ms ) . c seen_ms
        = . c cut_ms + . c cut_ms away
        = . c ask_ms + . c ask_ms away
        = . c seen_ms + . c seen_ms away
        ^
    } {}
    = . c cut 0
}

@ _pg_turn PgConn h inout PgConnImpl c → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ( _pg_turn_in c t )
    ( locked_restore [PgTx] . h tx t )
}

@ _pg_limited inout PgConnImpl c → b { ^ | > . c until 0 . c watched }

// The shorter of two waits, a negative one being for ever.
@ __pg_sooner i a i b → i { ^ ? < a 0 b ? | < b 0 < a b a b }

// See to the limits: a request whose time is up, or that was told to stop, has
// the server asked to end it, and its answer is waited for as before. How long
// to wait before the next look, -1 for ever; -2 when the answer does not come.
@ __pg_check inout PgConnImpl c → i {
    ? & ! ( _pg_limited c ) == . c cut 0 { ^ -1 } {}
    : ~ i now ( monotonic_ms )
    ? == . c cut 0 {
        ? & . c watched ( pg_stopped . c stop ) { = . c cut 2 } {
            ? & > . c until 0 >= now . c until { = . c cut 1 } {}
        }
        ? == . c cut 0 {
            ^ ( __pg_sooner ? . c watched PG_STOP_LOOK_MS -1 ? > . c until 0 - . c until now -1 )
        } {}
        = . c cut_ms now
        = . c ask_ms now
    } {}
    = . c seen_ms now
    : i end + . c cut_ms PG_CUT_GRACE_MS
    ? >= now end { ^ -2 } {}
    ? . c doubt { ^ - end now } {}
    // A batch is many requests, and each cancel ends one: ask again while the
    // answer to the last one is not in.
    ? >= now . c ask_ms {
        : i asked ( _pg_ask_cancel . ( arc_get [PgReach] . c reach ) way ( string_data . ( arc_get [PgReach] . c reach ) peer ) . c tls . c key ? < end + now PG_ASK_MS end + now PG_ASK_MS )
        = now ( monotonic_ms )
        = . c ask_ms + now ? == asked 1 100 500
        ? < asked 0 { = . c doubt T } {}
    } {}
    ^ ? > end now ( __pg_sooner - end now ? > . c ask_ms now - . c ask_ms now 0 ) 0
}

// Wait until the socket can be read (or written, with `writable`), the limits
// seen to meanwhile. F when the wait fails, or a request does not end.
@ _pg_await inout PgConnImpl c b writable → b {
    ~ T {
        : i wait ( __pg_check c )
        ? == wait -2 { ^ F } {}
        : i r ( tcp_wait_io . c conn T writable wait )
        ? != r 0 { ^ > r 0 } {}
    }
    ^ F
}

// ── writing ───────────────────────────────────────────────────────
// Send `data` while taking in what the server says: it may have to be read
// from before it reads on.
@ _pg_push inout PgConnImpl c ( Vec u ) data → b {
    ? ! . c tls { ^ ( __pg_wire c data 0 ) } {}
    : ( Vec u ) wire ( vec_with_cap [u] + ( vec_len [u] data ) 1024 )
    : i _control ( tcp_prepare_control_to . c conn wire )
    : ( Vec u ) none ( vec_new [u] )
    ?? ( tcp_prepare_write2_to . c conn wire data none ) { T _ → {} F _ → { ^ F } }
    ^ ( __pg_wire c wire 0 )
}

// Send what is in txbuf, which nearly always goes in one write.
@ _pg_push_queued inout PgConnImpl c → b {
    : i sent ? . c tls 0 ?? ( tcp_try_write_wire . c conn . c txbuf 0 ) { T k → k F _ → -1 }
    ? < sent 0 { ^ F } {}
    ? == sent ( vec_len [u] . c txbuf ) { ^ T } {}
    // The rest, with the connection free to be read from meanwhile.
    : ( Vec u ) out . c txbuf
    = . c txbuf ( vec_new [u] )
    : b ok ? . c tls ( _pg_push c out ) ( __pg_wire c out sent )
    = . c txbuf out
    ^ ok
}

// Send `wire` from byte `from` on.
@ __pg_wire inout PgConnImpl c ( Vec u ) wire i from → b {
    : ~ i n ( vec_len [u] wire )
    : ~ i at from
    ~ < at n {
        : i sent ?? ( tcp_try_write_wire . c conn wire at ) { T k → k F _ → -1 }
        ? < sent 0 { ^ F } {}
        = at + at sent
        ? == sent 0 {
            ? | ! ( _pg_hear c ) ! ( _pg_await c T ) { ^ F } {}
            // (what TLS has to say goes behind what is sealed already)
            = n + n ( tcp_prepare_control_to . c conn wire )
        } {}
    }
    ^ T
}

// Take in what has come, without waiting for more. All of it: a fiber that then
// waits is woken by what comes, not by what it left (docs/ASYNC.md, the
// netpoller's edge-triggered contract).
@ _pg_hear inout PgConnImpl c → b {
    ~ T {
        : i n ?? ( tcp_try_read_into . c conn . c rxbuf 65536 ) { T k → k F _ → -1 }
        ? <= n 0 { ^ == n 0 } {}
    }
    ^ T
}
