// packages/psql/src/session.nu — a connection of one's own, and transactions.
//
//   : PgSession s \ ( pg_session db )          from a pool: lent until `s` goes
//   : PgSession s \ ( pg_session cfg )         or a new one, closed when `s` goes
//
//   : !i PgError moved ( pg_transaction [i] s \ PgTxn t → !i PgError {
//       : i a \ ( pg_exec t `UPDATE account SET sum = sum - 10 WHERE id = $1` [ PgVal | ( pg_i 1 ) ] )
//       : i b \ ( pg_exec t `UPDATE account SET sum = sum + 10 WHERE id = $1` [ PgVal | ( pg_i 2 ) ] )
//       ^ @ !i PgError { T + a b }
//   } )
//
// The transaction is committed when the closure answers T. An error it
// answers with, or a panic in it, rolls it back.
//
// A session and a transaction belong to the fiber or thread that has them:
// the compiler refuses to send one to another.

$ `stdlib/std/atomic.nu`
$ `stdlib/std/pool.nu`
$ `cancel.nu`
$ `conn.nu`
$ `copyio.nu`
$ `pool.nu`

: PgSession {
    PgConn conn
    ? ( Pooled PgConn PgError ) lent  // F for a connection of its own
}

% NotSend PgSession {}

// Where a session comes from.
% PgSource [C] { @ pg_session C self → !PgSession PgError }

% PgSource PgConfig {
    @ pg_session PgConfig self → !PgSession PgError {
        : PgConn c \ ( _pg_connect self )
        ^ @ !PgSession PgError { T @ PgSession { c @ ?( Pooled PgConn PgError ) { F } } }
    }
}

% PgSource PgPool {
    @ pg_session PgPool self → !PgSession PgError {
        : ( Pooled PgConn PgError ) g \ ( pool_get [PgConn PgError] . self lent )
        : PgConn c ( PgConn_share ( pooled_get [PgConn PgError] g ) )
        ^ @ !PgSession PgError { T @ PgSession { c @ ?( Pooled PgConn PgError ) { T g } } }
    }
}

@ __pg_in_closure → PgError {
    ^ ( pg_error_text # PgErrKind PgMisuse `a transaction is open on this session, and ends with its closure: use the PgTxn that the closure was given` )
}

% PgRun PgSession {
    @ pg_run PgSession self s sql PgArgs args → !PgResult PgError {
        : i effect ( _pg_effect sql )
        ? >= effect 3 { ^ @ !PgResult PgError { F ( _pg_not_as_query effect ) } } {}
        ? & == effect 1 ( _pg_scoped . self conn ) { ^ @ !PgResult PgError { F ( __pg_in_closure ) } } {}
        ? != effect 0 { ( _pg_mark . self conn ) } {}
        ^ ( _pg_extended . self conn sql args )
    }

    @ pg_query_many PgSession self s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
        : i effect ( _pg_effect sql )
        ? >= effect 3 { ^ @ !( Vec PgResult ) PgError { F ( _pg_not_as_query effect ) } } {}
        ? & == effect 1 ( _pg_scoped . self conn ) { ^ @ !( Vec PgResult ) PgError { F ( __pg_in_closure ) } } {}
        ? != effect 0 { ( _pg_mark . self conn ) } {}
        ^ ( _pg_many . self conn sql sets )
    }
}

// ── limits ────────────────────────────────────────────────────────
// What a session or a transaction runs can be ended early. The server is
// asked to stop it, and its error is PgTimeout or PgCancelled; the connection
// is as good as after any other error, unless the server did not answer. A
// request that finished all the same has its answer, and no error.
//
// The limits are the session's until they are changed, for each call anew: a
// query, a batch of them, some rows of a stream, a piece of a COPY. The ones
// set in a transaction's or a savepoint's closure end with it.
% PgLimited [C] {
    // At most `ms` milliseconds for each call, 0 for no limit.
    @ pg_set_timeout C self i ms → v

    // End what is running, and refuse what comes after, once `stop` is used.
    @ pg_set_stop C self PgStop stop → v

    @ pg_unset_stop C self → v
}

@ __pg_set_ms PgConn h i ms → v {
    : PgLimits l ( _pg_limits_of h )
    ( _pg_limits_set h @ PgLimits { ? < ms 0 0 ms . l watched ( PgStop_share . l stop ) . l own_ms } )
}

@ __pg_set_stop PgConn h b watched PgStop stop → v {
    : PgLimits l ( _pg_limits_of h )
    ( _pg_limits_set h @ PgLimits { . l ms watched ( PgStop_share stop ) . l own_ms } )
}

% PgLimited PgSession {
    @ pg_set_timeout PgSession self i ms → v { ( __pg_set_ms . self conn ms ) }

    @ pg_set_stop PgSession self PgStop stop → v { ( __pg_set_stop . self conn T stop ) }

    @ pg_unset_stop PgSession self → v { ( __pg_set_stop . self conn F ( pg_stop_new ) ) }
}

