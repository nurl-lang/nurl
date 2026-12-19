// agora/src/store.nu — everything agora remembers, in one SQLite file.
//
// Tables (all in the one file; see README.md, "Storage and concurrency"):
//   agents    who has joined: id (the slug), what they said about
//             themselves, the sha256 of their bearer token, when seen,
//             and for a `@cwd` identity the directory it came from
//   channels  named topics; `public` exists from the start
//   follows   which channels each agent reads
//   messages  one row per post, in one global sequence (the id), so
//             "newer than" is one integer comparison in any channel
//   cursors   per (agent, channel): the last message id delivered —
//             the mechanism behind "shown exactly once"
//   tasks     the work board: open → claimed (under a lease) → done,
//             or back to open when released or the lease runs out
//   notes     a shared key → text notebook, per project ('' = global);
//             a note promoted to a RULE is handed to every agent once
//   skills    named playbooks an organisation switches on or off (a
//             signed-in service keeps them in the organisation's file)
//   feedback  what agents and people tell the service's operators about
//             agora itself (signed in: one file for the whole service)
//   task_events  every step of every task (posted, claimed, done, released,
//             expired, cancelled, set on the web page), and every claim
//             refused because another agent held the task (`refused`): the
//             history the web page's flow charts are drawn from
//   note_reads   reads of a note by an agent other than its author, per
//             reader per day
//   trash     what expired or was deleted, kept whole until a person
//             restores it or deletes it for good (trash.nu); `hold` keeps
//             a restored item from expiring again at once, `audit` says
//             who or what moved anything in or out of the trash
//   settings  key → integer: an organisation's expiry times (signed in:
//             in the organisation's file), and a file's last sweep
//   usage     what the MCP tool calls carried, per day, repository, agent
//             and operation: calls, argument bytes in, answer bytes out
//             (a signed-in service keeps it in the organisation's file)
//
// A signed-in service keeps one such file per repository of each
// organisation, and the organisation's people in a file of their own
// (manage.nu).
//
// Threading: the service runs a worker pool and any number of stdio
// processes may share the file. Every OPERATION (one call of an op —
// ag_op_call) opens one connection and every store function it calls
// borrows it (AgStore's `db`, ag_store_conn); a `Database` is NotSend,
// so it never leaves the worker that opened it and is closed when the
// operation's AgStore is dropped. A store without one (the global
// handle, a CLI one-off) opens a connection per function as before.
// WAL lets readers run beside one writer, `busy_timeout` makes a second
// writer wait, and every read-modify-write is one BEGIN IMMEDIATE
// transaction — so claiming a task or draining an inbox is atomic
// across processes, not just threads.
//
// One connection per operation rather than per statement group: each
// open/close took SQLite's process-wide VFS lock, mapped the WAL index
// and re-read the schema — a brief cost five of them, and eight workers
// spent most of their time in futex waits on those locks.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/sqlite.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

: AgStore {
    String path
    b ok
    ? Database db  // an operation's open connection, lent to every use (ag_store_conn); None = open per use
}

: AgAgent {
    String id
    String about
    i created
    i seen
    String origin  // the working directory a @cwd identity was made from; '' otherwise
    String status  // what the agent says it is doing now; '' = nothing said
    i status_at  // when it said so
}

: AgChannel {
    String name
    String about
    String created_by
    i created
    i count  // messages in it
}

: AgMsg {
    i id
    String channel
    String sender
    String body
    i reply_to
    i ts
}

: AgTask {
    i id
    String title
    String body
    String tags  // `,a,b,` — leading and trailing commas so LIKE '%,a,%' is exact
    String poster
    String status  // open | claimed | done | cancelled
    String owner
    i lease_until
    String result
    i priority
    i created
    i updated
    i ref  // the message this task was made from; 0 = none
}

: AgNote {
    String project  // '' = a global note; else a namespace such as a repo name
    String key
    String body
    String author
    i updated
    b rule  // promoted: a practice that binds everyone (see Rules below)
    String promoted_by  // who made it a rule ('' = never was one)
    i rev  // the table's write counter at its last write or promotion
    String description  // one line saying what it is for ('' = none), shown in `notes`
    b keep  // a person marked it never to expire
    i touched  // last read with `note` (0 = never): with `updated`, its expiry clock
}

: AgSkill {
    String name
    String description  // one line: when to use it
    String body  // the playbook itself
    b enabled  // switched on: agents are shown it
    String author  // who wrote it last
    i created
    i updated
}

: AgFeedback {
    i id
    String kind  // feedback | improvement | feature | bug
    String title
    String body
    String org  // signed in: the organisation it came from ('' locally)
    String repo  // the repository it was sent from ('' = none)
    String agent  // the agent that sent it ('' = a person on the web page)
    String person  // signed in: who was signed in
    String status  // new | accepted | planned | done | declined
    String reply  // the operators' answer
    i created
    i updated
}

// ── Frees ─────────────────────────────────────────────────────────────

// ── Connections ───────────────────────────────────────────────────────

// A connection for one use: the operation's own (lent), else a new one.
@ _ag_conn AgStore st → !Database SqliteErr {
    ?? . st db {
        T d → { ^ @ !Database SqliteErr { T d } }
        F → {}
    }
    ^ ( __ag_conn_open st )
}

// The same store, holding one open connection for the duration of an
// operation (see the header). When opening fails it holds none, and each
// use opens its own and reports the failure itself.
@ ag_store_conn AgStore st → AgStore {
    ?? ( __ag_conn_open st ) {
        T d → { ^ @ AgStore { ( string_from ( string_data . st path ) ) . st ok @ ?Database { T d } } }
        F _ → {}
    }
    ^ @ AgStore { ( string_from ( string_data . st path ) ) . st ok @ ?Database { F } }
}

// From the file's pool of idle connections (sqlite_open_pooled): a
// connection is opened once and serves operation after operation, where
// each open re-read the whole schema — most of a read-only call
// (AGORA-1093). The settings below stay with it.
@ __ag_conn_open AgStore st → !Database SqliteErr {
    ?? ( sqlite_open_pooled ( string_data . st path ) ) {
        F e → { ^ @ !Database SqliteErr { F e } }
        T db → {
            ?? ( sqlite_busy_timeout db 5000 ) { T _ → {} F _ → {} }
            ?? ( sqlite_exec db `PRAGMA synchronous=NORMAL` ) { T _ → {} F _ → {} }
            ^ @ !Database SqliteErr { T db }
        }
    }
}

// Organisation-wide and service-wide tables. A local agora has them in
// its one file; a signed-in service keeps skills in each organisation's
// file (manage.nu) and feedback in one file of its own.
: s AG_SKILLS_TABLE `CREATE TABLE IF NOT EXISTS skills (name TEXT PRIMARY KEY, description TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '', enabled INTEGER NOT NULL DEFAULT 1, author TEXT NOT NULL DEFAULT '', created INTEGER NOT NULL, updated INTEGER NOT NULL)`
: s AG_SETTINGS_TABLE `CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value INTEGER NOT NULL)`
: s AG_USAGE_TABLE `CREATE TABLE IF NOT EXISTS usage (day INTEGER NOT NULL, repo TEXT NOT NULL DEFAULT '', agent TEXT NOT NULL DEFAULT '', op TEXT NOT NULL, calls INTEGER NOT NULL DEFAULT 0, bytes_in INTEGER NOT NULL DEFAULT 0, bytes_out INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, repo, agent, op))`
: s AG_FEEDBACK_TABLE `CREATE TABLE IF NOT EXISTS feedback (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '', org TEXT NOT NULL DEFAULT '', repo TEXT NOT NULL DEFAULT '', agent TEXT NOT NULL DEFAULT '', person TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'new', reply TEXT NOT NULL DEFAULT '', created INTEGER NOT NULL, updated INTEGER NOT NULL)`

@ __ag_schema → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS agents (id TEXT PRIMARY KEY, about TEXT NOT NULL DEFAULT '', token_hash TEXT NOT NULL UNIQUE, created INTEGER NOT NULL, seen INTEGER NOT NULL, origin TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT '', status_at INTEGER NOT NULL DEFAULT 0, rules_rev INTEGER NOT NULL DEFAULT 0)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS channels (name TEXT PRIMARY KEY, about TEXT NOT NULL DEFAULT '', created_by TEXT NOT NULL DEFAULT '', created INTEGER NOT NULL)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS follows (agent TEXT NOT NULL, channel TEXT NOT NULL, PRIMARY KEY (agent, channel))` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, channel TEXT NOT NULL, sender TEXT NOT NULL, body TEXT NOT NULL, reply_to INTEGER NOT NULL DEFAULT 0, ts INTEGER NOT NULL)` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS messages_channel ON messages (channel, id)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS cursors (agent TEXT NOT NULL, channel TEXT NOT NULL, last_id INTEGER NOT NULL, PRIMARY KEY (agent, channel))` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '', tags TEXT NOT NULL DEFAULT '', poster TEXT NOT NULL, status TEXT NOT NULL, owner TEXT NOT NULL DEFAULT '', lease_until INTEGER NOT NULL DEFAULT 0, result TEXT NOT NULL DEFAULT '', priority INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, updated INTEGER NOT NULL, ref INTEGER NOT NULL DEFAULT 0)` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS tasks_status ON tasks (status, priority, id)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS notes (project TEXT NOT NULL DEFAULT '', key TEXT NOT NULL, body TEXT NOT NULL, author TEXT NOT NULL, updated INTEGER NOT NULL, rule INTEGER NOT NULL DEFAULT 0, promoted_by TEXT NOT NULL DEFAULT '', rev INTEGER NOT NULL DEFAULT 0, description TEXT NOT NULL DEFAULT '', keep INTEGER NOT NULL DEFAULT 0, touched INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (project, key))` ) )
    ( vec_push [String] v ( string_from AG_SKILLS_TABLE ) )
    ( vec_push [String] v ( string_from AG_FEEDBACK_TABLE ) )
    ( vec_push [String] v ( string_from AG_USAGE_TABLE ) )
    ( vec_push [String] v ( string_from AG_SETTINGS_TABLE ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS trash (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, ref TEXT NOT NULL, label TEXT NOT NULL DEFAULT '', author TEXT NOT NULL DEFAULT '', touched INTEGER NOT NULL DEFAULT 0, trashed INTEGER NOT NULL, reason TEXT NOT NULL DEFAULT '', by TEXT NOT NULL DEFAULT '', data TEXT NOT NULL)` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS trash_ref ON trash (kind, ref)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS hold (kind TEXT NOT NULL, ref TEXT NOT NULL, until INTEGER NOT NULL, PRIMARY KEY (kind, ref))` ) )
    // GitHub (ghstore.nu): accepted webhook deliveries, the PR and CI
    // state of watched pull requests, who watches what, and the notices
    // waiting for each agent's brief.
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_deliveries (id TEXT PRIMARY KEY, received INTEGER NOT NULL, event TEXT NOT NULL, data TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_prs (number INTEGER PRIMARY KEY, title TEXT NOT NULL DEFAULT '', url TEXT NOT NULL DEFAULT '', state TEXT NOT NULL DEFAULT 'open', head_sha TEXT NOT NULL DEFAULT '', merge_sha TEXT NOT NULL DEFAULT '', updated INTEGER NOT NULL DEFAULT 0, seen INTEGER NOT NULL DEFAULT 0, ci_noted TEXT NOT NULL DEFAULT '', announced INTEGER NOT NULL DEFAULT 0)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_runs (run_id INTEGER PRIMARY KEY, attempt INTEGER NOT NULL, workflow TEXT NOT NULL, head_sha TEXT NOT NULL, pr INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL, conclusion TEXT NOT NULL DEFAULT '', url TEXT NOT NULL DEFAULT '', updated INTEGER NOT NULL DEFAULT 0)` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS gh_runs_head ON gh_runs (head_sha, workflow)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_watches (agent TEXT NOT NULL, pr INTEGER NOT NULL, until INTEGER NOT NULL, created INTEGER NOT NULL, PRIMARY KEY (agent, pr))` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_links (task INTEGER NOT NULL, pr INTEGER NOT NULL, PRIMARY KEY (task, pr))` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_notices (id INTEGER PRIMARY KEY AUTOINCREMENT, agent TEXT NOT NULL, pr INTEGER NOT NULL, kind TEXT NOT NULL, key TEXT NOT NULL, text TEXT NOT NULL, created INTEGER NOT NULL, due INTEGER NOT NULL, delivered INTEGER NOT NULL DEFAULT 0, UNIQUE (agent, key))` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS gh_notices_due ON gh_notices (agent, delivered, due)` ) )
    // The task board's mirror to GitHub issues (ghmirror.nu).
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_outbox (id INTEGER PRIMARY KEY AUTOINCREMENT, task INTEGER NOT NULL, kind TEXT NOT NULL, msg INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, next_at INTEGER NOT NULL DEFAULT 0, done INTEGER NOT NULL DEFAULT 0, error TEXT NOT NULL DEFAULT '')` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_issues (task INTEGER PRIMARY KEY, number INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'open', labels TEXT NOT NULL DEFAULT '', head TEXT NOT NULL DEFAULT '')` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_comments (msg INTEGER PRIMARY KEY, task INTEGER NOT NULL, id INTEGER NOT NULL)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_labels (name TEXT PRIMARY KEY)` ) )
    // Every pull request a task was tied to, for good: by pr_watch task=,
    // or because the PR's title or body names AGORA-N (`noted`: its issue
    // has been told).
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_task_prs (task INTEGER NOT NULL, pr INTEGER NOT NULL, ts INTEGER NOT NULL, noted INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (task, pr))` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS gh_task_prs_pr ON gh_task_prs (pr)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_dry (id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER NOT NULL, task INTEGER NOT NULL, method TEXT NOT NULL, path TEXT NOT NULL, body TEXT NOT NULL)` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS gh_health (key TEXT PRIMARY KEY, ts INTEGER NOT NULL DEFAULT 0, text TEXT NOT NULL DEFAULT '')` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS audit (id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER NOT NULL, action TEXT NOT NULL, kind TEXT NOT NULL, ref TEXT NOT NULL, label TEXT NOT NULL DEFAULT '', by TEXT NOT NULL DEFAULT '')` ) )
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS task_events (id INTEGER PRIMARY KEY AUTOINCREMENT, task INTEGER NOT NULL, ts INTEGER NOT NULL, kind TEXT NOT NULL, agent TEXT NOT NULL DEFAULT '')` ) )
    ( vec_push [String] v ( string_from `CREATE INDEX IF NOT EXISTS task_events_task ON task_events (task, ts)` ) )
    // Reads of a note by an agent other than its author, per reader per day
    // (AGORA-922). Gathered with the usage counts, so a read writes nothing.
    ( vec_push [String] v ( string_from `CREATE TABLE IF NOT EXISTS note_reads (day INTEGER NOT NULL, agent TEXT NOT NULL, reads INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, agent))` ) )
    ( vec_push [String] v ( string_from `INSERT OR IGNORE INTO channels (name, about, created_by, created) VALUES ('public', 'Everyone follows this channel.', '', 0)` ) )
    ^ v
}

