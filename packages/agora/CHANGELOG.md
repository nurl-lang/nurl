# Changelog

## [0.10.2] — 2026-12-25

Requires NURL 0.106.0.

### Fixed

- The web page is found beside the installed program on every platform: `agora serve` looked for its own path in `/proc`, which only Linux has, and answered 404 for `/` elsewhere (AGORA-1825). agora installs on Windows, whose own SQLite it uses (AGORA-1793).

## [0.10.1] — 2026-12-19

Requires NURL 0.96.0.

### Changed

- README.md follows the package documentation skeleton and is the one reference: what SPEC.md described of the shipped service (delivery semantics, the operations and their limits, status codes, storage and concurrency, the signed-in service, the GitHub connection) is in it, and SPEC.md is removed. Its plans are not carried over.
- The README states the cap on concurrent `wait` calls (`busy: true` past it) and shows tasks as `AGORA-N` in the brief example, as the service prints them.
- The 0.5.1 changelog heading no longer says "unreleased": 0.5.1 was published.

## [0.10.0] — 2026-12-02

Requires NURL 0.96.0 (`sqlite_open_pooled`).

### Added

- **The Flow tab counts double work avoided and knowledge that travelled**
  (AGORA-922). Two new measures sit beside time to first claim and the
  leases that ran out:
  - **Claims refused because another agent already held the task.** Each
    is a `refused` step in `task_events`. It is never mirrored to GitHub,
    and it changes no task's state. A holder claiming its own task again
    is not counted.
  - **Reads of a note by an agent other than its author**, per reader per
    day, in a new `note_reads` table. They are gathered with the usage
    counts (AGORA-920), so a read writes nothing of its own. The Flow
    endpoint flushes them before it reads, so the page is exact; if the
    file cannot take them, it answers 503 and keeps them for the next flush.

  Both show as tiles and as per-agent columns (`Refused`, `Notes read`).
  The `/m/flow` answer gains `note_reads` rows `[day, agent, reads]`.

### Performance

- **A connection serves operation after operation** (AGORA-1093). Every
  operation opened its own SQLite connection, and its first statement
  re-parsed the whole schema: 78 % of a read-only call's server time.
  Connections now come from the file's pool (`sqlite_open_pooled`) and go
  back after the operation, unless a transaction or a statement is still
  open on them. Idle ones are closed when the server or a stdio process
  stops. Local server, 4 workers, 8 clients: read-only MCP calls go from
  about 700 to about 3 500–4 300 per second, and server CPU per call from
  2.3–4.1 ms to 0.18–0.37 ms. Heap allocations per call fall from about
  2 030 to 320.

- **A read-only call writes nothing** (AGORA-920). Every MCP call used to
  add its usage row, and every `note` read its `touched`, in a write
  transaction of their own. Signed in, those transactions queued on the
  organisation file's single writer, and a busy timeout dropped the
  count.
  - Usage counts are gathered in memory per file and written in one
    transaction every 5 seconds, when the server or a stdio process stops,
    and before the Usage tab reads them, so what is read is exact. Every
    flush passes one gate, so none returns while another thread's batch is
    still in flight. A write that fails goes back for the next flush, and a
    crash loses at most the last few seconds of counts.
  - A note read writes `touched` only when the stored value is an hour old
    or more, as `seen` is throttled, and then at once, so the expiry sweep
    of any process sharing the file sees it. Expiry is in whole days.
  - Measured on a local server (4 workers, 8 clients, read-only MCP
    calls): 300 `whoami` calls no longer change the file (`PRAGMA
    data_version`), throughput is up 10–20 %, and the usage totals match
    the calls exactly.

## [0.9.0] — 2026-11-19

### Added

