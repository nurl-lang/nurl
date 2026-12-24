// packages/psql/src/conn.nu — a connection: login, the pipeline that carries
// the requests of many fibers and threads over it, and the statement cache.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/hash_md5.nu`
$ `stdlib/std/random.nu`
$ `err.nu`
$ `config.nu`
$ `cancel.nu`
$ `saslprep.nu`
$ `scram.nu`
$ `pgwire.nu`
$ `query.nu`
$ `word.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/async_ffi.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`

// A statement the connection prepared: what Describe said of it, and the
// formats its results are asked in.
: PgStmt {
    String sql
    i hash  // of sql, compared before the text
    i seq  // its name is __pg_stmt_name seq
    String name
    ( Vec i ) param_oids
    ( Arc ( Vec PgCol ) ) cols  // fmt = the format asked for (pgw_result_fmt); every result shares them
    ( Vec i ) rfmts  // Bind's result-format codes for cols
    i used  // the connection's clock when last executed (LRU)
}

// The name a statement the connection prepares is given. One that is not to be
// kept (PG_ONCE) has none.
: i PG_ONCE -1

@ __pg_stmt_name i seq → String {
    : String name ( string_with_cap 24 )
    ? == seq PG_ONCE { ^ name } {}
    ( string_push_str name `nurl_s` )
    ( string_push_int name seq )
    ^ name
}

// The most a connection's send buffers keep between writes.
: i PG_BUF_KEEP 65536

// ── the connection ────────────────────────────────────────────────
//
// A PgConn's copies share one session, and they share it CONCURRENTLY:
// every request is queued with its messages (one Sync each) and the
// answers come back in the order the requests went out, so N fibers or
// threads on one connection keep up to N requests in flight — implicit
// pipelining. The state is in two halves:
//
//   PgTx, the send side, every copy's: the frontend bytes queued and not
//     written yet, the requests on their way (`pending`, in wire order),
//     the statement cache and what the server last reported. It is held
//     only between I/O, never across it, and a request is queued under it
//     in one step — its bytes appended AND its slot pushed — which is what
//     keeps the wire's order and `pending`'s the same.
//   PgConnImpl, the socket, its receive buffer and the answer being read:
//     the DRIVER's alone. A request queued while nobody drives makes its
//     caller the driver: it writes what is queued, reads, and hands each
//     answer to the request at the head of `pending` (through that
//     request's one-shot Channel), writing again whatever was queued
//     meanwhile, until its own answer is in — then it hands the socket to
//     the next waiting request and returns. No thread per connection, no
//     lock held during I/O; a waiting fiber parks and a thread blocks.
//
// One Sync per request: an error ends only its own request (the server
// skips to that request's Sync). A lost stream fails every request on its
// way with PgConnLost, and those not written yet with PgConnFail. The transaction status is the session's, as it
// always was: BEGIN … COMMIT through copies used at the same time
// interleaves with their other requests — the pool lends a connection to
// one borrower at a time for that.

// The settings of the connection, without the password, and the address of the
// server that has it. (Behind one word: the driver's state is copied out and
// in for each turn at the socket.)
: PgReach {
    PgConfig way
    String peer
}

// The socket and what reads it — the driver's. During startup, before the
// connection is shared, it is the whole state.
: PgConnImpl {
    TcpConn conn  // the transport: plaintext, or TLS once tcp_starttls ran
    b tls
    ( Vec u ) rxbuf  // backend bytes; messages from rpos on are not read yet
    i rpos
    ( Vec u ) txbuf  // the frontend messages being sent
    PgNotice err  // startup's ErrorResponse
    ( Vec u ) key  // BackendKeyData as it came: what a cancel request names
    ( Arc PgReach ) reach  // how to get to the server again
    i turn  // the request these limits are of (PgTx.turn)
    i until  // the monotonic time it is to be done by, 0 none
    b watched  // `stop` can end it
    PgStop stop
    i cut  // it is being cut short: 1 its time was up, 2 it was told to stop
    i cut_ms  // since when
    i rest_ms  // when the last call of an open COPY that is cut short was done
    i ask_ms  // when the server is next asked to
    b doubt  // a cancel may still be on its way: no request may follow
    String srv_ver  // server_version from ParameterStatus (for the banner)
    i started  // 1 once the StartupMessage went out: say Terminate on close
    b broken  // an I/O or protocol failure: the stream is lost
    i txn  // ReadyForQuery's status at the end of startup
    ( Vec PgCollect ) partial  // the answer being read for the head of `pending`, when one is begun (at most one)
}

// Its last owner says goodbye — a best-effort Terminate, once the server
// was spoken to — and the TcpConn then closes the TLS session or the
// socket with the rest of the fields.
% Drop PgConnImpl {
    @ drop PgConnImpl c → v {
        ? & == . c started 1 ! . c broken {
            : ( Vec u ) term ( vec_with_cap [u] 5 )
            ( pgw_terminate term )
            ?? ( tcp_write_all . c conn term ) { T _ → {} F _ → {} }
        } {}
    }
}

// What a waiting request is handed: its answer, or (`lead`) the socket —
// with an empty collector then, two buffers' worth. (A struct and not an
// enum: a payload moved out of an enum received from a Channel is
// dropped again with it today, agora #264.)
: PgReply {
    b lead
    PgCollect col
}

// A request on its way: where its answer goes, and the columns its rows
// come in — for an Execute of a cached statement, which sends no
// Describe, the statement's own description (shared); for any other
// request none, and the answer's own RowDescription says.
: PgSlot {
    i id
    ( Channel PgReply ) ch
    ( Arc ( Vec PgCol ) ) cols
}

// The send side: every copy's, held only between I/O.
: PgTx {
    ( Vec u ) buf  // frontend messages queued, not written yet
    ( Vec PgSlot ) pending  // requests whose answers have not come back, in wire order
    i next_id  // names the next request's slot
    i sent_id  // the requests below it were handed to the socket
    b driving  // a request is driving the socket
    b broken  // the stream is lost: every request fails at once
    b copying  // a COPY has the connection to itself: every other request fails at once
    b dirty  // a statement ran that changes more than data (_pg_mark)
    b scoped  // a transaction's closure is running (session.nu)
    i txn  // the last ReadyForQuery status: 73 idle, 84 in a transaction, 69 failed one
    ( Vec PgStmt ) stmts  // the statement cache
    i stmt_cap
    i stmt_seq  // names the next statement
    i clock  // ticks per execution, for the LRU
    b tls
    String srv_ver
    String db_name  // connection identity, for the banner and \conninfo
    String user_name
    String host_name
    ( Arc PgLimits ) limits  // for the requests to come
    i turn  // counts the calls that took their limits
    i until  // this one's: the monotonic time it is to be done by, 0 none
    i way  // …and what it is for (_pg_begin)
    ( Arc ( Vec PgCol ) ) nocols  // the description of a request that brings its own
}

// A PgConn is a handle on both halves: every copy is the same connection,
// on any thread or fiber, and the last owner closes it.
: PgConn {
    ( Locked PgTx ) tx
    ( Locked PgConnImpl ) io
}

@ PgConn_share PgConn h → PgConn {
    ^ @ PgConn { ( Locked_share [PgTx] . h tx ) ( Locked_share [PgConnImpl] . h io ) }
}

@ PgConn_drop sink PgConn h → v {}

