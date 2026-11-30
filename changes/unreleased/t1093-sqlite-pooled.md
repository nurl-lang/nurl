### Added

- **`sqlite_open_pooled`: a connection kept for the next open of its
  file** (AGORA-1093). Opening a SQLite connection maps the WAL index
  and, at the first statement, re-reads and parses the whole schema. A
  server that opened one per request spent most of a read-only request
  there: 78 % of agora's `whoami`. The handle `sqlite_open_pooled path`
  gives is an ordinary `Database`. When it goes, its connection returns
  to a pool of the file's idle connections, at most 16, and the next open
  of the file takes one from there. Settings made on it (`busy_timeout`,
  PRAGMAs) stay with it.
  - A connection goes back only when nothing of its last user is left on
    it: no transaction open, no statement alive, no authorizer. Otherwise
    it is closed as before.
  - Pooled connections are opened in SQLite's serialized mode
    (`SQLITE_OPEN_FULLMUTEX`) and are always in exactly one place, the
    pool or one handle. A connection a later request takes on another
    thread is therefore never used by two threads at once, while
    `Database` stays `NotSend`.
  - `:memory:` is never pooled, since each open is a new private
    database.
  - `sqlite_pool_close_all` closes the idle connections, e.g. when a
    server stops.
  - `sqlite_open` and every existing caller are unchanged. Test
    `sqlite_pooled`.

### Performance

- **agora takes its connections from the pool** (AGORA-1093). Local
  server, 4 workers, 8 clients, read-only MCP calls against main:
  - `whoami` from 660–780 to 3 770–4 360 calls/s, `brief` from 620–730
    to 3 110–3 750;
  - server CPU per call from 2.3–4.1 ms to 0.18–0.37 ms, and it no
    longer grows over a run;
  - heap allocations per call from about 2 030 to 320.
