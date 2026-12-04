# Changelog

All notable changes to this package are documented here.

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
