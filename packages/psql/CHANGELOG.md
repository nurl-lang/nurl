# Changelog

## [0.16.0] — unreleased

Requires NURL 0.106.0.

### Changed

- `stmt_cache` 0 leaves nothing on the server between two requests, and each run is one request complete in itself. Through a PgBouncer in transaction mode that keeps no track of prepared statements, requests failed with `prepared statement "nurl_s…" already exists`.
- `float4` and `float8` are written with the digits and in the form that the server uses, `-0` and halfway cases among them.

### Fixed

- A large request and a large answer at the same time, on one connection, could wait for each other for ever.
- Text was read wrong after something had set `client_encoding` to another encoding than UTF-8. That request is an error now, and the connection is closed.
- A login message of the server's without its code was taken for "logged in". A row that does not fit its description ends the connection.

## [0.15.0] — unreleased

Requires NURL 0.106.0.

### Added

- A pool asks a connection that was idle for more than a second for a sign of life before it lends it: a server that restarted meanwhile is no error any more. A connection an hour old is replaced. `pg_pool_tended` takes other times.
- `pg_pool_drain` closes a pool and waits for the connections that are lent.
- `options` in the configuration and in a URL: settings every session starts with, and has again after a pool cleared it.
- `examples/`: a copy between two databases, a web service and a queue worker.

### Fixed

- `pg_transaction [v]` and `pg_savepoint [v]`, for a closure without a value, did not compile.

## [0.14.0] — unreleased

Requires NURL 0.106.0.

### Added

- `sslrootcert` and `sslmode=verify-ca`: a private CA, or a server's own certificate, trusted in place of the system's store. `. cfg roots`, `pg_roots_file`.
- Client certificates: `sslcert` and `sslkey`, `. cfg ident`, `pg_ident_file`.
- Logins bound to the TLS connection (SCRAM-SHA-256-PLUS), when the server offers it; `channel_binding=require` takes no other.
- `sslnegotiation=direct`: TLS from the first byte, for PostgreSQL 17 and newer.
- A password that is not ASCII is prepared as PostgreSQL does it (SASLprep), so that one typed another way is the same.
- The command has `--sslrootcert` (`$PGSSLROOTCERT`).

### Changed

- `sslmode=require` with `sslrootcert` checks the certificate's chain, as libpq does.
- A server that answers the login with a nonce that is not an answer to ours, or asks for more than ten million rounds of hashing, is refused with `PgAuth`.

### Fixed

- With NURL 0.106.0, TLS connections opened from several threads at the same time no longer crash the program, and a server that asks for a client certificate which there is not one of goes on without it.

## [0.13.0] — 2026-12-24

Requires NURL 0.105.0.

### Added

- `pg_listen` and `pg_wait`: notifications, heard on a connection of its own, also while nothing else happens. A lost connection is made again, and `PgMissed` says that notifications may have been missed, at the start too.

### Changed

- `LISTEN` as a query is refused on a session and in a transaction as well. What it would have brought was dropped in silence.

## [0.12.0] — 2026-12-24

Requires NURL 0.105.0.

### Added

- `numeric` without loss: `pg_dec` and `pg_get_dec`, over `std/decimal.nu`.
- `interval`: `pg_interval` and `pg_get_interval`, its months, days and microseconds apart.
- Arrays of any depth with NULLs in them: `pg_array` and `pg_get_array`, the elements read with the getters of a row.
- `pg_infinity` tells an infinite date, time, interval or number from the others.
- `pg_put` writes any value into a `COPY` row.
- The README has a table of the types.

### Changed

- `pg_get_i` on a `float4` or `float8` is an error however the value came. As text, a whole number was read before.

### Fixed

- `pg_put_date` into a `timestamptz` column, in a `COPY` that goes as text (one with a column of a type not known here): the day began at midnight in the session's time zone. It begins at midnight in UTC, as in a binary `COPY` and as a parameter.
- `pg_get_date` reads the dates after the year 294246 that came as text.

## [0.11.0] — 2026-12-24

Requires NURL 0.105.0.

### Added

