# psql — a pure-NURL PostgreSQL client

A PostgreSQL client written entirely in NURL: the **version-3 wire
protocol**, the **authentication** (trust / cleartext / MD5 /
SCRAM-SHA-256) and the **TLS transport** are all implemented from scratch,
with **no libpq and no OpenSSL**. A secure, authenticated connection works
on a machine that has nothing installed — the produced binary links
`libc` only, on Linux, macOS, the BSDs and Windows.

It uses the stdlib's pure-NURL TLS 1.3 / 1.2 client (`std/tls.nu`)
and the stdlib crypto, so the TLS handshake — X25519 **and** NIST P-256
key exchange, ChaCha20-Poly1305 / AES-GCM, the certificate verification —
needs nothing from the host either.

## What's implemented

* **Connection** — TCP, with PostgreSQL's `SSLRequest` negotiation to
  upgrade the same socket to TLS before the startup message.
* **TLS** — opt-in per `sslmode`, over the pure-NURL TLS client. The key
  exchange offers both X25519 and **secp256r1 (P-256)**, so it interoperates
  with the common PostgreSQL/OpenSSL default (`ssl_ecdh_curve = prime256v1`).
* **Authentication**
  * **SCRAM-SHA-256** (RFC 7677), bound to the TLS connection when the server
    offers it (SCRAM-SHA-256-PLUS);
  * **a client certificate**;
  * **MD5** (`md5(md5(password‖user)‖salt)`);
  * **cleartext** and **trust**.
* **Queries**, both protocols:
  * the **extended protocol** for parameterised queries — Parse /
    Describe / Bind / Execute / Sync, every `$n` bound to a typed `PgVal`
    (never interpolated into the SQL), the parameter types inferred by the
    server and each value sent the way its type takes it best: binary for
    integers, floats, bool, bytea, uuid, timestamps and dates, the text
    form otherwise (which the server parses as the inferred type);
  * **binary results** for the fixed-width types (int2/4/8, oid, float4/8,
    bool, uuid, date, time, timestamp/timestamptz, bytea), text for the
    rest, read through **typed accessors** (`pg_get_i`, `pg_get_f`, …)
    that tell a value, NULL and an error apart;
  * a per-connection **prepared-statement cache** keyed by SQL text:
    the first run of a statement prepares it (one extra round trip), every
    later run is one round trip; bounded (64 by default), the least
    recently used closed on the server when it is full; a statement the
    server no longer has as it was described (`DEALLOCATE ALL`, a table
    altered under it) is prepared again transparently, outside a
    transaction;
  * the **simple protocol** for scripts — any number of statements in one
    `pg_script`, text results, the last statement's rows kept.
  Backend `ErrorResponse`s are surfaced with their SQLSTATE, message,
  detail and hint; the transaction status is tracked.
* **Implicit pipelining** — the copies of one `PgConn` on any number of
  fibers or threads use it at the same time: every request is queued with
  its own Sync and each answer comes back to the request that asked, so N
  callers keep up to N queries in flight on one socket. Whoever drives the
  socket writes everything queued in one write and hands over every
  answer a read brought before it lets go (one connection, loopback, two
  runtime workers: 69k queries/s for 8 fibers, 118k for 128). An error
  ends only its own request; a lost stream fails every request on its
  way. The transaction status is the session's: BEGIN … COMMIT through
  copies used at the same time interleaves with their other requests —
  take a pooled connection (below) for a transaction.
* **A connection pool, sessions and transactions** — `pg_pool`,
    `pg_session` and `pg_transaction`, over the standard library's
    `std/pool.nu`; a checkout is a guard, and returns by itself.
* **A psql-style front end** — aligned result tables (numeric columns
  right-justified, NULLs blank, an `(N rows)` footer), backslash
  meta-commands, a multi-line REPL that accumulates a statement until its
  `;` terminator, TTY-only prompts and banner, and one-shot `-c`.

## sslmode