// The connection's text fields, copied out.
@ pg_conn_server_version PgConn h → String {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : String r ( string_clone . t srv_ver )
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

@ pg_conn_db_name PgConn h → String {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : String r ( string_clone . t db_name )
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

@ pg_conn_user_name PgConn h → String {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : String r ( string_clone . t user_name )
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

@ pg_conn_host_name PgConn h → String {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : String r ( string_clone . t host_name )
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

// T when the connection runs over TLS.
@ pg_conn_tls PgConn h → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : b r . t tls
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

// F once an I/O or protocol failure lost the stream: every request then
// fails with PgConnFail, and a pool drops the connection.
@ pg_conn_ok PgConn h → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : b r ! . t broken
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

// The transaction status the server last reported: 73 'I' idle, 84 'T'
// inside a transaction block, 69 'E' inside a failed one.
@ pg_conn_txn_status PgConn h → i {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : i r . t txn
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

// How many prepared statements the connection keeps from now on (at first
// the configuration's stmt_cache). 0: nothing is left on the server between two
// requests, and each one is complete in itself (__pg_run_once).
// A smaller bound closes the least recently used ones on the next prepare.
@ pg_conn_set_stmt_cache PgConn h i n → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    = . t stmt_cap ? < n 0 0 n
    ( locked_restore [PgTx] . h tx t )
}

// The statements in the cache now.
@ pg_conn_stmt_count PgConn h → i {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : i r ( vec_len [PgStmt] . t stmts )
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

// ── byte helpers ──────────────────────────────────────────────────
@ __bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

@ __rd32 ( Vec u ) v i off → i {
    : ~ i acc 0
    : ~ i k 0
    ~ < k 4 { = acc | << acc 8 ( __bget v + off k ) = k + k 1 }
    ^ acc
}

@ __push_raw ( Vec u ) v s raw → v { ( pgw_put_raw v raw ) }

@ __push_cstr ( Vec u ) v s raw → v { ( pgw_put_cstr v raw ) }

@ __push_strv ( Vec u ) v String s → v { ( pgw_put_slice v ( string_bytes s ) ) }

// Bytes [from,to) of a Vec u as a heap String.
@ __slice_str ( Vec u ) v i from i to → String {
    : ( Slice u ) b ( slice_from_vec [u] v )
    : i n ? > to from - to from 0
    : String out ( string_with_cap n )
    ? > n 0 { ( string_push_window out b from n ) } {}
    ^ out
}

// StartupMessage, but for its length: protocol 3.0 and the session's settings.
@ _pg_startup PgConfig cfg s database → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ( pgw_put32 out 196608 )  // protocol 3.0
    ( __push_cstr out `user` )
    ( __push_cstr out ( string_data . cfg user ) )
    ( __push_cstr out `database` )
    ( __push_cstr out database )
    ? > ( string_len . cfg options ) 0 {
        ( __push_cstr out `options` )
        ( __push_cstr out ( string_data . cfg options ) )
    } {}
    ? > ( string_len . cfg application_name ) 0 {
        ( __push_cstr out `application_name` )
        ( __push_cstr out ( string_data . cfg application_name ) )
    } {}
    ( __push_cstr out `client_encoding` )
    ( __push_cstr out `UTF8` )
    ( vec_push [u] out # u 0 )  // trailing terminator
    ^ out
}

// ── transport ─────────────────────────────────────────────────────
// Send the request in txbuf (and empty it). F when the write failed: the
// stream is lost.
@ __pg_flush inout PgConnImpl c → b {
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
@ _pg_answer_tls inout PgConnImpl c → b {
    ? ! . c tls { ^ T } {}
    : ( Vec u ) wire ( vec_new [u] )
    ? <= ( tcp_prepare_control_to . c conn wire ) 0 { ^ T } {}
    ^ ( __pg_wire c wire )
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
    ? ( __pg_limited c ) {
        ~ T {
            : i n ?? ( tcp_try_read_into . c conn . c rxbuf 65536 ) { T k → k F _ → -1 }
            // (rows that keep coming are no reason to go on)
            ? > n 0 { ? == ( __pg_check c ) -2 { = . c broken T ^ F } {} ^ T } {}
            ? | | < n 0 ! ( _pg_answer_tls c ) ! ( _pg_await c F ) { = . c broken T ^ F } {}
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
    : b go ( __pg_begin_in t way )
    ( locked_restore [PgTx] . h tx t )
    ^ go
}

// …for a caller that has the send side already.
@ __pg_begin_in inout PgTx t i way → b {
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
@ __pg_turn inout PgConnImpl c inout PgTx t → v {
    ? == . c turn . t turn { ^ } {}
    = . c turn . t turn
    = . c until . t until
    = . c watched & != . t way 2 != . t way 4
    ? . c watched { = . c stop ( PgStop_share . ( arc_get [PgLimits] . t limits ) stop ) } {}
    ? & >= . t way 3 != . c cut 0 {
        // A COPY that is on its way out. The time between two calls is the
        // caller's, not the server's, and does not count.
        : i away - ( monotonic_ms ) . c rest_ms
        = . c cut_ms + . c cut_ms away
        = . c ask_ms + . c ask_ms away
        ^
    } {}
    = . c cut 0
}

@ _pg_turn PgConn h inout PgConnImpl c → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ( __pg_turn c t )
    ( locked_restore [PgTx] . h tx t )
}

@ __pg_limited inout PgConnImpl c → b { ^ | > . c until 0 . c watched }

// The shorter of two waits, a negative one being for ever.
@ __pg_sooner i a i b → i { ^ ? < a 0 b ? | < b 0 < a b a b }

// See to the limits: a request whose time is up, or that was told to stop, has
// the server asked to end it, and its answer is waited for as before. How long
// to wait before the next look, -1 for ever; -2 when the answer does not come.
@ __pg_check inout PgConnImpl c → i {
    ? & ! ( __pg_limited c ) == . c cut 0 { ^ -1 } {}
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
    ? ! . c tls { ^ ( __pg_wire c data ) } {}
    : ( Vec u ) wire ( vec_with_cap [u] + ( vec_len [u] data ) 1024 )
    : i _control ( tcp_prepare_control_to . c conn wire )
    : ( Vec u ) none ( vec_new [u] )
    ?? ( tcp_prepare_write2_to . c conn wire data none ) { T _ → {} F _ → { ^ F } }
    ^ ( __pg_wire c wire )
}

@ __pg_wire inout PgConnImpl c ( Vec u ) wire → b {
    : ~ i n ( vec_len [u] wire )
    : ~ i at 0
    ~ < at n {
        : i sent ?? ( tcp_try_write_wire . c conn wire at ) { T k → k F _ → -1 }
        ? < sent 0 { ^ F } {}
        = at + at sent
        ? == sent 0 { ? | ! ( _pg_hear c ) ! ( _pg_await c T ) { ^ F } {} } {}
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

// ── the pipeline ──────────────────────────────────────────────────
// A request goes on `pending` as its bytes go on `buf`, under one hold of
// the send side, so the wire's order and pending's agree. Its id says
// which answer is whose; the answer comes on `ch`.
@ __pg_slot inout PgTx t ( Channel PgReply ) ch ( Arc ( Vec PgCol ) ) cols → i {
    : i id . t next_id
    = . t next_id + id 1
    ( vec_push [PgSlot] . t pending @ PgSlot { id ( Channel_share [PgReply] ch ) ( arc_clone [( Vec PgCol )] cols ) } )
    ^ id
}

// …for a request whose answer describes its own rows.
@ __pg_slot_plain inout PgTx t ( Channel PgReply ) ch → i {
    : i id . t next_id
    = . t next_id + id 1
    ( vec_push [PgSlot] . t pending @ PgSlot { id ( Channel_share [PgReply] ch ) ( arc_clone [( Vec PgCol )] . t nocols ) } )
    ^ id
}

// Why no request may be queued now. One beside a COPY could only wait for its
// end, and on the fiber the COPY is on, that is for ever.
@ _pg_shut inout PgTx t → PgError {
    ? . t broken { ^ ( pg_error # PgErrKind PgConnFail ) } {}
    ^ ( pg_error_text # PgErrKind PgMisuse `a COPY is open on this connection: end it before anything else` )
}

// Take the socket if nobody drives it (send side held): T when this
// request is now the driver.
@ _pg_claim inout PgTx t → b {
    ? . t driving { ^ F } {}
    = . t driving T
    ^ T
}

// The answer of a stream that was lost: `sent` F for a request no byte of
// which was written (rc 4).
@ __pg_lost b sent → PgCollect {
    : ~ PgCollect c ( pgw_collect_new )
    = . c rc ? sent 1 4
    = . c done T
    ^ c
}

// The answer to request `id`, queued by the caller (who has let the send
// side go; `drive` T when it took the socket): drive until it is in, or
// wait for it — and drive when the socket is handed over.
@ __pg_wait PgConn h ( Channel PgReply ) ch i id b drive → PgCollect {
    ? drive { ^ ( __pg_drive h id ) } {}
    ~ T {
        ?? ( chan_recv [PgReply] ch ) {
            T r → {
                ? . r lead { ^ ( __pg_drive h id ) } {}
                ^ . r col
            }
            F → { ^ ( __pg_lost T ) }
        }
    }
    ^ ( __pg_lost T )
}

// Queued requests go out. They are copied into the driver's buffer
// under the send side's lock and written outside it: a request is tens of
// bytes, so the copy costs less than the fresh buffer the send side was
// given before, and neither buffer is ever moved. A buffer a very large
// batch grew is let go, so its size is not kept for the connection's
// life. F when the write failed.
@ _pg_send_queued PgConn h inout PgConnImpl c → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ( bytes_extend_bytes . c txbuf . t buf )
    ( vec_clear [u] . t buf )
    = . t sent_id . t next_id
    ( __pg_turn c t )
    ? > ( vec_cap [u] . t buf ) PG_BUF_KEEP { = . t buf ( vec_with_cap [u] 1024 ) } {}
    ( locked_restore [PgTx] . h tx t )
    : ~ b ok T
    ? > ( vec_len [u] . c txbuf ) 0 {
        // However little it is: what went before can have filled the way there,
        // and the server reads on only when its answers are read.
        : ( Vec u ) out . c txbuf
        = . c txbuf ( vec_new [u] )
        = ok ( _pg_push c out )
        = . c txbuf out
    } {}
    ( vec_clear [u] . c txbuf )
    ? > ( vec_cap [u] . c txbuf ) PG_BUF_KEEP { = . c txbuf ( vec_with_cap [u] 1024 ) } {}
    ^ ok
}

// The driver goes. The socket goes to the next waiting request, or nobody
// drives. A lost stream fails every request still on its way but `id`, whose
// caller knows. The answer: whether `id` had been sent.
@ _pg_leave PgConn h i id b lost → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? lost {
        = . t broken T
        = . t driving F
        ~ > ( vec_len [PgSlot] . t pending ) 0 {
            ?? ( vec_remove [PgSlot] . t pending 0 ) {
                T sl → {
                    ? != . sl id id {
                        : b _sent ( chan_send [PgReply] . sl ch @ PgReply { F ( __pg_lost < . sl id . t sent_id ) } )
                    } {}
                }
                F → {}
            }
        }
    } {
        ?? ( vec_get [PgSlot] . t pending 0 ) {
            T sl → { : b _sent ( chan_send [PgReply] . sl ch @ PgReply { T ( pgw_collect_for ( pgw_result_with . t nocols ) ) } ) }
            F → { = . t driving F }
        }
    }
    : b sent < id . t sent_id
    ( locked_restore [PgTx] . h tx t )
    ^ sent
}

// Drive the socket until the answer to request `id` is in: write what is
// queued — everything queued while the driver waited leaves in one write
// — read, and hand each answer to the request at the head of `pending`.
// Then the socket goes to the next waiting request (or nobody drives). A
// lost stream fails every request on its way.
//
// Every complete answer already read is handed over before the driver
// leaves, not only those up to its own: one read brings the answers of a
// whole batch, and stopping at its own made each of the others wait for
// the socket to change hands — a wake-up and a write per request rather
// than per batch. An answer is folded in a collector made when its first
// message is in (__pg_next_answer); one a read cut short waits in
// `partial` for whoever drives next.
@ __pg_drive PgConn h i id → PgCollect {
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    // A connection a fiber used has a non-blocking socket (std/net.nu's
    // fiber paths set it), and a thread's blocking calls on it would see
    // "no data yet" as a timeout: a pooled connection passes between
    // fibers and threads, so a thread driving it puts it back first
    // (memoised in the runtime: no syscall when it already is).
    ? == ( nurl_fiber_current ) 0 { ( tcp_set_nonblock_conn . c conn 0 ) } {}
    : ~ ? PgCollect mine @ ?PgCollect { F # PgCollect 0 }
    : ~ b have F
    : ~ b lost . c broken
    : ~ b out F
    ~ & ! have ! lost {
        // Every answer already read, to its request.
        : ~ b more T
        ~ & more ! lost {
            ?? ( __pg_next_answer h c ) {
                T got → {
                    // The head's answer is complete: it leaves `pending`
                    // and goes to its request.
                    : ~ PgTx t ( locked_take [PgTx] . h tx )
                    = . t txn . got txn
                    ? ( _pgw_made_table got ) { = . t dirty T } {}
                    : ?PgSlot head ( vec_remove [PgSlot] . t pending 0 )
                    ( locked_restore [PgTx] . h tx t )
                    ?? head {
                        T sl → {
                            ? == . sl id id { = mine @ ?PgCollect { T got } = have T } {
                                : b _sent ( chan_send [PgReply] . sl ch @ PgReply { F got } )
                            }
                        }
                        F → { = lost T }
                    }
                }
                F st → { ? < st 0 { = lost T } { = more F } }
            }
        }
        ? & ! have ! lost {
            // What was queued goes out, then the next answer is read. Behind
            // a request that may be cut short nothing goes out: a cancel
            // could hit it.
            ? ! & out ( __pg_limited c ) {
                ? ! ( _pg_send_queued h c ) { = . c broken T = lost T } {}
                = out T
            } {
                // What ends a script's COPY is a part of the request that is on.
                ? > ( vec_len [u] . c txbuf ) 0 {
                    : ( Vec u ) own . c txbuf
                    = . c txbuf ( vec_with_cap [u] 1024 )
                    ? ! ( _pg_push c own ) { = . c broken T = lost T } {}
                } {}
            }
            ? ! lost { ? ! ( _pg_fill c ) { = lost T } {} } {}
        } {}
    }
    // Leaving with its own answer: what was queued meanwhile goes out
    // first, so the next requests are on the wire while the socket
    // changes hands rather than after.
    ? . c doubt { = lost T } {}
    ? & have ! lost {
        ? ! ( _pg_send_queued h c ) { = . c broken T = lost T } {}
    } {}
    ? lost { = . c broken T } {}
    : i cut . c cut
    ( locked_restore [PgConnImpl] . h io c )
    : b sent ( _pg_leave h id lost )
    // Its own answer — or, when the stream was lost before it came, the
    // lost stream's.
    ?? mine { T x → { ^ x } F → {} }
    : ~ PgCollect gone ( __pg_lost sent )
    = . gone cut cut
    ^ gone
}

// The collector for request `sl`'s answer: in its statement's columns when
// it was a cached one's Execute (one share more of them), else in what
// its own RowDescription will say.
@ __pg_collect_for PgSlot sl → PgCollect {
    ^ ( pgw_collect_for ( pgw_result_with . sl cols ) )
}

// The collector for the answer of the head of `pending` — F when nobody is
// waiting for one, and an answer then means the stream is not what this
// side thinks it is.
@ __pg_head_collect inout PgTx t → ?PgCollect {
    ?? ( vec_get [PgSlot] . t pending 0 ) {
        T sl → { ^ @ ?PgCollect { T ( __pg_collect_for sl ) } }
        F → { ^ @ ?PgCollect { F # PgCollect 0 } }
    }
}

// The next answer, folded from the messages already read: the one begun
// before (held in `partial`), or a new one when a message of it is in. T
// with it when it is complete; F 0 when more must be read (what was
// folded so far waits in `partial`); F -1 when the stream is lost.
@ __pg_next_answer PgConn h inout PgConnImpl c → !PgCollect i {
    : i n0 ( pgw_frame . c rxbuf . c rpos )
    ? < n0 0 { ^ @ !PgCollect i { F -1 } } {}
    ? == n0 0 { ^ @ !PgCollect i { F 0 } } {}
    : ~ PgCollect col ?? ( vec_pop [PgCollect] . c partial ) {
        T x → x
        F → {
            : ~ PgTx t ( locked_take [PgTx] . h tx )
            : ?PgCollect fresh ( __pg_head_collect t )
            ( locked_restore [PgTx] . h tx t )
            ?? fresh { T x → x F → { ^ @ !PgCollect i { F -1 } } }
        }
    }
    ~ T {
        : i n ( pgw_frame . c rxbuf . c rpos )
        ? < n 0 { ^ @ !PgCollect i { F -1 } } {}
        ? == n 0 {
            ( vec_push [PgCollect] . c partial col )
            ^ @ !PgCollect i { F 0 }
        } {}
        : i at . c rpos
        : i mtype ( __bget . c rxbuf at )
        ( pgw_collect_feed col mtype . c rxbuf + at 5 + at n )
        = . c rpos + at n
        // A row that does not fit its description: what follows cannot be
        // trusted to be anybody's answer.
        ? == . col rc 1 { ^ @ !PgCollect i { F -1 } } {}
        // A COPY in a script: the server waits for data that nobody brings.
        ? == mtype 71 { ( pgw_copy_fail . c txbuf `a script has no data for COPY FROM STDIN: use pg_copy_in` ) } {}
        ? . col done { = . col cut . c cut ^ @ !PgCollect i { T col } } {}
    }
    ^ @ !PgCollect i { F -1 }
}

// A failed answer as its error: the server's (rc 3), or the lost stream.
// `kept`: what of the request may have been committed when it failed: 0
// nothing, 1 not known of this kind of statement, 2 a part of it.
// The answer is lent: a caller whose answer succeeded moves its rows out
// itself (`. col res`), so a result is never copied on its way to the
// caller.
@ _pg_fail PgCollect col i kept → PgError {
    ? == . col rc 3 {
        ?? . col err {
            T n → {
                // 57014: query_canceled, and this side had asked for it.
                : PgError e ? & != . col cut 0 != 0 ( nurl_str_eq ( string_data . n code ) `57014` )
                @ PgError { ( _pg_cut_kind . col cut ) ( arc_new [PgNotice] ( pgw_notice_clone n ) ) # PgRetry PgRetrySafe }
                ( pg_error_server n )
                ^ ? == kept 0 e ? == kept 1 ( pg_error_unsure e ) ( pg_error_partial e )
            }
            F → {}
        }
    } {}
    // Given up: the server was asked to end it, and did not say that it has.
    ? & != . col cut 0 != . col rc 4 { ^ ( pg_error_partial ( pg_error ( _pg_cut_kind . col cut ) ) ) } {}
    ^ ( pg_error ? == . col rc 4 # PgErrKind PgConnFail # PgErrKind PgConnLost )
}

// A failed statement leaves nothing behind when it ran in a transaction block
// (which has failed with it), and when it is of a kind that cannot commit on
// its way; a COMMIT that fails has rolled back. CALL and DO can commit a part.
@ __pg_kept PgCollect col s sql → i {
    ? == . col txn 69 { ^ 0 } {}
    : String word ( _pg_word sql )
    : s v ( string_data word )
    ? | | | | ( _pg_same v `select` ) ( _pg_same v `insert` ) ( _pg_same v `update` ) ( _pg_same v `delete` ) ( _pg_same v `with` ) { ^ 0 } {}
    ? | | | ( _pg_same v `merge` ) ( _pg_same v `values` ) ( _pg_same v `commit` ) ( _pg_same v `end` ) { ^ 0 } {}
    ^ ? | ( _pg_same v `call` ) ( _pg_same v `do` ) 2 1
}

// The same of a script. Its statements run in one transaction, where none can
// commit on its way, unless it is a single one; or until it says COMMIT.
@ __pg_script_kept PgCollect col s sql → i {
    ^ ? == . col ended 2 2 ? == . col ended 1 0 ( __pg_kept col sql )
}

// The next whole message during startup, its payload copied out.
: PgMsg {
    i mtype
    ( Vec u ) payload
}

@ __pg_next inout PgConnImpl c → !PgMsg PgError {
    ~ T {
        : i n ( pgw_frame . c rxbuf . c rpos )
        ? < n 0 { = . c broken T ^ @ !PgMsg PgError { F ( pg_error # PgErrKind PgProtocol ) } } {}
        ? > n 0 {
            : i at . c rpos
            : i mtype ( __bget . c rxbuf at )
            : ( Vec u ) payload ( bytes_slice . c rxbuf + at 5 + at n )
            = . c rpos + at n
            ^ @ !PgMsg PgError { T @ PgMsg { mtype payload } }
        } {}
        ? ! ( _pg_fill c ) { ^ @ !PgMsg PgError { F ( pg_error_text # PgErrKind PgConnFail `the server hung up during the login` ) } } {}
    }
}

// Frame and send a typed frontend message (authentication).
@ __pg_send_typed inout PgConnImpl c i mtype ( Vec u ) payload → i {
    : i at ( pgw_begin . c txbuf mtype )
    ( bytes_extend_bytes . c txbuf payload )
    ( pgw_end . c txbuf at )
    ^ ? ( __pg_flush c ) 1 0
}

// ── authentication ────────────────────────────────────────────────
// MD5: "md5" + md5_hex( md5_hex(password ++ user) ++ salt )
@ __pg_md5_auth inout PgConnImpl c s user s password ( Vec u ) salt → i {
    : ( Vec u ) inner ( vec_new [u] )
    ( __push_raw inner password )
    ( __push_raw inner user )
    : ( Vec u ) inner_d ( md5_pure inner )
    : String inner_hex ( bytes_to_hex inner_d )

    : ( Vec u ) outer ( vec_new [u] )
    ( __push_strv outer inner_hex )
    ( bytes_extend_bytes outer salt )
    : ( Vec u ) outer_d ( md5_pure outer )
    : String outer_hex ( bytes_to_hex outer_d )

    : ( Vec u ) payload ( vec_new [u] )
    ( __push_raw payload `md5` )
    ( __push_strv payload outer_hex )
    ( vec_push [u] payload # u 0 )
    : i ok ( __pg_send_typed c 112 payload )

    ^ ok
}

// Run the whole startup→auth→ReadyForQuery sequence. `plain_fallback`:
// sslmode=prefer found no TLS — a password goes only through SCRAM. `bound` is
// what a login can be bound to (scram.nu); with `must` no other login will do.
@ __pg_authenticate inout PgConnImpl c s user s password b plain_fallback ( Vec u ) bound b must → !v PgError {
    : String nonce ( rand_hex_str 18 )
    : ~ ? PgScram scram @ ?PgScram { F }
    : ~ String expected ( string_new )

    // The steps come in order: SASL (1), Continue (2), Final (3), whose
    // signature is the server's proof that it knows the password, and only
    // then AuthenticationOk; ReadyForQuery only after that.
    : ~ i sasl 0
    : ~ b authed F
    : ~ i done 0
    : ~ i rc 0
    ~ == done 0 {
        : !PgMsg PgError mr ( __pg_next c )
        : PgMsg m ?? mr {
            T x → x
            F e → {
                ?? . e kind { PgConnFail → { ^ @ !v PgError { F e } } _ → {} }
                = done 1
                = rc 1
                @ PgMsg { 0 ( vec_new [u] ) }
            }
        }
        ? == done 1 {} {
            : i t . m mtype
            : ( Vec u ) pl . m payload
            ? == t 82 {
                // AuthenticationRequest
                // (One without its code asks for nothing known: it is no Ok.)
                : i sub ? < ( vec_len [u] pl ) 4 -1 ( __rd32 pl 0 )
                // Nothing is asked after AuthenticationOk, and no other method
                // once SCRAM has begun: what the login proved would not be
                // what it ended with.
                ? | authed & != sasl 0 | == sub 3 == sub 5 { = done 1 = rc 2 = authed F } {
                    ? == sub 0 {
                        // AuthenticationOk: keep reading until Z.
                        ? | & == sasl 0 ! must == sasl 3 { = authed T } { = done 1 = rc 2 }
                    } {}
                    ? | == sub 3 == sub 5 {
                        // Cleartext (3) and MD5 (5) hand whoever asks the
                        // password, or a hash of it to crack offline: never
                        // to a server reached by falling back from TLS.
                        ? plain_fallback { = done 1 = rc 5 } {}
                        ? & must == done 0 { = done 1 = rc 6 } {}
                    } {}
                    ? & == sub 3 == done 0 {
                        ? == ( nurl_str_len password ) 0 { = done 1 = rc 4 } {
                            : ( Vec u ) pw ( vec_new [u] )
                            ( __push_cstr pw password )
                            : i _o ( __pg_send_typed c 112 pw )
                        }
                    } {}
                    ? & == sub 5 == done 0 {
                        ? == ( nurl_str_len password ) 0 { = done 1 = rc 4 } {
                            : ( Vec u ) salt ( bytes_slice pl 4 ( vec_len [u] pl ) )
                            : i _o ( __pg_md5_auth c user password salt )
                        }
                    } {}
                    ? == sub 10 {
                        ? == ( nurl_str_len password ) 0 { = done 1 = rc 4 } {
                            ? != sasl 0 { = done 1 = rc 2 } {
                                = sasl 1
                                : ( Slice u ) list ( slice_from_vec [u] pl )
                                : i n ( slice_len [u] list )
                                = scram ( pg_scram_choose ? > n 4 ( slice_window [u] list 4 - n 4 ) list bound must )
                                ?? scram {
                                    T x → {
                                        : String first ( pg_scram_first x ( string_data nonce ) )
                                        : ( Vec u ) payload ( vec_new [u] )
                                        ( __push_cstr payload . x mechanism )
                                        ( pgw_put32 payload ( string_len first ) )
                                        ( __push_strv payload first )
                                        : i _o ( __pg_send_typed c 112 payload )
                                    }
                                    F → { = done 1 = rc ? must 6 2 }
                                }
                            }
                        }
                    } {}
                    ? & == sub 11 != sasl 1 { = done 1 = rc 2 } {}
                    ? & == sub 11 == sasl 1 {
                        = sasl 2
                        // SASLContinue: payload is the server-first message
                        : String sf ( __slice_str pl 4 ( vec_len [u] pl ) )
                        : ?PgProof answer ?? scram {
                            T x → ( pg_scram_final x ( _pg_saslprep password ) ( string_data nonce ) sf )
                            F → @ ?PgProof { F }
                        }
                        ?? answer {
                            T p → {
                                : ( Vec u ) cf ( vec_new [u] )
                                ( __push_strv cf . p message )
                                : i _o ( __pg_send_typed c 112 cf )
                                = expected ( string_clone . p expected )
                            }
                            F → { = done 1 = rc 2 }
                        }
                    } {}
                    ? == sub 12 {
                        // SASLFinal: the server's own proof.
                        : String got ( __slice_str pl 4 ( vec_len [u] pl ) )
                        ? & == sasl 2 ( string_eq got expected ) { = sasl 3 } { = done 1 = rc 2 }
                    } {}
                    ? & & & & != sub 0 != sub 3 != sub 5 != sub 10 & != sub 11 != sub 12 {
                        = done 1 = rc ? > sub 0 7 2
                    } {}
                }
            } {
                ? == t 69 {
                    = . c err ( pgw_notice pl 0 ( vec_len [u] pl ) )
                    = done 1 = rc 3
                } {
                    ? == t 83 {
                        // ParameterStatus: key\0 value\0 — keep server_version.
                        : i pn ( vec_len [u] pl )
                        : ~ i e 0
                        ~ & < e pn != ( __bget pl e ) 0 { = e + e 1 }
                        : String key ( __slice_str pl 0 e )
                        ? ( nurl_str_eq ( string_data key ) `server_version` ) {
                            : i vs + e 1
                            : ~ i ve vs
                            ~ & < ve pn != ( __bget pl ve ) 0 { = ve + ve 1 }
                            = . c srv_ver ( __slice_str pl vs ve )
                        } {}
                    } {}
                    ? == t 75 {
                        = . c key ( vec_clone [u] pl )
                    } {}
                    ? == t 78 {} {}  // NoticeResponse
                    ? == t 90 { = . c txn ( __bget pl 0 ) = done 1 = rc ? authed 0 1 } {}  // ReadyForQuery
                }
            }
        }
    }
    ? == rc 0 { ^ @ !v PgError { T 0 } } {}
    ? == rc 4 { ^ @ !v PgError { F ( pg_error # PgErrKind PgNeedPassword ) } } {}
    ? == rc 5 { ^ @ !v PgError { F ( pg_error # PgErrKind PgInsecureAuth ) } } {}
    ? == rc 6 { ^ @ !v PgError { F ( pg_error_text # PgErrKind PgAuth `the login cannot be bound to the TLS connection, and channel_binding is require` ) } } {}
    ? == rc 7 { ^ @ !v PgError { F ( pg_error_text # PgErrKind PgAuth `the server asks for a login of a kind that this client does not have (GSSAPI, SSPI or another)` ) } } {}
    ? == rc 3 { ^ @ !v PgError { F ( pg_error_server . c err ) } } {}
    ? == rc 1 { ^ @ !v PgError { F ( pg_error # PgErrKind PgProtocol ) } } {}
    ^ @ !v PgError { F ( pg_error # PgErrKind PgAuth ) }
}

// `e`, or, when it is only the consequence of a time limit that has passed
// (at_ms, monotonic; 0 none), the limit.
@ __pg_late i at_ms PgError e → PgError {
    ? & > at_ms 0 >= ( monotonic_ms ) at_ms {
        ?? . e kind {
            PgConnFail → { ^ ( pg_error_text # PgErrKind PgConnFail `not connected within connect_ms` ) }
            PgTls → { ^ ( pg_error_text # PgErrKind PgConnFail `not connected within connect_ms` ) }
            _ → {}
        }
    } {}
    ^ e
}

// …for whoever wants the bare connection, which any number of fibers may use
// at a time. A limit is for one that has it alone.
@ pg_connect PgConfig cfg → !PgConn PgError {
    ? > . cfg query_ms 0 { ^ @ !PgConn PgError { F ( pg_error_text # PgErrKind PgBadConfig `query_ms is for a pool or a session: use pg_pool or pg_session` ) } } {}
    ^ ( _pg_connect cfg )
}

@ _pg_connect PgConfig cfg → !PgConn PgError {
    : s wrong ( pgc_wrong cfg )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !PgConn PgError { F ( pg_error_text # PgErrKind PgBadConfig wrong ) } } {}
    : i at_ms ? > . cfg connect_ms 0 + ( monotonic_ms ) . cfg connect_ms 0
    : ~ i got_tls 0
    : TcpConn conn ?? ( _pg_dial cfg ( string_data . cfg host ) at_ms got_tls ) {
        T x → x
        F e → { ^ @ !PgConn PgError { F ( __pg_late at_ms e ) } }
    }
    : b tls == got_tls 1
    : b plain_fallback == got_tls 2
    : b must ?? . cfg binding { PgBindRequire → T _ → F }
    : b bind & tls ?? . cfg binding { PgBindDisable → F _ → T }
    : ( Vec u ) bound ? bind ( pg_scram_bound ( tcp_tls_peer_cert conn ) ) ( vec_new [u] )
    : ~ PgConfig way ( pg_config_clone cfg )
    = . way password ( string_new )
    : String peer ( _pg_peer cfg conn )
    // The server names the database after the user when none is given; the
    // connection says which one it is, so the choice is made here.
    : String database ? > ( string_len . cfg database ) 0 ( string_clone . cfg database ) ( string_clone . cfg user )
    // The state now: every early return below lets go of it, and its drop
    // closes the connection.
    : ~ PgConnImpl c @ PgConnImpl {
        conn
        tls
        ( vec_with_cap [u] 65536 )
        0
        ( vec_with_cap [u] 1024 )
        ( pgw_notice_empty )
        ( vec_new [u] )
        ( arc_new [PgReach] @ PgReach { way peer } )
        0
        0
        F
        ( pg_stop_new )
        0
        0
        0
        0
        F
        ( string_new )
        0
        F
        0
        ( vec_with_cap [PgCollect] 1 )
    }

    // ── StartupMessage ──
    : ( Vec u ) startup ( _pg_startup cfg ( string_data database ) )

    ( pgw_put32 . c txbuf + 4 ( vec_len [u] startup ) )
    ( bytes_extend_bytes . c txbuf startup )
    = . c started 1
    ? ! ( __pg_flush c ) { ^ @ !PgConn PgError { F ( __pg_late at_ms ( pg_error # PgErrKind PgConnFail ) ) } } {}

    // Authentication failed: the connection is let go with the error (the
    // caller only inspects the PgError).
    ?? ( __pg_authenticate c ( string_data . cfg user ) ( string_data . cfg password ) plain_fallback bound must ) {
        T _ → {}
        F e → { ^ @ !PgConn PgError { F ( __pg_late at_ms e ) } }
    }
    ? > at_ms 0 {
        ( tcp_set_read_deadline . c conn 0 )
        ( tcp_set_write_deadline . c conn 0 )
    } {}
    // Ready: the send side starts empty, with what startup learned.
    : PgTx t @ PgTx {
        ( vec_with_cap [u] 1024 )
        ( vec_new [PgSlot] )
        0
        0
        F
        F
        F  // copying
        F
        F
        . c txn
        ( vec_new [PgStmt] )
        . cfg stmt_cache
        0
        0
        tls
        ( string_clone . c srv_ver )
        database
        ( string_clone . cfg user )
        ( string_clone . cfg host )
        ( arc_new [PgLimits] ( _pg_limits . cfg query_ms ) )
        0
        0
        2
        ( arc_new [( Vec PgCol )] ( vec_new [PgCol] ) )
    }
    ^ @ !PgConn PgError { T @ PgConn { ( locked_new [PgTx] t ) ( locked_new [PgConnImpl] c ) } }
}

// ── simple query ──────────────────────────────────────────────────
// Any number of statements, without parameters; text cells. The result is
// the last statement's. Never put a value into the text: pg_query takes it
// beside the SQL.
@ _pg_script PgConn h s sql → !PgResult PgError { ^ ( _pg_script_way h sql 0 ) }

// `way` as _pg_begin has it.
@ _pg_script_way PgConn h s sql i way → !PgResult PgError {
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? | . t broken . t copying {
        : PgError why ( _pg_shut t )
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F why }
    } {}
    ? ! ( __pg_begin_in t way ) {
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F ( _pg_not_begun ) }
    } {}
    ( pgw_query . t buf sql )
    : i id ( __pg_slot_plain t ch )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect col ( __pg_wait h ch id drive )
    ? & == . col rc 0 == . col copy 2 {
        ^ @ !PgResult PgError { F ( pg_error_text # PgErrKind PgMisuse `the script ran, but the data of its COPY TO STDOUT went nowhere: use pg_copy_out` ) }
    } {}
    ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
    ^ @ !PgResult PgError { F ( _pg_fail col ( __pg_script_kept col sql ) ) }
}

// ── extended query: parameters, binary cells, the statement cache ──
// `sql` with `$1 … $n` placeholders, `params` their values in order. The
// statement is prepared once per connection — Parse + Describe, the
// server inferring every parameter's type — and kept under its SQL text
// (the least recently used closed past the cache's bound); each run is one
// round trip: Bind (each value in the format its type takes best,
// pgw_param_fmt), Execute, Sync. Cells of the fixed-width types come
// binary, the rest as text.
% PgRun PgConn {
    @ pg_run PgConn self s sql PgArgs args → !PgResult PgError {
        : i effect ( _pg_effect sql )
        ? > effect 0 { ^ @ !PgResult PgError { F ( _pg_not_here effect ) } } {}
        ^ ( _pg_extended self sql args )
    }

    @ pg_query_many PgConn self s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
        : i effect ( _pg_effect sql )
        ? > effect 0 { ^ @ !( Vec PgResult ) PgError { F ( _pg_not_here effect ) } } {}
        ^ ( _pg_many self sql sets )
    }
}

// A cheap hash of the SQL text (FNV-1a), compared before the text.
@ __pg_hash s sql → i {
    : ( Slice u ) b ( slice_of_str sql )
    : i n ( slice_len [u] b )
    : ~ i hsh -3750763034362895579
    : ~ i k 0
    ~ < k n { = hsh * ^^ hsh ( slice_byte b k ) 1099511628211 = k + k 1 }
    ^ hsh
}

@ __pg_stmt_find inout PgTx t s sql i hsh → i {
    : i n ( vec_len [PgStmt] . t stmts )
    : ~ i k 0
    ~ < k n {
        : PgStmt st ( vec_at [PgStmt] . t stmts k )
        ? & == . st hash hsh != 0 ( nurl_str_eq ( string_data . st sql ) sql ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Drop cache entries until fewer than `keep` remain, least recently used
// first, a Close for each appended to the request being queued. A request
// queued earlier that runs one of them is ahead of its Close on the wire.
@ __pg_stmt_trim inout PgTx t i keep → v {
    ~ & > ( vec_len [PgStmt] . t stmts ) 0 >= ( vec_len [PgStmt] . t stmts ) keep {
        : i n ( vec_len [PgStmt] . t stmts )
        : ~ i old 0
        : ~ i k 1
        ~ < k n {
            ? < . ( vec_at [PgStmt] . t stmts k ) used . ( vec_at [PgStmt] . t stmts old ) used { = old k } {}
            = k + k 1
        }
        ?? ( vec_remove [PgStmt] . t stmts old ) {
            T gone → { ( pgw_close . t buf 83 ( string_data . gone name ) ) }
            F → {}
        }
    }
}

// Parse `sql` under that name; the answer has its parameters and columns.
@ _pg_describe PgConn h s name s sql → !PgCollect PgError {
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? | . t broken . t copying {
        : PgError why ( _pg_shut t )
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgCollect PgError { F why }
    } {}
    ( pgw_parse . t buf name sql )
    ( pgw_describe . t buf 83 name )
    ( pgw_sync . t buf )
    : i id ( __pg_slot_plain t ch )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect col ( __pg_wait h ch id drive )
    ? != . col rc 0 { ^ @ !PgCollect PgError { F ( _pg_fail col 0 ) } } {}
    ^ @ !PgCollect PgError { T col }
}

@ __pg_clock PgConn h → i {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : i now . t clock
    ( locked_restore [PgTx] . h tx t )
    ^ now
}

// Parse + Describe + Sync under `name`: the statement as the server sees
// it, the formats its results will be asked in decided from the columns.
@ __pg_prepare PgConn h s sql i seq → !PgStmt PgError {
    : String name ( __pg_stmt_name seq )
    : PgCollect col \ ( _pg_describe h ( string_data name ) sql )
    : i clock ( __pg_clock h )
    // The columns, each in the format it will be asked in.
    : ( Vec PgCol ) desc ( _pg_cols . col res )
    : i nc ( vec_len [PgCol] desc )
    : ( Vec PgCol ) cols ( vec_with_cap [PgCol] nc )
    : ( Vec i ) fmts ( vec_with_cap [i] nc )
    : ~ i nbin 0
    : ~ i k 0
    ~ < k nc {
        : PgCol d ( vec_at [PgCol] desc k )
        : i f ( pgw_result_fmt . d oid )
        = nbin + nbin f
        ( vec_push [PgCol] cols @ PgCol { ( string_clone . d name ) . d oid f } )
        ( vec_push [i] fmts f )
        = k + k 1
    }
    // Bind's codes: none when all are text, one when all are binary.
    : ( Vec i ) rfmts ( vec_new [i] )
    ? & > nbin 0 == nbin nc { ( vec_push [i] rfmts 1 ) } {
        ? > nbin 0 { ( vec_extend [i] rfmts fmts ) } {}
    }
    : ( Vec i ) poids ?? . col param_oids { T v → ( vec_clone [i] v ) F → ( vec_new [i] ) }
    ^ @ !PgStmt PgError { T @ PgStmt {
            ( string_from sql )
            ( __pg_hash sql )
            seq
            name
            poids
            ( arc_new [( Vec PgCol )] cols )
            rfmts
            clock
        } }
}

// Without a cache a run is one request that stands alone: the statement parsed
// again, without a name, with the types that were found out before, run in
// portal `portal` and its rows described anew. So it does not matter which server
// connection a pooler such as PgBouncer hands it to, nor what other requests
// did with the unnamed statement in between. The caller has put `args` between
// the two halves.
@ __pg_once_parse inout PgTx t s sql PgStmt st → v {
    // No cache any more: what it still holds goes too.
    ( __pg_stmt_trim t 1 )
    ( pgw_parse_typed . t buf sql . st param_oids )
}

@ __pg_once_run inout PgTx t s portal i max → v {
    ( pgw_describe . t buf 80 portal )
    ( pgw_execute . t buf portal max )
}

// Take statement `name` out of the cache, its Close queued: the request
// queued next — the same caller's fresh prepare — carries it.
@ __pg_forget PgConn h String name → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : i n ( vec_len [PgStmt] . t stmts )
    : ~ i at -1
    : ~ i k 0
    ~ < k n {
        ? ( string_eq . ( vec_at [PgStmt] . t stmts k ) name name ) { = at k } {}
        = k + k 1
    }
    ? >= at 0 { : ?PgStmt _gone ( vec_remove [PgStmt] . t stmts at ) } {}
    ( pgw_close . t buf 83 ( string_data name ) )
    ( locked_restore [PgTx] . h tx t )
}

// The protocol counts a statement's parameters in 16 bits.
: i PG_MAX_PARAMS 65535

@ __pg_too_many → PgError { ^ ( pg_error_text # PgErrKind PgMisuse `more than 65535 parameters in one statement; send an array, or fewer rows at a time` ) }

@ _pg_extended PgConn h s sql PgArgs args → !PgResult PgError { ^ ( _pg_open h `` 0 sql args ) }

// The same through the portal of that name, at most `max` rows of it (0: all).
// A result without a command tag has more to come: _pg_fetch.
@ _pg_open PgConn h s portal i max s sql PgArgs args → !PgResult PgError {
    ? > ( pgw_args_count args ) PG_MAX_PARAMS { ^ @ !PgResult PgError { F ( __pg_too_many ) } } {}
    : i hsh ( __pg_hash sql )
    : ~ i tries 0
    ~ T {
        : ( Channel PgReply ) ch ( chan_new [PgReply] )
        : ~ PgTx t ( locked_take [PgTx] . h tx )
        ? | . t broken . t copying {
            : PgError why ( _pg_shut t )
            ( locked_restore [PgTx] . h tx t )
            ^ @ !PgResult PgError { F why }
        } {}
        ? & == tries 0 ! ( __pg_begin_in t 0 ) {
            ( locked_restore [PgTx] . h tx t )
            ^ @ !PgResult PgError { F ( _pg_not_begun ) }
        } {}
        = . t clock + . t clock 1
        : i at ? > . t stmt_cap 0 ( __pg_stmt_find t sql hsh ) -1
        ? >= at 0 {
            // Cached: its run is queued under the same hold that found it,
            // so no Close a later request queues can overtake its Bind.
            : ~ PgStmt st ?? ( vec_remove [PgStmt] . t stmts at ) {
                T x → x
                F → {
                    ( locked_restore [PgTx] . h tx t )
                    ^ @ !PgResult PgError { F ( pg_error # PgErrKind PgProtocol ) }
                }
            }
            = . st used . t clock
            ( pgw_bind . t buf portal ( string_data . st name ) args . st param_oids . st rfmts )
            ( pgw_execute . t buf portal max )
            ( pgw_sync . t buf )
            : i id ( __pg_slot t ch . st cols )
            : i sseq . st seq
            ( vec_push [PgStmt] . t stmts st )
            : b drive ( _pg_claim t )
            ( locked_restore [PgTx] . h tx t )
            : PgCollect col ( __pg_wait h ch id drive )
            // A stale statement outside a transaction failed before it did
            // anything: close it, prepare it afresh and run it once more.
            ? & & == tries 0 == . col rc 3 & == . col txn 73 . col stale {
                = tries 1
                ( __pg_forget h ( __pg_stmt_name sseq ) )
            } {
                ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
                ^ @ !PgResult PgError { F ( _pg_fail col ( __pg_kept col sql ) ) }
            }
        } {
            // Not cached: prepare under a name of its own (an unnamed
            // statement could be replaced by another request's Parse between
            // the two round trips), then run. No cache: __pg_once_parse.
            : b once <= . t stmt_cap 0
            : i seq ? once PG_ONCE . t stmt_seq
            ? once {} { = . t stmt_seq + seq 1 }
            ( locked_restore [PgTx] . h tx t )
            : PgStmt st \ ( __pg_prepare h sql seq )
            : ~ PgTx t2 ( locked_take [PgTx] . h tx )
            ? | . t2 broken . t2 copying {
                : PgError why ( _pg_shut t2 )
                // The server has the statement: kept, it is closed like any other.
                ( vec_push [PgStmt] . t2 stmts st )
                ( locked_restore [PgTx] . h tx t2 )
                ^ @ !PgResult PgError { F why }
            } {}
            ? once { ( __pg_once_parse t2 sql st ) } {}
            ( pgw_bind . t2 buf portal ( string_data . st name ) args . st param_oids . st rfmts )
            ? once { ( __pg_once_run t2 portal max ) } { ( pgw_execute . t2 buf portal max ) }
            : i id ? once ( __pg_slot_plain t2 ch ) ( __pg_slot t2 ch . st cols )
            // Into the cache — unless it has no room for any, or another
            // request prepared the same SQL meanwhile: then this one is
            // closed after its run, in the same request.
            ? once {} {
                ? & > . t2 stmt_cap 0 < ( __pg_stmt_find t2 sql hsh ) 0 {
                    ( __pg_stmt_trim t2 . t2 stmt_cap )
                    ( vec_push [PgStmt] . t2 stmts st )
                } {
                    ( pgw_close . t2 buf 83 ( string_data . st name ) )
                    ? <= . t2 stmt_cap 0 { ( __pg_stmt_trim t2 1 ) } {}
                }
            }
            ( pgw_sync . t2 buf )
            : b drive ( _pg_claim t2 )
            ( locked_restore [PgTx] . h tx t2 )
            : PgCollect col ( __pg_wait h ch id drive )
            ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
            ^ @ !PgResult PgError { F ( _pg_fail col ( __pg_kept col sql ) ) }
        }
    }
    ^ @ !PgResult PgError { F ( pg_error # PgErrKind PgProtocol ) }
}

// The next `max` rows of an open portal, in the columns its first ones came in.
@ _pg_fetch PgConn h s portal i max ( Arc ( Vec PgCol ) ) cols → !PgResult PgError {
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? | . t broken . t copying {
        : PgError why ( _pg_shut t )
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F why }
    } {}
    ? ! ( __pg_begin_in t 0 ) {
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F ( _pg_not_begun ) }
    } {}
    ( pgw_execute . t buf portal max )
    ( pgw_sync . t buf )
    : i id ( __pg_slot t ch cols )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect col ( __pg_wait h ch id drive )
    ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
    ^ @ !PgResult PgError { F ( _pg_fail col 0 ) }
}

// Close a portal. An error is a lost connection, and the portal is gone with it.
@ _pg_close_portal PgConn h s portal → v {
    : b _always ( _pg_begin h 2 )
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    // (A COPY has the connection to itself: the portal ends with the transaction.)
    ? | . t broken . t copying { ( locked_restore [PgTx] . h tx t ) ^ } {}
    ( pgw_close . t buf 80 portal )
    ( pgw_sync . t buf )
    : i id ( __pg_slot_plain t ch )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect _col ( __pg_wait h ch id drive )
}

// ── many runs of one statement, pipelined ─────────────────────────
// `sql` once for each parameter set in `sets`, every run queued in one hold
// and so in one write: N runs cost one round trip for the lot, not N —
// what a request that needs N rows by key wants (TechEmpower's /queries).
// The statement cache is the same. Each run is its own request
// with its own Sync, so a failed run ends only itself: the results come
// back in the order of `sets`, and the call fails with the first run that
// did (the runs after it ran all the same). No sets, no results.
@ _pg_many PgConn h s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
    : i n ( vec_len [( Vec PgVal )] sets )
    : ( Vec PgResult ) out ( vec_with_cap [PgResult] n )
    ? == n 0 { ^ @ !( Vec PgResult ) PgError { T out } } {}
    ~ set sets {
        ? > ( vec_len [PgVal] set ) PG_MAX_PARAMS { ^ @ !( Vec PgResult ) PgError { F ( __pg_too_many ) } } {}
    }
    : i hsh ( __pg_hash sql )
    : ~ i tries 0
    ~ T {
        // One channel for the lot: the answers come back in order.
        : ( Channel PgReply ) ch ( chan_new [PgReply] )
        : ~ PgTx t ( locked_take [PgTx] . h tx )
        ? | . t broken . t copying {
            : PgError why ( _pg_shut t )
            ( locked_restore [PgTx] . h tx t )
            ^ @ !( Vec PgResult ) PgError { F why }
        } {}
        ? & == tries 0 ! ( __pg_begin_in t 0 ) {
            ( locked_restore [PgTx] . h tx t )
            ^ @ !( Vec PgResult ) PgError { F ( _pg_not_begun ) }
        } {}
        = . t clock + . t clock 1
        : i at ? > . t stmt_cap 0 ( __pg_stmt_find t sql hsh ) -1
        ? >= at 0 {
            : ~ PgStmt st ?? ( vec_remove [PgStmt] . t stmts at ) {
                T x → x
                F → {
                    ( locked_restore [PgTx] . h tx t )
                    ^ @ !( Vec PgResult ) PgError { F ( pg_error # PgErrKind PgProtocol ) }
                }
            }
            = . st used . t clock
            : i first . t next_id
            : ~ i k 0
            ~ < k n {
                ( pgw_bind_vec . t buf `` ( string_data . st name ) ( vec_at [( Vec PgVal )] sets k ) . st param_oids . st rfmts )
                ( pgw_execute . t buf `` 0 )
                ( pgw_sync . t buf )
                : i _id ( __pg_slot t ch . st cols )
                = k + k 1
            }
            : i sseq . st seq
            ( vec_push [PgStmt] . t stmts st )
            : b drive ( _pg_claim t )
            ( locked_restore [PgTx] . h tx t )
            ?? ( __pg_wait_all h sql ch first n drive == tries 0 out ) {
                T retry → {
                    ? ! retry { ^ @ !( Vec PgResult ) PgError { T out } } {}
                    // A stale statement failed every run before any did
                    // anything: close it, prepare afresh, run them again.
                    = tries 1
                    ( __pg_forget h ( __pg_stmt_name sseq ) )
                }
                F e → { ^ @ !( Vec PgResult ) PgError { F e } }
            }
        } {
            : b once <= . t stmt_cap 0
            : i seq ? once PG_ONCE . t stmt_seq
            ? once {} { = . t stmt_seq + seq 1 }
            ( locked_restore [PgTx] . h tx t )
            : PgStmt st ?? ( __pg_prepare h sql seq ) {
                T x → x
                F e → { ^ @ !( Vec PgResult ) PgError { F e } }
            }
            : ~ PgTx t2 ( locked_take [PgTx] . h tx )
            ? | . t2 broken . t2 copying {
                : PgError why ( _pg_shut t2 )
                // The server has the statement: kept, it is closed like any other.
                ( vec_push [PgStmt] . t2 stmts st )
                ( locked_restore [PgTx] . h tx t2 )
                ^ @ !( Vec PgResult ) PgError { F why }
            } {}
            // Into the cache, as _pg_extended does — or, with no room or
            // a twin prepared meanwhile, closed by the last run, before its
            // Sync.
            : b keep & & ! once > . t2 stmt_cap 0 < ( __pg_stmt_find t2 sql hsh ) 0
            : i first . t2 next_id
            : ~ i k 0
            ~ < k n {
                ? once { ( __pg_once_parse t2 sql st ) } {}
                ( pgw_bind_vec . t2 buf `` ( string_data . st name ) ( vec_at [( Vec PgVal )] sets k ) . st param_oids . st rfmts )
                ? once { ( __pg_once_run t2 `` 0 ) } { ( pgw_execute . t2 buf `` 0 ) }
                ? & & ! once ! keep == k - n 1 {
                    ( pgw_close . t2 buf 83 ( string_data . st name ) )
                    ? <= . t2 stmt_cap 0 { ( __pg_stmt_trim t2 1 ) } {}
                } {}
                ( pgw_sync . t2 buf )
                : i _id ? once ( __pg_slot_plain t2 ch ) ( __pg_slot t2 ch . st cols )
                = k + k 1
            }
            ? keep {
                ( __pg_stmt_trim t2 . t2 stmt_cap )
                ( vec_push [PgStmt] . t2 stmts st )
            } {}
            : b drive ( _pg_claim t2 )
            ( locked_restore [PgTx] . h tx t2 )
            ?? ( __pg_wait_all h sql ch first n drive F out ) {
                T _ → { ^ @ !( Vec PgResult ) PgError { T out } }
                F e → { ^ @ !( Vec PgResult ) PgError { F e } }
            }
        }
    }
    ^ @ !( Vec PgResult ) PgError { F ( pg_error # PgErrKind PgProtocol ) }
}

// The answers to requests first … first + n - 1, queued on `ch` (`drive` T
// when the caller took the socket), every one waited for — a request
// nobody waits for could be handed the socket and strand it. Successes go
// into `out` in order until a run fails; then the first failure is the
// answer (F, its error kept as the connection's last). T T when the first
// run failed on a stale statement outside a transaction and `may_retry`:
// every run then failed the same way, before doing anything. The error speaks
// for the lot: outside a transaction a run that did not fail has committed,
// so one more go at all of them is not safe.
@ __pg_wait_all PgConn h s sql ( Channel PgReply ) ch i first i n b drive b may_retry ( Vec PgResult ) out → !b PgError {
    : ~ b failed F
    : ~ b partial F
    : ~ b in_txn F
    : ~ ? PgError ferr @ ?PgError { F }
    : ~ b stale F
    : ~ i k 0
    ~ < k n {
        : PgCollect col ( __pg_wait h ch + first k & drive == k 0 )
        ? == . col rc 0 {
            = partial T
            ? ! failed { ( vec_push [PgResult] out . col res ) } {}
        } {
            ? & & & may_retry == k 0 == . col rc 3 & == . col txn 73 . col stale { = stale T } {}
            : PgError e ( _pg_fail col ( __pg_kept col sql ) )
            ?? ( pg_err_retry e ) { PgRetryUnknown → { = partial T } _ → {} }
            ? ! failed {
                = failed T
                = in_txn == . col txn 69
                = ferr @ ?PgError { T e }
            } {}
        }
        = k + k 1
    }
    ? & stale ! partial { ^ @ !b PgError { T T } } {}
    ?? ferr { T e → { ^ @ !b PgError { F ? & partial ! in_txn ( pg_error_partial e ) e } } F → {} }
    ^ @ !b PgError { T F }
}

// ── a transaction's closure ───────────────────────────────────────
// While it runs, nothing but its own end ends the transaction (session.nu).
@ _pg_set_scoped PgConn h b on → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    = . t scoped on
    ( locked_restore [PgTx] . h tx t )
}

@ _pg_scoped PgConn h → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : b r . t scoped
    ( locked_restore [PgTx] . h tx t )
    ^ r
}

// ── back to a pool ────────────────────────────────────────────────
// Something other than a query may have run here: what it leaves behind is
// cleared before the next borrower.
@ _pg_mark PgConn h → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    = . t dirty T
    ( locked_restore [PgTx] . h tx t )
}

// Ready the connection for its next user: T when it is usable, idle and
// carries nothing of the last one. It is rolled back when it was left inside
// a transaction, and settings, channels, cursors, temporary tables and locks
// are dropped when a statement that makes them ran.
@ _pg_conn_reset PgConn h → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : b ok ! . t broken
    : b dirty . t dirty
    : i txn . t txn
    = . t limits ( arc_new [PgLimits] ( _pg_limits . ( arc_get [PgLimits] . t limits ) own_ms ) )
    ( locked_restore [PgTx] . h tx t )
    ? ! ok { ^ F } {}
    ? != txn 73 {
        ?? ( _pg_script h `ROLLBACK` ) { T _ → {} F _ → { ^ F } }
    } {}
    ? dirty {
        ?? ( _pg_script h `DISCARD ALL` ) { T _ → {} F _ → { ^ F } }
        : ~ PgTx t2 ( locked_take [PgTx] . h tx )
        = . t2 dirty F
        // The server has dropped them all.
        ( vec_clear [PgStmt] . t2 stmts )
        ( locked_restore [PgTx] . h tx t2 )
    } {}
    ^ == ( pg_conn_txn_status h ) 73
}

// The server is still there: it answers a request that asks for nothing, in
// five seconds.
@ _pg_alive PgConn h → b {
    : PgLimits was ( _pg_limits_of h )
    ( _pg_limits_set h ( _pg_limits 5000 ) )
    : b up ?? ( _pg_script h `` ) { T _ → T F _ → F }
    ( _pg_limits_set h was )
    ^ & up ( pg_conn_ok h )
}

// What the requests from now on are held to.
@ _pg_limits_of PgConn h → PgLimits {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : PgLimits l ( _pg_limits_clone ( arc_get [PgLimits] . t limits ) )
    ( locked_restore [PgTx] . h tx t )
    ^ l
}

@ _pg_limits_set PgConn h sink PgLimits l → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    = . t limits ( arc_new [PgLimits] l )
    ( locked_restore [PgTx] . h tx t )
}
