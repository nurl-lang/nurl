# Changelog

## [0.1.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- The Lua 5.4 language: a lexer and a parser that resolves names as it goes, a compiler to register bytecode and a virtual machine, with integers and floats, closures, metatables, `goto`, to-be-closed variables, coroutines, weak tables and finalizers. No function is `unsafe`.
- The standard library: base, `package`, `coroutine`, `string` (patterns, `format`, `pack`, `dump`), `utf8`, `table`, `math`, `io`, `os` and `debug`, with the reference implementation's messages.
- The `lua` command with the reference's options (`-e`, `-i`, `-l`, `-v`, `-E`, `-W`, `--`, `-`), its environment variables and its interactive mode.
- `src/lua.nu`, to run Lua inside a NURL program.