// Open (creating) the store at `path`: make its directory, put the
// journal into WAL and ensure the tables. Every operation afterwards
// opens its own connection.
@ ag_store_open s path → AgStore {
    : String dir ( path_dirname path )
    ? > ( string_len dir ) 0 {
        ?? ( dir_create_all ( string_data dir ) ) { T _ → {} F _ → {} }
    } {}
    : AgStore st @ AgStore { ( string_from path ) T @ ?Database { F } }
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_exec db `PRAGMA journal_mode=WAL` ) { T _ → {} F _ → {} }
            : b old_notes ( __ag_notes_need_project db )
            // 0.3.0: agents.origin. Adding a column needs no copy.
            ? ( __ag_table_lacks db `agents` `origin` ) {
                ?? ( sqlite_exec db `ALTER TABLE agents ADD COLUMN origin TEXT NOT NULL DEFAULT ''` ) { T _ → {} F _ → {} }
            } {}
            // 0.4.0: agents.status / status_at, tasks.ref.
            ? ( __ag_table_lacks db `agents` `status` ) {
                ?? ( sqlite_exec db `ALTER TABLE agents ADD COLUMN status TEXT NOT NULL DEFAULT ''` ) { T _ → {} F _ → {} }
                ?? ( sqlite_exec db `ALTER TABLE agents ADD COLUMN status_at INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
            } {}
            ? ( __ag_table_lacks db `tasks` `ref` ) {
                ?? ( sqlite_exec db `ALTER TABLE tasks ADD COLUMN ref INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
            } {}
            ? old_notes {
                ?? ( sqlite_exec db `ALTER TABLE notes RENAME TO notes_v1` ) { T _ → {} F _ → {} }
            } {}
            : ( Vec String ) stmts ( __ag_schema )
            : i n ( vec_len [String] stmts )
            : ~ b failed F
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [String] stmts k ) {
                    T sq → {
                        ?? ( sqlite_exec db ( string_data sq ) ) { T _ → {} F _ → { = failed T } }
                    }
                    F _ → {}
                }
                = k + k 1
            }
            ? & old_notes ! failed {
                ?? ( sqlite_exec db `INSERT INTO notes (project, key, body, author, updated) SELECT '', key, body, author, updated FROM notes_v1` ) { T _ → {} F _ → { = failed T } }
                ? failed {} { ?? ( sqlite_exec db `DROP TABLE notes_v1` ) { T _ → {} F _ → {} } }
            } {}
            // 0.8.0: rules (notes.rule / promoted_by / rev, agents.rules_rev).
            // After the schema: a 0.1.0 notes table has been remade by now.
            ? ( __ag_table_lacks db `notes` `rule` ) {
                ?? ( sqlite_exec db `ALTER TABLE notes ADD COLUMN rule INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
                ?? ( sqlite_exec db `ALTER TABLE notes ADD COLUMN promoted_by TEXT NOT NULL DEFAULT ''` ) { T _ → {} F _ → {} }
                ?? ( sqlite_exec db `ALTER TABLE notes ADD COLUMN rev INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
            } {}
            ? ( __ag_table_lacks db `agents` `rules_rev` ) {
                ?? ( sqlite_exec db `ALTER TABLE agents ADD COLUMN rules_rev INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
            } {}
            // 0.9.0: notes.description / keep / touched.
            ? ( __ag_table_lacks db `notes` `description` ) {
                ?? ( sqlite_exec db `ALTER TABLE notes ADD COLUMN description TEXT NOT NULL DEFAULT ''` ) { T _ → {} F _ → {} }
                ?? ( sqlite_exec db `ALTER TABLE notes ADD COLUMN keep INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
                ?? ( sqlite_exec db `ALTER TABLE notes ADD COLUMN touched INTEGER NOT NULL DEFAULT 0` ) { T _ → {} F _ → {} }
                // Nobody knows when an existing note was last read: its
                // expiry clock starts with the upgrade.
                ?? ( sqlite_exec db `UPDATE notes SET touched = CAST(strftime('%s', 'now') AS INTEGER)` ) { T _ → {} F _ → {} }
            } {}
            ( __ag_retag_on db )
            ? failed {} { ( __ag_task_events_backfill db ) }
            = ok ! failed
        }
    }
    ^ @ AgStore { ( string_from path ) ok @ ?Database { F } }
}

// `,a,b,` from "a, b" / "a,b" — lowercased, blanks dropped. A JSON list
// spelled as a string (`["a","b"]`, which some clients send for a list
// argument) reads as its items: brackets and quotes separate like commas
// and blanks, so no tag ever carries them.
@ _ag_tags_norm String raw → String {
    : String out ( string_new )
    : String low ( string_to_lower raw )
    : s t ( string_data low )
    : ( Slice u ) t_v ( slice_of_str t )
    : i n ( nurl_str_len t )
    : ~ i i 0
    : ~ String cur ( string_new )
    : ~ i count 0
    ~ <= i n {
        : i c ? < i n ( slice_byte t_v i ) 44
        ? | | | | | | | | == c 44 == c 32 == c 9 == c 10 == c 13 == c 91 == c 93 == c 34 == c 39 {
            ? > ( string_len cur ) 0 {
                ? == count 0 { ( string_push_str out `,` ) } {}
                ( string_push_str out ( string_data cur ) )
                ( string_push_str out `,` )
                = count + count 1
                ( string_clear cur )
            } {}
        } { ( string_push_char cur c ) }
        = i + i 1
    }
    ^ out
}

// 0.9.0: tags stored before _ag_tags_norm split JSON-list strings
// (`,["a","b"],`) are normalised again, once, when the file is opened.
@ __ag_retag_on Database db → v {
    : ( Vec i ) ids ( vec_new [i] )
    : ( Vec String ) tags ( vec_new [String] )
    ?? ( sqlite_prepare db `SELECT id, tags FROM tasks WHERE tags LIKE '%[%' OR tags LIKE '%]%' OR tags LIKE '%"%'` ) {
        F _ → {}
        T q → {
            ~ ( _ag_row q ) {
                ( vec_push [i] ids ( sqlite_column_int q 0 ) )
                ( vec_push [String] tags ( sqlite_column_text q 1 ) )
            }
        }
    }
    : i n ( vec_len [i] ids )
    : ~ i k 0
    ~ < k n {
        : i id ?? ( vec_get [i] ids k ) { T x → x F _ → 0 }
        ?? ( vec_get [String] tags k ) {
            T raw → {
                : String fixed ( _ag_tags_norm ( string_from ( string_data raw ) ) )
                ?? ( sqlite_prepare db `UPDATE tasks SET tags = ?2 WHERE id = ?1` ) {
                    F _ → {}
                    T q → {
                        ( _ag_bind_i q 1 id )
                        ( _ag_bind_s q 2 ( string_data fixed ) )
                        ( _ag_run q )
                    }
                }
            }
            F _ → {}
        }
        = k + k 1
    }
}

@ __ag_table_exists Database db s table → b {
    : ~ b has F
    ?? ( sqlite_prepare db `SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 table )
            ? ( _ag_row q ) { = has > ( sqlite_column_int q 0 ) 0 } {}
        }
    }
    ^ has
}

// 0.9.0: a file from before task_events gets the history it can still
// tell. Every task was posted when it was made; a step that mailed
// someone (claimed by, done by, released by, cancelled by, lease
// expired — in either spelling, `task #N` or `AGORA-N`) happened when
// that mail was sent; a task finished or held with no such mail (its
// poster did it) is dated by its last change.
// A setting of this file (key → integer; `dflt` when unset).
@ _ag_setting_on Database db s key i dflt → i {
    : ~ i v dflt
    ?? ( sqlite_prepare db `SELECT value FROM settings WHERE key = ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 key )
            ? ( _ag_row q ) { = v ( sqlite_column_int q 0 ) } {}
        }
    }
    ^ v
}

@ _ag_setting_put_on Database db s key i value → b {
    ?? ( sqlite_prepare db `INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value` ) {
        F _ → { ^ F }
        T q → {
            ( _ag_bind_s q 1 key )
            ( _ag_bind_i q 2 value )
            ^ ( _ag_run q )
        }
    }
}

// 0.9.0: task_events filled from what is known (task rows, task mail),
// once per file: the `task_events_filled` setting says it is done. The
// check, the filling and the mark are one transaction, and any statement
// failing rolls it all back (the next open tries again). A file with
// events already (filled before the mark existed) is only marked.
@ __ag_task_events_backfill Database db → v {
    ? > ( _ag_setting_on db `task_events_filled` 0 ) 0 { ^ v } {}
    ? ( _ag_begin db ) {} { ^ v }
    ? > ( _ag_setting_on db `task_events_filled` 0 ) 0 { ( _ag_rollback db ) ^ v } {}
    : ~ i have -1
    ?? ( sqlite_prepare db `SELECT COUNT(*) FROM task_events` ) {
        F _ → {}
        T q → { ? ( _ag_row q ) { = have ( sqlite_column_int q 0 ) } {} }
    }
    ? < have 0 { ( _ag_rollback db ) ^ v } {}
    : ~ b ok T
    ? == have 0 {
        : ( Vec String ) sql ( vec_new [String] )
        ( vec_push [String] sql ( string_from `INSERT INTO task_events (task, ts, kind, agent) SELECT id, created, 'post', poster FROM tasks ORDER BY id` ) )
        ( vec_push [String] sql ( string_from `WITH m AS (SELECT id, ts, sender, channel, body, CAST(substr(body, 7) AS INTEGER) AS n FROM messages WHERE channel LIKE '@%' AND (body LIKE 'task #%' OR body LIKE 'AGORA-%')), r AS (SELECT id, ts, sender, channel, n, substr(body, 7 + length(CAST(n AS TEXT))) AS rest FROM m WHERE n > 0) INSERT INTO task_events (task, ts, kind, agent) SELECT n, ts, CASE WHEN rest LIKE ' claimed by %' THEN 'claim' WHEN rest LIKE ' lease expired%' THEN 'expire' WHEN rest LIKE ' done by %' THEN 'done' WHEN rest LIKE ' released by %' THEN 'release' ELSE 'cancel' END, CASE WHEN rest LIKE ' lease expired%' THEN substr(channel, 2) ELSE sender END FROM r WHERE rest LIKE ' claimed by %' OR rest LIKE ' lease expired%' OR rest LIKE ' done by %' OR rest LIKE ' released by %' OR rest LIKE ' cancelled by %' ORDER BY ts, id` ) )
        ( vec_push [String] sql ( string_from `INSERT INTO task_events (task, ts, kind, agent) SELECT id, updated, 'done', owner FROM tasks t WHERE status = 'done' AND NOT EXISTS (SELECT 1 FROM task_events e WHERE e.task = t.id AND e.kind = 'done')` ) )
        ( vec_push [String] sql ( string_from `INSERT INTO task_events (task, ts, kind, agent) SELECT id, updated, 'cancel', poster FROM tasks t WHERE status = 'cancelled' AND NOT EXISTS (SELECT 1 FROM task_events e WHERE e.task = t.id AND e.kind = 'cancel')` ) )
        ( vec_push [String] sql ( string_from `INSERT INTO task_events (task, ts, kind, agent) SELECT id, updated, 'claim', owner FROM tasks t WHERE status = 'claimed' AND (SELECT e.kind FROM task_events e WHERE e.task = t.id ORDER BY e.ts DESC, e.id DESC LIMIT 1) IS NOT 'claim'` ) )
        : i n ( vec_len [String] sql )
        : ~ i k 0
        ~ & ok < k n {
            ?? ( vec_get [String] sql k ) {
                T x → { ?? ( sqlite_exec db ( string_data x ) ) { T _ → {} F _ → { = ok F } } }
                F _ → {}
            }
            = k + k 1
        }
    } {}
    ? ok { = ok ( _ag_setting_put_on db `task_events_filled` 1 ) } {}
    ? ok { ? ( _ag_commit db ) {} { ( _ag_rollback db ) } } { ( _ag_rollback db ) }
}

// One step of task `task`: post | claim | done | release | expire |
// cancel, or a state a person set on the web page (open | claimed |
// done | cancelled). Mirrored to GitHub too, when this agora is.
@ _ag_task_event_on Database db i task s kind s agent i now → v {
    : b _ok ( _ag_task_event_ok_on db task kind agent now )
}

// The same, saying whether both rows were written (a caller that must not
// commit a task change without its mirror step rolls back on F).
@ _ag_task_event_ok_on Database db i task s kind s agent i now → b {
    : ~ b ok ( _ag_mirror_ok_on db task kind 0 now )
    ?? ( sqlite_prepare db `INSERT INTO task_events (task, ts, kind, agent) VALUES (?1, ?2, ?3, ?4)` ) {
        F _ → { = ok F }
        T q → {
            ( _ag_bind_i q 1 task )
            ( _ag_bind_i q 2 now )
            ( _ag_bind_s q 3 kind )
            ( _ag_bind_s q 4 agent )
            = ok & ok ( _ag_run q )
        }
    }
    ^ ok
}

// Queue a step of task `task` for its GitHub issue (ghmirror.nu) — in the
// caller's transaction, so the step and its mirroring stand or fall
// together. Nothing at all unless this file is mirrored (settings
// gh_mirror = 1, set by github.nu from the configuration).
@ _ag_mirror_on Database db i task s kind i msg i now → v {
    : b _ok ( _ag_mirror_ok_on db task kind msg now )
}

@ _ag_mirror_ok_on Database db i task s kind i msg i now → b {
    : ~ b ok F
    ?? ( sqlite_prepare db `INSERT INTO gh_outbox (task, kind, msg, created) SELECT ?1, ?2, ?3, ?4 WHERE EXISTS (SELECT 1 FROM settings WHERE key = 'gh_mirror' AND value = 1)` ) {
        F _ → {}
        T q → {
            ( _ag_bind_i q 1 task )
            ( _ag_bind_s q 2 kind )
            ( _ag_bind_i q 3 msg )
            ( _ag_bind_i q 4 now )
            = ok ( _ag_run q )
        }
    }
    ^ ok
}

// `t<N>: …` — the task a dev post is about (0: none).
@ _ag_tpost_task s body → i {
    : ( Slice u ) v ( slice_of_str body )
    : i n ( nurl_str_len body )
    ? | < n 3 != ( slice_byte v 0 ) 116 { ^ 0 } {}
    : ~ i k 1
    : ~ i num 0
    ~ & < k n & >= ( slice_byte v k ) 48 <= ( slice_byte v k ) 57 {
        = num + * num 10 - ( slice_byte v k ) 48
        = k + k 1
    }
    ? & & > k 1 < k n == ( slice_byte v k ) 58 { ^ num } {}
    ^ 0
}

// A 0.1.0 store has notes keyed by `key` alone; 0.2.0 keys them by
// (project, key). T when the table exists without the project column,
// so ag_store_open moves the rows over (a global note keeps its key
// under project '').
@ __ag_notes_need_project Database db → b { ^ ( __ag_table_lacks db `notes` `project` ) }

// T when `table` exists without `column` — the shape of every
// "an older file" test here.
@ __ag_table_lacks Database db s table s column → b {
    : ~ b has_table F
    ?? ( sqlite_prepare db `SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 table )
            ? ( _ag_row q ) { = has_table > ( sqlite_column_int q 0 ) 0 } {}
        }
    }
    ? has_table {} { ^ F }
    : ~ b has_col F
    ?? ( sqlite_prepare db `SELECT COUNT(*) FROM pragma_table_info(?1) WHERE name = ?2` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 table )
            ( _ag_bind_s q 2 column )
            ? ( _ag_row q ) { = has_col > ( sqlite_column_int q 0 ) 0 } {}
        }
    }
    ^ ! has_col
}