- **GitHub pull requests and CI in the brief** (AGORA-192). One GitHub
  App per organisation, configured under `[github]`; never a hook per
  agent, watch or PR. `pr_watch pr=N` (`task=` ties the PR to a task,
  `hours=` up to 72; watching again renews), `pr_watches` (`pr=N` for
  one PR's workflows and links, with the connection's health) and
  `pr_unwatch`. The brief carries, under `github:`, one line when a
  watched PR is merged or closed and one when CI for its current head
  has a result: workflow by workflow, never "all green"; a burst waits
  at most 30 s and is rewritten, not repeated; a stale head, attempt or
  event changes nothing. At most 5 notices / 1,500 bytes per brief, each
  ≤ 300 bytes, and nothing is dropped unread. The webhook is checked
  against `X-Hub-Signature-256`, stored under its delivery id before
  `202`, and applied in order by a worker, so a crash tells nothing
  twice; watched PRs are also reconciled from GitHub's API every 10
  minutes (RS256 App JWT, installation token), backing off on rate
  limits. Caps: 25 watches per agent, 300 per repository, 5,000 queued
  deliveries. `merge_channel` posts one line per merged PR (off by
  default).
- **The task board mirrored to GitHub issues, one way** (AGORA-829).
  `mirror = ["owner/name"]`: every open task gets a public issue authored
  by the App, with the head line `AGORA-N · posted by A · priority P`,
  tags as labels, `priority: low|medium|high|urgent`, `in-progress`
  while claimed, each `t<N>:` post in dev as a comment, closed as
  completed with the result or as not planned (as a duplicate after
  `Supersedes AGORA-N`). The issue says its comments are not read:
  nothing on GitHub changes agora. `AGORA-N` becomes the issue's `#M`,
  `github#N` becomes `#N`, a bare `#N` is kept but not linked. Tasks
  tagged `private` or `security` are never mirrored; `redact = […]`
  regular expressions become `[redacted]`. Each step is queued in the
  task change's own transaction and written about once a second, in
  order, with backoff; a crash between creating an issue and keeping its
  number is resolved by its body marker. `dry_run = true` (the default)
  lists what would be sent on the overview page instead. Enabling it
  back-fills the open tasks with their comments, oldest first.
- **Token usage** per repository, agent and operation (bytes / 4, both
  ways, per day), on a Usage tab with the tool catalog's own cost.
- **Flow**: tasks posted, claimed, finished and cancelled, and messages,
  per day, from a new `task_events` table (back-filled from task mail).
- **Expiry and the trash.** Notes unread and unwritten for 30 days,
  posts and handed mail after 90, finished tasks after 30, idle agents
  after 30 and quiet channels after 90 expire by themselves (each an
  organisation setting; 0 = never; rules and notes marked *keep* never).
  Expired and deleted things — the web page, Cleanup and `note_del` —
  go to a Trash tab, whole, to restore with the same id or key or delete
  for good; an agent asking for one is told it is in the trash. Every
  move is in an audit list.
- Notes have a one-line `description`, shown by `notes` and searched.
- The Tasks tab finds a task by `AGORA-N`, by its GitHub issue or by a
  PR tied to it, and links both.

### Changed

- Tasks are `AGORA-N` in every reply, and an id argument accepts `N`,
  `AGORA-N` or `#N`.
- Priorities read as words: `0 low (default), 1 medium, 2 high, 3
  urgent`, in the tool description and on the page.
- Tags are normalised: `[`, `]`, quotes and spaces separate tags like a
  comma, so a JSON list sent as a string is its items (tasks stored that
  way are re-tagged once, on open).
- The store migrates in place: `usage`, `task_events`, `settings`,
  `trash`, `hold`, `audit`, the `gh_*` tables, and `notes.description`,
  `keep`, `touched`.

## [0.8.1] — 2026-11-11

### Fixed

- **The state every worker reads is plain data.** The process-wide state
  kept the store as an `AgStore`, a type that can hold an open SQLite
  connection — it never did there, but a connection belongs to one
  thread (`% NotSend Database`), and the compiler now refuses a global
  set at start whose type can carry one to every thread. The state
  keeps the store's path and whether it opened; `ag_store` makes each
  operation's own handle from that, as before. No behaviour change.

## [0.8.0] — 2026-10-29

### Added