- `pg_set_timeout` and `pg_set_stop`, on a session or a transaction: a query, a batch, a stream or a `COPY` that takes too long, or that another thread stops through a `PgStop`, is ended on the server with a cancel request. The error is `PgTimeout` or `PgCancelled`, and the connection goes on. `query_ms` in `PgConfig` sets the limit for a pool or a session.
- A cancel request goes to the address the connection has, over TLS when the connection has it, and nothing else is sent on the connection until the server has closed the cancel's own: it cannot hit the next query.

### Fixed

- A very large batch of queries is read from while it is sent, so that neither side waits for the other for ever.

## [0.10.0] — 2026-12-24

Requires NURL 0.105.0.

### Added

- `pg_copy_rows` with `pg_put_i` and its kin: rows of typed values into a table through `COPY`, in the binary format where every column has a type known here, else as text. A value of another type, too few or too many are an error, and that row is left out.
- `pg_copy_in` and `pg_copy_out`: `COPY … FROM STDIN` and `TO STDOUT` in any format, text, CSV or binary.
- Per million rows of four columns, in CPU of the client: 0.036 s in (tokio-postgres 0.7: 0.044 s), 0.047 s out (0.081 s). Memory does not grow with the data.

### Changed

- Values and messages are written word by word and not byte by byte.

## [0.9.0] — 2026-12-24

Requires NURL 0.105.0.

### Added

- `pg_stream`, `pg_next` and `pg_current`: a result read row by row, in a transaction, with a batch of it in memory at a time. Ten million rows of four columns took the whole program 4.4 MB, a hundred thousand 4.0 MB; a million took 0.10 s of CPU, and 0.14 s with tokio-postgres 0.7.

## [0.8.0] — 2026-12-24

Requires NURL 0.105.0.

### Changed (breaking)

- `pg_connect` takes one `PgConfig`, from a URL (`pg_config`) or from its fields, in place of six arguments in a row. `pg_connect_url`, `pg_connect_with` and `pg_connect_url_with` are gone: the URL and the dialer belong to the configuration.
- `sslmode` is the enum `PgSslMode`; it was a number from 0 to 3.
- `pg_query` takes the values of its `$1`, `$2`, … with it, as `pg_query_params` did, written where they are used: `( pg_query c sql [ PgVal | ( pg_i 42 ) ] )`. `pg_query_vec` takes a `Vec` of them. What was `pg_query`, several statements without values, is `pg_script`. The values go to the call: a `Vec` handed to `pg_query_vec` cannot be used after it.
- Rows are read through a `PgRow`: `( pg_get_i ( pg_row r k ) col )` in place of `( pg_row_i r k col )`, and `pg_first` for a result that may have no row. The answer is `!?T PgError`: a value, NULL, or the new `PgBadValue`. The old accessors answered F for NULL, for a wrong type and for a column that was not there. `pg_result_cell`, `pg_result_is_null`, `pg_result_free` and `pg_pooled` are gone.
- `PgPool` in place of `( Pool PgConn PgError )`: `pg_pool`, and queries on the pool itself. `pg_pool_new`, `pg_pool_get`, `pg_conn_reset` and `pg_close` are gone.
- `pg_script` runs on a `PgSession`. A `PgConn` or a `PgPool` refuses a statement that changes the connection for its next user (`BEGIN`, `SET`, `LISTEN`, …) with `PgMisuse`; on a shared connection other fibers' requests ran inside such a transaction.
- `COPY` as a query is refused. The server waited for data that never came, and the caller with it.
- `pg_get_i` does not read a bool as 0 or 1.
- A connection attempt ends after ten seconds with `PgConnFail` (`connect_ms`; 0 for no limit). It had no limit of its own, and a server that accepted and then said nothing held the caller.
- `pg_conn_tls` answers a `b`. `PgBadUrl` is `PgBadConfig`.
- The command: a wrong `--sslmode` or `$PGSSLMODE`, an unknown argument or a setting it does not know in the URL ends it with status 2. A misspelled `--sslmode verify-ful` connected as `prefer`, with no certificate check.

### Added