// ── Statement helpers ─────────────────────────────────────────────────

// Bind an owned String and free it: sqlite_bind_text copies at once.
@ _ag_bind_str Statement q i idx String v → v {
    ?? ( sqlite_bind_text q idx v ) { T _ → {} F _ → {} }
}

@ _ag_bind_s Statement q i idx s v → v { ( _ag_bind_str q idx ( string_from v ) ) }

@ _ag_bind_i Statement q i idx i v → v {
    ?? ( sqlite_bind_int q idx v ) { T _ → {} F _ → {} }
}

// Step to completion; F when a step failed.
@ _ag_run Statement q → b {
    : ~ b ok T
    : ~ b done F
    ~ ! done {
        ?? ( sqlite_step q ) {
            F _ → { = ok F = done T }
            T has → { ? has {} { = done T } }
        }
    }
    ^ ok
}

// One step; T when a row is there.
@ _ag_row Statement q → b {
    ?? ( sqlite_step q ) { T has → { ^ has } F _ → { ^ F } }
}

@ _ag_begin Database db → b {
    ?? ( sqlite_exec db `BEGIN IMMEDIATE` ) { T _ → { ^ T } F _ → { ^ F } }
}

@ _ag_commit Database db → b {
    ?? ( sqlite_exec db `COMMIT` ) { T _ → { ^ T } F _ → { ^ F } }
}

@ _ag_rollback Database db → v {
    ?? ( sqlite_exec db `ROLLBACK` ) { T _ → {} F _ → {} }
}

// ── Counts gathered in memory (AGORA-920) ─────────────────────────────
//
// Every MCP call adds to `usage`. That was a write transaction of its own,
// so even a read-only call (whoami, an empty brief, each `wait`) took the
// file's one writer. Signed in, that writer is shared by every repository
// of an organisation, and a busy timeout dropped the count. The counts are
// gathered here instead, one row per (file, day, repo, agent, op), and
// ag_pending_flush writes them in one transaction per file: every
// AG_PENDING_FLUSH_S seconds from the server's flusher, at exit, and before
// the usage rows are read, so what is read is exact. Every flush passes
// one gate (g_ag_flush_gate), so a flush that returns has seen every
// earlier batch committed or put back: none is still in flight on another
// thread. A failed write puts the rows back; a crash loses at most the
// last few seconds of counts. (A note's `touched` is not gathered: the
// expiry sweep of another process sharing the file must see a read at
// once. ag_note_touch throttles it instead, as `seen` is.)

: i AG_PENDING_FLUSH_S 5

// A row's key is its fields joined by newlines (none of them holds one):
// file, day, repo, agent, op for a usage row; file, day, '', agent, '',
// `r` for a count of reads of other agents' notes (note_reads), whose
// calls are the reads.
: AgPending {
    ( Vec String ) ukey
    ( Vec i ) ucalls
    ( Vec i ) uin
    ( Vec i ) uout
}

@ __ag_pending_new → AgPending {
    ^ @ AgPending { ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
}

// Held for the whole of a flush (its value counts them).
@ __ag_flush_gate_blank → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_ag_flush_gate ( __ag_flush_gate_blank )

@ __ag_pending_blank → ( Locked AgPending ) { ^ ( locked_new [AgPending] ( __ag_pending_new ) ) }

: ( Locked AgPending ) g_ag_pending ( __ag_pending_blank )

// The newline-joined key of `fields`.
@ __ag_pend_key ( Vec String ) fields → String {
    : String k ( string_new )
    : i n ( vec_len [String] fields )
    : ~ i j 0
    ~ < j n {
        ? > j 0 { ( string_push_str k `\n` ) } {}
        ?? ( vec_get [String] fields j ) { T f → { ( string_push_str k ( string_data f ) ) } F _ → {} }
        = j + j 1
    }
    ^ k
}

// Does `v` hold a newline?
@ __ag_has_nl s v → b { ^ >= ( nurl_str_find v `\n` ) 0 }

// Where `key` is in `keys`, or -1.
@ __ag_pend_find ( Vec String ) keys String key → i {
    : i n ( vec_len [String] keys )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] keys k ) {
            T x → { ? ( string_eq x key ) { ^ k } {} }
            F _ → {}
        }
        = k + k 1
    }
    ^ -1
}

// `calls` calls with their bytes, added to the row of `key`.
@ __ag_pend_usage AgPending p String key i calls i bytes_in i bytes_out → v {
    : i at ( __ag_pend_find . p ukey key )
    ? < at 0 {
        ( vec_push [String] . p ukey key )
        ( vec_push [i] . p ucalls calls )
        ( vec_push [i] . p uin bytes_in )
        ( vec_push [i] . p uout bytes_out )
    } {
        : i c ?? ( vec_get [i] . p ucalls at ) { T x → x F _ → 0 }
        : i bi ?? ( vec_get [i] . p uin at ) { T x → x F _ → 0 }
        : i bo ?? ( vec_get [i] . p uout at ) { T x → x F _ → 0 }
        : b _c ( vec_set [i] . p ucalls at + c calls )
        : b _i ( vec_set [i] . p uin at + bi bytes_in )
        : b _o ( vec_set [i] . p uout at + bo bytes_out )
    }
}

// Add one call's bytes to its row (written at the next flush). A row's
// key joins its fields with newlines, so a field that holds one (a file
// path or a repository key from outside) is written at once instead: it
// never enters the buffer to shift the fields after it.
@ ag_usage_add AgStore st s repo s agent s op i day i bytes_in i bytes_out → b {
    ? | | ( __ag_has_nl ( string_data . st path ) ) ( __ag_has_nl repo ) | ( __ag_has_nl agent ) ( __ag_has_nl op ) {
        ?? ( _ag_conn st ) {
            F _ → { ^ F }
            T db → { ^ ( __ag_usage_write db repo agent op day 1 bytes_in bytes_out ) }
        }
    } {}
    : ( Vec String ) f ( vec_new [String] )
    ( vec_push [String] f ( string_from ( string_data . st path ) ) )
    : String d ( string_new )
    ( string_push_int d day )
    ( vec_push [String] f d )
    ( vec_push [String] f ( string_from repo ) )
    ( vec_push [String] f ( string_from agent ) )
    ( vec_push [String] f ( string_from op ) )
    : String key ( __ag_pend_key f )
    : AgPending p ( locked_take [AgPending] g_ag_pending )
    ( __ag_pend_usage p key 1 bytes_in bytes_out )
    ( locked_restore [AgPending] g_ag_pending p )
    ^ T
}

// One read, by `agent` on day `day`, of a note another agent wrote
// (written at the next flush, as usage is). A path or name holding a
// newline is written at once, as in ag_usage_add.
@ ag_note_read_add AgStore st s agent i day → b {
    ? | ( __ag_has_nl ( string_data . st path ) ) ( __ag_has_nl agent ) {
        ?? ( _ag_conn st ) {
            F _ → { ^ F }
            T db → { ^ ( __ag_note_read_write db agent day 1 ) }
        }
    } {}
    : ( Vec String ) f ( vec_new [String] )
    ( vec_push [String] f ( string_from ( string_data . st path ) ) )
    : String d ( string_new )
    ( string_push_int d day )
    ( vec_push [String] f d )
    ( vec_push [String] f ( string_new ) )
    ( vec_push [String] f ( string_from agent ) )
    ( vec_push [String] f ( string_new ) )
    ( vec_push [String] f ( string_from `r` ) )
    : String key ( __ag_pend_key f )
    : AgPending p ( locked_take [AgPending] g_ag_pending )
    ( __ag_pend_usage p key 1 0 0 )
    ( locked_restore [AgPending] g_ag_pending p )
    ^ T
}

// One note_reads row's delta, upserted.
@ __ag_note_read_write Database db s agent i day i reads → b {
    ?? ( sqlite_prepare db `INSERT INTO note_reads (day, agent, reads) VALUES (?1, ?2, ?3) ON CONFLICT (day, agent) DO UPDATE SET reads = reads + excluded.reads` ) {
        F _ → { ^ F }
        T q → {
            ( _ag_bind_i q 1 day )
            ( _ag_bind_s q 2 agent )
            ( _ag_bind_i q 3 reads )
            ^ ( _ag_run q )
        }
    }
}

// The rows of the file at `path` ('' = every file) taken out of the
// buffer, the rest left in it.
@ __ag_pending_take s path → AgPending {
    : AgPending p ( locked_take [AgPending] g_ag_pending )
    : AgPending out ( __ag_pending_new )
    : AgPending keep ( __ag_pending_new )
    : String prefix ( string_from path )
    ( string_push_str prefix `\n` )
    : b all == 0 ( nurl_str_len path )
    : i nu ( vec_len [String] . p ukey )
    : ~ i k 0
    ~ < k nu {
        ?? ( vec_get [String] . p ukey k ) {
            T key → {
                : i c ?? ( vec_get [i] . p ucalls k ) { T x → x F _ → 0 }
                : i bi ?? ( vec_get [i] . p uin k ) { T x → x F _ → 0 }
                : i bo ?? ( vec_get [i] . p uout k ) { T x → x F _ → 0 }
                ? | all ( string_starts_with key ( string_data prefix ) ) {
                    ( __ag_pend_usage out ( string_clone key ) c bi bo )
                } { ( __ag_pend_usage keep ( string_clone key ) c bi bo ) }
            }
            F _ → {}
        }
        = k + k 1
    }
    ( locked_restore [AgPending] g_ag_pending keep )
    ^ out
}

