# Changelog

## [0.1.3] — 2026-12-30

### Fixed

- `tests/lua_test.sh`: the official suite's test of ^C takes the shell's `$!` and the first line of the script it starts out of one pipe, and interrupted process 12 where the script was faster. The script waits half a second now.

## [0.1.2] — 2026-12-29

### Performance

- **A table with fractions as keys, or with multiples of a large power of two (`x << 32`), finds a key in constant time** (AGORA-2041). All of them shared one bucket: 8 000 keys `i + 0.5` set and read took 3 950 M instructions and take 15 M, where the reference takes 10.5 M.
- **A chain of n operations compiles in time proportional to n**: `a + a + …` of 8 000 terms 2 706 M → 18 M. Numbers are folded where the parser meets them, as the reference does.
- **`table.insert` and `table.remove` in the middle** of a table without a metatable move its elements as one block: 2 000 inserts at the front 1 211 M → 17 M, the reference 254 M.
- `tests/scaling.sh` counts what fifteen such scripts cost at n and at 4n.

## [0.1.1] — 2026-12-29

### Fixed

- `src/code.nu` imports the module whose `Value` it names, so it compiles by itself with a NURL that checks a type argument's name.

## [0.1.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- The Lua 5.4 language: a lexer and a parser that resolves names as it goes, a compiler to register bytecode and a virtual machine, with integers and floats, closures, metatables, `goto`, to-be-closed variables, coroutines, weak tables and finalizers. No function is `unsafe`.
- The standard library: base, `package`, `coroutine`, `string` (patterns, `format`, `pack`, `dump`), `utf8`, `table`, `math`, `io`, `os` and `debug`, with the reference implementation's messages.
- The `lua` command with the reference's options (`-e`, `-i`, `-l`, `-v`, `-E`, `-W`, `--`, `-`), its environment variables and its interactive mode.
- `src/lua.nu`, to run Lua inside a NURL program.
