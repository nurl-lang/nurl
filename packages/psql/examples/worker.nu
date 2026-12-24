// worker.nu — jobs from a table, taken as soon as they are there.
//
//   DATABASE_URL=postgres://… ./worker
//
// Whoever adds a job says so:
//
//   INSERT INTO jobs (what) VALUES ('…'); NOTIFY jobs;
//
// A job is done once: it is locked while it is worked on, by as many workers as
// there are, and marked in the same transaction. When a worker dies its job is
// free again. A job that fails is put off for a second, not lost.

$ `stdlib/core/string.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/pool.nu`
$ `src/pg.nu`

@ complain PgError e → v {
    ( nurl_eprint ( string_data ( pg_err_text e ) ) )
    ( nurl_eprint `\n` )
}

// The work itself. Here: `what` in capital letters into `done`; what is a
// number cannot be done.
@ work PgTxn t PgRow job → !v PgError {
    : ?String what \ ( pg_get_s job 1 )
    : i _n \ ( pg_exec t `INSERT INTO done (what) SELECT upper($1) WHERE 1 / (CASE WHEN $1 ~ '^[0-9]+$' THEN 0 ELSE 1 END) = 1` [PgVal | ?? what { T x → ( pg_str x ) F → ( pg_null ) }] )
    ^ @ !v PgError { T 0 }
}

// Take a job and do it: F when there is none.
@ one PgSession s → !b PgError {
    ^ ( pg_transaction [b] s \ PgTxn t → !b PgError {
        : PgResult r \ ( pg_query t `DELETE FROM jobs WHERE id = (SELECT id FROM jobs WHERE due <= now() ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id, what` [PgVal |] )
        : PgRow job ?? ( pg_first r ) { T x → x F → { ^ @ !b PgError { T F } } }
        : ?String what \ ( pg_get_s job 1 )
        // The work is a savepoint: what it did is undone when it fails, and the
        // job goes back.
        ?? ( pg_savepoint [v] t \ PgTxn u → !v PgError { ^ ( work u job ) } ) {
            T _ → {}
            F e → {
                ( complain e )
                : i _n \ ( pg_exec t `INSERT INTO jobs (what, due) VALUES ($1, now() + interval '1 second')` [PgVal | ?? what { T x → ( pg_str x ) F → ( pg_null ) }] )
            }
        }
        ^ @ !b PgError { T T }
    } )
}

@ all PgPool db → !v PgError {
    : PgSession s \ ( pg_session db )
    ~ \ ( one s ) {}
    ^ @ !v PgError { T 0 }
}

@ main → i {
    : String url ?? ( env_get `DATABASE_URL` ) { T v → v F → ( string_new ) }
    : PgConfig cfg ?? ( pg_config ( string_data url ) ) { T c → c F e → { ( complain e ) ^ 1 } }
    : PgPool db ( pg_pool cfg @ PoolCfg { 0 2 5000 60000 } )
    : ~ PgListener l ?? ( pg_listen cfg [s | `jobs`] ) { T x → x F e → { ( complain e ) ^ 1 } }
    ~ T {
        // Whatever happened, a notification, a lost connection or a quiet
        // second, the table says what there is to do.
        ?? ( pg_wait l 1000 ) { T _ → {} F e → { ( complain e ) } }
        ?? ( all db ) { T _ → {} F e → { ( complain e ) } }
    }
    ^ 0
}