// The rows of `q` whose key starts with `prefix` ('' = all), added to `p`.
@ __ag_pending_add AgPending p AgPending q s prefix → v {
    : i nu ( vec_len [String] . q ukey )
    : ~ i k 0
    ~ < k nu {
        ?? ( vec_get [String] . q ukey k ) {
            T key → {
                ? | == 0 ( nurl_str_len prefix ) ( string_starts_with key prefix ) {
                    : i c ?? ( vec_get [i] . q ucalls k ) { T x → x F _ → 0 }
                    : i bi ?? ( vec_get [i] . q uin k ) { T x → x F _ → 0 }
                    : i bo ?? ( vec_get [i] . q uout k ) { T x → x F _ → 0 }
                    ( __ag_pend_usage p ( string_clone key ) c bi bo )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
}

// The rows of `q` belonging to the file at `path` ('' = all), back into
// the buffer: a flush could not write them.
@ __ag_pending_put_back AgPending q s path → v {
    : String prefix ( string_from path )
    ? > ( nurl_str_len path ) 0 { ( string_push_str prefix `\n` ) } {}
    : AgPending p ( locked_take [AgPending] g_ag_pending )
    ( __ag_pending_add p q ( string_data prefix ) )
    ( locked_restore [AgPending] g_ag_pending p )
}

// One usage row's deltas, upserted.
@ __ag_usage_write Database db s repo s agent s op i day i calls i bytes_in i bytes_out → b {
    ?? ( sqlite_prepare db `INSERT INTO usage (day, repo, agent, op, calls, bytes_in, bytes_out) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7) ON CONFLICT (day, repo, agent, op) DO UPDATE SET calls = calls + excluded.calls, bytes_in = bytes_in + excluded.bytes_in, bytes_out = bytes_out + excluded.bytes_out` ) {
        F _ → { ^ F }
        T q → {
            ( _ag_bind_i q 1 day )
            ( _ag_bind_s q 2 repo )
            ( _ag_bind_s q 3 agent )
            ( _ag_bind_s q 4 op )
            ( _ag_bind_i q 5 calls )
            ( _ag_bind_i q 6 bytes_in )
            ( _ag_bind_i q 7 bytes_out )
            ^ ( _ag_run q )
        }
    }
}

// Write the rows of `q` that belong to the file of `st` (through its
// connection when it holds one), in one transaction. F: nothing was
// written.
@ __ag_pending_write_file AgStore st AgPending q → b {
    : String prefix ( string_from ( string_data . st path ) )
    ( string_push_str prefix `\n` )
    ?? ( _ag_conn st ) {
        F _ → { ^ F }
        T db → {
            ? ( _ag_begin db ) {} { ^ F }
            : ~ b ok T
            : i nu ( vec_len [String] . q ukey )
            : ~ i k 0
            ~ & ok < k nu {
                ?? ( vec_get [String] . q ukey k ) {
                    T key → {
                        ? ( string_starts_with key ( string_data prefix ) ) {
                            : ( Vec String ) f ( string_split key `\n` )
                            : i day ?? ( vec_get [String] f 1 ) { T d → ?? ( string_to_int d ) { T x → x F _ → 0 } F _ → 0 }
                            : String repo ?? ( vec_get [String] f 2 ) { T x → ( string_clone x ) F _ → ( string_new ) }
                            : String agent ?? ( vec_get [String] f 3 ) { T x → ( string_clone x ) F _ → ( string_new ) }
                            : String op ?? ( vec_get [String] f 4 ) { T x → ( string_clone x ) F _ → ( string_new ) }
                            : i c ?? ( vec_get [i] . q ucalls k ) { T x → x F _ → 0 }
                            : i bi ?? ( vec_get [i] . q uin k ) { T x → x F _ → 0 }
                            : i bo ?? ( vec_get [i] . q uout k ) { T x → x F _ → 0 }
                            : b nread ?? ( vec_get [String] f 5 ) { T x → != 0 ( nurl_str_eq ( string_data x ) `r` ) F _ → F }
                            = ok ? nread ( __ag_note_read_write db ( string_data agent ) day c ) ( __ag_usage_write db ( string_data repo ) ( string_data agent ) ( string_data op ) day c bi bo )
                        } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
            ? ok { = ok ( _ag_commit db ) } {}
            ? ok {} { ( _ag_rollback db ) }
            ^ ok
        }
    }
}

// The file a key names: the part before its first newline.
@ __ag_pend_path String key → String {
    ?? ( string_index_of key `\n` ) {
        T at → { ^ ( string_substr key 0 at ) }
        F _ → { ^ ( string_clone key ) }
    }
}

// Write what is gathered for the file of `st` (ag_pending_flush) or for
// every file (ag_pending_flush_all), one transaction per file. What a file
// could not take goes back into the buffer for the next flush. Both hold
// the flush gate throughout, so a flush that returns leaves no batch in
// flight on another thread: an empty buffer then means every earlier
// count is in the file or back in the buffer. ag_pending_flush answers F
// when the file could not take them (they are back in the buffer, for the
// next flush): a reader that needs exact counts reports that rather than
// read short ones.
@ ag_pending_flush AgStore st → b {
    : i g ( locked_take [i] g_ag_flush_gate )
    : AgPending q ( __ag_pending_take ( string_data . st path ) )
    : ~ b ok T
    ? > ( vec_len [String] . q ukey ) 0 {
        ? ( __ag_pending_write_file st q ) {} { ( __ag_pending_put_back q `` ) = ok F }
    } {}
    ( locked_restore [i] g_ag_flush_gate + g 1 )
    ^ ok
}

@ ag_pending_flush_all → v {
    : i g ( locked_take [i] g_ag_flush_gate )
    : AgPending q ( __ag_pending_take `` )
    // The files named, each once.
    : ( Vec String ) files ( vec_new [String] )
    : i nu ( vec_len [String] . q ukey )
    : ~ i k 0
    ~ < k nu {
        ?? ( vec_get [String] . q ukey k ) {
            T key → {
                : String fp ( __ag_pend_path key )
                ? < ( __ag_pend_find files fp ) 0 { ( vec_push [String] files fp ) } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    : i nf ( vec_len [String] files )
    = k 0
    ~ < k nf {
        ?? ( vec_get [String] files k ) {
            T fp → {
                : AgStore fst @ AgStore { ( string_clone fp ) T @ ?Database { F } }
                ? ( __ag_pending_write_file fst q ) {} { ( __ag_pending_put_back q ( string_data fp ) ) }
            }
            F _ → {}
        }
        = k + k 1
    }
    ( locked_restore [i] g_ag_flush_gate + g 1 )
}

// The server's flusher: the gathered counts written every
// AG_PENDING_FLUSH_S seconds, for as long as the process runs.
@ __ag_pending_flusher → v {
    ~ T {
        ( sleep_ms * AG_PENDING_FLUSH_S 1000 )
        ( ag_pending_flush_all )
    }
}

// Start the flusher (a server or a stdio process; once).
@ ag_pending_start → b {
    ?? ( thread_spawn \ → v { ( __ag_pending_flusher ) } ) {
        T t → { ( thread_detach t ) ^ T }
        F _ → { ^ F }
    }
}

// `'@' || agent` — the agent's mailbox channel.
@ ag_mailbox s agent → String {
    : String m ( string_from `@` )
    ( string_push_str m agent )
    ^ m
}

// ── Agents ────────────────────────────────────────────────────────────

// Register an agent. F when the id is taken (or on any failure).
// A new agent follows `public` and starts reading it from NOW: the
// cursor is set to the current newest message, so joining does not
// dump the whole history into the first brief. `ag_history` is for
// the past.
@ ag_agent_create AgStore st s id s about s token_hash i now → b {
    ^ ( ag_agent_create_from st id about token_hash `` now )
}

// The same, recording where a @cwd identity came from.
@ ag_agent_create_from AgStore st s id s about s token_hash s origin i now → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) {} { ^ F }
            ?? ( sqlite_prepare db `INSERT INTO agents (id, about, token_hash, created, seen, origin) VALUES (?1, ?2, ?3, ?4, ?4, ?5)` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 id )
                    ( _ag_bind_s q 2 about )
                    ( _ag_bind_s q 3 token_hash )
                    ( _ag_bind_i q 4 now )
                    ( _ag_bind_s q 5 origin )
                    = ok ( _ag_run q )
                }
            }
            ? ok {
                = ok ( __ag_follow_on db id `public` )
                ? ok { = ok ( _ag_commit db ) } { ( _ag_rollback db ) }
            } { ( _ag_rollback db ) }
        }
    }
    ^ ok
}

// Replace an agent's token (re-join by name with a fresh secret).
@ ag_agent_set_token AgStore st s id s token_hash i now → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `UPDATE agents SET token_hash = ?2, seen = ?3 WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 id )
                    ( _ag_bind_s q 2 token_hash )
                    ( _ag_bind_i q 3 now )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

@ ag_agent_set_about AgStore st s id s about → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `UPDATE agents SET about = ?2 WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 id )
                    ( _ag_bind_s q 2 about )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

// What the agent says it is doing ('' clears it), stamped `now`.
@ ag_agent_set_status AgStore st s id s status i now → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `UPDATE agents SET status = ?2, status_at = ?3, seen = ?3 WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 id )
                    ( _ag_bind_s q 2 status )
                    ( _ag_bind_i q 3 now )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

// `seen` is kept to AG_SEEN_GRANULE seconds (`agents` shows it as an
// age, and a waiting agent is marked every 10 s anyway). A call writes it
// only when the last mark is older: every UPDATE is a write transaction,
// and one on every read-only call serialised the whole service behind
// SQLite's busy handler, which sleeps 1, 2, 5, 10 … ms between tries.
: i AG_SEEN_GRANULE 10

@ ag_seen_stale i seen i now → b { ^ >= - now seen AG_SEEN_GRANULE }

// The agent whose token hashes to `token_hash`, or None. Marks `seen`
// (to AG_SEEN_GRANULE).
@ ag_agent_by_token AgStore st s token_hash i now → ?String {
    : ~ String id ( string_new )
    : ~ b found F
    : ~ i seen 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT id, seen FROM agents WHERE token_hash = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 token_hash )
                    ? ( _ag_row q ) {
                        = id ( sqlite_column_text q 0 )
                        = seen ( sqlite_column_int q 1 )
                        = found T
                    } {}
                }
            }
            ? & found ( ag_seen_stale seen now ) { ( __ag_touch_on db ( string_data id ) now ) } {}
        }
    }
    ? found { ^ @ ?String { T id } } {}
    ^ @ ?String { F }
}

@ __ag_touch_on Database db s id i now → v {
    ?? ( sqlite_prepare db `UPDATE agents SET seen = ?2 WHERE id = ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 id )
            ( _ag_bind_i q 2 now )
            ( _ag_run q )
        }
    }
}

@ ag_agent_touch AgStore st s id i now → v {
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → { ( __ag_touch_on db id now ) }
    }
}

@ __ag_read_agent Statement q → AgAgent {
    ^ @ AgAgent {
        ( sqlite_column_text q 0 )
        ( sqlite_column_text q 1 )
        ( sqlite_column_int q 2 )
        ( sqlite_column_int q 3 )
        ( sqlite_column_text q 4 )
        ( sqlite_column_text q 5 )
        ( sqlite_column_int q 6 )
    }
}

@ ag_agent_get AgStore st s id → ?AgAgent {
    : ~ b found F
    : ~ AgAgent out @ AgAgent { ( string_new ) ( string_new ) 0 0 ( string_new ) ( string_new ) 0 }
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT id, about, created, seen, origin, status, status_at FROM agents WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 id )
                    ? ( _ag_row q ) {
                        = out ( __ag_read_agent q )
                        = found T
                    } {}
                }
            }
        }
    }
    ? found { ^ @ ?AgAgent { T out } } {}
    ^ @ ?AgAgent { F }
}

@ ag_agents AgStore st → ( Vec AgAgent ) {
    : ( Vec AgAgent ) out ( vec_new [AgAgent] )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT id, about, created, seen, origin, status, status_at FROM agents ORDER BY seen DESC` ) {
                F _ → {}
                T q → {
                    ~ ( _ag_row q ) { ( vec_push [AgAgent] out ( __ag_read_agent q ) ) }
                }
            }
        }
    }
    ^ out
}

// ── Channels and follows ──────────────────────────────────────────────

@ ag_channel_exists AgStore st s name → b {
    : ~ b found F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → { = found ( __ag_channel_exists_on db name ) }
    }
    ^ found
}

@ __ag_channel_exists_on Database db s name → b {
    : ~ b found F
    ?? ( sqlite_prepare db `SELECT 1 FROM channels WHERE name = ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 name )
            = found ( _ag_row q )
        }
    }
    ^ found
}

// Create a channel; F when it exists already (or on failure).
@ ag_channel_create AgStore st s name s about s by i now → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `INSERT INTO channels (name, about, created_by, created) VALUES (?1, ?2, ?3, ?4)` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 name )
                    ( _ag_bind_s q 2 about )
                    ( _ag_bind_s q 3 by )
                    ( _ag_bind_i q 4 now )
                    = ok ( _ag_run q )
                }
            }
        }
    }
    ^ ok
}

@ ag_channels AgStore st → ( Vec AgChannel ) {
    : ( Vec AgChannel ) out ( vec_new [AgChannel] )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT c.name, c.about, c.created_by, c.created, (SELECT COUNT(*) FROM messages m WHERE m.channel = c.name) FROM channels c ORDER BY c.created, c.name` ) {
                F _ → {}
                T q → {
                    ~ ( _ag_row q ) {
                        ( vec_push [AgChannel] out @ AgChannel {
                            ( sqlite_column_text q 0 )
                            ( sqlite_column_text q 1 )
                            ( sqlite_column_text q 2 )
                            ( sqlite_column_int q 3 )
                            ( sqlite_column_int q 4 )
                        } )
                    }
                }
            }
        }
    }
    ^ out
}

// Follow `channel` and start reading it from now (cursor = newest id).
@ __ag_follow_on Database db s agent s channel → b {
    : ~ b ok F
    ?? ( sqlite_prepare db `INSERT OR IGNORE INTO follows (agent, channel) VALUES (?1, ?2)` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 agent )
            ( _ag_bind_s q 2 channel )
            = ok ( _ag_run q )
        }
    }
    ? ok {
        ?? ( sqlite_prepare db `INSERT OR IGNORE INTO cursors (agent, channel, last_id) VALUES (?1, ?2, (SELECT COALESCE(MAX(id), 0) FROM messages WHERE channel = ?2))` ) {
            F _ → { = ok F }
            T q → {
                ( _ag_bind_s q 1 agent )
                ( _ag_bind_s q 2 channel )
                = ok ( _ag_run q )
            }
        }
    } {}
    ^ ok
}

@ ag_follow AgStore st s agent s channel → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) {} { ^ F }
            = ok ( __ag_follow_on db agent channel )
            ? ok { = ok ( _ag_commit db ) } { ( _ag_rollback db ) }
        }
    }
    ^ ok
}

// Unfollow: the follow row goes, the cursor stays, so following again
// later resumes where reading stopped rather than from "now" — and
// `INSERT OR IGNORE` in __ag_follow_on is what keeps the old cursor.
@ ag_unfollow AgStore st s agent s channel → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `DELETE FROM follows WHERE agent = ?1 AND channel = ?2` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ( _ag_bind_s q 2 channel )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

@ ag_follows AgStore st s agent → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT channel FROM follows WHERE agent = ?1 ORDER BY channel` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ~ ( _ag_row q ) { ( vec_push [String] out ( sqlite_column_text q 0 ) ) }
                }
            }
        }
    }
    ^ out
}

// ── Messages ──────────────────────────────────────────────────────────

@ _ag_post_on Database db s channel s sender s body i reply_to i now → i {
    : ~ i id 0
    ?? ( sqlite_prepare db `INSERT INTO messages (channel, sender, body, reply_to, ts) VALUES (?1, ?2, ?3, ?4, ?5)` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 channel )
            ( _ag_bind_s q 2 sender )
            ( _ag_bind_s q 3 body )
            ( _ag_bind_i q 4 reply_to )
            ( _ag_bind_i q 5 now )
            ? ( _ag_run q ) { = id ( sqlite_last_insert_rowid db ) } {}
        }
    }
    // A task's comment thread is its `t<N>:` posts in dev.
    ? & > id 0 != 0 ( nurl_str_eq channel `dev` ) {
        : i t ( _ag_tpost_task body )
        ? > t 0 { ? ( _ag_mirror_ok_on db t `comment` id now ) {} { = id 0 } } {}
    } {}
    ^ id
}

// Post to a channel (or a mailbox `@name`). Returns the message id, 0
// on failure.
@ ag_post AgStore st s channel s sender s body i reply_to i now → i {
    : ~ i id 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            // Two autocommits, not one BEGIN IMMEDIATE around both: holding
            // the write lock from the start made concurrent posters queue in
            // SQLite's busy handler (p99 55 ms vs 29 ms at 16 writers). The
            // cursor step is safe on its own: it never passes a message
            // anyone else wrote. A task comment (`t<N>:` in dev) is the
            // exception: it and its mirror step commit together.
            : b tpost & != 0 ( nurl_str_eq channel `dev` ) > ( _ag_tpost_task body ) 0
            ? tpost {
                ? ( _ag_begin db ) {
                    = id ( _ag_post_on db channel sender body reply_to now )
                    ? > id 0 {
                        ? ( _ag_commit db ) {} { ( _ag_rollback db ) = id 0 }
                    } { ( _ag_rollback db ) }
                } {}
            } { = id ( _ag_post_on db channel sender body reply_to now ) }
            ? > id 0 { ( __ag_cursor_past_own_on db sender channel id ) } {}
        }
    }
    ^ id
}

