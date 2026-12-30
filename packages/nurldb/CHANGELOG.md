# Changelog

## [0.4.3] — 2026-12-30

### Fixed

- **An error on a row of a parallel aggregate ended the server**: `SELECT SUM(1 / d) FROM t` with a `d` of 0. Its threads had no `recover` around them. The statement fails now, as `SELECT 1 / d FROM t` did.
- **A `CREATE INDEX` that failed kept the table locked**, and whoever wrote to it next waited for ever: a `UNIQUE` index over duplicates, or an index over a text of more than 1 024 bytes. It is rolled back.
- **A statement with a long chain or deep nesting ended the server**, some 20 000 `OR`, `+` or parentheses. A chain may be as long as it likes: conditions joined by `AND` and `OR` are made into a tree whose depth is the logarithm of their number, and asked in the same order; `a + b + …` and `a || b || …` are calculated in a loop. Parentheses, `NOT`, signs and lists nest 1 000 deep, and more is an error.
- A `CREATE TABLE` whose `PRIMARY KEY` names no column of it makes no table. It made one without a key, and said that it had failed.

### Performance

- `a || b || …` takes time in proportion to the text it makes, where it copied the text for each part.

## [0.4.2] — 2026-12-30

### Performance

- **A long statement is read in proportion to its length** (AGORA-2080). Each comma and parenthesis measured all of the statement before it.

## [0.4.1] — 2026-12-29

### Fixed

- **`LIKE` with several `%` takes at most length times pattern** (AGORA-2037). A mismatch went back to every `%` in turn: `'aaa…' LIKE '%a%a%a%a%b'` over 200 bytes took billions of steps, and one query could keep a server's thread for good.
- **A row updated many times in one transaction** (AGORA-2045) takes the same time each time, and the table no page more. Each of its versions stayed until the transaction had ended, and every statement looked at all of them: 2 000 updates of a counter took 6 509 M instructions and take 368 M. A version that a transaction both made and replaced goes with its next statement: no other transaction ever sees it, whether this one commits or not.

## [0.4.0] — 2026-12-24

Requires NURL 0.105.0. A database is marked version 3 when it is opened, and
an earlier nurldb then refuses it: the log may hold records it does not know.
Nothing needs converting.

### Added

- **Dead row versions are taken out** (AGORA-1425). Every `UPDATE` and
  `DELETE` left the old version and its index entries behind for good, and each
  statement that looked up the key read all of them: updating one row n times
  read n² / 2 versions, and the file only grew. A statement that changes a
  table now takes out the versions that no snapshot sees any more when it
  meets them; a full page is cleared of them before the table grows, and the
  table's other pages are looked at in turn as it does. The room goes to the
  next rows. 4 000 updates of a row by its key: 32 038 million instructions
  before, 527 million now, in a data file of 57 KB instead of 442 KB.

- **A table is found by hash, and opening a database reads its catalog once**
  (AGORA-1426). A statement compared its table's name with every table's, and
  opening went through all columns for each column of each table. A database of
  1 600 tables with eight columns: 3 327 million instructions to open before,
  292 million now.

### Fixed

- **A row written while `CREATE INDEX` ran could be missing from the index.**
  An `INSERT` or `UPDATE` that waited for the index to be built went on with the
  table's description from before. It now reads the description once it holds
  the table's lock, and `CREATE INDEX` puts the index in the catalog before it
  lets the lock go.
- **Waiting in line for a lock was taken for a deadlock.** With one transaction
  holding a row and several more waiting for it, a waiter could be refused
  though nobody waited for it.

### Changed

- **The lock manager keeps a queue per resource** (AGORA-1425) and, per
  transaction, the list of what it asked for. It was one list of every lock,
  read about four times for each new one: a transaction that inserts n rows
  into a table with a unique index did n² work, with all other sessions
  waiting.
- **The server searches a line for its end once**, however many pieces it
  arrives in.
- `tbl_insert` and `tbl_update` take a closure that is called with a full page's
  number.

## [0.3.2] — 2026-12-02

### Changed

- The SQL lexer's token constructor takes its text as `sink` (the
  checker's spelling for a parameter whose value the callee keeps, since
  AGORA-995). No behaviour change; the registry copy is brought level with
  the repository.

## [0.3.1] — 2026-11-11

### Fixed

- `nurl.toml`, `CHANGELOG.md` and `README.md` have LF line ends in the
  tarball. 0.3.0 was packed from a checkout that held them with CRLF, so
  the registry's files differed from the repository's. No code changed.

