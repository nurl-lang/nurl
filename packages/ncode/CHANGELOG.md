# Changelog

All notable changes to this package are documented here.

## [0.1.0] — unreleased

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