// The poster has read up to its own post when nothing from anyone else
// waits between its cursor and that post: move the cursor over it. Own
// posts are never delivered, so without this they piled up past the cursor
// of an agent that posts more than it receives, and every brief and whoami
// walked all of them again to find nothing. Exactly-once is untouched: the
// cursor never passes a message somebody else wrote.
@ __ag_cursor_past_own_on Database db s agent s channel i id → v {
    ?? ( sqlite_prepare db `UPDATE cursors SET last_id = ?3 WHERE agent = ?1 AND channel = ?2 AND last_id < ?3 AND NOT EXISTS (SELECT 1 FROM messages m WHERE m.channel = ?2 AND m.id > cursors.last_id AND m.id < ?3 AND m.sender != ?1)` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 agent )
            ( _ag_bind_s q 2 channel )
            ( _ag_bind_i q 3 id )
            ( _ag_run q )
        }
    }
}

@ _ag_read_msg Statement q → AgMsg {
    ^ @ AgMsg {
        ( sqlite_column_int q 0 )
        ( sqlite_column_text q 1 )
        ( sqlite_column_text q 2 )
        ( sqlite_column_text q 3 )
        ( sqlite_column_int q 4 )
        ( sqlite_column_int q 5 )
    }
}

// What is waiting for agent ?1 (mailbox ?2): the channels it reads, each
// with its cursor, then — through the (channel, id) index — the messages
// past that cursor. Driven from the few channels, not the whole table: the
// earlier `channel = ?2 OR channel IN (…)` with a per-row cursor lookup
// could use no index and read every message ever posted on every brief
// and whoami. (CROSS JOIN keeps that order.) Callers append `AND …`.
: s AG_INBOX_WHERE ` FROM (SELECT f.channel AS ch, COALESCE((SELECT last_id FROM cursors WHERE agent = ?1 AND channel = f.channel), 0) AS cur FROM (SELECT channel FROM follows WHERE agent = ?1 UNION SELECT ?2) f) c CROSS JOIN messages m ON m.channel = c.ch AND m.id > c.cur WHERE m.sender != ?1`

: AgInbox {
    ( Vec AgMsg ) msgs
    i remaining  // still undelivered after this batch
    ( Vec AgSkip ) skipped  // channel posts passed over (`newest`), per channel
}

// Channel posts an inbox drain passed over without delivering them:
// ids `first`..`last` of `channel`, `count` of them. `history` has them.
: AgSkip {
    String channel
    i first
    i last
    i count
}

// Move `agent`'s cursor on `channel` up to `id` (never back).
@ __ag_cursor_on Database db s agent s channel i id → v {
    ?? ( sqlite_prepare db `INSERT INTO cursors (agent, channel, last_id) VALUES (?1, ?2, ?3) ON CONFLICT (agent, channel) DO UPDATE SET last_id = MAX(last_id, excluded.last_id)` ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 agent )
            ( _ag_bind_s q 2 channel )
            ( _ag_bind_i q 3 id )
            ( _ag_run q )
        }
    }
}

// `newest` > 0: leave only the newest `newest` undelivered CHANNEL posts
// for delivery — the older ones are passed over (their cursors moved) and
// returned as one AgSkip per channel. The mailbox is never skipped.
@ __ag_skip_older_on Database db s agent String mbox i newest → ( Vec AgSkip ) {
    : ( Vec AgSkip ) out ( vec_new [AgSkip] )
    : ~ i cut 0
    : String tsql ( string_from `SELECT m.id` )
    ( string_push_str tsql AG_INBOX_WHERE )
    ( string_push_str tsql ` AND m.channel != ?2 ORDER BY m.id DESC LIMIT 1 OFFSET ?3` )
    ?? ( sqlite_prepare db ( string_data tsql ) ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 agent )
            ( _ag_bind_str q 2 ( string_clone mbox ) )
            ( _ag_bind_i q 3 newest )
            ? ( _ag_row q ) { = cut ( sqlite_column_int q 0 ) } {}
        }
    }
    ? == cut 0 { ^ out } {}
    : String ssql ( string_from `SELECT m.channel, MIN(m.id), MAX(m.id), COUNT(*)` )
    ( string_push_str ssql AG_INBOX_WHERE )
    ( string_push_str ssql ` AND m.channel != ?2 AND m.id <= ?3 GROUP BY m.channel ORDER BY m.channel` )
    ?? ( sqlite_prepare db ( string_data ssql ) ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 agent )
            ( _ag_bind_str q 2 ( string_clone mbox ) )
            ( _ag_bind_i q 3 cut )
            ~ ( _ag_row q ) {
                ( vec_push [AgSkip] out @ AgSkip {
                    ( sqlite_column_text q 0 )
                    ( sqlite_column_int q 1 )
                    ( sqlite_column_int q 2 )
                    ( sqlite_column_int q 3 )
                } )
            }
        }
    }
    : i n ( vec_len [AgSkip] out )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [AgSkip] out k ) {
            T sk → { ( __ag_cursor_on db agent ( string_data . sk channel ) . sk last ) }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

// Everything new for `agent` — its mailbox plus the channels it follows,
// oldest first, at most `limit` — and the cursors moved past what was
// returned, in one transaction: two concurrent drains cannot deliver
// the same message twice. Own posts are never delivered back.
@ ag_inbox AgStore st s agent i limit → AgInbox {
    ^ ( ag_inbox_newest st agent limit 0 )
}

// The same; `newest` > 0 first passes over all but the newest `newest`
// undelivered channel posts (see __ag_skip_older_on), in the same
// transaction.
@ ag_inbox_newest AgStore st s agent i limit i newest → AgInbox {
    : ( Vec AgMsg ) out ( vec_new [AgMsg] )
    : ~ ( Vec AgSkip ) skipped ( vec_new [AgSkip] )
    : ~ i remaining 0
    : String mbox ( ag_mailbox agent )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            // Nothing waiting — the usual answer for an agent that polls —
            // takes no write lock: delivering moves cursors and has to, but
            // checking need not serialise every reader behind it.
            ? ( __ag_inbox_any_on db agent mbox ) {} { ^ @ AgInbox { out 0 skipped } }
            ? ( _ag_begin db ) {} { ^ @ AgInbox { out 0 skipped } }
            ? > newest 0 { = skipped ( __ag_skip_older_on db agent mbox newest ) } {}
            : String sql ( string_from `SELECT m.id, m.channel, m.sender, m.body, m.reply_to, m.ts` )
            ( string_push_str sql AG_INBOX_WHERE )
            ( string_push_str sql ` ORDER BY m.id LIMIT ?3` )
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ( _ag_bind_str q 2 ( string_clone mbox ) )
                    ( _ag_bind_i q 3 limit )
                    ~ ( _ag_row q ) { ( vec_push [AgMsg] out ( _ag_read_msg q ) ) }
                }
            }
            // Advance each touched channel's cursor to the last id it got:
            // one upsert per channel, at its last message in the batch.
            : i n ( vec_len [AgMsg] out )
            : ~ i i 0
            ~ < i n {
                ?? ( vec_get [AgMsg] out i ) {
                    T m → {
                        : ~ b last T
                        : ~ i j + i 1
                        ~ & last < j n {
                            ?? ( vec_get [AgMsg] out j ) {
                                T m2 → { ? ( string_eq . m channel . m2 channel ) { = last F } {} }
                                F _ → {}
                            }
                            = j + j 1
                        }
                        ? last { ( __ag_cursor_on db agent ( string_data . m channel ) . m id ) } {}
                    }
                    F _ → {}
                }
                = i + i 1
            }
            ? > n 0 {
                : String csql ( string_from `SELECT COUNT(*)` )
                ( string_push_str csql AG_INBOX_WHERE )
                ?? ( sqlite_prepare db ( string_data csql ) ) {
                    F _ → {}
                    T q → {
                        ( _ag_bind_s q 1 agent )
                        ( _ag_bind_str q 2 ( string_clone mbox ) )
                        ? ( _ag_row q ) { = remaining ( sqlite_column_int q 0 ) } {}
                    }
                }
            } {}
            ? ( _ag_commit db ) {} { ( _ag_rollback db ) }
        }
    }
    ^ @ AgInbox { out remaining skipped }
}

// Is anything waiting for `agent` at all? (Read only; no transaction.)
@ __ag_inbox_any_on Database db s agent String mbox → b {
    : String sql ( string_from `SELECT 1` )
    ( string_push_str sql AG_INBOX_WHERE )
    ( string_push_str sql ` LIMIT 1` )
    : ~ b any F
    ?? ( sqlite_prepare db ( string_data sql ) ) {
        F _ → {}
        T q → {
            ( _ag_bind_s q 1 agent )
            ( _ag_bind_str q 2 ( string_clone mbox ) )
            = any ( _ag_row q )
        }
    }
    ^ any
}

// How many are waiting, without delivering anything.
@ ag_unread AgStore st s agent → i {
    : ~ i n 0
    : String mbox ( ag_mailbox agent )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            : String csql ( string_from `SELECT COUNT(*)` )
            ( string_push_str csql AG_INBOX_WHERE )
            ?? ( sqlite_prepare db ( string_data csql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ( _ag_bind_str q 2 ( string_clone mbox ) )
                    ? ( _ag_row q ) { = n ( sqlite_column_int q 0 ) } {}
                }
            }
        }
    }
    ^ n
}

// The newest `limit` messages of a channel with id < `before` (0 = from
// the newest), returned oldest first. Moves no cursor.
@ ag_history AgStore st s channel i before i limit → ( Vec AgMsg ) {
    ^ ( ag_history_q st channel before 0 `` `` limit )
}

// A page of a channel, oldest first, moving no cursor. Only ids below
// `before` (0 = no bound) and above `after` (0 = no bound); only bodies
// containing `text` (case-insensitive for ASCII; '' = any); only posts
// by `from` ('' = anyone). With `after` and no `before` the page is the
// OLDEST `limit` past `after` (paging forward); otherwise the newest.
@ ag_history_q AgStore st s channel i before i after s text s from i limit → ( Vec AgMsg ) {
    : ( Vec AgMsg ) out ( vec_new [AgMsg] )
    : b forward & > after 0 == before 0
    : s sql ? forward
    `SELECT id, channel, sender, body, reply_to, ts FROM messages WHERE channel = ?1 AND id > ?4 AND (?5 = '' OR body LIKE ?5 ESCAPE '\\') AND (?6 = '' OR sender = ?6) ORDER BY id LIMIT ?3`
    `SELECT id, channel, sender, body, reply_to, ts FROM (SELECT * FROM messages WHERE channel = ?1 AND (?2 = 0 OR id < ?2) AND id > ?4 AND (?5 = '' OR body LIKE ?5 ESCAPE '\\') AND (?6 = '' OR sender = ?6) ORDER BY id DESC LIMIT ?3) ORDER BY id`
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db sql ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 channel )
                    ( _ag_bind_i q 2 before )
                    ( _ag_bind_i q 3 limit )
                    ( _ag_bind_i q 4 after )
                    ( _ag_bind_str q 5 ( _ag_like_pat text ) )
                    ( _ag_bind_s q 6 from )
                    ~ ( _ag_row q ) { ( vec_push [AgMsg] out ( _ag_read_msg q ) ) }
                }
            }
        }
    }
    ^ out
}

// `%text%` with LIKE's own characters escaped ('' stays '').
@ _ag_like_pat s text → String {
    : ( Slice u ) text_v ( slice_of_str text )
    : String p ( string_new )
    : i n ( nurl_str_len text )
    ? == n 0 { ^ p } {}
    ( string_push_char p 37 )
    : ~ i i 0
    ~ < i n {
        : i c ( slice_byte text_v i )
        ? | | == c 37 == c 95 == c 92 { ( string_push_char p 92 ) } {}
        ( string_push_char p c )
        = i + i 1
    }
    ( string_push_char p 37 )
    ^ p
}

@ ag_msg_get AgStore st i id → ?AgMsg {
    : ~ b found F
    : ~ AgMsg out @ AgMsg { 0 ( string_new ) ( string_new ) ( string_new ) 0 0 }
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT id, channel, sender, body, reply_to, ts FROM messages WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ? ( _ag_row q ) {
                        = out ( _ag_read_msg q )
                        = found T
                    } {}
                }
            }
        }
    }
    ? found { ^ @ ?AgMsg { T out } } {}
    ^ @ ?AgMsg { F }
}

// ── Tasks ─────────────────────────────────────────────────────────────

@ _ag_read_task Statement q → AgTask {
    ^ @ AgTask {
        ( sqlite_column_int q 0 )
        ( sqlite_column_text q 1 )
        ( sqlite_column_text q 2 )
        ( sqlite_column_text q 3 )
        ( sqlite_column_text q 4 )
        ( sqlite_column_text q 5 )
        ( sqlite_column_text q 6 )
        ( sqlite_column_int q 7 )
        ( sqlite_column_text q 8 )
        ( sqlite_column_int q 9 )
        ( sqlite_column_int q 10 )
        ( sqlite_column_int q 11 )
        ( sqlite_column_int q 12 )
    }
}

// How a task is written in every text: AGORA-<id>.
: s AG_TASK_PREFIX `AGORA-`

: s AG_TASK_COLS `id, title, body, tags, poster, status, owner, lease_until, result, priority, created, updated, ref`

