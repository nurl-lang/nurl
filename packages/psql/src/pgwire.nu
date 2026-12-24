// packages/psql/src/pgwire.nu — the PostgreSQL v3 protocol as messages.
//
// The codec, with no socket and no lock in it: frontend messages are
// appended to a byte buffer, backend messages are framed and decoded out
// of one, and a collector folds the messages answering one request (up
// to its ReadyForQuery) into a result. pg.nu runs it over a connection;
// a writer that coalesces several requests into one write and a reader
// that hands each Sync-delimited answer to the request that sent it can
// run the same functions.
//
//   frontend   pgw_query  pgw_parse  pgw_describe  pgw_bind  pgw_execute
//              pgw_parse_typed  pgw_close  pgw_sync  pgw_terminate         → append to a ( Vec u )
//   framing    ( pgw_frame buf off )        → i   bytes of the complete message
//                                                  at off, 0 = need more, -1 = bad
//   answer     ( pgw_collect_new )  ( pgw_collect_feed c type buf off end )
//              → PgCollect: the result, the server's error, the
//                transaction status, done at ReadyForQuery
//   values     PgVal (a typed parameter) → binary or text per the type the
//              server inferred; a result cell ← text or binary per column
//
// Results are a flat table: every DataRow's payload is appended to one
// byte buffer as it arrived, and each cell is an (offset, length) span
// into it (length -1 = NULL) — one copy per row, nothing per cell. The
// typed accessors (pg_row_i, pg_row_f, pg_row_b, pg_row_s, …) decode a
// span in the column's format; a NULL, or a value the accessor's type
// does not hold, is F.
//
// This file brings the parts: frame.nu, text.nu, param.nu and answer.nu.

$ `frame.nu`
$ `text.nu`
$ `param.nu`
$ `answer.nu`