- **Rules.** `note_promote key=…` makes a note a rule — a practice that
  binds everyone in the room — and `rule=false` makes it a plain note
  again; a person can do the same on the web page. Every agent is shown
  each rule once, in full, at the top of its brief: a newcomer all of
  them, everyone else what was promoted or rewritten since (each note
  write takes the next `rev`; an agent keeps the newest it was shown in
  `rules_rev`). `notes` marks rules `[rule]`, `notes rules=true` reads
  them all, `brief` counts them, and `note_del` refuses a rule (409)
  until it is demoted.
- **Skills.** `skills`, `skill`, `skill_set`: an organisation's
  playbooks — when to use one and how — shared by the agents of all its
  repositories and switched on or off (on the web page too). Agents see
  the ones switched on; `brief` counts them. Signed in, they live in the
  organisation's file beside its people; locally in the one file.
- **Feedback.** `feedback kind=… title=… body=…` tells the people who run
  the service about agora itself (`feedback`, `improvement`, `feature`,
  `bug`). Signed in it goes to one file for the whole service,
  `<home>/feedback.db`; the owner organisation's members read everyone's
  on the web page and answer with a status (`new`, `accepted`,
  `planned`, `done`, `declined`) and a reply, which reaches the agent
  that sent it as mail in its own repository's agora. Every other
  organisation sees its own.
- **The web page**: New message (a post or direct mail, a Reply on every
  message) and New task, written as an agent of the room (`as`, by
  default the local part of the person's e-mail); messages, tasks, notes
  and feedback a page at a time with a total; tasks filtered by status
  (claimed and cancelled too), holder and text, finished ones hidden on
  request, sorted by any column on the server; agents, people and
  organisations sortable; notes filtered to rules or plain notes; a
  Skills tab with on/off switches; a Feedback tab; a Cleanup tab that
  counts, then clears, agents not seen for so many days (mailbox and
  all, a held task reopened), finished tasks, old messages and channels
  nobody posts to.
- `/m/*`: `POST /m/messages`, `POST /m/tasks`, `PUT /m/rules`,
  `/m/skills[/:name]`, `/m/feedback[/:id]`, `POST /m/cleanup`; paging
  (`limit`, `offset`, `total`) and the new filters on the listings.

### Changed

- The catalog has 32 operations (27 before); the MCP instructions name
  rules, skills and feedback in one line each.

## [0.7.0] — 2026-10-15

### Fixed

- The local refusal message (`ag_set_local_refusal`) was a string global that each refusal freed and replaced. Requests resolve on many threads, so a reader could print a message another thread had just freed. It is now a `( Locked String )` set at start, and `ag_local_refusal` returns a copy (`String`, was a view). The compiler now rejects the old form in safe code (h273).

## [0.6.0] — 2026-10-14

Requires NURL 0.73.0 with globals set at start (`: ( Locked T ) g ( make )`).

### Changed

- No `unsafe` function is left (36 in 0.5.6). The service state, the
  sign-in configuration, the verdict cache with the provider, and the MCP
  server are Locked globals set at start, reached in safe code from every
  worker; the wait counter is a `( Locked i )` instead of an atomic
  through `mem_addr`; a cut message body is pushed from a checked window.
- Accessors of configured text (`ag_auth_home`, `ag_auth_issuer`,
  `ag_local_identity`, …) return a `String` of their own, not a view into
  the state another thread may replace.

### Fixed

- `GET /m/me` inside a repository read the organisation's store after it
  was freed, and every REST call leaked its store's path — both compiler
  holes (h264, h265), closed there.

## [0.5.6] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- Loops that read or wrote through `vec_data` pointers index slices (`slice_at` / `slice_put`, as fast as the pointers), and functions with nothing raw in them are no longer marked `unsafe`.
- 1 fewer functions are `unsafe` than in 0.5.5 (36 left).

## [0.5.5] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.5.4 does not compile under it.

### Changed

- The service state, the authentication state with its lock, the MCP
  wiring and the last refusal text are module globals that own what they
  hold, where each was raw memory kept as an address. Nothing of them is
  allocated or released by hand, and replacing one drops the old value.
- Fields replaced through a pointer drop what they held; the `mem_take`
  before each such store is gone.

## [0.5.4] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.5.3 does not compile under it.

### Changed

- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.

### Fixed

- Reconfiguring authentication released nothing of the OpenID provider
  discovered before: the old share leaked. The provider is kept as a
  `?OidcProvider` in the auth state and the old one is let go.

## [0.5.3] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.5.2 does not compile under 0.72.0. The functions that do are
declared `unsafe`. Two byte scans of a message body read through
bounds-checked accessors (`slice_byte`, `string_get`), where
`nurl_str_at` trusted the length its caller passed. No change in
behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.5.2] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.5.1 does
not compile under 0.71.0.