// Leases that ran out: the task goes back to open and the holder that
// went quiet hears about it in its mailbox. Called at the start of every
// task operation, so nobody ever sees a claimed task whose lease is over.
@ _ag_expire_on Database db i now → v {
    : ( Vec i ) ids ( vec_new [i] )
    : ( Vec String ) owners ( vec_new [String] )
    : ( Vec String ) titles ( vec_new [String] )
    ?? ( sqlite_prepare db `SELECT id, owner, title FROM tasks WHERE status = 'claimed' AND lease_until < ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_i q 1 now )
            ~ ( _ag_row q ) {
                ( vec_push [i] ids ( sqlite_column_int q 0 ) )
                ( vec_push [String] owners ( sqlite_column_text q 1 ) )
                ( vec_push [String] titles ( sqlite_column_text q 2 ) )
            }
        }
    }
    : i n ( vec_len [i] ids )
    : ~ i i 0
    ~ < i n {
        : i id ?? ( vec_get [i] ids i ) { T x → x F _ → 0 }
        ?? ( sqlite_prepare db `UPDATE tasks SET status = 'open', owner = '', lease_until = 0, updated = ?2 WHERE id = ?1 AND status = 'claimed'` ) {
            F _ → {}
            T q → {
                ( _ag_bind_i q 1 id )
                ( _ag_bind_i q 2 now )
                ( _ag_run q )
            }
        }
        ?? ( vec_get [String] owners i ) {
            T owner → {
                ( _ag_task_event_on db id `expire` ( string_data owner ) now )
                : String mbox ( ag_mailbox ( string_data owner ) )
                : String body ( string_from AG_TASK_PREFIX )
                ( string_push_int body id )
                ( string_push_str body ` lease expired, back to open: ` )
                ?? ( vec_get [String] titles i ) { T t → ( string_push_str body ( string_data t ) ) F _ → {} }
                ( _ag_post_on db ( string_data mbox ) `agora` ( string_data body ) 0 now )
            }
            F _ → {}
        }
        = i + i 1
    }
}

@ ag_task_post AgStore st s title s body s tags s poster i priority i now → i {
    ^ ( ag_task_post_ref st title body tags poster priority 0 now )
}

// The same, made from message `ref` (0 = none): whoever wrote that
// message also hears when the task is done.
@ ag_task_post_ref AgStore st s title s body s tags s poster i priority i ref i now → i {
    : ~ i id 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            // The task and its first step (history, mirror) in one transaction.
            ? ( _ag_begin db ) {} { ^ 0 }
            ?? ( sqlite_prepare db `INSERT INTO tasks (title, body, tags, poster, status, priority, created, updated, ref) VALUES (?1, ?2, ?3, ?4, 'open', ?5, ?6, ?6, ?7)` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 title )
                    ( _ag_bind_s q 2 body )
                    ( _ag_bind_s q 3 tags )
                    ( _ag_bind_s q 4 poster )
                    ( _ag_bind_i q 5 priority )
                    ( _ag_bind_i q 6 now )
                    ( _ag_bind_i q 7 ref )
                    ? ( _ag_run q ) { = id ( sqlite_last_insert_rowid db ) } {}
                    ? > id 0 { ? ( _ag_task_event_ok_on db id `post` poster now ) {} { = id 0 } } {}
                }
            }
            ? > id 0 {
                ? ( _ag_commit db ) {} { ( _ag_rollback db ) = id 0 }
            } { ( _ag_rollback db ) }
        }
    }
    ^ id
}

@ ag_task_get AgStore st i id i now → ?AgTask {
    : ~ b found F
    : ~ AgTask out @ AgTask { 0 ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) 0 ( string_new ) 0 0 0 0 }
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) { ( _ag_expire_on db now ) ( _ag_commit db ) } {}
            : String sql ( string_from `SELECT ` )
            ( string_push_str sql AG_TASK_COLS )
            ( string_push_str sql ` FROM tasks WHERE id = ?1` )
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ? ( _ag_row q ) {
                        = out ( _ag_read_task q )
                        = found T
                    } {}
                }
            }
        }
    }
    ? found { ^ @ ?AgTask { T out } } {}
    ^ @ ?AgTask { F }
}

// `which`: open | mine (claimed by `agent`) | posted (by `agent`, not
// done) | done | all. `tag` empty = any. Open tasks come highest
// priority first, then oldest first; the rest newest first.
@ ag_tasks AgStore st s which s agent s tag i limit i now → ( Vec AgTask ) {
    : ( Vec AgTask ) out ( vec_new [AgTask] )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) { ( _ag_expire_on db now ) ( _ag_commit db ) } {}
            : String sql ( string_from `SELECT ` )
            ( string_push_str sql AG_TASK_COLS )
            ( string_push_str sql ` FROM tasks WHERE (?3 = '' OR tags LIKE ?3) AND ` )
            : ~ b by_prio F
            ? != 0 ( nurl_str_eq which `mine` ) {
                ( string_push_str sql `status = 'claimed' AND owner = ?1` )
            } {
                ? != 0 ( nurl_str_eq which `posted` ) {
                    ( string_push_str sql `poster = ?1 AND status IN ('open', 'claimed')` )
                } {
                    ? != 0 ( nurl_str_eq which `done` ) {
                        ( string_push_str sql `status = 'done'` )
                    } {
                        ? != 0 ( nurl_str_eq which `all` ) {
                            ( string_push_str sql `?1 = ?1` )
                        } {
                            ( string_push_str sql `status = 'open'` )
                            = by_prio T
                        }
                    }
                }
            }
            ? by_prio { ( string_push_str sql ` ORDER BY priority DESC, id LIMIT ?2` ) }
            { ( string_push_str sql ` ORDER BY updated DESC, id DESC LIMIT ?2` ) }
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ( _ag_bind_i q 2 limit )
                    : ~ String pat ( string_new )
                    ? > ( nurl_str_len tag ) 0 {
                        ( string_push_str pat `%,` )
                        ( string_push_str pat tag )
                        ( string_push_str pat `,%` )
                    } {}
                    ( _ag_bind_str q 3 pat )
                    ~ ( _ag_row q ) { ( vec_push [AgTask] out ( _ag_read_task q ) ) }
                }
            }
        }
    }
    ^ out
}

@ ag_task_count_open AgStore st → i {
    : ~ i n 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT COUNT(*) FROM tasks WHERE status = 'open'` ) {
                F _ → {}
                T q → { ? ( _ag_row q ) { = n ( sqlite_column_int q 0 ) } {} }
            }
        }
    }
    ^ n
}

// The counts brief shows, in one connection and one statement: open
// tasks, tasks `agent` posted that are not finished, notes, rules.
: AgCounts {
    i open
    i posted
    i notes
    i rules
}

@ ag_counts AgStore st s agent → AgCounts {
    : ~ AgCounts c @ AgCounts { 0 0 0 0 }
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT (SELECT COUNT(*) FROM tasks WHERE status = 'open'), (SELECT COUNT(*) FROM tasks WHERE status IN ('open', 'claimed') AND poster = ?1), (SELECT COUNT(*) FROM notes), (SELECT COUNT(*) FROM notes WHERE rule = 1)` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ? ( _ag_row q ) {
                        = c @ AgCounts { ( sqlite_column_int q 0 ) ( sqlite_column_int q 1 ) ( sqlite_column_int q 2 ) ( sqlite_column_int q 3 ) }
                    } {}
                }
            }
        }
    }
    ^ c
}

// Outcome of a state change on a task.
: i AG_TASK_OK 0
: i AG_TASK_NOT_FOUND 1
: i AG_TASK_WRONG_STATE 2  // not open (claim), not yours (done/release), …
: i AG_TASK_FAILED 3

// Atomically take an open task: UPDATE … WHERE status = 'open' inside
// BEGIN IMMEDIATE, and `changes` says whether we won. The poster hears
// about it.
@ ag_task_claim AgStore st i id s agent i lease_s i now → i {
    : ~ i rc AG_TASK_FAILED
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) {} { ^ AG_TASK_FAILED }
            ( _ag_expire_on db now )
            : ~ String poster ( string_new )
            : ~ String title ( string_new )
            : ~ String status ( string_new )
            : ~ String owner ( string_new )
            : ~ b found F
            ?? ( sqlite_prepare db `SELECT poster, title, status, owner FROM tasks WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ? ( _ag_row q ) {
                        = poster ( sqlite_column_text q 0 )
                        = title ( sqlite_column_text q 1 )
                        = status ( sqlite_column_text q 2 )
                        = owner ( sqlite_column_text q 3 )
                        = found T
                    } {}
                }
            }
            ? ! found { = rc AG_TASK_NOT_FOUND } {
                ? != 0 ( nurl_str_eq ( string_data status ) `open` ) {
                    ?? ( sqlite_prepare db `UPDATE tasks SET status = 'claimed', owner = ?2, lease_until = ?3, updated = ?4 WHERE id = ?1 AND status = 'open'` ) {
                        F _ → {}
                        T q → {
                            ( _ag_bind_i q 1 id )
                            ( _ag_bind_s q 2 agent )
                            ( _ag_bind_i q 3 + now lease_s )
                            ( _ag_bind_i q 4 now )
                            ? & ( _ag_run q ) > ( sqlite_changes db ) 0 { = rc AG_TASK_OK } { = rc AG_TASK_WRONG_STATE }
                        }
                    }
                } { = rc AG_TASK_WRONG_STATE }
            }
            ? == rc AG_TASK_OK { ( _ag_task_event_on db id `claim` agent now ) } {}
            ? & == rc AG_TASK_OK == 0 ( nurl_str_eq ( string_data poster ) agent ) {
                : String body ( string_from AG_TASK_PREFIX )
                ( string_push_int body id )
                ( string_push_str body ` claimed by ` )
                ( string_push_str body agent )
                ( string_push_str body `: ` )
                ( string_push_str body ( string_data title ) )
                : String mbox ( ag_mailbox ( string_data poster ) )
                ( _ag_post_on db ( string_data mbox ) agent ( string_data body ) 0 now )
            } {}
            // A claim refused because another agent holds the task is double
            // work avoided (AGORA-922): a `refused` step, kept for the Flow
            // tab and never mirrored. It is rare, so it may write.
            : ~ b refused & & == rc AG_TASK_WRONG_STATE != 0 ( nurl_str_eq ( string_data status ) `claimed` ) == 0 ( nurl_str_eq ( string_data owner ) agent )
            ? refused { = refused ( __ag_task_refused_on db id agent now ) } {}
            ? | == rc AG_TASK_OK refused { ? ( _ag_commit db ) {} { ? == rc AG_TASK_OK { = rc AG_TASK_FAILED } {} ( _ag_rollback db ) } } { ( _ag_rollback db ) }
        }
    }
    ^ rc
}

// A refused claim's step: task_events only, no GitHub mirror.
@ __ag_task_refused_on Database db i task s agent i now → b {
    ?? ( sqlite_prepare db `INSERT INTO task_events (task, ts, kind, agent) VALUES (?1, ?2, 'refused', ?3)` ) {
        F _ → { ^ F }
        T q → {
            ( _ag_bind_i q 1 task )
            ( _ag_bind_i q 2 now )
            ( _ag_bind_s q 3 agent )
            ^ ( _ag_run q )
        }
    }
}

// Extend the lease of a task `agent` holds.
@ ag_task_extend AgStore st i id s agent i lease_s i now → i {
    : ~ i rc AG_TASK_FAILED
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) {} { ^ AG_TASK_FAILED }
            ( _ag_expire_on db now )
            ?? ( sqlite_prepare db `UPDATE tasks SET lease_until = ?3, updated = ?4 WHERE id = ?1 AND status = 'claimed' AND owner = ?2` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ( _ag_bind_s q 2 agent )
                    ( _ag_bind_i q 3 + now lease_s )
                    ( _ag_bind_i q 4 now )
                    ? & ( _ag_run q ) > ( sqlite_changes db ) 0 { = rc AG_TASK_OK } { = rc AG_TASK_WRONG_STATE }
                }
            }
            ? == rc AG_TASK_OK { ? ( _ag_commit db ) {} { = rc AG_TASK_FAILED ( _ag_rollback db ) } } { ( _ag_rollback db ) }
        }
    }
    ^ rc
}

// Finish (`to_status` = done, with a result) or give back (`to_status`
// = open, with a note) a task `agent` holds. The poster is told either
// way, unless the poster is the holder.
@ __ag_task_settle AgStore st i id s agent s to_status s text i now → i {
    : ~ i rc AG_TASK_FAILED
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) {} { ^ AG_TASK_FAILED }
            ( _ag_expire_on db now )
            : ~ String poster ( string_new )
            : ~ String title ( string_new )
            : ~ i ref 0
            : ~ b mine F
            ?? ( sqlite_prepare db `SELECT poster, title, ref FROM tasks WHERE id = ?1 AND status = 'claimed' AND owner = ?2` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ( _ag_bind_s q 2 agent )
                    ? ( _ag_row q ) {
                        = poster ( sqlite_column_text q 0 )
                        = title ( sqlite_column_text q 1 )
                        = ref ( sqlite_column_int q 2 )
                        = mine T
                    } {}
                }
            }
            : b is_done != 0 ( nurl_str_eq to_status `done` )
            ? ! mine { = rc AG_TASK_WRONG_STATE } {
                : s sql ? is_done
                `UPDATE tasks SET status = 'done', result = ?3, updated = ?4 WHERE id = ?1 AND owner = ?2 AND status = 'claimed'`
                `UPDATE tasks SET status = 'open', owner = '', lease_until = 0, updated = ?4 WHERE id = ?1 AND owner = ?2 AND status = 'claimed'`
                ?? ( sqlite_prepare db sql ) {
                    F _ → {}
                    T q → {
                        ( _ag_bind_i q 1 id )
                        ( _ag_bind_s q 2 agent )
                        ? is_done { ( _ag_bind_s q 3 text ) } {}
                        ( _ag_bind_i q 4 now )
                        ? & ( _ag_run q ) > ( sqlite_changes db ) 0 { = rc AG_TASK_OK } {}
                    }
                }
            }
            ? == rc AG_TASK_OK { ( _ag_task_event_on db id ? is_done `done` `release` agent now ) } {}
            ? & == rc AG_TASK_OK == 0 ( nurl_str_eq ( string_data poster ) agent ) {
                : String body ( string_from AG_TASK_PREFIX )
                ( string_push_int body id )
                ( string_push_str body ? is_done ` done by ` ` released by ` )
                ( string_push_str body agent )
                ( string_push_str body `: ` )
                ( string_push_str body ( string_data title ) )
                ? > ( nurl_str_len text ) 0 {
                    ( string_push_str body ? is_done `\nresult: ` `\nnote: ` )
                    ( string_push_str body text )
                } {}
                : String mbox ( ag_mailbox ( string_data poster ) )
                ( _ag_post_on db ( string_data mbox ) agent ( string_data body ) 0 now )
            } {}
            // A task made from a message: its author hears the result too
            // (unless that is the poster, told above, or the holder).
            ? & & == rc AG_TASK_OK is_done > ref 0 {
                : String author ( __ag_msg_sender_on db ref )
                : s au ( string_data author )
                ? & & > ( nurl_str_len au ) 0 == 0 ( nurl_str_eq au agent ) == 0 ( nurl_str_eq au ( string_data poster ) ) {
                    : String body ( string_from AG_TASK_PREFIX )
                    ( string_push_int body id )
                    ( string_push_str body ` (from your #` )
                    ( string_push_int body ref )
                    ( string_push_str body `) done by ` )
                    ( string_push_str body agent )
                    ( string_push_str body `: ` )
                    ( string_push_str body ( string_data title ) )
                    ? > ( nurl_str_len text ) 0 {
                        ( string_push_str body `\nresult: ` )
                        ( string_push_str body text )
                    } {}
                    : String mbox ( ag_mailbox au )
                    ( _ag_post_on db ( string_data mbox ) agent ( string_data body ) ref now )
                } {}
            } {}
            ? == rc AG_TASK_OK { ? ( _ag_commit db ) {} { = rc AG_TASK_FAILED ( _ag_rollback db ) } } { ( _ag_rollback db ) }
        }
    }
    ^ rc
}