| mode          | `PgSslMode`       | behaviour                                            |
|---------------|-------------------|------------------------------------------------------|
| `disable`     | `PgSslDisable`    | plaintext only                                        |
| `prefer`      | `PgSslPrefer`     | TLS if the server offers it, no certificate check (the default, as libpq's) |
| `require`     | `PgSslRequire`    | TLS mandatory, no certificate check; with roots of its own, as `verify-ca` |
| `verify-ca`   | `PgSslVerifyCa`   | TLS mandatory, the chain checked against roots of its own, any name |
| `verify-full` | `PgSslVerifyFull` | TLS mandatory, the chain checked against roots of its own or the system's, and the name against the host |

**Use `verify-full` for any server reached over a network.** For a private CA,
or a server with a certificate it signed itself, say whom to trust:

```
postgres://me:pw@db.internal/app?sslmode=verify-full&sslrootcert=/etc/app/ca.pem
```

`prefer` is the default of the command (`$PGSSLMODE` overrides it) and of
`pg_config`, as it is libpq's, but it cannot stop a downgrade: anyone in the
path can answer the SSLRequest with "no". So under `prefer` a server that
declined TLS gets the password only through SCRAM-SHA-256, which never
reveals it; one that asks for it in the clear or as MD5 (a hash anyone in
the path could have asked for, and crack offline) is refused with
`PgInsecureAuth`; `disable` is the explicit way to send it anyway.

Over TLS a login is **bound to its connection** when the server offers it
(SCRAM-SHA-256-PLUS): somebody in between with a certificate of their own cannot
pass it on, even under `require`. They can leave the offer out, or ask for
another kind of login; `channel_binding=require` takes no login but a bound one.

A **client certificate** (`sslcert`, `sslkey`) is shown to a server that asks for
one, once the server has passed the check that the mode asks for.
`sslnegotiation=direct` starts TLS with the first byte, one round trip less; the
server is PostgreSQL 17 or newer.

libpq's own files (`~/.postgresql/root.crt` and the like) are not looked for.

## Examples

Three small programs, each run by the tests against every PostgreSQL version:

* [`examples/etl.nu`](examples/etl.nu) reads a table of one database as a stream, computes, and writes
  it to another with `COPY`, all or nothing.
* [`examples/web.nu`](examples/web.nu) is an HTTP service on a pool: errors as status codes, and an
  end that lets the requests under way finish.
* [`examples/worker.nu`](examples/worker.nu) takes jobs from a table as soon as `NOTIFY` tells of
  them, each done once however many workers there are.

## Use as a command

```
nurlpkg install psql

psql -h localhost -p 5432 -U me -d mydb -c "select 1"
psql --sslmode require -U me -d mydb -c "select * from t"
psql "postgres://me:secret@db.example.com:5432/mydb?sslmode=verify-full" -c "select now()"
```

Run `psql --help` for a usage summary (flags are parsed by the cli package). The password is taken from
`$PGPASSWORD` or the URL; if the server asks for one and neither is set, you
are prompted for it on the terminal (with echo off, like the real `psql`).
`-h/-p/-U/-d` fall back to `$PGHOST/$PGPORT/$PGUSER/$PGDATABASE`. With no
`-c`, it runs an interactive
REPL: SQL is read across lines until a `;`, prompts (`nurl=>` / `nurl->`)
and the banner appear only on a terminal, so piping a script through it
produces clean, prompt-free output.

Backslash meta-commands (when no statement is pending):

| command       | action                          |
|---------------|---------------------------------|
| `\dt`         | list tables                     |
| `\d TABLE`    | describe a table's columns      |
| `\dn`         | list schemas                    |
| `\l`          | list databases                  |
| `\du`         | list roles                      |
| `\conninfo`   | show the connection (and whether it is TLS-encrypted) |
| `\?`          | meta-command help               |
| `\q`          | quit                            |

## Use as a library

```
nurlpkg add psql
```

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/ext/env.nu`
$ `deps/psql/src/pg.nu`

@ main → i {
    // postgres://user:password@host:5432/database?sslmode=verify-full
    : String url ?? ( env_get `DATABASE_URL` ) {
        T u → u
        F → { ( nurl_eprint `set DATABASE_URL\n` ) ^ 1 }
    }
    : PgConfig cfg ?? ( pg_config ( string_data url ) ) {
        T x → x
        F e → { ( nurl_eprint ( string_data ( pg_err_text e ) ) ) ( nurl_eprint `\n` ) ^ 1 }
    }
    : PgConn c ?? ( pg_connect cfg ) {
        T x → x
        F e → { ( nurl_eprint ( string_data ( pg_err_text e ) ) ) ( nurl_eprint `\n` ) ^ 1 }
    }
    ?? ( pg_query c `SELECT id, $2::text AS name FROM generate_series(1, $1::int4) AS id` [ PgVal | ( pg_i 3 ) ( pg_s `O'Brien` ) ] ) {
        T r → {
            : ~ i k 0
            ~ < k . r nrows {
                : PgRow row ( pg_row r k )
                : i id ?? ( pg_get_i row 0 ) { T o → ?? o { T x → x F → 0 } F _ → 0 }  // the inner F: NULL
                : String name ?? ( pg_get_s row 1 ) { T o → ?? o { T s → s F → ( string_new ) } F _ → ( string_new ) }
                ( nurl_print ( nurl_str_int id ) )
                ( nurl_print ` ` )
                ( nurl_print ( string_data name ) )
                ( nurl_print `\n` )
                = k + k 1
            }
        }
        F e → {
            ( nurl_eprint ( string_data ( pg_err_text e ) ) )  // [SQLSTATE] message
            ( nurl_eprint `\n` )
            ^ 1
        }
    }
    ^ 0  // the connection closes with its last owner
}
```

### Settings

A `PgConfig` says where a connection goes, and how. It is read from a URL, put
together from its parts, or both:

```
: ~ PgConfig cfg ( pg_config_new )          // the defaults below
= . cfg host ( string_from `db.example.com` )
= . cfg sslmode # PgSslMode PgSslVerifyFull