// Several statements in one text, without values, as one round trip. The
// answer is the last one's, its cells as text. Not inside pg_transaction: a
// COMMIT in the text would end it.
@ pg_script PgSession s s sql → !PgResult PgError {
    ? ( _pg_scoped . s conn ) { ^ @ !PgResult PgError { F ( __pg_in_closure ) } } {}
    ( _pg_mark . s conn )
    ^ ( _pg_script . s conn sql )
}

// ── transactions ──────────────────────────────────────────────────

: | PgIsolation {
    PgServerDefault  // what the server is set to: read committed, unless told otherwise
    PgReadCommitted
    PgRepeatableRead
    PgSerializable
}

: PgTxnOpts {
    PgIsolation isolation
    b read_only
    b deferrable  // of use to a serializable read-only one: it waits, and then cannot fail
}

// A transaction or a savepoint in it. `id` is its scope's own; `now` is the
// scope that is open, so one kept after its end, or used while a savepoint in
// it is open, is told apart. While a COPY is open in the scope, `now` is the
// scope's id negated: the connection carries nothing else until it ends.
: PgTxn {
    PgConn conn
    i id
    Atomic now
    Atomic last  // the last id given
    Atomic failed  // 1: a call on this scope failed, which the server need not know of
}

% NotSend PgTxn {}

// Ends the scope on every way out but its commit.
: PgTxnGuard {
    PgConn conn
    i id
    i outer  // the scope around it, 0 none
    Atomic now
    PgLimits limits  // the ones before it: what the closure set goes with it
}

% Drop PgTxnGuard {
    @ drop PgTxnGuard g → v {
        ? == . g outer 0 { ( _pg_set_scoped . g conn F ) } {}
        ( _pg_copy_settle . g conn . g now . g id )
        ? == ( atomic_load . g now ) . g id {
            ( atomic_store . g now . g outer )
            : String undo ( string_from `ROLLBACK` )
            ? != . g outer 0 { ( __pg_mark_sql undo ` TO SAVEPOINT ` . g id ) ( __pg_mark_sql undo `; RELEASE SAVEPOINT ` . g id ) } {}
            // An error here is a lost connection, which rolls back by itself.
            ?? ( _pg_script_way . g conn ( string_data undo ) 2 ) { T _ → {} F _ → {} }
        } {}
        ( _pg_limits_set . g conn ( _pg_limits_clone . g limits ) )
    }
}

// A number no other savepoint or stream of the transaction has.
@ _pg_txn_id PgTxn t → i {
    : i id + ( atomic_load . t last ) 1
    ( atomic_store . t last id )
    ^ id
}

@ __pg_mark_sql String out s verb i id → v {
    ( string_push_str out verb )
    ( string_push_str out `nurl_` )
    ( string_push_int out id )
}

// Why this PgTxn may not be used now, or an empty text.
@ _pg_txn_wrong PgTxn t i effect → s {
    : i now ( atomic_load . t now )
    ? == now - 0 . t id { ^ `a COPY is open in this transaction: end it before anything else` } {}
    ? != now . t id { ^ ? > ? < now 0 - 0 now now . t id `a savepoint is open in this transaction: use the one its closure was given` `this transaction has ended` } {}
    ? == effect 1 { ^ `the transaction ends with its closure: answer T to commit, an error to roll back, and use pg_savepoint for a part of it` } {}
    ? >= effect 3 { ^ ( _pg_as_query effect ) } {}
    ^ ``
}

// A failed call on `t`: its closure cannot commit, whatever it makes of it.
@ _pg_txn_error PgTxn t sink PgError e → PgError {
    ( atomic_store . t failed 1 )
    ^ e
}