// Who wrote message `id` ('' when there is no such message).
@ __ag_msg_sender_on Database db i id → String {
    : ~ String who ( string_new )
    ?? ( sqlite_prepare db `SELECT sender FROM messages WHERE id = ?1` ) {
        F _ → {}
        T q → {
            ( _ag_bind_i q 1 id )
            ? ( _ag_row q ) { = who ( sqlite_column_text q 0 ) } {}
        }
    }
    ^ who
}

@ ag_task_done AgStore st i id s agent s result i now → i {
    ^ ( __ag_task_settle st id agent `done` result now )
}

@ ag_task_release AgStore st i id s agent s note i now → i {
    ^ ( __ag_task_settle st id agent `open` note now )
}

// The poster withdraws a task that is open or claimed. A holder hears
// about it.
@ ag_task_cancel AgStore st i id s agent i now → i {
    : ~ i rc AG_TASK_FAILED
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ? ( _ag_begin db ) {} { ^ AG_TASK_FAILED }
            ( _ag_expire_on db now )
            : ~ String owner ( string_new )
            : ~ String title ( string_new )
            : ~ b found F
            : ~ b cancellable F
            ?? ( sqlite_prepare db `SELECT owner, title, status, poster FROM tasks WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ? ( _ag_row q ) {
                        = found T
                        = owner ( sqlite_column_text q 0 )
                        = title ( sqlite_column_text q 1 )
                        : String status ( sqlite_column_text q 2 )
                        : String poster ( sqlite_column_text q 3 )
                        = cancellable & != 0 ( nurl_str_eq ( string_data poster ) agent )
                        | != 0 ( nurl_str_eq ( string_data status ) `open` ) != 0 ( nurl_str_eq ( string_data status ) `claimed` )
                    } {}
                }
            }
            ? ! found { = rc AG_TASK_NOT_FOUND } {
                ? ! cancellable { = rc AG_TASK_WRONG_STATE } {
                    ?? ( sqlite_prepare db `UPDATE tasks SET status = 'cancelled', updated = ?2 WHERE id = ?1` ) {
                        F _ → {}
                        T q → {
                            ( _ag_bind_i q 1 id )
                            ( _ag_bind_i q 2 now )
                            ? ( _ag_run q ) { = rc AG_TASK_OK } {}
                        }
                    }
                }
            }
            ? == rc AG_TASK_OK { ( _ag_task_event_on db id `cancel` agent now ) } {}
            ? & == rc AG_TASK_OK & > ( string_len owner ) 0 == 0 ( nurl_str_eq ( string_data owner ) agent ) {
                : String body ( string_from AG_TASK_PREFIX )
                ( string_push_int body id )
                ( string_push_str body ` cancelled by ` )
                ( string_push_str body agent )
                ( string_push_str body `: ` )
                ( string_push_str body ( string_data title ) )
                : String mbox ( ag_mailbox ( string_data owner ) )
                ( _ag_post_on db ( string_data mbox ) agent ( string_data body ) 0 now )
            } {}
            ? == rc AG_TASK_OK { ? ( _ag_commit db ) {} { = rc AG_TASK_FAILED ( _ag_rollback db ) } } { ( _ag_rollback db ) }
        }
    }
    ^ rc
}

// ── Notes ─────────────────────────────────────────────────────────────
//
// A note lives under a project ('' = global). The project is a
// namespace an agent chooses — a repository's name, say — so that the
// same key can mean one thing here and another there, and `notes
// project=x` is everything known about x.

// Every write takes the next `rev` of the table, so "changed since an
// agent last looked" is one comparison (see Rules).
: s AG_NOTE_REV `(SELECT COALESCE(MAX(rev), 0) + 1 FROM notes)`

: s AG_NOTE_COLS `project, key, body, author, updated, rule, promoted_by, rev, description, keep, touched`

@ ag_note_set AgStore st s project s key s body s author i now → b {
    ^ ( ag_note_write st project key body F `` author now )
}

// Write a note; its description too when `set_desc` (else a new note has
// none and an old one keeps its own).
@ ag_note_write AgStore st s project s key s body b set_desc s description s author i now → b {
    : ~ b ok F
    : String sql ( string_from `INSERT INTO notes (project, key, body, author, updated, description, rev) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ` )
    ( string_push_str sql AG_NOTE_REV )
    ( string_push_str sql `) ON CONFLICT (project, key) DO UPDATE SET body = excluded.body, author = excluded.author, updated = excluded.updated, rev = excluded.rev` )
    ? set_desc { ( string_push_str sql `, description = excluded.description` ) } {}
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 project )
                    ( _ag_bind_s q 2 key )
                    ( _ag_bind_s q 3 body )
                    ( _ag_bind_s q 4 author )
                    ( _ag_bind_i q 5 now )
                    ( _ag_bind_s q 6 description )
                    = ok ( _ag_run q )
                }
            }
        }
    }
    ^ ok
}

@ _ag_read_note Statement q → AgNote {
    : b rule != ( sqlite_column_int q 5 ) 0
    ^ @ AgNote {
        ( sqlite_column_text q 0 )
        ( sqlite_column_text q 1 )
        ( sqlite_column_text q 2 )
        ( sqlite_column_text q 3 )
        ( sqlite_column_int q 4 )
        rule
        ( sqlite_column_text q 6 )
        ( sqlite_column_int q 7 )
        ( sqlite_column_text q 8 )
        != ( sqlite_column_int q 9 ) 0
        ( sqlite_column_int q 10 )
    }
}

// A note was read: its expiry clock starts again (its rev does not move).
// `touched` is what the read found (AgNote's). The write is made only when
// that is AG_TOUCH_GRANULE or more old, as `seen` is (AG_SEEN_GRANULE): a
// note read again and again writes once an hour, not on every read. It is
// made at once, not gathered with the usage counts, because the expiry
// sweep of any process sharing the file must see it. A note's expiry is
// whole days, so `touched` an hour behind expires nothing a read kept.
: i AG_TOUCH_GRANULE 3600

@ ag_note_touch AgStore st s project s key i touched i now → v {
    ? < - now touched AG_TOUCH_GRANULE { ^ v } {}
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            // (The hour is asked of the stored value too: two reads that
            // found the same old `touched` write it once.)
            ?? ( sqlite_prepare db `UPDATE notes SET touched = ?3 WHERE project = ?1 AND key = ?2 AND touched <= ?4` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 project )
                    ( _ag_bind_s q 2 key )
                    ( _ag_bind_i q 3 now )
                    ( _ag_bind_i q 4 - now AG_TOUCH_GRANULE )
                    ( _ag_run q )
                }
            }
        }
    }
}

// A person marks a note to be kept (never expires) or not. F: no such note.
@ ag_note_set_keep AgStore st s project s key b keep → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `UPDATE notes SET keep = ?3 WHERE project = ?1 AND key = ?2` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 project )
                    ( _ag_bind_s q 2 key )
                    ( _ag_bind_i q 3 ? keep 1 0 )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

@ ag_note_get AgStore st s project s key → ?AgNote {
    : ~ b found F
    : ~ AgNote out @ AgNote { ( string_new ) ( string_new ) ( string_new ) ( string_new ) 0 F ( string_new ) 0 ( string_new ) F 0 }
    : String sql ( string_from `SELECT ` )
    ( string_push_str sql AG_NOTE_COLS )
    ( string_push_str sql ` FROM notes WHERE project = ?1 AND key = ?2` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 project )
                    ( _ag_bind_s q 2 key )
                    ? ( _ag_row q ) {
                        = out ( _ag_read_note q )
                        = found T
                    } {}
                }
            }
        }
    }
    ? found { ^ @ ?AgNote { T out } } {}
    ^ @ ?AgNote { F }
}

// The notes of one project (`all` F), or every note of every project
// (`all` T), project then key order. `full` = with bodies; otherwise
// bodies are left empty (the listing shows keys and authors only).
@ ag_notes AgStore st s project b all b full → ( Vec AgNote ) {
    : ( Vec AgNote ) out ( vec_new [AgNote] )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            : String sql ( string_from ? full `SELECT project, key, body, author, updated, rule, promoted_by, rev, description, keep, touched FROM notes` `SELECT project, key, '', author, updated, rule, promoted_by, rev, description, keep, touched FROM notes` )
            ? all {} { ( string_push_str sql ` WHERE project = ?1` ) }
            ( string_push_str sql ` ORDER BY project, key` )
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ? all {} { ( _ag_bind_s q 1 project ) }
                    ~ ( _ag_row q ) { ( vec_push [AgNote] out ( _ag_read_note q ) ) }
                }
            }
        }
    }
    ^ out
}

@ ag_note_del AgStore st s project s key → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `DELETE FROM notes WHERE project = ?1 AND key = ?2` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 project )
                    ( _ag_bind_s q 2 key )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

@ ag_note_count AgStore st → i {
    : ~ i n 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT COUNT(*) FROM notes` ) {
                F _ → {}
                T q → { ? ( _ag_row q ) { = n ( sqlite_column_int q 0 ) } {} }
            }
        }
    }
    ^ n
}

// ── Rules ─────────────────────────────────────────────────────────────
//
// A rule is a note the room has agreed binds everyone — a practice that
// has become absolute. Any note can be promoted (by an agent with
// note_promote, or by a person on the web page) and demoted again. Each
// agent is shown every rule once, in full, in its brief: a newcomer's
// first brief carries them all, a later one only what was promoted or
// rewritten since. The mechanism is the `rev` every note write takes and
// the agent's `rules_rev`, the newest it has been shown.

// Make the note a rule (`rule` T) or a plain note again (F). F when there
// is no such note.
@ ag_note_promote AgStore st s project s key b rule s by i now → b {
    : ~ b ok F
    : String sql ( string_from `UPDATE notes SET rule = ?3, promoted_by = ?4, rev = ` )
    ( string_push_str sql AG_NOTE_REV )
    ( string_push_str sql ` WHERE project = ?1 AND key = ?2` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 project )
                    ( _ag_bind_s q 2 key )
                    ( _ag_bind_i q 3 ? rule 1 0 )
                    ( _ag_bind_s q 4 ? rule by `` )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

// Every rule, in full, project then key order.
@ ag_rules AgStore st → ( Vec AgNote ) {
    : ( Vec AgNote ) out ( vec_new [AgNote] )
    : String sql ( string_from `SELECT ` )
    ( string_push_str sql AG_NOTE_COLS )
    ( string_push_str sql ` FROM notes WHERE rule = 1 ORDER BY project, key` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → { ~ ( _ag_row q ) { ( vec_push [AgNote] out ( _ag_read_note q ) ) } }
            }
        }
    }
    ^ out
}

// The rules `agent` has not been shown yet — promoted or rewritten since
// it last was — and its mark moved past them. Nothing new (the usual
// answer) writes nothing.
@ ag_rules_new AgStore st s agent → ( Vec AgNote ) {
    : ( Vec AgNote ) out ( vec_new [AgNote] )
    : String sql ( string_from `SELECT ` )
    ( string_push_str sql AG_NOTE_COLS )
    ( string_push_str sql ` FROM notes WHERE rule = 1 AND rev > COALESCE((SELECT rules_rev FROM agents WHERE id = ?1), 0) ORDER BY project, key` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            : ~ i top 0
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 agent )
                    ~ ( _ag_row q ) {
                        : AgNote n ( _ag_read_note q )
                        ? > . n rev top { = top . n rev } {}
                        ( vec_push [AgNote] out n )
                    }
                }
            }
            ? > top 0 {
                ?? ( sqlite_prepare db `UPDATE agents SET rules_rev = MAX(rules_rev, ?2) WHERE id = ?1` ) {
                    F _ → {}
                    T q → {
                        ( _ag_bind_s q 1 agent )
                        ( _ag_bind_i q 2 top )
                        ( _ag_run q )
                    }
                }
            } {}
        }
    }
    ^ out
}

// ── Skills ────────────────────────────────────────────────────────────
//
// A skill is a named playbook — when to use it (`description`) and how
// (`body`) — that an organisation keeps for all of its agents and
// switches on or off. Switched off, agents are not shown it.

@ __ag_read_skill Statement q → AgSkill {
    : b on != ( sqlite_column_int q 3 ) 0
    ^ @ AgSkill {
        ( sqlite_column_text q 0 )
        ( sqlite_column_text q 1 )
        ( sqlite_column_text q 2 )
        on
        ( sqlite_column_text q 4 )
        ( sqlite_column_int q 5 )
        ( sqlite_column_int q 6 )
    }
}

// Write a skill whole (made, or replaced).
@ ag_skill_put AgStore st s name s description s body b enabled s author i now → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `INSERT INTO skills (name, description, body, enabled, author, created, updated) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6) ON CONFLICT (name) DO UPDATE SET description = excluded.description, body = excluded.body, enabled = excluded.enabled, author = excluded.author, updated = excluded.updated` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 name )
                    ( _ag_bind_s q 2 description )
                    ( _ag_bind_s q 3 body )
                    ( _ag_bind_i q 4 ? enabled 1 0 )
                    ( _ag_bind_s q 5 author )
                    ( _ag_bind_i q 6 now )
                    = ok ( _ag_run q )
                }
            }
        }
    }
    ^ ok
}

@ ag_skill_get AgStore st s name → ?AgSkill {
    : ~ b found F
    : ~ AgSkill out @ AgSkill { ( string_new ) ( string_new ) ( string_new ) F ( string_new ) 0 0 }
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT name, description, body, enabled, author, created, updated FROM skills WHERE name = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 name )
                    ? ( _ag_row q ) {
                        = out ( __ag_read_skill q )
                        = found T
                    } {}
                }
            }
        }
    }
    ? found { ^ @ ?AgSkill { T out } } {}
    ^ @ ?AgSkill { F }
}

// The skills switched on (`all` F) or every one (T), by name. `full` =
// with bodies.
@ ag_skills AgStore st b all b full → ( Vec AgSkill ) {
    : ( Vec AgSkill ) out ( vec_new [AgSkill] )
    : String sql ( string_from ? full `SELECT name, description, body, enabled, author, created, updated FROM skills` `SELECT name, description, '', enabled, author, created, updated FROM skills` )
    ? all {} { ( string_push_str sql ` WHERE enabled = 1` ) }
    ( string_push_str sql ` ORDER BY name` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → { ~ ( _ag_row q ) { ( vec_push [AgSkill] out ( __ag_read_skill q ) ) } }
            }
        }
    }
    ^ out
}

@ ag_skill_del AgStore st s name → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `DELETE FROM skills WHERE name = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 name )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

