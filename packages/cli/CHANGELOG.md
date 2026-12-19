# Changelog

## [0.4.5] — 2026-12-19

Requires NURL 0.73.0.

### Changed

- README.md follows the package documentation skeleton: install and import lines, a compiling example, the API, behaviour, configuration and limits. No code changed.

## [0.4.4] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- The builder checks the state out of its `Rc` (`rc_take` / `rc_restore`) and the run reads it (`rc_get`), instead of `rc_ptr`. No function is `unsafe` any more.
- 21 fewer functions are `unsafe` than in 0.4.3 (0 left).

## [0.4.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.4.2 does not compile under it.

### Changed

- `Cli` keeps its state in an `Rc` (stdlib/std/rc.nu) instead of an
  `rcbox`: the hooks are ordinary safe functions, and the state, which
  holds closures that may capture the handle, is collected when such a
  cycle is left unreachable.
- 2 fewer functions are `unsafe` than in 0.4.2.

### Fixed

- A command handler that captures its own `Cli` no longer keeps it alive
  for the rest of the process: the `Rc` cycle collector releases the pair.

## [0.4.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.4.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

## [0.4.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.4.0 does
not compile under 0.71.0.

## [0.4.0] — 2026-10-03

Requires NURL 0.69.0.

### Changed (breaking)

- `Cli` is a handle that releases itself: `( cli_new prog about version )` returns
  `Cli` (was `*Cli`, a heap pointer the caller had to free). Every builder and
  `cli_run` take the `Cli` handle (`cli_flag_str`/`_int`/`_bool`/`_float`, `cli_cmd`,
  `cli_default`, `cli_run`). Callers change `: *Cli c` to `: Cli c` and drop the
  `( cli_free c )` call — the last owner releases the strings, flags and commands.
  `cli_free` remains as an optional early release.
- A `CliCtx`'s `cli` field is a `Cli` handle (one more owner) instead of a `* Cli`
  back-pointer.

### Fixed

- `cli_run` and the default-command path no longer free the parser, token and argv
  vectors by hand; each command context gets its own copy of the parser and is
  dropped with everything it holds.
- `ctx_str` results and the strings handlers allocate are released by auto-drop —
  handlers no longer need `string_free`.

## 0.3.1

The command context owns its own copy of the parsed arguments, so `cli_run` releasing the parser no longer frees it twice under NURL 0.67.0's auto-drop (#1143).

## 0.3.0

`cli_free` now takes a **`sink`** parameter.

The compiler-ownership hardening in the toolchain (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time but this package was never republished, so the
registry has been serving 0.2.1 — the same version number, different
source — ever since. That is what this release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.2.0

Driven by migrating yoloe, redis and psql onto the facade:

- **`cli_default c handler`** — register a default command for programs that
  *are* the command (psql/redis-cli shape): a bare invocation runs it instead
  of printing usage, and a first positional that matches no subcommand (e.g.
  a `redis://…` connection URL) routes to it and stays readable as
  `ctx_arg 0`. Registered subcommands still win; the default is hidden from
  the help's command list and the usage line shows `[COMMAND]`.
- **Automatic help-short yield** — when a user flag claims short `-h`
  (psql-style `-h HOST`), the built-in help drops its short and remains
  reachable as `--help`.
- `ctx_arg` / `ctx_nargs` are default-command-aware (no command token to
  skip when the ctx carries an empty command name).

## 0.1.0

Initial release: `Cli` builder over std/args + std/term + ext/env —
subcommand dispatch, typed global flags with env fallbacks and defaults,
coloured `--help`/`--version`, exit-code conventions, and interactive
prompts (`cli_prompt` / `cli_confirm` / `cli_password`).
