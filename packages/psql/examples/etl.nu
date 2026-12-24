// etl.nu — a table of one database, worked on and copied into another.
//
//   FROM_URL=postgres://… TO_URL=postgres://… ./etl
//
// It reads `orders` and writes `orders_eur`. The rows go through one by one, so
// the table can be of any size. The old rows make way for the new ones in the one
// transaction: whoever reads the copy sees all of the old or all of the new, and
// it can be run again after any error, a commit whose answer was lost included.

$ `stdlib/core/string.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/decimal.nu`
$ `src/pg.nu`

@ session_of s name → !PgSession PgError {
    : String url ?? ( env_get name ) { T v → v F → ( string_new ) }
    : PgConfig cfg \ ( pg_config ( string_data url ) )
    ^ ( pg_session cfg )
}

@ copy_all PgTxn from PgTxn to → !i PgError {
    : i _old \ ( pg_exec to `DELETE FROM orders_eur` [PgVal |] )
    : ~ PgRows rows \ ( pg_stream from `SELECT id, customer, total, rate, placed FROM orders` [PgVal |] )
    : ~ PgCopyIn out \ ( pg_copy_rows to `orders_eur` `id, customer, eur, placed` )
    ~ \ ( pg_next rows ) {
        : PgRow row ( pg_current rows )
        : ?i id \ ( pg_get_i row 0 )
        : ?( Slice u ) customer \ ( pg_get_view row 1 )
        : ?Decimal total \ ( pg_get_dec row 2 )
        : ?Decimal rate \ ( pg_get_dec row 3 )
        : ?i placed \ ( pg_get_ts row 4 )
        ?? id { T x → ( pg_put_i out x ) F → ( pg_put_null out ) }
        ?? customer { T x → ( pg_put_view out x ) F → ( pg_put_null out ) }
        ?? total {
            T sum → ?? rate { T x → ( pg_put out ( pg_dec ( dec_mul sum x ) ) ) F → ( pg_put_null out ) }
            F → ( pg_put_null out )
        }
        ?? placed { T x → ( pg_put_ts out x ) F → ( pg_put_null out ) }
        \ ( pg_row_end out )
    }
    ^ ( pg_copy_end out )
}

@ run → !i PgError {
    : PgSession from \ ( session_of `FROM_URL` )
    : PgSession to \ ( session_of `TO_URL` )
    ^ ( pg_transaction_with [i] from @ PgTxnOpts { # PgIsolation PgRepeatableRead T F } \ PgTxn a → !i PgError {
        ^ ( pg_transaction [i] to \ PgTxn b2 → !i PgError { ^ ( copy_all a b2 ) } )
    } )
}

@ main → i {
    ?? ( run ) {
        T n → {
            ( nurl_print ( nurl_str_int n ) )
            ( nurl_print ` rows\n` )
            ^ 0
        }
        F e → {
            ( nurl_eprint ( string_data ( pg_err_text e ) ) )
            ( nurl_eprint `\n` )
            ^ 1
        }
    }
}
