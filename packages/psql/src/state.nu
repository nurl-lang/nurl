// packages/psql/src/state.nu — what a connection is: the halves of its state, the
// statements it keeps, and what can be asked of it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/net.nu`
$ `err.nu`
$ `config.nu`
$ `cancel.nu`
$ `pgwire.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/arc.nu`

// A statement the connection prepared: what Describe said of it, and the
// formats its results are asked in.
: PgStmt {
    String sql
    i hash  // of sql, compared before the text
    i seq  // its name is _pg_stmt_name seq
    String name
    ( Vec i ) param_oids
    ( Arc ( Vec PgCol ) ) cols  // fmt = the format asked for (pgw_result_fmt); every result shares them
    ( Vec i ) rfmts  // Bind's result-format codes for cols
    i used  // the connection's clock when last executed (LRU)
}

// The name a statement the connection prepares is given. One that is not to be
// kept (PG_ONCE) has none.
: i PG_ONCE -1

@ _pg_stmt_name i seq → String {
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
