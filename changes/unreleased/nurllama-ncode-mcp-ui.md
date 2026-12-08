### Added

- **`stdlib/ext/mcp_conn.nu`: an MCP client of one server, whichever way it
  is reached.** It takes a server as `.mcp.json` writes one: a program to
  start (`command`, `args`, `env`) or an address (`url`, `headers`).
  `mcp_conn_open` starts and initializes it, `mcp_conn_tools` lists its
  tools (every page), `mcp_conn_call` calls one and `mcp_result_text` reads
  the result; `mcp_entry_check` says why an entry is no server. Over HTTP it
  speaks the Streamable HTTP transport, which `mcp_client.nu` (one request,
  no state) does not: the `Mcp-Session-Id` the server gives at initialize
  and the protocol version it agreed to go with every request after it, and
  a reply may be JSON or an event stream (the first event that is the
  response; its lines end in CR, LF or CRLF, a CRLF split between two
  reads being one line end). Request ids are one sequence per
  connection (1, 2, …), stdio and HTTP alike, shared by every copy of it
  (`mcp_conn_share`), so none is sent twice in a session; `mcp_stdio.nu`'s
  `McpStdioClient` keeps that sequence (a new `seq` field) instead of
  taking the millisecond clock as the id. Its errors are sentences a host can show its user. A program's
  `env` goes through `env(1)`; on Windows it is not applied and the open
  says so. ncode and nurllama use it; `compiler/tests/mcp_conn.nu` drives a
  program and an HTTP server with a session and event-stream replies.
  A failure says what is known of it (`McpConnErr`): a session the server
  ended (HTTP 404 to its id — the spec's sign that it did not take the
  request; open again, send again), a call that may or may not have been
  done (the program exited, the connection broke, a 5xx, an answer over
  16 MiB — read while it streams, never held whole), or one that was
  refused. `tools/list` past 64 pages is an error, not a partial list.
  `mcp_entry_check` refuses a header name that is not a token, a header
  value with a line break or control character, and an environment name
  that is empty or holds `=` (and a program's environment goes to
  `env(1)` after `--`, so a name such as `--chdir` is a name, not an
  option); and a credential in one of the forms recognised — an `Authorization`,
  `Proxy-Authorization` or `Cookie` header, a header whose name holds
  `token`, `secret`, `password`, `api-key` or `apikey`, or a user or
  password in the URL — is refused over plain `http://` to a machine
  other than this one (localhost, 127.x.x.x, `[::1]`). A credential in
  the query string (`?token=…`) or under another header name is not
  recognised, and is sent as given.
  `mcp_entry_text` shows an entry whole for a host to ask about it, a
  control character, C1 control or bidi override in it escaped
  (`\u001b`); `mcp_entry_line` escapes them too, and `mcp_escape` escapes
  any text the same way, for a host's own messages. `mcp_conn_alive` asks
  the system whether a program has ended (`proc_try_wait`, new in
  `stdlib/std/process.nu`: a waitpid that does not wait on POSIX, a wait
  of 0 ms on the process handle on Windows — the new runtime function
  `nurl_proc_spawn_try_wait`), so one that exited between two calls is
  started again before the next is sent.
  `stdlib/ext/http.nu` gains `http_stream_open_opts` (a streamed request
  with timeouts and limits). The HTTP client (`stdlib/ext/http_pure.nu`)
  sends a header blob only when it is header lines — each `Name: value`,
  the name a token, the value free of control bytes, ended by CRLF or LF
  — and a User-Agent with no control byte; otherwise the request fails
  as `HttpInvalidHeader` before anything is sent, so no value can end its
  line and add a header or end the header block (`hp_headers_ok`,
  `hp_header_name_ok`, `hp_header_value_ok`;
  `compiler/tests/http_header_injection.nu`).
- **nurllama: the web chat's model calls the tools of MCP servers.** The
  page's *MCP servers…* dialog lists, adds and removes them: a command the
  server starts (stdio, with an optional environment) or a URL (Streamable
  HTTP, with optional headers). They are kept in the config file under
  `mcp_servers` and started when added, or when a chat first wants them.
  A chat offers the model their tools through its own template, runs each
  call it makes, and goes on with the result, up to 16 rounds (the last
  offered no tools); the calls and results stream into the reply,
  folded, and the conversation keeps each round as it ends, the calls as
  they were sent. A call goes to the server its name meant when the reply
  began. A model whose template takes no tools is told so instead. A
  command runs as nurllama's user, for anyone with the server's token,
  and the dialog says so. The config file is written owner-only, under
  one lock, and one that cannot be read is not written over. A request
  that changes something under `/web/` from another site's page (a
  foreign `Origin`, `Sec-Fetch-Site: cross-site`) or with a body not sent
  as `application/json` is refused; a server with no token that the
  network reaches adds no command server, and one on this machine
  answers only a request made to it as `localhost`, `127.x.x.x` or
  `[::1]` (DNS rebinding; a server with a token answers any name, as a
  TLS proxy in front of it forwards). A server is started before a
  reply takes the model, and only for a model that may be offered tools;
  never inside a reply: one that ended its session or had exited is
  started again on its own and the call fails at once, not made.
- **ncode: `/mcp`.** `/mcp` lists the MCP servers; `/mcp add NAME COMMAND
  ARGS…` or `/mcp add NAME URL` saves one to the user's config file and
  starts it (its tools are the model's from the next turn); `/mcp remove
  NAME` stops it and takes it out. A `/remote` browser's MCP dialog does
  the same through the session, and ncode asks first unless tools run
  unasked (`--yes`), showing the server whole (command, arguments,
  environment). ncode now speaks to HTTP MCP servers (`url`, `headers`)
  and passes a server's `env`; it keeps where each server came from, and
  writes the user's config owner-only, each change under its lock. A
  server name it shows is escaped.

### Changed

- **Breaking: `HttpErr` (`stdlib/ext/http.nu`) gains `HttpInvalidHeader`**
  (error code 8, `NURL_HTTP_ERR_HEADER`): a request whose header blob is
  not header lines, or whose User-Agent holds a control byte, is refused
  before anything is sent and fails with it, where it failed as
  `HttpInvalidUrl` before. `http_stream_err` now also names
  `HttpTooLarge` and `HttpInvalidHeader` (it said `HttpOther`).
  `ClaudeErr` (`stdlib/ext/anthropic.nu`) gains `ClaudeHttpInvalidHeader`
  to match; `cluster.nu` reports it as `ClSerialize` (a request that
  could not be formed, not worth another try) and `mcp_conn.nu` as a
  failure in which nothing was sent. Migration: every exhaustive match
  on `HttpErr` (`?? e { HttpConnect → … }`) adds an `HttpInvalidHeader`
  arm, and every one on `ClaudeErr` a `ClaudeHttpInvalidHeader` arm; a
  match with a `_` arm needs no change. In-repo code is migrated
  (`examples/http_basic.nu`, openai 0.1.1).
