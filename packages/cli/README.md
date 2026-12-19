# cli

A command-line framework for NURL programs: subcommands, typed flags with
environment fallbacks, generated `--help` / `--version`, exit codes and
interactive prompts.

**Status:** stable. **Requires:** NURL 0.73.0 or later.

## Install

```toml
[dependencies]
cli = "^0.4"
```

```nurl
$ `deps/cli/src/cli.nu`
```

`cli.nu` builds on the standard library's `std/args` (parser), `std/term`
(TTY detection, ANSI colour, raw mode), `core/io` and `ext/env`, and has no
package dependencies.

## Example

```nurl
$ `deps/cli/src/cli.nu`

@ main → i {
    : Cli c ( cli_new `greet` `a tiny greeter` `1.0.0` )
    ( cli_flag_str  c `name` 110 `NAME` `who to greet` `world` `GREET_NAME` )
    ( cli_flag_bool c `loud` 108 `shout it` )
    ( cli_cmd c `hello` `print a greeting` \ CliCtx x → i {
        : String who ( ctx_str x `name` )
        ( nurl_print `hello, ` ) ( nurl_print ( string_data who ) )
        ? ( ctx_bool x `loud` ) { ( nurl_print `!` ) } {}
        ( nurl_print `\n` )
        ^ 0
    } )
    ^ ( cli_run c )
}
```

```text
$ greet hello --name Ada --loud
hello, Ada!
$ GREET_NAME=Env greet hello
hello, Env
$ greet --version
greet 1.0.0
```

## API

A `Cli` is a handle: every copy is the same CLI, and its last owner releases
it. `cli_free` releases it early; nothing has to be freed by hand.

Construction and run:

| Call | Result |
| --- | --- |
| `( cli_new prog about version )` | `Cli` |
| `( cli_run c )` | `i`: parses the process arguments, runs the matching command, returns its exit code |
| `( cli_free c )` | early release (optional) |

Flags are global: every command sees every flag. Each takes `long`, a
`short` character code (`0` for none) and a help line; value flags also take
a `metavar`, a default and the name of an environment variable (empty for
none):

| Call | Flag |
| --- | --- |
| `( cli_flag_bool c long short help )` | presence flag |
| `( cli_flag_str c long short metavar help dflt env )` | string |
| `( cli_flag_int c long short metavar help dflt env )` | integer (`dflt` is `i`) |
| `( cli_flag_float c long short metavar help dflt env )` | float (`dflt` is `f`) |

Commands. A handler has type `( @ i CliCtx )` and returns the exit code:

| Call | |
| --- | --- |
| `( cli_cmd c name help handler )` | registers a subcommand |
| `( cli_default c handler )` | registers the default command: it runs on a bare invocation and when the command token matches no subcommand; `ctx_arg x 0` is then the first parsed positional |

Inside a handler:

| Call | Result |
| --- | --- |
| `( ctx_str x name )` | `String`: the flag's value, else its environment variable, else its default, else empty |
| `( ctx_int x name )`, `( ctx_float x name )` | the same, parsed; `0` / `0.0` when it does not parse |
| `( ctx_bool x name )` | `b`: whether the flag was given |
| `( ctx_arg x idx )` | `String`: the `idx`-th positional after the command; empty when absent |
| `( ctx_nargs x )` | `i`: the number of positionals after the command |
| `( ctx_stdin x )` | `String`: standard input read to end of file |
| `( ctx_cmd x )` | `s`: the command name (empty under the default command) |

Prompts (`src/prompt.nu`, imported by `cli.nu`). They write the question to
standard error and read one line from standard input:

| Call | Result |
| --- | --- |
| `( cli_prompt question )` | `String`: the line; empty at end of file |
| `( cli_confirm question def )` | `b`: a line starting with `y`/`Y` is true, one starting with `n`/`N` false, anything else or an empty line is `def` |
| `( cli_password question )` | `String`: read with echo off when standard input is a terminal |

## Behaviour

- `--help` (and `-h`) prints the generated help: usage, the commands and the
  options with their defaults and environment variables.
  `prog <command> --help` prints that command's help. When one of the
  program's flags uses `-h` itself, help is reachable only as `--help`.
- `--version` prints `prog version` when no command is given.
- Exit codes: a command's handler decides its own. A parse error or an
  unknown command is `2`. A bare invocation without a default command
  prints the help and exits `1`; `--help` exits `0`.
- Colour is used only when standard output is a terminal and `NO_COLOR` is
  unset.

## Configuration

| Variable | Effect |
| --- | --- |
| `NO_COLOR` | set: no ANSI colour in help or errors |
| the `env` named by a flag | the flag's value when the flag is not given |

## Limits

- The command is the first non-empty argument that does not start with
  `-`, chosen before options are parsed, so an option value placed before the command
  is taken as the command: `prog --name Ada hello` routes `Ada`. Put the
  command first (`prog hello --name Ada`).
- Flags are global; there are no per-command flags.
- A boolean flag has no environment fallback.
- `ctx_int` and `ctx_float` read a value that does not parse as `0`; the
  program cannot tell it from a given `0`.
- `cli_password` has no line editing: control bytes below 32 are dropped,
  and DEL (127, what most terminals send for backspace) is kept as a
  character.

## Tests

`./tests/cli_test.sh` builds `tests/demo.nu` and `tests/demo_default.nu`
and checks routing, flags with environment fallbacks and defaults,
positionals, standard input, prompts, help, version and exit codes; with
AddressSanitizer available it re-runs the allocating paths under it.