( pg_config url )           → !PgConfig PgError   postgres://user:pw@host:port/db?sslmode=…
( pg_config_over cfg url )  → !PgConfig PgError   what the URL says, and cfg for the rest
( pg_config_clone cfg )     → PgConfig
( pg_sslmode `require` )    → ?PgSslMode
( pg_roots_file `ca.pem` )  → !TlsRoots PgError            = . cfg roots @ ?TlsRoots { T \ ( … ) }
( pg_ident_file `me.pem` `me.key` ) → !( Arc TlsIdent ) PgError
```

| field              | default     | in a URL                     |
|--------------------|-------------|------------------------------|
| `host`, `port`     | `localhost`, 5432 | `host:port`; IPv6 in `[ ]` |
| `user`, `password` | `postgres`, none  | `user:password@`       |
| `database`         | the one named as the user | `/database`    |
| `sslmode`          | `PgSslPrefer` | `sslmode=`                 |
| `roots`            | the system's store | `sslrootcert=`, a PEM file or `system` |
| `ident`            | none        | `sslcert=` and `sslkey=`, PEM files, the key not encrypted |
| `binding`          | `PgBindPrefer` | `channel_binding=` disable, prefer, require |
| `direct_tls`       | `F`         | `sslnegotiation=` postgres, direct |
| `options`          | none        | `options=`, settings the session starts with: `-c statement_timeout=5000`, percent-encoded |
| `application_name` | none        | `application_name=`          |
| `connect_ms`       | 10000       | `connect_timeout=`, in whole seconds |
| `query_ms`         | 0: no limit | |
| `stmt_cache`       | 64          |                              |
| `dialer`           | the kernel's sockets |                     |

`connect_ms` bounds name lookup, TLS and login together; 0 is no limit.
The parts of a URL are percent-encoded: `@` in a password is `%40`. A setting
the client does not take is an error (`PgBadConfig`), and no error repeats the
URL. `dialer` takes a `std/net` `NetDialer`, so the client runs over a
simulated network too.

Four things run a query, and the query is written the same way on each:

| type        | what it is                                               | for |
|-------------|----------------------------------------------------------|-----|
| `PgConn`    | one connection shared by any number of fibers and threads, pipelined | queries |
| `PgPool`    | connections lent one query at a time                     | queries |
| `PgSession` | a connection of your own, from a pool or a config        | queries, transactions, scripts, `SET` |
| `PgTxn`     | a transaction, inside its closure                        | queries, streams, `COPY`, savepoints |

A `PgConn` and a `PgPool` refuse, before it is sent, a statement that would
change the connection for the next request: `BEGIN`, `SET`, `LISTEN`,
`CREATE TEMP TABLE` and the like (`PgMisuse`). It is told by its first words, so
a `SELECT … INTO TEMP` or a table made in the schema `pg_temp` is sent; a pool
clears the connection after it, and on a `PgConn` the table stays. What a
function in a query does cannot be told: one that leaves something on the
connection, as `pg_advisory_lock` and `set_config` do, belongs in a `pg_script`
on a session. After any script the session is cleared before its connection
goes back to the pool.

A pool:

```
: PgPool db ( pg_pool cfg @ PoolCfg { 1 16 5000 60000 } )   // min max wait_ms idle_ms
?? ( pg_exec db `UPDATE t SET n = n + 1 WHERE id = $1` [ PgVal | ( pg_i 7 ) ] ) {
    T rows → {}
    F e → {}      // PgPoolTimeout after wait_ms, a connect error, or the query's own
}
```

A transaction is a closure: `T` commits, an error or a panic rolls back.

```
: PgSession s \ ( pg_session db )           // lent until s goes out of scope
: i moved \ ( pg_transaction [i] s \ PgTxn t → !i PgError {
    : i a \ ( pg_exec t `UPDATE account SET sum = sum - 10 WHERE id = $1` [ PgVal | ( pg_i 1 ) ] )
    : i b \ ( pg_exec t `UPDATE account SET sum = sum + 10 WHERE id = $1` [ PgVal | ( pg_i 2 ) ] )
    ^ @ !i PgError { T + a b }
} )
```

`pg_savepoint t …` does the same for a part of it. A closure that answers `T`
after a request on `t` failed, on the server or before it was sent, gets
`PgRolledBack`: nothing was committed. Reading a value is no request: return
the error of a `pg_get_i` that has to roll back. When the connection is lost during COMMIT the answer is `PgCommitUnknown`; lost
before it, the error is safe to retry: the transaction's changes to the data are
undone. What a rollback does not undo is done again by a retry: a sequence moved
with `setval`, a mail sent from the closure. Nothing is retried for you. While
the closure runs, its session takes no `pg_script`, `COMMIT` or `ROLLBACK`. The compiler
refuses to send a session or a transaction to another fiber or thread.

A result of any length is read row by row with a stream:

```
: i n \ ( pg_transaction [i] s \ PgTxn t → !i PgError {
    : ~ PgRows rs \ ( pg_stream t `SELECT id, name FROM big WHERE id > $1` [ PgVal | ( pg_i 100 ) ] )
    : ~ i seen 0
    ~ \ ( pg_next rs ) {
        : PgRow row ( pg_current rs )      // a view, until the next pg_next
        = seen + seen 1
    }
    ^ @ !i PgError { T seen }
} )
```

The rows come in batches, the next one asked for when the last is read, so the
memory does not grow with the length of the result: the whole program took
4.0 MB for a hundred thousand rows and 4.4 MB for ten million. The first batch
is 64 rows; the later ones are as many as make about 256 KiB when they are as
wide as those before. The protocol limits rows and not bytes, so very wide rows
make larger batches. Other statements may run on the transaction between two
rows.

A query can be given a time, or be stopped from another fiber or thread:

```
( pg_set_timeout s 500 )            // milliseconds, for each call from now on; 0: none
: PgStop stop ( pg_stop_new )
( pg_set_stop s stop )              // ( pg_stop stop ) ends what runs, and refuses the rest
```

Both work on a session and in a transaction, for queries, batches, streams and
`COPY`; what a transaction's closure sets ends with it. `query_ms` of the
configuration is the limit every session and every query of a pool begins with.
The server is asked to stop the query, and the error is `PgTimeout` or
`PgCancelled`; the connection goes on. A query that finished all the same gives
its answer. A cancel never hits another query: nothing else is sent until the
server is done with it. A server that has not ended the query five seconds
later loses the connection, and whether the query ran is then unknown.

`COPY` moves data in bulk, in constant memory as well. Rows of typed values go
in column by column:

```
: i n \ ( pg_transaction [i] s \ PgTxn t → !i PgError {
    : ~ PgCopyIn c \ ( pg_copy_rows t `public.big` `id, name, price` )
    : ~ i k 1
    ~ <= k 1000 {
        ( pg_put_i c k )
        ( pg_put_s c `a name` )
        ( pg_put_f c 0.5 )
        \ ( pg_row_end c )                 // a value of a wrong type is told here
        = k + k 1
    }
    ^ ( pg_copy_end c )                    // how many rows the server took
} )
```

Data that is text, CSV or binary already is passed on as it is:

```
: ~ PgCopyIn c \ ( pg_copy_in t `COPY big FROM STDIN (FORMAT csv, HEADER)` )
\ ( pg_copy_write c ( slice_from_vec [u] chunk ) )     // cut anywhere
: i n \ ( pg_copy_end c )