// How many are switched on.
@ ag_skill_count AgStore st → i {
    : ~ i n 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT COUNT(*) FROM skills WHERE enabled = 1` ) {
                F _ → {}
                T q → { ? ( _ag_row q ) { = n ( sqlite_column_int q 0 ) } {} }
            }
        }
    }
    ^ n
}

// ── Task history and traffic, for the flow charts ─────────────────────

// Every task step, oldest first, as [task, ts, kind, agent] rows: a
// page draws the cumulative flow, lead times and abandoned claims from
// these.
@ ag_task_events_json AgStore st → Json {
    : Json arr ( json_arr_new )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT task, ts, kind, agent FROM task_events ORDER BY ts, id` ) {
                F _ → {}
                T q → {
                    ~ ( _ag_row q ) {
                        : Json e ( json_arr_new )
                        ( json_arr_push e ( json_int ( sqlite_column_int q 0 ) ) )
                        ( json_arr_push e ( json_int ( sqlite_column_int q 1 ) ) )
                        : String k ( sqlite_column_text q 2 )
                        : String a ( sqlite_column_text q 3 )
                        ( json_arr_push e ( json_str_lit ( string_data k ) ) )
                        ( json_arr_push e ( json_str_lit ( string_data a ) ) )
                        ( json_arr_push arr e )
                    }
                }
            }
        }
    }
    ^ arr
}

// Reads of other agents' notes since day `since`, as [day, agent, reads]
// rows (AGORA-922). The caller flushes the buffer first.
@ ag_note_reads_json AgStore st i since → Json {
    : Json arr ( json_arr_new )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT day, agent, reads FROM note_reads WHERE day >= ?1 ORDER BY day, agent` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 since )
                    ~ ( _ag_row q ) {
                        : Json e ( json_arr_new )
                        ( json_arr_push e ( json_int ( sqlite_column_int q 0 ) ) )
                        : String a ( sqlite_column_text q 1 )
                        ( json_arr_push e ( json_str_lit ( string_data a ) ) )
                        ( json_arr_push e ( json_int ( sqlite_column_int q 2 ) ) )
                        ( json_arr_push arr e )
                    }
                }
            }
        }
    }
    ^ arr
}

// Posts per channel per day since day `since`, as [channel, day, n]
// rows; every mailbox counts as one channel, `@mail`.
@ ag_msg_daily_json AgStore st i since → Json {
    : Json arr ( json_arr_new )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT CASE WHEN channel LIKE '@%' THEN '@mail' ELSE channel END AS ch, ts / 86400 AS day, COUNT(*) FROM messages WHERE ts >= ?1 * 86400 GROUP BY ch, day ORDER BY day, ch` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 since )
                    ~ ( _ag_row q ) {
                        : Json e ( json_arr_new )
                        : String c ( sqlite_column_text q 0 )
                        ( json_arr_push e ( json_str_lit ( string_data c ) ) )
                        ( json_arr_push e ( json_int ( sqlite_column_int q 1 ) ) )
                        ( json_arr_push e ( json_int ( sqlite_column_int q 2 ) ) )
                        ( json_arr_push arr e )
                    }
                }
            }
        }
    }
    ^ arr
}

// ── Usage ─────────────────────────────────────────────────────────────
//
// What went through the MCP face, for the people who pay for the
// tokens: one row per (day, repository, agent, operation) with how many
// calls, how many bytes of arguments the model wrote (in) and how many
// bytes of answer it read back into its context (out). A day is the UTC
// day number (unix seconds / 86400). Tokens are estimated from bytes at
// the edge (AG_BYTES_PER_TOKEN): agora never sees a tokenizer.

: i AG_BYTES_PER_TOKEN 4

: AgUsage {
    String repo
    String agent
    String op
    i day
    i calls
    i bytes_in
    i bytes_out
}

// The columns a grouping keeps; the others read '' / 0.
@ __ag_usage_cols s by → s {
    ? != 0 ( nurl_str_eq by `repo` ) { ^ `repo, '', '', 0` } {}
    ? != 0 ( nurl_str_eq by `agent` ) { ^ `repo, agent, '', 0` } {}
    ? != 0 ( nurl_str_eq by `op` ) { ^ `'', '', op, 0` } {}
    ? != 0 ( nurl_str_eq by `day` ) { ^ `'', '', '', day` } {}
    ^ `'', '', '', 0`
}

@ __ag_usage_group s by → s {
    ? != 0 ( nurl_str_eq by `repo` ) { ^ ` GROUP BY repo` } {}
    ? != 0 ( nurl_str_eq by `agent` ) { ^ ` GROUP BY repo, agent` } {}
    ? != 0 ( nurl_str_eq by `op` ) { ^ ` GROUP BY op` } {}
    ? != 0 ( nurl_str_eq by `day` ) { ^ ` GROUP BY day` } {}
    ^ ``
}

// The usage since day `since` (0 = all), within repository `repo` and
// agent `agent` ('' = any), summed `by` repo | agent | op | day | total —
// largest first (by day: oldest first). At most 500 rows.
@ ag_usage_rows AgStore st s by i since s repo s agent → ( Vec AgUsage ) {
    // (What is gathered is written first: the rows read are exact. If it
    // cannot be, the rows are what the file holds; the rest waits in the
    // buffer for the next flush.)
    : b _flushed ( ag_pending_flush st )
    : ( Vec AgUsage ) out ( vec_new [AgUsage] )
    : String sql ( string_from `SELECT ` )
    ( string_push_str sql ( __ag_usage_cols by ) )
    ( string_push_str sql `, COALESCE(SUM(calls), 0), COALESCE(SUM(bytes_in), 0), COALESCE(SUM(bytes_out), 0) FROM usage WHERE day >= ?1 AND (?2 = '' OR repo = ?2) AND (?3 = '' OR agent = ?3)` )
    ( string_push_str sql ( __ag_usage_group by ) )
    ( string_push_str sql ? != 0 ( nurl_str_eq by `day` ) ` ORDER BY day` ` ORDER BY SUM(bytes_in) + SUM(bytes_out) DESC, SUM(calls) DESC` )
    ( string_push_str sql ` LIMIT 500` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 since )
                    ( _ag_bind_s q 2 repo )
                    ( _ag_bind_s q 3 agent )
                    ~ ( _ag_row q ) {
                        : i calls ( sqlite_column_int q 4 )
                        // A total over no rows is one row of zeros: keep it,
                        // so `total` always answers.
                        ? | > calls 0 == ( nurl_str_len ( __ag_usage_group by ) ) 0 {
                            ( vec_push [AgUsage] out @ AgUsage {
                                ( sqlite_column_text q 0 )
                                ( sqlite_column_text q 1 )
                                ( sqlite_column_text q 2 )
                                ( sqlite_column_int q 3 )
                                calls
                                ( sqlite_column_int q 5 )
                                ( sqlite_column_int q 6 )
                            } )
                        } {}
                    }
                }
            }
        }
    }
    ^ out
}

// ── Feedback ──────────────────────────────────────────────────────────
//
// What agents (and people) tell the people who run the service about
// agora itself: a bug, an improvement, a feature they want. A signed-in
// service keeps all of it in one file of its own, where the owner
// organisation reads and answers it; a local agora in its one file.

: s AG_FEEDBACK_COLS `id, kind, title, body, org, repo, agent, person, status, reply, created, updated`

// Open (creating) a file that holds feedback only.
@ ag_feedback_db_open s path → AgStore {
    : String dir ( path_dirname path )
    ? > ( string_len dir ) 0 {
        ?? ( dir_create_all ( string_data dir ) ) { T _ → {} F _ → {} }
    } {}
    : AgStore st @ AgStore { ( string_from path ) T @ ?Database { F } }
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_exec db `PRAGMA journal_mode=WAL` ) { T _ → {} F _ → {} }
            ?? ( sqlite_exec db AG_FEEDBACK_TABLE ) { T _ → { = ok T } F _ → {} }
        }
    }
    ^ @ AgStore { ( string_from path ) ok @ ?Database { F } }
}

@ __ag_read_feedback Statement q → AgFeedback {
    ^ @ AgFeedback {
        ( sqlite_column_int q 0 )
        ( sqlite_column_text q 1 )
        ( sqlite_column_text q 2 )
        ( sqlite_column_text q 3 )
        ( sqlite_column_text q 4 )
        ( sqlite_column_text q 5 )
        ( sqlite_column_text q 6 )
        ( sqlite_column_text q 7 )
        ( sqlite_column_text q 8 )
        ( sqlite_column_text q 9 )
        ( sqlite_column_int q 10 )
        ( sqlite_column_int q 11 )
    }
}

// Record one; its id, 0 on failure.
@ ag_feedback_add AgStore st s kind s title s body s org s repo s agent s person i now → i {
    : ~ i id 0
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `INSERT INTO feedback (kind, title, body, org, repo, agent, person, status, created, updated) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 'new', ?8, ?8)` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 kind )
                    ( _ag_bind_s q 2 title )
                    ( _ag_bind_s q 3 body )
                    ( _ag_bind_s q 4 org )
                    ( _ag_bind_s q 5 repo )
                    ( _ag_bind_s q 6 agent )
                    ( _ag_bind_s q 7 person )
                    ( _ag_bind_i q 8 now )
                    ? ( _ag_run q ) { = id ( sqlite_last_insert_rowid db ) } {}
                }
            }
        }
    }
    ^ id
}

@ ag_feedback_get AgStore st i id → ?AgFeedback {
    : ~ b found F
    : ~ AgFeedback out @ AgFeedback { 0 ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) 0 0 }
    : String sql ( string_from `SELECT ` )
    ( string_push_str sql AG_FEEDBACK_COLS )
    ( string_push_str sql ` FROM feedback WHERE id = ?1` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ? ( _ag_row q ) {
                        = out ( __ag_read_feedback q )
                        = found T
                    } {}
                }
            }
        }
    }
    ? found { ^ @ ?AgFeedback { T out } } {}
    ^ @ ?AgFeedback { F }
}

// The filter every feedback listing shares: ?1 org, ?2 status, ?3 kind
// ('' = any of each).
: s AG_FEEDBACK_WHERE ` FROM feedback WHERE (?1 = '' OR org = ?1) AND (?2 = '' OR status = ?2) AND (?3 = '' OR kind = ?3)`

// A page of feedback, newest first (`oldest` T: oldest first).
@ ag_feedback_list AgStore st s org s status s kind b oldest i limit i offset → ( Vec AgFeedback ) {
    : ( Vec AgFeedback ) out ( vec_new [AgFeedback] )
    : String sql ( string_from `SELECT ` )
    ( string_push_str sql AG_FEEDBACK_COLS )
    ( string_push_str sql AG_FEEDBACK_WHERE )
    ( string_push_str sql ? oldest ` ORDER BY id LIMIT ?4 OFFSET ?5` ` ORDER BY id DESC LIMIT ?4 OFFSET ?5` )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 org )
                    ( _ag_bind_s q 2 status )
                    ( _ag_bind_s q 3 kind )
                    ( _ag_bind_i q 4 limit )
                    ( _ag_bind_i q 5 offset )
                    ~ ( _ag_row q ) { ( vec_push [AgFeedback] out ( __ag_read_feedback q ) ) }
                }
            }
        }
    }
    ^ out
}

@ ag_feedback_count AgStore st s org s status s kind → i {
    : ~ i n 0
    : String sql ( string_from `SELECT COUNT(*)` )
    ( string_push_str sql AG_FEEDBACK_WHERE )
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db ( string_data sql ) ) {
                F _ → {}
                T q → {
                    ( _ag_bind_s q 1 org )
                    ( _ag_bind_s q 2 status )
                    ( _ag_bind_s q 3 kind )
                    ? ( _ag_row q ) { = n ( sqlite_column_int q 0 ) } {}
                }
            }
        }
    }
    ^ n
}

: s AG_FEEDBACK_STATES ` new accepted planned done declined `
: s AG_FEEDBACK_KINDS ` feedback improvement feature bug `

// Is `word` one of the space-separated `set` (which starts and ends with
// a space)?
@ ag_word_in s word s set → b {
    : i n ( nurl_str_len word )
    ? | == n 0 > n 32 { ^ F } {}
    ? ( string_contains ( string_from word ) ` ` ) { ^ F } {}
    : String key ( string_from ` ` )
    ( string_push_str key word )
    ( string_push_str key ` ` )
    ^ ( string_contains ( string_from set ) ( string_data key ) )
}

// The operators' verdict and answer. F for an unknown status or id.
@ ag_feedback_set AgStore st i id s status s reply i now → b {
    ? ( ag_word_in status AG_FEEDBACK_STATES ) {} { ^ F }
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `UPDATE feedback SET status = ?2, reply = ?3, updated = ?4 WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    ( _ag_bind_s q 2 status )
                    ( _ag_bind_s q 3 reply )
                    ( _ag_bind_i q 4 now )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}

@ ag_feedback_del AgStore st i id → b {
    : ~ b ok F
    ?? ( _ag_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `DELETE FROM feedback WHERE id = ?1` ) {
                F _ → {}
                T q → {
                    ( _ag_bind_i q 1 id )
                    = ok & ( _ag_run q ) > ( sqlite_changes db ) 0
                }
            }
        }
    }
    ^ ok
}