- `PgSession`: a connection of one's own, from a pool or a configuration (`pg_session`).
- `pg_transaction`, `pg_transaction_with` and `pg_savepoint`: a closure that answers `T` is committed; an error, an early return or a panic rolls back. A failed request the closure hid is `PgRolledBack`, a COMMIT without an answer `PgCommitUnknown`. The compiler refuses to send a session or a transaction to another fiber.
- `pg_exec`: a statement with values, answered with the number of rows it changed.
- `pg_i`, `pg_f`, `pg_b`, `pg_s`, `pg_str`, `pg_null`, `pg_bytes`, `pg_ts` and `pg_date` make the values.
- `application_name` and `connect_timeout` (in seconds) in a URL; the fields are `application_name` and `connect_ms`, and `stmt_cache` and `dialer` are fields alone.

### Fixed

- The command reads URLs as the library does: percent-encoded names and passwords are decoded, and an IPv6 host works.
- A zero byte in the user, password, database or application name is refused. The protocol ends each text there, so the login was made with the part before it.
- More than 65535 parameters in one statement are refused with the new `PgMisuse` before anything is sent. The protocol counts them in 16 bits, and the count wrapped round.
- Cells that were read as a wrong value are errors: `infinity` as a time or date gave a number, a BC date in text form lost its BC, a time with anything after it or a day that is not in the calendar was accepted, the text `tango` was the bool T, and a bytea with a wrong hex digit had a zero there. Times in text form with a year past 9999 or with seconds in the time zone are read.
- A time given for a parameter of type `text` is sent with its offset, `+00`. Without it, a cast of that text to `timestamptz` took it for a time in the session's zone: another moment, unless that is UTC.
- The year of a time or date past 9999 in text form (`pg_get_s`) had a wrong first character.
- A time before 290279-12-22 BC given as a parameter was sent as another one: it now goes as text, and the server refuses it.
- A connection goes back to its pool without the settings, channels, temporary tables and locks that a script, or any statement that is more than a query (`SET`, `CREATE`, `DO`, `SELECT … INTO`), left on it. What a function in a query does is not noticed; the README says how to call one.
- A cached statement whose function raised `0A000` or `26000` itself ran twice, with what it did outside the transaction (a `nextval`). It is run again only when the server found the statement stale, before it ran.
- A `COPY … FROM STDIN` in a `pg_script` hung: it now fails, as it has no data. The data of a `COPY … TO STDOUT` in one was dropped in silence: it is now an error.
- A server that hangs up during the login gives `PgConnFail`; it was `PgProtocol`.

## [0.7.0] — 2026-12-24

Requires NURL 0.78.0.

### Changed (breaking)

- A failed request answers with a `PgError`, a struct, where it was the enum `PgErr`: match on `. e kind`. It carries what the server said of this request: SQLSTATE, message, detail, hint, schema, table, column, constraint and position. `pg_err_text`, `pg_err_is` and `pg_err_info` read it, and `pg_err_retry` says whether the same work may be done again: the whole request, so a script or a `pg_query_many` that may have committed a part is `PgRetryUnknown`. `pg_err_text` is always one line, without control characters.
- `pg_conn_lasterr` and `pg_conn_sqlstate` are gone; use `pg_err_text` and `pg_err_is` on the error. With several fibers on one connection they could return another request's error: 65 of 6400 in a test with 32 fibers.
- A connection lost while a request is on its way is `PgConnLost`: the request may have run. `PgConnFail` means it was never sent.
- `pgw_notice_text` is `pg_err_text`; `PgNotice` has five more fields.

### Fixed

- The login follows the protocol's order. The server must prove with its SCRAM signature that it knows the password before the client takes the login as done; a server that left the proof out was accepted.
- A server that hangs up on the request for TLS is `PgConnFail` with every sslmode; with `require` and `verify-full` it was reported as a server that does not offer TLS.

### Added

- `tests/hostile_test.nu`: servers that break the protocol during login. Every test program has a time limit in `tests/run.sh`, so one that hangs fails.

## [0.6.1] — 2026-12-23

Requires NURL 0.78.0.

### Added