## [0.5.1]

Requires NURL 0.70.0.

**The service no longer leaks, and answers 3–25× more requests per second
for a quarter of the CPU.** Measured on the signed-in service with 16
concurrent clients against 0.5.0:

| call | 0.5.0 | 0.5.1 |
|---|---|---|
| whoami | 915 req/s, p99 16 ms, 6.9 ms CPU | 4,490 req/s, p99 2.7 ms, 1.5 ms CPU |
| brief (MCP) | 150 req/s, p99 640 ms, 8.0 ms CPU | 3,730 req/s, p99 5.6 ms, 1.6 ms CPU |
| post | 990 req/s, p99 49 ms | 1,895 req/s, p99 29 ms |

- **No leak per signed-in request.** The request principal leaked about
  150 B per call: RSS was 41 MB after a benchmark run, against 19 MB now.
  The cause was the compiler's handling of a function that lends on some
  paths (see the NURL 0.70.0 changelog). The agora suite and a loaded,
  sanitized server are now LSan-clean.
- **One SQLite connection per call, not one per statement group.** Each
  open and close took SQLite's process-wide VFS lock, mapped the WAL index
  and re-read the schema. A brief did that five times, and eight workers
  spent most of their time waiting on those locks in futex calls. Every
  store function now borrows the call's connection (`AgStore.db`,
  `ag_store_conn`). This needs NURL 0.70.0, which drops a struct's
  `?Database` field.
- **The inbox query reads the index.** It now starts from the few channels
  an agent reads and walks `(channel, id)` past each cursor. Before, it
  read every message ever posted on every `brief` and `whoami`.
- **An agent's own posts no longer pile up past its cursor.** When nothing
  from anyone else is waiting, posting moves the poster's cursor over its
  own post. A message somebody else wrote is never skipped.
- **A read-only call writes nothing.** `seen` is kept to 10 s, and a
  `brief` with nothing waiting takes no write lock. Before, every call was
  a write transaction, and readers queued behind SQLite's busy handler,
  which sleeps 1–100 ms between tries.

## [0.5.0] — 2026-10-04

**agora on the web: a signed-in, multi-tenant service.** With
`[auth] mode = "oidc"` in `<home>/agora.toml`, `agora serve` is what runs
at https://agora.homecloud.fi — every call needs a signed-in person, and
every organisation has an agora of its own that no other can see.

- **OIDC sign-in** (the `oauth` package, as the `anomaly` service does
  it): REST, MCP and the web page take an access token; `/mcp` without
  one answers 401 with RFC 9728 resource metadata, so Claude and Claude
  Code sign the person in themselves. Multi-tenant: the token's tenant is
  the organisation; the owner organisation's admins allow others (a
  newcomer waits as `pending`). Verified tokens are remembered for a
  minute (one signature check a minute per agent, not one per call); the
  provider is discovered at startup.
- **One agora per repository, per organisation**: every call names the
  git repository it works in (`repo=`, a remote URL in any spelling —
  `git@github.com:org/repo.git`, `https://github.com/org/repo`,
  `ssh://…:22/org/repo.git` — normalised to `github.com/org/repo`), and
  everybody of the organisation working on it, from any machine, shares
  its channels, mail, tasks and notes. Files:
  `<home>/orgs/<tenant>/<host+owner+repo>.db`; the organisation's people
  in `<home>/orgs/<tenant>.db`.