: ~ PgCopyOut o \ ( pg_copy_out t `COPY big TO STDOUT (FORMAT csv)` )
~ \ ( pg_copy_next o ) { … ( pg_copy_data o ) … }     // a view, until the next one
```

Nothing is kept of a copy into the server without its `pg_copy_end`: dropped
before, it fails, and the transaction with it. `pg_savepoint` around the copy
keeps the rest. While a copy is open its connection runs nothing else: any other request fails at once with `PgMisuse`. A copy
out that is dropped early is read to its end first.

A connection goes back to its pool rolled back. When more than plain
queries ran on it (a script, a `SET`, a `CREATE`, a `DO`, a `SELECT … INTO`), it is also cleared
with `DISCARD ALL`, one more round trip.

The API. A name that this page does not mention is not part of it, and may change:

```
( pg_connect cfg )                        → !PgConn PgError     cfg: a PgConfig, see Settings
( pg_query x sql [ PgVal | … ] )       → !PgResult PgError   `$1`, `$2`, … are the values in order
( pg_exec x sql [ PgVal | … ] )        → !i PgError          the number of rows changed
( pg_query_vec x sql values )          → !PgResult PgError   the values in a ( Vec PgVal ), for a
                                            number known only at run time
( pg_query_many x sql sets )           → !( Vec PgResult ) PgError   ( Vec ( Vec PgVal ) ) sets:
                                            one run per set, all pipelined — one round trip