@ _pg_txn_misuse PgTxn t s wrong → PgError { ^ ( _pg_txn_error t ( pg_error_text # PgErrKind PgMisuse wrong ) ) }

// Nothing on a transaction that has ended: its connection may be another's.
% PgLimited PgTxn {
    @ pg_set_timeout PgTxn self i ms → v { ? ( __pg_live self ) { ( __pg_set_ms . self conn ms ) } {} }

    @ pg_set_stop PgTxn self PgStop stop → v { ? ( __pg_live self ) { ( __pg_set_stop . self conn T stop ) } {} }

    @ pg_unset_stop PgTxn self → v { ? ( __pg_live self ) { ( __pg_set_stop . self conn F ( pg_stop_new ) ) } {} }
}

@ __pg_live PgTxn t → b {
    : i now ( atomic_load . t now )
    ^ == ? < now 0 - 0 now now . t id
}

% PgRun PgTxn {
    @ pg_run PgTxn self s sql PgArgs args → !PgResult PgError {
        : i effect ( _pg_effect sql )
        : s wrong ( _pg_txn_wrong self effect )
        ? > ( nurl_str_len wrong ) 0 { ^ @ !PgResult PgError { F ( _pg_txn_misuse self wrong ) } } {}
        ? != effect 0 { ( _pg_mark . self conn ) } {}
        ?? ( _pg_extended . self conn sql args ) {
            T r → { ^ @ !PgResult PgError { T r } }
            F e → { ^ @ !PgResult PgError { F ( _pg_txn_error self ( pg_error_undone e ) ) } }
        }
    }

    @ pg_query_many PgTxn self s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
        : i effect ( _pg_effect sql )
        : s wrong ( _pg_txn_wrong self effect )
        ? > ( nurl_str_len wrong ) 0 { ^ @ !( Vec PgResult ) PgError { F ( _pg_txn_misuse self wrong ) } } {}
        ? != effect 0 { ( _pg_mark . self conn ) } {}
        ?? ( _pg_many . self conn sql sets ) {
            T r → { ^ @ !( Vec PgResult ) PgError { T r } }
            F e → { ^ @ !( Vec PgResult ) PgError { F ( _pg_txn_error self ( pg_error_undone e ) ) } }
        }
    }
}

// Run `body` in the scope `begin` opens and `commit` ends.
@ __pg_scope [R] PgTxn t i outer s begin s commit ( @ !R PgError PgTxn ) body → !R PgError {
    ?? ( _pg_script . t conn begin ) { T _ → {} F e → { ^ @ !R PgError { F ( pg_error_undone e ) } } }
    ( atomic_store . t now . t id )
    : PgTxnGuard g @ PgTxnGuard { ( PgConn_share . t conn ) . t id outer ( Atomic_share . t now ) ( _pg_limits_of . t conn ) }
    ( _pg_set_scoped . g conn T )
    // (Kept as it came: R may be v.)
    : !R PgError out ( body t )
    ?? out { T _ → {} F _ → { ^ out } }
    // A COPY the closure let out unfinished ends here: one that was writing
    // fails, and the transaction with it.
    ( _pg_copy_settle . g conn . g now . g id )
    // T: it is to be kept, unless a call in it failed, whatever the closure
    // made of the error. When it failed on the server that has undone it
    // already, and would answer COMMIT with a rollback and no error.
    : i state ( pg_conn_txn_status . g conn )
    ? | == state 69 & == state 84 != 0 ( atomic_load . t failed ) { ^ @ !R PgError { F ( pg_error # PgErrKind PgRolledBack ) } } {}
    ? & != state 84 ( pg_conn_ok . g conn ) {
        ( atomic_store . g now outer )
        ^ @ !R PgError { F ( pg_error_text # PgErrKind PgMisuse `the transaction was ended inside its closure` ) }
    } {}
    ? == outer 0 { ( atomic_store . g now 0 ) } {}
    ?? ( _pg_script_way . g conn commit 1 ) {
        T _ → { ( atomic_store . g now outer ) ^ out }
        F e → { ^ @ !R PgError { F ? == outer 0 ( pg_error_commit e ) ( pg_error_undone e ) } }
    }
}

// Run `body` in a transaction: T commits, F rolls back and is the answer.
@ pg_transaction [R] PgSession s ( @ !R PgError PgTxn ) body → !R PgError {
    ^ ( pg_transaction_with [R] s @ PgTxnOpts { # PgIsolation PgServerDefault F F } body )
}

@ pg_transaction_with [R] PgSession s PgTxnOpts opts ( @ !R PgError PgTxn ) body → !R PgError {
    ? & ( pg_conn_ok . s conn ) != ( pg_conn_txn_status . s conn ) 73 {
        ^ @ !R PgError { F ( pg_error_text # PgErrKind PgMisuse `the session is in a transaction already: use pg_savepoint` ) }
    } {}
    : String begin ( string_from `BEGIN` )
    ( string_push_str begin ?? . opts isolation {
        PgServerDefault → ``
        PgReadCommitted → ` ISOLATION LEVEL READ COMMITTED`
        PgRepeatableRead → ` ISOLATION LEVEL REPEATABLE READ`
        PgSerializable → ` ISOLATION LEVEL SERIALIZABLE`
    } )
    ? . opts read_only { ( string_push_str begin ` READ ONLY` ) } {}
    ? . opts deferrable { ( string_push_str begin ` DEFERRABLE` ) } {}
    : PgTxn t @ PgTxn { ( PgConn_share . s conn ) 1 ( atomic_new 0 ) ( atomic_new 1 ) ( atomic_new 0 ) }
    ^ ( __pg_scope [R] t 0 ( string_data begin ) `COMMIT` body )
}

// A part of a transaction that can fail alone: F undoes what `body` did, and
// the transaction goes on.
@ pg_savepoint [R] PgTxn t ( @ !R PgError PgTxn ) body → !R PgError {
    : s wrong ( _pg_txn_wrong t 0 )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !R PgError { F ( _pg_txn_misuse t wrong ) } } {}
    : i id ( _pg_txn_id t )
    : String begin ( string_new )
    ( __pg_mark_sql begin `SAVEPOINT ` id )
    : String commit ( string_new )
    ( __pg_mark_sql commit `RELEASE SAVEPOINT ` id )
    : PgTxn part @ PgTxn { ( PgConn_share . t conn ) id ( Atomic_share . t now ) ( Atomic_share . t last ) ( atomic_new 0 ) }
    ^ ( __pg_scope [R] part . t id ( string_data begin ) ( string_data commit ) body )
}