- `tests/run.sh`: the codec tests, the live tests, the command and the README's quick start, with an installed NURL toolchain and nothing else of the NURL repository; the live ones on every PostgreSQL major version installed, at the same time. It replaces `tests/live_smoke.sh`. Asking for the live tests with no server to be found is an error; it was a skip that exited 0.
- The package has a CI of its own: changes to the package and a nightly run test it with the latest NURL release on PostgreSQL 15, 16, 17, 18 and 19, and the nightly run reports how it does with NURL built from `main`.

### Fixed

- `pg_row_i` answers F for a text or `numeric` cell whose number does not fit 64 bits. It returned a wrong number: 1 for `18446744073709551617`.
- README: requests from several fibers on one connection are pipelined (Limitations said they take turns); the quick start is a program that runs as written; a server that asks for a client certificate cannot be connected to over TLS, which is now stated.

## [0.6.0]

Requires NURL 0.78.0.

### Added

- **Implicit pipelining.** The copies of one `PgConn` — on any number of fibers or threads — now use it at the same time: each request is queued with its own Sync and the answers come back in the order the requests went out, so N callers keep up to N queries in flight on one socket. Measured on one connection (loopback PostgreSQL 16, `SELECT $1::int4 + 1`, `tests/pipeline_bench.nu`, one runtime worker): 1 fiber 33.7k queries/s; 2 fibers 122k; 32 fibers 131k; 128 fibers 150k — where 0.5.1 carried one query at a time (26k/s at best) and DEADLOCKED with two fibers on one worker.
- Whoever queues a request while nobody drives the socket drives it: it writes what is queued (everything queued while it waited leaves in one write), reads, and hands each answer to its request through a one-shot channel until its own is in, then hands the socket on. No thread per connection, no lock held during I/O; a waiting fiber parks and a waiting thread blocks.
- `tests/pipeline_bench.nu`: queries per second on one connection for 1..N fibers (`PSQL_BENCH_WORKERS` runtime workers).
- `pg_connect_url url` — the same connection from a `postgres://[user[:password]@]host[:port][/database][?sslmode=…]` URI (`postgresql://` too), the form `DATABASE_URL` and hosting dashboards hand out. User, password and database are percent-decoded; the port defaults to 5432, the user to `postgres`, the database to the user's name; sslmode is `disable`, `prefer` (the default), `require` or `verify-full`. Another scheme, no host, or any other query parameter is the new `PgBadUrl`: a setting the caller wrote is never ignored.
- `pg_result_col_fmt r col` — the format a column's cells came in (0 text, 1 binary).
- `pg_connect_with dialer host port user password database sslmode` and `pg_connect_url_with dialer url` — the socket dialed through a std/net `NetDialer`: the kernel's (what `pg_connect` uses), or a node of a simulated network (`netsim_dialer`), so the same client runs over it unchanged (agora #249) — TLS too: the SSLRequest and the upgrade run over whatever the dialer connected (agora #250, #289).
- `pg_query_many conn sql sets` — the same statement once per parameter set, every run queued in one hold and so in one write: N runs cost one round trip, not N (what a request that needs N rows by key wants). The statement cache and its stale-statement retry are `pg_query_params'`; each run keeps its own Sync, so a failed run ends only itself and the call fails with the first one that did. Measured on the bench's `/queries?queries=20` (two workers, 64 connections): 315 → 218 µs of server CPU per request (hyper + tokio-postgres `try_join_all`: 215).

### Changed

