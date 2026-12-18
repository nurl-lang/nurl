# Changelog

All notable changes to this package are documented here.

## [0.7.0] — 2026-12-18

Requires NURL 0.100.0 and openai 0.2.0.

### Added

- **A `/remote` browser sees what ncode is doing, and can stop it**
  (AGORA-1352). ncode says, as it goes, what it is doing — waiting for
  the model, the model answering, running a call, compressing the
  conversation — and a browser's Stop ends the turn: the calls left are
  not made (each answered "stopped from the browser" to the model), the
  reply is dropped, `(stopped from the browser)` is said on both sides,
  and the next message is taken as usual. Its model requests carry the
  session (`X-Ncode-Remote: ID`), so a nurllama server running one stops
  it at once (nurllama 0.41.0); another server's reply is dropped as it
  begins. `tests/stop_test.sh`.

## [0.6.1] — 2026-12-18

Requires NURL 0.100.0.

### Changed

- A `/remote` session's tool events carry the call whole — its `name` and
  `args` beside the transcript's one-line `call` — so a browser can show
  a command complete (nurllama 0.40.0's side panel: every line of a
  multi-line `run_command`, arguments past 160 characters) (AGORA-1350).

## [0.6.0] — 2026-12-18

Requires NURL 0.100.0.

### Added