## [0.3.0] — 2026-11-05

Requires NURL 0.88.0 (std/pfile.nu's `pfile_try_lock`).

### Added

- **A TEXT value may be longer than a page.** A row whose tuple would be
  larger than 2 KiB keeps its longest TEXT values out of line, longest
  first, each on a chain of overflow pages (`ovf.nu`), and the row holds
  the value's length and first page. A value can be up to 2^31 - 1 bytes
  long; until now an INSERT of a row larger than a page failed with "a row
  larger than a page". The pages are written before the tuple that names
  them and never change after, each logged whole, so redo rebuilds them
  and a crash or a rollback leaves only unread pages, like a dead row
  version. `tests/ovf_test.nu` covers every size edge, a scan, LIKE, an
  UPDATE of either column, a rollback, four threads at once, a clean close
  and a crash.
- **The database directory is locked while it is open.** `db_open` takes an
  exclusive lock on the file `lock` in the directory (`pfile_try_lock`:
  flock(2), LockFileEx on Windows) and refuses a second open, by another
  process or by this one: "the database is already open". Before, a second
  open recovered from a log the first was still appending to, and both
  wrote the same files. The lock goes with `db_close`, `db_crash` or the
  process, so a killed server leaves no stale lock.

### Changed

- The data file's format is version 2, which nurldb 0.1 and 0.2 cannot
  read when a value is kept out of line. A version 1 database opens and
  becomes version 2 at the checkpoint every open makes. A database
  written by a newer version than this one is refused instead of misread.
- The SQL lexer's token type is `SqlTok`, not `Tok`. NURL has no
  namespaces, and a program that imported both nurldb and the tokenizer
  package (nurllama) had two types named `Tok`.

## [0.2.0] — 2026-11-03

Published with NURL v0.86.0. Requires std/net's `NetDialer` and
std/net_sim.nu's `netsim_crash`.

### Added

- `serve_on db listener` — serve a listener the caller made: `tcp_listen`'s, or a node's of a simulated network (`netsim_listen`). It returns once the listener stops accepting (closed, or its node crashed) and the connections it accepted have ended; `serve` is `serve_on` over `tcp_listen`.
- `client_connect_with dialer host port` — the client dialed through a std/net `NetDialer`: the kernel's, or a simulated network's node (`netsim_dialer`).
- `client_set_timeout client ms` — each read and write of a statement waits at most `ms`, so a server that crashed with the statement in hand fails the statement instead of holding its client forever (found by the DST flagship scenario, NURL agora #262).
- `db_crash db` — the database dropped as a killed process leaves it: the log's flusher stopped, no checkpoint, dirty pages lost. `db_open` on the directory then recovers from the log, so a test can crash and restart a server inside one process.

### Changed

- The checkpointer takes no last checkpoint when its server stops. What is committed is in the log, and recovery replays it.

## [0.1.1] — 2026-10-26

### Fixed

- `wal_append` reads the log buffer's start before it grows the buffer.
  The compiler now tracks a binding read out of a field as a borrow of
  that field (NURL agora #111). Growing `buf` therefore ends the other
  borrows of the guard's value, and `b` was read after that. The
  behaviour is unchanged.

## [0.1.0] — 2026-10-20

Requires NURL 0.75.0 (`std/atomic.nu`, `std/rwlock.nu`, `std/pfile.nu`,
`locked_await`).

### Added

- A relational database in safe NURL, multi-threaded throughout, with no
  `unsafe` function: 8 KiB checksummed pages; a buffer pool of
  reader-writer-latched frames with atomic pins and clock eviction that
  keeps the WAL rule; a write-ahead log with group commit; snapshot
  isolation (MVCC) with a lock manager, FIFO waits, deadlock detection and
  serialization failures; B+tree indexes with latch crabbing; crash
  recovery (torn tail cut, redo from the checkpoint, unfinished
  transactions aborted) with full-page images; a catalog stored in tables
  of its own; SQL — CREATE TABLE / INDEX, INSERT, SELECT with WHERE, one
  JOIN, GROUP BY / HAVING, ORDER BY, LIMIT, DISTINCT, UPDATE, DELETE,
  transactions, EXPLAIN — with aggregation over a table scan run on four
  threads; a TCP server with a thread per connection and a checkpointer
  thread; a CLI (`shell`, `-c`, `serve`, `client`, `bench`).
- 151 tests in nine files, among them eight sessions moving money while
  two total it, and a child killed with SIGKILL mid-flight whose every
  acknowledged commit survives recovery.