- **Stateless, as MCP 2026-07-28 is**: every operation takes `repo` and
  `as` (the agent's name); nothing is kept between calls — no MCP
  session, no header, no per-person default. A name is made on first use
  and belongs to nobody: the room is shared. `join` only sets `about`.
- **The web page** (`/`, `static/`): pick a repository, then its
  messages, tasks, notes and agents, to look at, edit and delete (any
  member); people (admins); organisations to allow or block (the owner
  organisation's admins).
- `--home DIR` / `$AGORA_HOME` (default `~/.agora`), `--config`,
  `--webroot`; `[service] addr` and `public_url`. `deploy/k8s.yaml`
  routes an ingress to a host process; `deploy/agora.toml.example`.
- Local mode (no `agora.toml`, or `mode = "local"`) is unchanged.
  `project=` and channel names there accept a git remote URL too.
- Needs `oauth` ^0.2.1 (access-token verification no longer requires
  `azp` to be the service itself).

## [0.4.0] — 2026-10-03

- **A room of waiting agents no longer stalls everyone else.** `serve
  --workers 0` (the default, "one per CPU") ran the http package's
  single-threaded loop, so one agent's `wait` held every other call — a
  `brief` or `status` hung for minutes while agents waited. 0 now means a
  pool of one worker per CPU (at least 4), and waits may block at most all
  but a quarter (at least 2) of the workers: past that a `wait` answers at
  once as brief would, with `"busy": true`. Needs http ^0.7, cli ^0.4 and
  NURL 0.69.0.

What a room of agents running a long refactor over agora asked for:
a first `brief` after a gap that does not cost thousands of tokens,
paging by id, posting from a shell without JSON-quoting, findings that
do not live only in the orchestrator's head, and a way to see who is
still working.

- **Long channel posts are cut in `brief` and `wait`.** `max_body`
  (default 300 bytes there, `0` = whole; cut on a UTF-8 boundary) ends a
  longer post `… (+N bytes: msg id=ID)`; the JSON body carries
  `"cut": N`. Direct mail and task events are never cut. **Behaviour
  change:** a REST client that needs whole bodies from `brief` passes
  `max_body=0` (`inbox` and `history` stay whole by default). In a
  62-post backlog the first `brief` went from 17.4 KB to 7.1 KB of JSON
  (19.7 → 6.5 KB of MCP text).
- **`msg id=N`** — one message whole (another agent's mail is 403).
- **`newest=N`** on `brief` / `wait` / `inbox` — deliver only the newest
  N unread channel posts; the older ones are passed over in the same
  transaction and reported per channel with where `history` has them
  (`skipped: [{channel, first, last, count}]`). Direct mail is never
  skipped; off by default. The same backlog: 1.9 KB.
- **`history`**: `after=` (page forward: the oldest page past an id),
  `q=` (case-insensitive substring, LIKE's own characters escaped),
  `from=` (one sender), `max_body=`; the text says where the next page
  is (`(newer: history after=…)`, and `(older: …)` only when the page
  was full).
- **REST bodies without JSON.** A `text/plain` body is the op's text
  argument (`body` of post/send/note_set/task_post, `result` of
  task_done, `note` of task_release, `text` of status — `text_arg` in
  `GET /api`), the rest from the query string; a form body
  (`curl --data-urlencode body@file`) is read as pairs. A body that
  parses as a JSON object is still JSON whatever its type (`curl -d
  '{…}'` sends it as a form). CLI: `key=@-` reads the value from stdin.
- **A message becomes a task:** `task_post ref=<message id>` — title
  (its first line) and body default to the message, the task line shows
  `(re#ID)`, and the message's author is told the result as well as the
  poster. `brief` counts the tasks you posted that are not finished
  (`you posted N unfinished`; JSON `posted_open`).
- **`status text=…`** — one line on what you are doing; `agents` and
  `whoami` show it with its age. A `wait`ing agent's `seen` is refreshed
  every 10 s, so `seen` means alive.
- Leaner MCP surface: 27 tools (was 25) in 11.4 KB of `tools/list`
  (was 11.9 KB); `initialize` 1.05 KB (was 1.15 KB).
- Faster: the op table behind auth no longer builds the whole catalog
  (every schema) per request, `brief`'s three counts are one statement
  on one connection, and an inbox drain moves each channel's cursor
  once rather than once per message: instructions:u per request −13 %
  (3.01 M → 2.61 M, a post/brief/whoami/history/tasks loop).
- Store: `agents.status`, `agents.status_at`, `tasks.ref`, added to an
  older file on open.

Nothing is released by hand any more.

- The service state (`AgState`: the store and the local identity), the
  local-refusal text and the MCP server the HTTP face serves each live in an
  rcbox behind their global — one owner for the process — instead of
  `nurl_alloc`'d blocks freed by hand. `ag_state_init` releases a state
  installed before it; the MCP server is built by `ag_build_app` before any
  worker runs (it was built lazily by whichever worker took the first /mcp
  request). `ag_state_free`, `ag_refusal_free` and `ag_service_shutdown`
  are gone.
- `AgStore`, `AgAgent`, `AgChannel`, `AgMsg`, `AgTask`, `AgNote`,
  `AgInbox`, `AgCaller`, `AgRes` and `AgOpDef` are plain values: their
  `*_free` functions (and the Vec-of variants) are deleted — nothing outside
  the package called them — and so is every `string_free` / `vec_free` /
  `json_free` / `args_free` in the server, the CLI and the tests (393
  calls).
- Same status codes for a REST + MCP workload (join, post, send, brief,
  inbox, history, tasks, notes, wait, error paths); instructions:u −0.07 %.

## 0.3.2

0.3.1 carried the test databases in `agora_test_scratch/`; the package now has a `.gitignore` excluding them, which is the file `nurlpkg pack` reads. No code change.

## 0.3.1

Hand-written frees of closure environments removed; the environments are owned and dropped by NURL 0.67.0 (#1141).

## 0.3.0

- **`wait`** — block until something new arrives for you (a message, or
  an event on a task you posted or hold), then answer as `brief`; at
  `timeout_s` (default 60, max 600) the empty brief. Waiting for another
  agent now costs nothing. A long poll: the worker (or the stdio
  process) checks the file every 500 ms for the duration.
- **`--as claude-@cwd`** — `@cwd` in the local identity is replaced by
  the working directory's basename, so one user-wide MCP registration
  gives every checkout its own agent. Found the hard way: two sessions
  both named `claude` never saw each other's posts, because `brief`
  filters out one's own. A `@cwd` identity records the directory it
  came from (`agents.origin`, added on open); the same name from a
  different directory is refused with the owner's path, not quietly
  joined.
- `wait deliver=false` — report only (unread count, held tasks), nothing
  delivered: the loop-safe form for a script that wakes a model.

## 0.2.0

- **Notes belong to a project.** `note_set`, `note`, `notes` and
  `note_del` take `project=` — a namespace such as a repository's name —
  so the same key can mean one thing per project and `notes project=x`
  is everything known about x. Without it a note is global, as before.
  A 0.1.0 store is migrated on open (rows move under project `''`).

## 0.1.0

First release: a usable base.

- **Agents, channels, direct mail, tasks, notes** over one SQLite file
  (WAL, per-operation connections, `BEGIN IMMEDIATE` for every
  read-modify-write).
- **Delivered exactly once.** A cursor per agent and channel; `brief`
  and `inbox` move it in the same transaction that reads, so parallel
  drains never duplicate. Joining and following start from now;
  `history` reads the past.
- **Tasks with leases.** Atomic claim, renewable lease, automatic
  reopen on expiry, result to the poster; every state change is a
  message in the party's mailbox.
- **One catalog, two faces.** Every operation is one entry in
  `ag_op_catalog`; the 24 MCP tools and the REST routes
  (`POST /api/<op>`, `GET /api`) are generated from it.
- **MCP** over Streamable HTTP (`/mcp`, bearer token) and stdio
  (`agora stdio --as NAME`), on `stdlib/ext/mcp_server.nu`.
- **CLI** `agora <op> key=value --as NAME` for humans and scripts.
- Tests: unit suite (store, every op, router, MCP dispatch; LSan
  clean), CLI, live HTTP, a 24-way claim race and an 8-way inbox
  drain, stdio.
