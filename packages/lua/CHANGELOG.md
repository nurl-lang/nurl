# Changelog

## [0.1.5] — 2026-12-31

### Fixed

- `tests/differential.py`: the random programs no longer ask for `(-0.0) - (0)` (AGORA-2222), which failed about one nightly run in three. The reference is wrong there: it answers 0.0 for a constant 0, and -0.0 for a variable that holds 0. This interpreter answers -0.0 both ways, which is right, and is unchanged.

## [0.1.4] — 2026-12-30

### Fixed

- **A chunk or a function that begins with `if true then` ended the process** (AGORA-2083), with `index out of bounds`: the first condition of an `if` that needed no code was looked for before the first instruction. Behind another `if` whose block is empty it moved that one's line, which a line hook saw.
- **A long chain of operators, indexes or calls ended the process** (AGORA-2083), some 20 000 of them on the main thread's stack and far fewer on a small one, `load` of a stranger's text included: `a + a + …`, `a and a and …`, `a.b.b…`, `f()()…`. The parser made a tree of a chain that was as deep as the chain is long, and the compiler walked it by calls. A chain is a list now. 100 000 links compile in 0.02 s, as many as you like do.
- A chain of more than 250 methods (`a:m():m()…`) or comparisons (`a == b == c…`) had `too many registers`. Each took a register of its own; the reference uses one.
- An error about a value at the end of a long chain, `a.b.b….x.y` with `x` nil, ended the process while the message was made. (It ends the reference's, too.)

### Performance

- Compiling a script takes 1 % fewer instructions (the official test suite's files): a name that the chunk has met makes no new string, and a keyword is told by its first letter. A source of 11 MB takes 16 % more memory while it is compiled, 450 → 523 MB, for the list that each chain has.
- `tests/scaling.sh` counts six more shapes.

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
