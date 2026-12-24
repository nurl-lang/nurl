// packages/psql/src/pool.nu — connections lent one at a time.
//
//   : PgPool db ( pg_pool cfg @ PoolCfg { 1 16 5000 60000 } )
//   ?? ( pg_query db `SELECT 1` [ PgVal | ] ) { … }
//
// A query on the pool borrows a connection for as long as it runs. What needs
// more than one statement on the same connection takes a session of its own
// (session.nu). The handle is shared by fibers and threads; stdlib/std/pool.nu
// has the limits.

$ `stdlib/std/pool.nu`
$ `conn.nu`

: PgPool { ( Pool PgConn PgError ) lent }

@ PgPool_share PgPool p → PgPool { ^ @ PgPool { ( Pool_share [PgConn PgError] . p lent ) } }

@ PgPool_drop sink PgPool p → v {}

// Connections are made as they are needed. One that lost its stream is
// dropped as it comes back; one left inside a transaction, or with settings
// changed, is cleared first (_pg_conn_reset). One that was idle for more than
// a second is asked for a sign of life before it is lent, and one that is an
// hour old is replaced.
@ pg_pool PgConfig cfg PoolCfg limits → PgPool { ^ ( pg_pool_tended cfg limits @ PoolCare { 1000 3600000 } ) }

// pg_pool with times of its own: probe_ms, how long a connection may be idle
// before it is asked (< 0: never), and age_ms, how old it may be (0: any age).
@ pg_pool_tended PgConfig cfg PoolCfg limits PoolCare care → PgPool {
    : PgConfig own ( pg_config_clone cfg )
    ^ @ PgPool { ( pool_new_tended [PgConn PgError]
        \ → !PgConn PgError { ^ ( _pg_connect own ) }
        \ PgConn c → b { ^ ( _pg_conn_reset c ) }
        \ PgConn c → b { ^ ( _pg_alive c ) }
        limits
        care
        ( pg_error # PgErrKind PgPoolTimeout )
        ( pg_error # PgErrKind PgPoolClosed ) ) }
}

// Connect until `min` connections are there: a wrong password shows at the
// start of the program rather than at its first query.
@ pg_pool_fill PgPool p → !v PgError { ^ ( pool_fill [PgConn PgError] . p lent ) }

// No more connections are lent: whoever waits gets PgPoolClosed. The ones
// lent are closed as they come back.
@ pg_pool_close PgPool p → v { ( pool_close [PgConn PgError] . p lent ) }

// Close the pool and wait, `ms` milliseconds at most (< 0: no limit), for the
// connections that are lent: T when every one has come back and is closed. For
// the end of a program, so that the work under way is finished.
@ pg_pool_drain PgPool p i ms → b { ^ ( pool_drain [PgConn PgError] . p lent ms ) }

// Close the ones idle too long, down to `min`, and those too old; how many went.
@ pg_pool_evict PgPool p → i { ^ ( pool_evict_idle [PgConn PgError] . p lent ) }

@ pg_pool_live PgPool p → i { ^ ( pool_live [PgConn PgError] . p lent ) }

@ pg_pool_idle PgPool p → i { ^ ( pool_idle [PgConn PgError] . p lent ) }

@ pg_pool_waiting PgPool p → i { ^ ( pool_waiting [PgConn PgError] . p lent ) }

% PgRun PgPool {
    @ pg_run PgPool self s sql PgArgs args → !PgResult PgError {
        : i effect ( _pg_effect sql )
        ? > effect 0 { ^ @ !PgResult PgError { F ( _pg_not_here effect ) } } {}
        : ( Pooled PgConn PgError ) g \ ( pool_get [PgConn PgError] . self lent )
        ? < effect 0 { ( _pg_mark ( pooled_get [PgConn PgError] g ) ) } {}
        ^ ( _pg_extended ( pooled_get [PgConn PgError] g ) sql args )
    }

    @ pg_query_many PgPool self s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
        : i effect ( _pg_effect sql )
        ? > effect 0 { ^ @ !( Vec PgResult ) PgError { F ( _pg_not_here effect ) } } {}
        : ( Pooled PgConn PgError ) g \ ( pool_get [PgConn PgError] . self lent )
        ? < effect 0 { ( _pg_mark ( pooled_get [PgConn PgError] g ) ) } {}
        ^ ( _pg_many ( pooled_get [PgConn PgError] g ) sql sets )
    }
}
