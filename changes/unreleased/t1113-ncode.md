### Added

- **`process_run_ex` and `process_run_shell_ex`: a working directory and a
  timeout for a child process** (AGORA-1113). `( process_run_ex cmd args
  stdin cwd timeout_ms )` starts the child in `cwd` (`` = this process's
  own), and once it outlives `timeout_ms` (0 = no limit) kills it together
  with every process it started — on POSIX the child leads a process group
  that is killed as one, on Windows it runs in a job object — and returns
  what it had written, with `( output_timed_out o )` true and exit code
  137 (128 + SIGKILL) on both.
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