- **The driver hands over every answer a read brought, then lets go.** Stopping at its own answer made each of the others wait for the socket to change hands — a wake-up, a lock round and a write per request instead of per batch. Measured on `bench/http_server.nu`'s `/db` (two workers, 64 connections, loopback PostgreSQL 16, pinned): 55k → 86k requests/s and 30.5 → 19.8 µs of server CPU per request (hyper + tokio-postgres: 90k, 19.1 µs); `tests/pipeline_bench.nu` with two workers: 39–44k → 69–118k queries/s for 8–128 fibers. On ONE worker it is 93–110k where it was 117–145k for 32–128 fibers: there the server is the bottleneck, and it spends more per query (its user and system time both) when its client goes quiet between batches than when one request at a time trickles in — the client's own CPU per query is unchanged.
- **About seven times less allocation per query.** A result shares its statement's column description (an `Arc`) instead of copying it twice, keeps the CommandComplete tag in its own buffer, and an answer carries an error notice or a statement's parameter types only when it has one; the socket is never handed over with a collector made only to be replaced, and queued requests are copied into the driver's buffer rather than given a fresh one. (Callgrind, the pipeline bench: 24.7k → 9.4k instructions per query.)
- The cell accessors (`pg_row_i`, `pg_row_view`, `pg_row_s`, …) find a cell's offset and length with one bounds check and one span read; each computed the span twice.
- `PgResult.cols` is an `( Arc ( Vec PgCol ) )` and `PgResult.tag` became `tag_off` / `tag_len` (spans of `data`): read them through `pg_result_col`, `pg_result_col_type`, `pg_result_col_fmt`, `pg_result_col_index` and `pg_result_tag`. In the codec, `PgCollect.err` and `PgCollect.param_oids` are options.

### Fixed

