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
- **nurllama: the web chat's model calls the tools of MCP servers.** The
  page's *MCP servers…* dialog lists, adds and removes them: a command the
  server starts (stdio, with an optional environment) or a URL (Streamable
  HTTP, with optional headers). They are kept in the config file under
  `mcp_servers` and started when added, or when a chat first wants them.
  A chat offers the model their tools through its own template, runs each
  call it makes, and goes on with the result, up to 16 rounds; the calls
  and results stream into the reply, folded, and the conversation keeps
  them. A model whose template takes no tools is told so instead. A
  command runs as nurllama's user, for anyone with the server's token,
  and the dialog says so.
- **ncode: `/mcp`.** `/mcp` lists the MCP servers; `/mcp add NAME COMMAND
  ARGS…` or `/mcp add NAME URL` saves one to the user's config file and
  starts it (its tools are the model's from the next turn); `/mcp remove
  NAME` stops it and takes it out. A `/remote` browser's MCP dialog does
  the same through the session, and ncode asks first unless tools run
  unasked (`--yes`). ncode now speaks to HTTP MCP servers (`url`,
  `headers`) and passes a server's `env`.
