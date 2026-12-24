// packages/psql/src/query.nu — asking the server something. The names are
// the same whatever runs the query:
//
//   ( pg_query x sql [ PgVal | ( pg_i 42 ) ( pg_s `new` ) ] )   → !PgResult PgError
//   ( pg_exec  x sql [ PgVal | … ] )                            → !i PgError, the rows it changed
//   ( pg_query_vec x sql values )      the values in a Vec, for a number known only at run time
//   ( pg_query_many x sql sets )       one run for each set of values, all in one round trip
//
// A value never becomes part of the SQL: it goes to the server beside it, as
// `$1`, `$2`, … in the order given.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `err.nu`
$ `pgwire.nu`

// What can run a query. pg_run and pg_query_many are what it brings; the
// rest follows from them.
% PgRun [C] {
    @ pg_run C self s sql PgArgs args → !PgResult PgError

    @ pg_query_many C self s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError

    @ pg_query C self s sql sink [PgVal values → !PgResult PgError { ^ ( pg_run self sql @ PgArgs { PgArgList values } ) }

    @ pg_query_vec C self s sql sink ( Vec PgVal ) values → !PgResult PgError { ^ ( pg_run self sql @ PgArgs { PgArgVec values } ) }

    @ pg_exec C self s sql sink [PgVal values → !i PgError {
        ?? ( pg_run self sql @ PgArgs { PgArgList values } ) {
            T r → { ^ @ !i PgError { T ( pg_result_affected r ) } }
            F e → { ^ @ !i PgError { F e } }
        }
    }
}

// ── values ────────────────────────────────────────────────────────
@ pg_null → PgVal { ^ @ PgVal { PgNull } }

@ pg_i i x → PgVal { ^ @ PgVal { PgInt x } }

@ pg_f f x → PgVal { ^ @ PgVal { PgFloat x } }

@ pg_b b x → PgVal { ^ @ PgVal { PgBool x } }

// Text, for a parameter of any type: the server reads it as that type.
@ pg_s s x → PgVal { ^ @ PgVal { PgText ( string_from x ) } }

@ pg_str String x → PgVal { ^ @ PgVal { PgText ( string_clone x ) } }

// A bytea, or the 16 bytes of a uuid.
@ pg_bytes ( Vec u ) x → PgVal { ^ @ PgVal { PgBytes ( vec_clone [u] x ) } }

// Microseconds since 1970-01-01 00:00 UTC.
@ pg_ts i us → PgVal { ^ @ PgVal { PgTimestamp us } }

// Days since 1970-01-01.
@ pg_date i days → PgVal { ^ @ PgVal { PgDate days } }
