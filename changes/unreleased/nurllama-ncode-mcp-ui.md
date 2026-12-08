### Added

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