( pg_script session sql )                 → !PgResult PgError   several statements, no values
    values: ( pg_i 42 ) ( pg_f 1.5 ) ( pg_b T ) ( pg_s `text` ) ( pg_str string ) ( pg_null )
            ( pg_bytes vec )  ( pg_ts µs since 1970 UTC )  ( pg_date days since 1970 )
( pg_result_nrows r ) ( pg_result_ncols r ) → i        (also the fields . r nrows / . r ncols)
( pg_result_col r col ) → String   ( pg_result_col_type r col ) → i (OID: PG_INT4, PG_TEXT, …)
( pg_result_col_fmt r col ) → i (0 text, 1 binary)
( pg_result_col_index r name ) → ?i   ( pg_result_tag r ) → String   ( pg_result_affected r ) → i
( pg_row r k ) → PgRow                    row k, from 0, as a view of the result
( pg_first r ) → ?PgRow                   the first row, F when there is none
( pg_stream t sql [ PgVal | … ] )  ( pg_stream_vec t sql values ) → !PgRows PgError
( pg_next rows ) → !b PgError   ( pg_current rows ) → PgRow   ( pg_stream_shape rows ) → PgResult, for its columns
( pg_copy_rows t table columns )  ( pg_copy_in t sql ) → !PgCopyIn PgError   ( pg_copy_out t sql ) → !PgCopyOut PgError
( pg_put_i c x )  _f _b _s _view _bytes _ts _date  ( pg_put_null c )   ( pg_row_end c ) → !v PgError
( pg_copy_write c slice ) → !v PgError   ( pg_copy_end c ) → !i PgError
( pg_copy_next o ) → !b PgError   ( pg_copy_data o ) → ( Slice u )
( pg_set_timeout s ms )   ( pg_set_stop s stop )   ( pg_unset_stop s )      on a session or a transaction
( pg_stop_new ) → PgStop   ( pg_stop stop )   ( pg_stopped stop ) → b
( pg_get_i row col )     → !?i PgError    int2/4/8, oid, or a text or numeric that is an integer
( pg_get_f row col )     → !?f PgError    float4/8, integers, numeric: the nearest double
( pg_get_b row col )     → !?b PgError
( pg_get_s row col )     → !?String PgError    any cell as text (a timestamptz in UTC, `+00`)
( pg_get_bytes row col ) → !?( Vec u ) PgError    a bytea, or a uuid's 16 bytes
( pg_get_ts row col )    → !?i PgError    timestamp / timestamptz / date as µs since 1970 UTC
( pg_get_date row col )  → !?i PgError    date (or a timestamp's day) as days since 1970
( pg_get_view row col )  → !?( Slice u ) PgError   a text's or bytea's bytes in place, no copy
( pg_is_null row col )   → !b PgError
( pg_conn_ok conn ) → b   ( pg_conn_txn_status conn ) → i   ( pg_conn_tls conn ) → b
( pg_conn_set_stmt_cache conn n ) → v   ( pg_conn_stmt_count conn ) → i
( pg_pool cfg limits ) → PgPool           ( pg_pool_fill db ) → !v PgError   connect `min` now
( pg_pool_tended cfg limits care ) → PgPool   care: @ PoolCare { probe_ms age_ms }
( pg_pool_drain db ms ) → b               close, and wait for the lent connections: T when all are back
( pg_pool_close db ) → v   ( pg_pool_evict db ) → i   ( pg_pool_live / _idle / _waiting db ) → i
( pg_session db )  ( pg_session cfg ) → !PgSession PgError      `. s conn` is its PgConn
( pg_transaction [R] s \ PgTxn t → !R PgError { … } ) → !R PgError
( pg_transaction_with [R] s opts … )      PgTxnOpts { isolation read_only deferrable }
( pg_savepoint [R] t \ PgTxn u → !R PgError { … } ) → !R PgError
```

### Through PgBouncer

In session mode there is no difference. In transaction mode PgBouncer lends a
server connection for one transaction, so:

* With PgBouncer's `max_prepared_statements` above 0 (200 unless set, from
  version 1.24) everything here that lasts no longer than a transaction works
  as it is: queries, batches, transactions, `COPY`, streams, time limits.
* With 0, and before version 1.21, set `stmt_cache=0`. A query then takes two
  round trips, one to find out its types and one to run it.
* What outlasts a transaction does not work, whatever the client: `SET`,
  temporary tables, session-level advisory locks, `LISTEN`.

### Notifications

`pg_listen` hears `NOTIFY` on a connection of its own:

```
: ~ PgListener l \ ( pg_listen cfg [ s | `jobs` ] )
~ T {
    ?? ( pg_wait l 60000 ) {                // milliseconds; below 0 for ever
        T ev → ?? ev {
            PgNotify n → { … }              // . n channel, . n payload, . n pid
            PgMissed → { … }                // look at the table: some may have been missed
            PgQuiet → {}                    // nothing in that time
        }
        F e → { … }                         // the connection is lost; the next call tries again
    }
}
```

The server keeps no notifications for a listener that is not connected, so
`PgMissed` is the first event, and comes again whenever the connection was
lost and made again. A program that looks at its table there misses nothing: a
queue's worker needs no other start. A server that is gone without a word is
found out within 40 seconds. Notifications are taken in when `pg_wait` is
called, and up to 4 MB of them kept; the rest is dropped, with `PgMissed` in
its place. Send one with ``( pg_exec db `SELECT pg_notify($1, $2)` … )``: it
goes out when its transaction commits.

`LISTEN` as a query is refused, as nobody would hear what it brings. A
listener needs the server itself, or a pooler in session mode.

### Types

| PostgreSQL type | to send | to read | as |
|-----------------|---------|---------|----|
| `int2`, `int4`, `int8`, `oid` | `pg_i` | `pg_get_i` | `i`; a value too large for the column's type is the server's error |
| `float4`, `float8` | `pg_f` | `pg_get_f` | `f` |
| `bool` | `pg_b` | `pg_get_b` | `b` |
| `numeric` | `pg_dec` | `pg_get_dec` | `Decimal` of `std/decimal.nu`, digit for digit |
| `text`, `varchar`, `char`, enums | `pg_s`, `pg_str` | `pg_get_s`, `pg_get_view` | `String`; the cell's bytes in place |
| `json`, `jsonb` | `pg_s`, `pg_str` | `pg_get_s`, `pg_get_view` | the JSON text |
| `bytea`, `uuid` | `pg_bytes`; a `uuid` also as text | `pg_get_bytes` | `( Vec u )` |
| `timestamptz`, `timestamp` | `pg_ts` | `pg_get_ts` | microseconds since 1970-01-01 UTC |
| `date` | `pg_date` | `pg_get_date` | days since 1970-01-01 |
| `interval` | `pg_interval` | `pg_get_interval` | `PgInterval`: months, days and microseconds, which the server keeps apart |
| arrays of these, nested too | `pg_array` | `pg_get_array` | `PgArray`: its dimensions, and its elements as the columns of a `PgRow` (`pg_elems`) |
| a domain | as its type | as its type | |
| any other | `pg_s`: its text | `pg_get_s` | its text; `pg_result_col_type` gives the type's OID |

NULL is `pg_null`, and an empty option when read. A getter for another type
than the cell has is an error (`PgBadValue`), never a guess: a `NaN` is no
`Decimal`, and `infinity` no date. `pg_infinity` tells an infinite date, time,
interval or number from the others; `pg_s` with `infinity` sends one.

```
: ( Vec PgVal ) ids ( vec_new [PgVal] )
~ x wanted { ( vec_push [PgVal] ids ( pg_i x ) ) }
: PgResult r \ ( pg_query db `SELECT price, tags FROM item WHERE id = ANY($1)` [ PgVal | ( pg_array ids ) ] )
```

In a `COPY`, `pg_put` takes any of these values for a column.

### Errors

A failed request answers with a `PgError`: `. e kind` says what failed, and
the server's own words come with it. They belong to the request that failed,
also when many fibers share the connection.

```
( pg_err_text e )  → String     `[23505] duplicate key value …`, or the message alone; one line,
                                control characters in it replaced by spaces
( pg_err_is e `23505` ) → b     the server gave this SQLSTATE
( pg_err_info e )  → PgNotice   severity code message detail hint schema table column
                                constraint, and position: the character of the SQL, from 1
( pg_err_name e )  → s          the kind's name: `PgServerError`, `PgConnLost`, …
( pg_err_retry e ) → PgRetry    whether the same work may be done again
```

`PgRetrySafe`: nothing of it was done (a serialization failure, a deadlock, no
connection to be had, a connection lost before the request was sent); in a
transaction, start again from its beginning.
`PgRetryUnknown`: it, or a part of it, may have been done: the connection was
lost after the request was sent (`PgConnLost`), other runs of a
`pg_query_many` were committed, or a script, a `CALL` or a `DO` may have
committed before it failed. `PgRetryNo`: it would fail the same way.

A typed accessor answers three things apart: a value, `F` for NULL, and an
error (`PgBadValue`) for a column that is not there or a cell that is not what
was asked for. A value that would come out wrong is an error too: a number that
does not fit, `infinity` as a time. The error names the column, never the value.
Nothing is released by hand: a `PgConn` is a handle whose last
owner sends Terminate and closes the TLS session or socket, a `PgResult`
is a plain value (its columns shared with the statement that made it),
a pool checkout a guard. A `PgConn` may be shared by threads and fibers:
their requests are pipelined on it. A pool is the way to give each its own
connection for as long as it needs it.

The protocol codec (`src/pgwire.nu`) holds no socket and no lock:
frontend messages are appended to a buffer, backend messages framed out of
one and folded by a collector into a result — the layer the connection
runs over.

## Limitations

* A transaction works on a `PgSession`, one fiber at a time.
* `pg_query` reads its result whole into memory; `pg_stream` does not.
* A connection goes over TCP to one host: no Unix socket, no list of hosts to
  try, no `target_session_attrs`. `~/.pgpass` and `pg_service.conf` are not read.
* Text is UTF-8. Whatever sets `client_encoding` to anything else gets an error,
  and its connection is closed.
* A login is bound to a certificate signed with RSA (PKCS#1) or ECDSA over
  SHA-256, SHA-384 or SHA-512 (ECDSA: the first two). Under a server
  certificate of another kind it is not bound.
* An encrypted client key is not read, and certificates are not checked for
  having been revoked.
* A binary timestamptz is rendered in UTC by `pg_get_s` (the session's
  `TimeZone` is not applied).
* `pg_get_interval` reads the server's default `intervalstyle`, `postgres`, and
  answers an error for the others. A `box[]`, whose elements are not divided by
  commas, is read as text.
* TLS is the standard library's client: TLS 1.3 and 1.2, ECDHE over X25519
  and P-256, RSA and ECDSA P-256 / P-384 certificate chains.

## Tests

* `tests/wire_test.nu` — the codec, no server: messages byte for byte,
  framing, the collector over hand-built streams, every decoder and
  renderer.
* `tests/login_test.nu` — the client's half of a login: which mechanism it
  takes, SCRAM's messages byte for byte, passwords prepared (SASLprep).
* `tests/secure_test.nu` — whom the client trusts and whom the server lets in:
  private roots, names, client certificates, somebody in between with a
  certificate of their own, TLS from the first byte.
* `tests/libpq_test.nu` — messages byte for byte against what libpq sent for the same calls, and the
  server's answers against the cells that libpq read (`tools/capture_libpq.py`).
* `tests/config_test.nu` — settings and URLs, no server.
* `tests/hostile_test.nu` — servers that break the protocol during the login,
  or stop answering in the middle of it.
* `tests/live_test.nu` — against a server named by `PSQL_TEST_PORT` (and
  `_HOST` / `_USER` / `_PASSWORD` / `_DB`): sslmode's verdicts and SCRAM,
  both protocols, typed round trips through real columns, the statement
  cache, errors and transactions, the pool on fibers and threads.
* `tests/session_test.nu`, `copy_test.nu`, `cancel_test.nu`, `types_test.nu`, `listen_test.nu`, `pool_test.nu` —
  transactions and streams, `COPY`, time limits and stops, notifications, and every type of the
  table above, against the same server.
* `tests/codec_test.nu` — random values of every scalar type, each against the text the
  server writes for it.
* `tests/cut_test.nu`, `fuzz_test.nu`, `sim_test.nu`, `soak_test.nu`, `fault_test.nu` — what goes
  wrong: the connection cut at every byte of a pipeline, a `COPY` and a commit;
  one message of the server's changed in every connection; both on a simulated
  network; 2000 fibers on a few connections, every answer checked; connections
  and the server ended under load, and panics inside transactions.
* `tests/examples.sh` — the three programs of `examples/`.
* `tests/run.sh` builds and runs them under AddressSanitizer with the NURL
  toolchain on `PATH` (or in `$NURL_HOME`): `wire`, `live [MAJOR…]`, or both
  (`all`), and `bouncer`: the 2000 fibers through a PgBouncer in transaction mode.
  Without `PSQL_TEST_PORT` it starts a cluster of its own (SCRAM, a
  self-signed certificate) for each PostgreSQL major it finds or is given,
  and it runs the command and the quick start above against each.

The package's CI (`.github/workflows/psql.yml`) runs them on a copy of the
package directory with the latest NURL release, against every PostgreSQL
major version upstream supports, 15 to 19, and through PgBouncer.