- **The system prompt is a file of the user's to tune** (AGORA-1349). On its first
  start ncode writes its built-in system prompt to
  `<config dir>/ncode/system_prompt.md` (`~/.config/ncode/` on Linux and
  macOS, `%APPDATA%\ncode\` on Windows) and says so once; from then on
  that file is the prompt. `{cwd}`, `{os}` and `{shell}` in it are filled
  in with the working directory, the operating system and `run_command`'s
  shell, and the project's `AGENTS.md` / `NCODE.md` still follow it. It is
  read as a conversation starts (a compression keeps the one it started
  with), so an edit counts from the next
  one (`/clear`) without a restart; an empty file means the built-in, and
  deleting the file brings back the built-in of the ncode that starts
  next. The file is written whole beside it and linked into place, so it
  never replaces a file another ncode made meanwhile and a failed write
  leaves nothing. Untouched, the model gets the same prompt as before,
  byte for byte.
- **Leaving says how to come back** (AGORA-1349). However a session ends
  — `/exit`, Ctrl-D, Ctrl-C at the prompt, the end of a `-p` run, or
  SIGINT, SIGTERM or SIGHUP in the middle of a turn (Ctrl-C while the model
  answers, the terminal closed) — ncode prints, on stderr, the command
  that takes the conversation up again with the same flags, e.g.
  `ncode --dangerously-skip-permissions --model qwen --resume
  20261204-192734-04e4`: where the model is and how ncode may act
  (`--dangerously-skip-permissions`, `--yes`, `--base-url`, `--model`,
  `--api-key-env`, `--config`, `--mcp-config`, `--no-mcp`,
  `--max-turns`, `--max-tokens`, `--temperature`, `--show-thinking`,
  `--remote-url`), values quoted for the shell where they need it; not the
  flags of that run only (`-p`, `--image`, `--continue`, `--resume`,
  `--remote`). Nothing is printed for a conversation that was not saved
  (`--no-save`, nothing asked yet). A signal in the middle of a turn ends
  ncode at once, as before (exit 130), now with that line; the request is
  saved as it is made, so only the unfinished reply is lost.
- `tests/mock_server.nu --hold MS`: each request is answered MS after it
  came (a turn to stop part way).

## [0.5.0] — 2026-12-10

### Added

- **`/mcp`: MCP servers added and removed while the session runs.**
  `/mcp` lists them (status, tool count, command or URL, which file names
  them); `/mcp add NAME COMMAND ARGS…` and `/mcp add NAME URL` save one to
  the user's own config file (`mcpServers`) and start it, its tools the
  model's from the next turn; `/mcp remove NAME` stops one and takes it
  out of that file (one a project's file or `--mcp-config` names is only
  stopped). A server that does not start is listed as failed, with why.
  Where each server came from (the user's file, the project's, or
  `--mcp-config`) is kept as it is loaded or replaced, and is what the
  list shows and what remove goes by. A name shown in a refusal or a
  removal has its control characters and bidi overrides escaped
  (`\u001b`, `mcp_escape`): a `/remote` browser's name cannot clear or
  retitle the terminal; it is looked up as given. The user's config file is written
  owner-only (it holds the servers' headers and environments), and every
  change to it (`/mcp`, the wizard, a project's approvals) is read,
  changed and stored under its lock (`config.json.lock`): two ncode
  processes that change it at once each keep their change.
- A `/remote` browser's *MCP servers…* dialog runs the same code: ncode
  pushes its servers with its state, and a server the browser adds is
  asked about first, at the terminal and in the browser, unless tools run
  unasked (`auto_yes`, `--yes`); a no neither saves nor starts it. That
  question, like a project file's, shows the server whole: the command,
  each argument quoted, the environment; a URL and the names of its
  headers — a control character, a C1 control or a bidi override in any
  of it shown escaped (`\u001b`), not sent to the terminal.
- **HTTP MCP servers** (`"url"`, `"headers"`): the Streamable HTTP
  transport, its session id kept, a reply as JSON or an event stream, no
  redirect followed. A server's `"env"` is added to its environment
  (through `env(1)`; on Windows it is said to be left out). The client is
  the standard library's `stdlib/ext/mcp_conn.nu`, as nurllama's is.
  A header's name must be a token and its value hold no line break or
  control character. A credential in one of the forms recognised — an `Authorization`,
  `Proxy-Authorization` or `Cookie` header, a header whose name holds
  `token`, `secret`, `password`, `api-key` or `apikey`, or a user or
  password in the URL — is refused over plain `http://` to a machine
  other than this one (localhost, 127.x.x.x, `[::1]`). A credential in
  the query string (`?token=…`) or under another header name is not
  recognised, and is sent as given. A server that ended its session is opened again
  and the call sent again; a program that exited before a call (asked
  of the system, not only what the last read found) is started again
  first; a call cut off (the program exited, the connection broke) is
  not sent again — its result says its outcome is not known — and the
  program is started again for the next call.
- `tests/agent_test.sh` [12/12] and `tests/remote_test.sh`: `/mcp` at the
  prompt and from a browser; a call cut off is counted by the server
  (`tests/mcp_echo.nu --calls`) and reached it once; `/mcp add` beside
  another process holding the config's lock.

### Changed

- Needs toolchain 0.100.0 (`nurl-version`): the MCP client is the
  standard library's `stdlib/ext/mcp_conn.nu`, new in it.

## [0.4.0] — 2026-12-08

### Added

- **The model sees images** (AGORA-1138): an image goes as an OpenAI
  `image_url` part with a data URL, named in a text part before it —
  from `read_file` of a PNG or JPEG (after the round's tool results, in a
  user message), `/image PATH`, `--image FILE`, and the images a `/remote`
  browser sends. A server that refuses an image (400, 415, 422) is told
  of once: every image in the conversation becomes a note that the model
  was not given it, and none is sent again in that session.

## [0.3.0] — 2026-12-04

### Added

- **Conversations saved, and taken up again** (AGORA-1137). Each
  conversation is saved as it goes (after every round of tool calls and
  every reply) under the config directory's `ncode/sessions/`, readable by
  the user only. `--continue` (`-c`) takes up the newest one held in this
  directory, `--resume ID` any one (taken up elsewhere, ncode says where
  it was held), `--sessions` lists this directory's. The model gets all of
  it, a compressed conversation's summary included; the terminal shows
  the last request and its answer. `--no-save` keeps one conversation in
  memory only, `"save_sessions": false` saves none.
- A conversation taken up again takes its `/remote` session with it: the
  same session and link when the server still has it open (ncode was
  killed), reopened when it was closed (nurllama's
  `POST /remote/:id/reopen`), else a new session with the conversation so
  far shown in it.

### Changed

- `/remote` no longer fills the screen when the server cannot be reached:
  the outage is said once (at most once a minute for a link that keeps
  dropping), its end once, and at the prompt each such line takes the
  place of the one before. The poller notices an outage too, so an idle
  session learns of it and of its end.

### Fixed

- Windows: a `/remote` session's keyboard reads the console as UTF-8 (the
  runtime's console reader), so ä, ö and the like typed at the prompt
  reach the model and the browser whole.

## [0.2.0] — 2026-12-04

### Added

- `/thinking [enable|disable]`: show or hide the model's reasoning for
  the rest of the session.
- **The context compressed**: `/compress [FOCUS]` replaces the
  conversation with the model's own summary of it (asked with the same
  tools offered and none to call, so a server's prompt cache still
  serves), put under the system prompt. ncode does it by itself before a
  request when the conversation fills `auto_compress` % (default 80; 0
  turns it off) of the model's context — `context_window` in a config
  file, else the `context_length` (or `max_model_len`,
  `context_window`) the server's `/models` gives the model — and when the
  server refuses a request as longer than its context (then it asks
  again; too long to summarize whole, the long messages are cut first,
  then the oldest turns left out until the request fits). How full the
  context is counts what was added since the last reply, and the next
  message, too.
  In the middle of a task the model is told to carry on from the summary.
