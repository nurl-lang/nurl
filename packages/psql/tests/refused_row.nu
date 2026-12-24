// packages/psql/tests/refused_row.nu — this program must not compile: a row
// of a stream is gone once pg_next has moved on. tests/run.sh sees to it.

$ `src/pg.nu`

@ main → i {
    ?? ( pg_session ( pg_config_new ) ) {
        T s → {
            ?? ( pg_transaction [i] s \ PgTxn t → !i PgError {
                : ~ PgRows rs \ ( pg_stream t `SELECT 1` [PgVal |] )
                : b _first \ ( pg_next rs )
                : PgRow row ( pg_current rs )
                : b _second \ ( pg_next rs )
                ^ @ !i PgError { T ?? \ ( pg_get_i row 0 ) { T x → x F → 0 } }
            } ) { T _ → {} F _ → {} }
        }
        F _ → {}
    }
    ^ 0
}
