### Added

- **`process_run_ex` and `process_run_shell_ex`: a working directory and a
  timeout for a child process** (AGORA-1113). `( process_run_ex cmd args
  stdin cwd timeout_ms )` starts the child in `cwd` (`` = this process's
  own), and once it outlives `timeout_ms` (0 = no limit) — input still
  being fed or output long closed — kills it together with what it
  started: on POSIX the child leads a process group that is killed as one
  (a process that leaves the group, as a daemon does with setsid, is not
  in it), on Windows it runs in a job object, which holds them all — and returns
  what it had written, with `( output_timed_out o )` true and exit code
  137 (128 + SIGKILL) on both, even when the child itself had exited 0
  and only what it started held the output open. A group that cannot be
  signalled (its members changed credentials, as under `sudo -u`) is not
  waited for without end: the run returns `ProcessIo` after a short grace.
  `process_run_shell_ex` is the shell form (`/bin/sh -c`, or cmd.exe on
  Windows) and takes stdin too. A working directory that does not exist is
  `ProcessExecFailed`, not `ProcessNotFound`.
- **`env_config_dir`** (stdlib/ext/env.nu): where a program keeps its
  user's settings — `%APPDATA%` on Windows, `$XDG_CONFIG_HOME` (when
  absolute) or `~/.config` elsewhere.
- **`mcp_stdio_notify`** (stdlib/ext/mcp_stdio.nu): send an MCP
  notification.
- **Packages `openai` and `ncode`** (AGORA-1113). `openai` is a client for
  OpenAI-compatible chat APIs (OpenAI, nurllama, llama.cpp, vLLM, Ollama,
  LM Studio, …) with tool calling, streaming, and requests sent again
  after a passing failure; `ncode` is a coding agent for the terminal
  built on it: file and shell tools, MCP servers over stdio, interactive
  and one-shot modes, a setup wizard, on Linux, macOS and Windows.

### Fixed

- **`mcp_stdio_initialize` completes the MCP handshake** (AGORA-1113): it
  now sends the client's `notifications/initialized` after a successful
  `initialize`, as the lifecycle requires. A server that refuses requests
  until it has seen it — the Python SDK's does — answered every later call
  with an error.
- **`mcp_stdio_tools_list`, `_prompts_list` and `_resources_list` report a
  JSON-RPC error** (AGORA-1113) as the new `McpStdioRpc`, instead of an
  empty list: a server that failed the call looked like one with nothing
  to offer. They also follow `nextCursor`: a server that lists in pages
  was read only up to its first page. A `??` over `McpStdioErr` that names every variant adds an arm
  for `McpStdioRpc` (none in the repository did).
- **`env_temp_dir` and `env_config_dir` keep a trailing backslash on
  POSIX** (AGORA-1113): it is an ordinary file-name character there, and
  only `/` is trimmed; on Windows both separators still are.
- **`process_run` no longer hangs on a large stdin** (AGORA-1113). The
  input was written whole before the output was read, so a child that
  wrote more than a pipe holds before it had read all of
  its input waited on the parent while the parent waited on it. The input
  is now fed from the same loop that drains the output (POSIX), or from a
  thread of its own (Windows).

### Performance

- **nurlc keeps less of each source it reads** (AGORA-1113). Every file a
  compile reads is kept for the whole compile in its source snapshot,
  and whole-line comments are 39–61 % of the bytes of the library's
  larger files. A line that is only a `//` comment is now emptied in the
  snapshot, its newline kept: every line keeps its number, every
  diagnostic quotes the line it did, and text inside a backtick string
  is never touched. Lint reads files as written, and a file carrying the
  autodrop marker keeps its comments. Over 394 corpus programs the
  compiler's peak heap is 2.0 % lower and its RSS 0.8 % lower than
  before this change set, and compile time is 1.4 % lower; compiling
  nurlc itself takes 4.4 MB less. Two compiler functions that needed no
  `unsafe` lost it, so the compiler has one unsafe function fewer.
- **`process_run` reads a child's output straight into the capture**
  (AGORA-1113), at most 64 KiB a read and as much as the capture already
  holds, instead of through a 4 KiB buffer and a copy: a child that
  writes 50 MB is captured in half the time (1.31 s → 0.62 s over 20
  runs), and a small output keeps a small buffer.
