// packages/psql/tests/refused_spawn.nu — this program must not compile: a
// transaction belongs to the fiber that has it. tests/run.sh sees to it.

$ `stdlib/std/async.nu`
$ `src/pg.nu`

@ main → i {
    ?? ( pg_session ( pg_config_new ) ) {
        T s → {
            ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
                ( spawn \ → v { ?? ( pg_exec t `SELECT 1` [PgVal |] ) { T _ → {} F _ → {} } } )
                ^ @ !i PgError { T 0 }
            } ) { T _ → {} F _ → {} }
        }
        F _ → {}
    }
    ^ 0
}
