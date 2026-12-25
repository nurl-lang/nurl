// packages/psql/src/pg.nu — a PostgreSQL client. This file is the one to
// import; it brings the others:
//
//   config.nu   where to connect and how: PgConfig, from a URL or its fields
//   conn.nu     PgConn, one connection shared by any number of fibers
//   pool.nu     PgPool, connections lent one at a time
//   session.nu  PgSession, a connection of one's own, and PgTxn, a transaction
//   copy.nu     COPY: rows and data in, data out (copyio.nu carries it)
//   listen.nu   pg_listen, notifications on a connection of its own
//   stream.nu   pg_stream, a long result row by row
//   query.nu    pg_query, pg_exec, …: the same on all four
//   row.nu      reading what came back
//   types.nu    numeric, interval, arrays, infinity
//   err.nu      PgError
//
//   : PgConfig cfg \ ( pg_config `postgres://me@db.example/app?sslmode=verify-full` )
//   : PgPool db ( pg_pool cfg @ PoolCfg { 1 16 5000 60000 } )
//   : PgResult r \ ( pg_query db `SELECT name FROM users WHERE id = $1` [ PgVal | ( pg_i 42 ) ] )
//
// Handles close by themselves with their last owner.

$ `config.nu`
$ `conn.nu`
$ `pool.nu`
$ `session.nu`
$ `query.nu`
$ `stream.nu`
$ `copy.nu`
$ `listen.nu`
$ `row.nu`
$ `types.nu`
$ `err.nu`
