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
  response). Its errors are sentences a host can show its user. A program's
  `env` goes through `env(1)`; on Windows it is not applied and the open
  says so. ncode and nurllama use it; `compiler/tests/mcp_conn.nu` drives a
  program and an HTTP server with a session and event-stream replies.
  A failure says what is known of it (`McpConnErr`): a session the server
  ended (HTTP 404 to its id — the spec's sign that it did not take the
  request; open again, send again), a call that may or may not have been
  done (the program exited, the connection broke, a 5xx, an answer over
  16 MiB — read while it streams, never held whole), or one that was
  refused. `tools/list` past 64 pages is an error, not a partial list.
  `mcp_entry_check` refuses credentials (`Authorization`, `Cookie`, a
  header named like a token, key or password, a password in the URL) over
  plain `http://` to another machine; `mcp_entry_text` shows an entry
  whole for a host to ask about it. `stdlib/ext/http.nu` gains
  `http_stream_open_opts` (a streamed request with timeouts and limits).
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
  one lock, and one that cannot be read is not written over.
- **ncode: `/mcp`.** `/mcp` lists the MCP servers; `/mcp add NAME COMMAND
  ARGS…` or `/mcp add NAME URL` saves one to the user's config file and
  starts it (its tools are the model's from the next turn); `/mcp remove
  NAME` stops it and takes it out. A `/remote` browser's MCP dialog does
  the same through the session, and ncode asks first unless tools run
  unasked (`--yes`), showing the server whole (command, arguments,
  environment). ncode now speaks to HTTP MCP servers (`url`, `headers`)
  and passes a server's `env`; it keeps where each server came from, and
  writes the user's config owner-only.