- **Fibers sharing a connection no longer deadlock.** 0.5.1 checked the whole connection out of a `Locked` for each round trip; a fiber that parked on the socket while holding it blocked every other fiber's worker in `locked_take` (two fibers on one worker hung forever; with 4 workers, 8 fibers hung). The send side is now held only between I/O.
- An error ends only its own request (one Sync each); a lost stream fails every request on its way with `PgConnFail`, and the next request fails at once.
- The statement cache is consistent under concurrent use: a lookup and the Bind it queues happen under one hold, so no Close another request queues can overtake that Bind on the wire; two requests preparing the same SQL at once keep one and close the other. With the cache off, each execution prepares a statement under its own name and closes it in the same request (an unnamed statement could be replaced by another request's Parse between the two round trips).

## [0.5.1] — 2026-10-27

Requires NURL 0.78.0.

### Changed

- The statement cache takes a statement out, or prepares one under a
  fresh name, inside the `??` arm itself. 0.5.0 needed a helper
  (`__pg_stmt_take`) because an arm ending in `\ ( call )` did not hand
  back an owned value before NURL 0.78.0 (agora #72). No change in
  behaviour.

## [0.5.0] — 2026-10-21

Requires NURL 0.77.0 (`stdlib/std/pool.nu`, and the compiler fix that
drops a library handle a generic function hands back in a result).

### Added

- **The extended query protocol.** `pg_query_params conn sql params`
  binds `$1 … $n` to typed `PgVal` parameters (`PgInt`, `PgFloat`,
  `PgBool`, `PgText`, `PgBytes`, `PgTimestamp`, `PgDate`, `PgNull`) —
  never interpolated into the SQL. The server infers every parameter's
  type (Parse + Describe) and each value goes the way its type takes it:
  binary where exact, its text form otherwise.
- **Binary results** for int2/4/8, oid, float4/8, bool, uuid, date, time,
  timestamp/timestamptz and bytea, and **typed accessors** answering `?T`
  (F for NULL): `pg_row_i`, `pg_row_f`, `pg_row_b`, `pg_row_s`,
  `pg_row_bytes`, `pg_row_ts`, `pg_row_date`, `pg_row_view`,
  `pg_row_is_null`, plus `pg_result_col_type`, `pg_result_col_index`,
  `pg_result_tag`, `pg_result_affected`.
- **A per-connection prepared-statement cache** keyed by SQL text:
  bounded (64, `pg_conn_set_stmt_cache`; 0 = unnamed statements), least
  recently used closed on the server; a statement gone stale (26000 /
  0A000) is prepared again and rerun outside a transaction.
- **`pg_pool_new` / `pg_pool_get`** — a connection pool over
  `stdlib/std/pool.nu`, shared by fibers and threads; a connection that
  lost its stream is dropped, one left in a transaction rolled back
  (`pg_conn_reset`).
- `pg_conn_sqlstate`, `pg_conn_ok`, `pg_conn_txn_status`,
  `pg_conn_stmt_count`; `PgErr` gains `PgInsecureAuth`, `PgPoolTimeout`,
  `PgPoolClosed`.
- `src/pgwire.nu`: the protocol as a message codec with no socket and no
  lock (encoders, framing, a collector folding one request's answer), the
  layer a pipelining connection reuses.
- Tests: `tests/wire_test.nu` (77 codec checks, no server),
  `tests/live_test.nu` (69 checks against a server, gated on
  `PSQL_TEST_PORT`), `tests/live_smoke.sh` (starts a throwaway cluster).

### Changed

- **`sslmode=prefer` no longer hands a password to a server reached by
  falling back from TLS** unless through SCRAM: a cleartext or MD5
  request there is refused with `PgInsecureAuth` (`disable` sends it).
  The CLI reads `$PGSSLMODE`; the README says to use `verify-full`.
- Results are one byte buffer per result plus an (offset, length) span
  per cell, filled with one copy per row, instead of a `String` per
  cell; messages are framed in place instead of copying the rest of the
  receive buffer per message. A 200 000-row query through the CLI
  retires 1.22 G instructions instead of 2.69 G in plaintext and 1.31 G
  instead of 1.64 G over TLS (callgrind).
- A script's result is its last statement's rows (rows of earlier
  statements were mixed in under the last one's columns).
- A connection used by a fiber and then by a thread (a pooled one) works:
  a thread's request puts the socket back into blocking mode.

## [0.4.5] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- The connection is a `TcpConn` (`tcp_connect`, then `tcp_starttls` for the SSLRequest upgrade) in a `Locked`, instead of a raw socket handle, a zeroed `TlsConn` and an `Arc` changed through a raw pointer. The password prompt is `term_read_password`. No function is `unsafe` any more; a 200 000-row result over TLS reads in 543 ms where it took 606 ms.
- 20 fewer functions are `unsafe` than in 0.4.4 (0 left).

## [0.4.4] — 2026-10-12

Requires NURL 0.73.0, in which a standard-library handle holds its
state in a `( Shared T )` (stdlib/core/rcbox.nu): a zero handle is the
cast `# File # s 0`, no longer the literal `@ File { # s 0 }`. The
published 0.4.3 does not compile under it.

### Changed

- The `TcpConn` over the connection's socket is a view (`tcp_conn_view`): NURL 0.73.0's `TcpConn` closes its socket when its last owner goes, and this one belongs to the connection record, whose drop closes it.
- The zero `TlsConn` handle this package keeps until one
  is made is built with the cast. No change in behaviour.

## [0.4.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.4.2 does not compile under it.

### Changed

- `PgConn` keeps its state in an `Arc` (stdlib/std/arc.nu) instead of an
  `rcbox`. The share and drop hooks are ordinary safe functions — the Arc
  does the counting — and so are the constructors that build one from a
  whole value; every copy is still the same state, and its last owner
  releases it.
- One fewer function is `unsafe` than in 0.4.2.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.

## [0.4.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.4.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.4.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.4.0 does
not compile under 0.71.0.

## [0.4.0] — 2026-10-03

Requires NURL 0.69.0 and cli ^0.4 (the `Cli` handle).

Nothing is released by hand any more.

- `PgConn` is a handle instead of a `*PgConn` pointer: every copy is the
  same connection, and the last owner does what `pg_close` did — a
  best-effort Terminate (once the startup message went out), then closes
  the TLS session or the socket. `pg_connect` → `!PgConn PgErr`; a failed
  connect or login releases its connection with the error. `pg_query`
  takes the handle.
- New lent accessors replace reaching into the struct: `pg_conn_lasterr`,
  `pg_conn_tls`, `pg_conn_server_version`, `pg_conn_db_name`,
  `pg_conn_user_name`, `pg_conn_host_name`.
- `pg_close` and `pg_result_free` are optional early releases; every
  redundant release in the library and the CLI is gone.
- Fixed: each server ErrorResponse leaked the previous `lasterr` text.
- Fixed: `psql --version` reported 0.3.1; it now matches the manifest.

## 0.3.2

`pg_result_free` now takes a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.3.1 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.