- `/tokens` says how full the context is (of how much, and where it is
  compressed), the tokens of all requests (the summary requests too),
  and how often it was
  compressed; a `/remote` browser sees the same in its meter, from the
  moment it opens the session (an estimate until the first reply).
- A `/remote` browser can attach files to its message: they are named on
  the terminal (`[+ notes.txt]`) and given to the model as nurllama's web
  chat gives them (a text file's contents in an `<attachment>` element).
- `--dangerously-skip-permissions`: nothing is asked — tools write and
  run as with `--yes`, and the project's MCP servers start without
  approval. A flag only (no config file sets it); ncode warns at start.
- `/remote` (and `--remote`): the session followed and driven from a
  browser. ncode opens a session on a nurllama server and prints its
  link; the browser that opens the link takes it, sees the turns, the
  replies as they stream, the tool calls and their output, and writes to
  ncode: a message (the next turn, taken when ncode is free) or the
  answer to a question — a write or a command is asked on both sides,
  the first answer counts. Typing goes on at the terminal meanwhile; a
  line half typed when the browser speaks waits at the next prompt, and
  keys typed while the model works are kept for it. `/remote off` closes
  the session. The server is `remote_url` (config, `NCODE_REMOTE_URL`,
  `--remote-url`), by default the API root without its `/v1`; its token
  comes from the variable `remote_key_env` names, by default the API
  key. A project's `.ncode.json` cannot set either. `remote_url` must be
  https, or plain http to this machine only; redirects are not followed.
  `tests/remote_test.sh`.

### Fixed

- Colors: the escape sequences were printed as the literal text
  `\x1b[2m` (a backtick literal cannot carry ESC); they are built with
  `stdlib/std/term.nu`'s `ansi_sgr` now.
- A tidier transcript: blank space around the reasoning and the answer
  is dropped (a run of blank lines becomes one), the `thinking…` stand-in
  is wiped once the answer starts, a tool call shows its main argument
  (paths relative to the working directory) instead of its JSON, and its
  result shows the first line of output and how many follow instead of
  `[exit 0] …`.

## [0.1.0] — 2026-12-02

Requires NURL 0.97.0.

### Added

- First release: a coding agent for the terminal on any OpenAI-compatible
  chat API — streaming output, built-in tools (read, write and edit files,
  list, find, search, run commands with a timeout), MCP servers over stdio
  configured as in `.mcp.json`, confirmation before writes and commands
  unless `--yes`, interactive and one-shot modes, config files per user and
  per project (a project's own MCP servers start only once approved, and
  its config cannot set the server, the key variable or `auto_yes`), and
  a setup wizard (`--wizard`, and on the first run) that
  asks for each setting with the current one as its default (AGORA-1113).
