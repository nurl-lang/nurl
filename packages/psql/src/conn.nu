// packages/psql/src/conn.nu — scripts, and a connection's way back to its pool. It
// brings the parts of a connection: state.nu, line.nu, pipeline.nu, login.nu and
// statement.nu.

$ `state.nu`
$ `line.nu`
$ `pipeline.nu`
$ `login.nu`
$ `statement.nu`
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
    ? ! ( _pg_begin_in t way ) {
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F ( _pg_not_begun ) }
    } {}
    ( pgw_query . t buf sql )
    : i id ( _pg_slot_plain t ch )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect col ( _pg_wait h ch id drive )
    ? & == . col rc 0 == . col copy 2 {
        ^ @ !PgResult PgError { F ( pg_error_text # PgErrKind PgMisuse `the script ran, but the data of its COPY TO STDOUT went nowhere: use pg_copy_out` ) }
    } {}
    ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
    ^ @ !PgResult PgError { F ( _pg_fail col ( _pg_script_kept col sql ) ) }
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
