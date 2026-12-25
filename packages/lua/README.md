# lua

A Lua 5.4 interpreter in safe NURL: the `lua` command, and a library that
runs Lua inside a NURL program. No function in it is `unsafe`.

**Status:** experimental. **Requires:** NURL 0.106.0 or later.

## Install

As a program:

```sh
nurlpkg install lua
```

As a library:

```toml
[dependencies]
lua = "^0.1"
```

```nurl
$ `deps/lua/src/lua.nu`
$ `deps/lua/src/value.nu`
```

`lua.nu` has the state and the calls, `value.nu` the type `Value`. No
dependencies beyond the standard library.

## Example

```sh
lua script.lua a b          # run a script; its arguments are in `arg` and `...`
lua -e 'print(1 + 1)'       # run a string
lua                         # on a terminal: read, run, print
```

```nurl
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `deps/lua/src/value.nu`
$ `deps/lua/src/lua.nu`

@ main → i {
    : ~ Lua l ( lua_new F )
    ( lua_set_global l `limit` @ Value { Int 4 } )
    : String src ( string_from `local t = {} for i = 1, limit do t[i] = i * i end return table.concat(t, ' ')` )
    ?? ( lua_run l src ( string_from `=squares` ) ) {
        F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
        T results → {
            ~ v results {
                ?? ( lua_text l v ) { T t → { ( nurl_print ( string_data t ) ) ( nurl_print `\n` ) } F _e → {} }
            }
        }
    }
    ^ 0
}
```

## CLI

```text
lua [options] [script [args]]

  -e stat   execute string 'stat'
  -i        enter interactive mode after executing 'script'
  -l mod    require library 'mod' into global 'mod'
  -l g=mod  require library 'mod' into global 'g'
  -v        show version information
  -E        ignore environment variables
  -W        turn warnings on
  --        stop handling options
  -         stop handling options and execute stdin
```

Exit codes: `0` success, `1` an error, or the code given to `os.exit`.
`LUA_INIT`, `LUA_PATH` and `LUA_CPATH`, and their `_5_4` forms, mean what they
mean to the reference implementation. The first ^C is the error
`interrupted!` in the script, the second ends the process.

## API

`lua.nu`:

| Call | Result |
| --- | --- |
| `( lua_new noenv )` | `Lua`: a state with the standard library; `noenv` as `-E` |
| `( lua_run l src name )` | `!( Vec Value ) String`: the chunk's results |
| `( lua_compile l src name )` | `!Value String`: the chunk as a function |
| `( lua_load_file l path )` | `!Value String`; the standard input's chunk when `path` is empty |
| `( lua_call l f args )` | `!( Vec Value ) String`: the results of a call |
| `( lua_get_global l name )` | `Value` |
| `( lua_set_global l name v )` | |
| `( lua_text l v )` | `!String String`: the value as `tostring` gives it |
| `( lua_close l )` | runs the finalizers that are left, writes what is buffered |

The error of `lua_run` and `lua_call` is a message with a traceback; the state
can be used after it. `name` is a chunk's name as `load` takes it: `=name`,
`@file`, or the text itself.

## How it works

- **Compiler.** `parse.nu` makes a syntax tree and resolves every name on the
  way; `gen.nu` makes register bytecode from it, in functions (`Proto`) whose
  instructions are plain structs.
- **Virtual machine.** `vm.nu` runs the frames of a coroutine in one loop.
  Calls of Lua functions, metamethods, `pcall` and `__close` are frames of
  that loop, never calls on the native stack: a coroutine may yield in any of
  them, and recursion ends in Lua's `stack overflow`. Only a library function
  that calls back (`table.sort`, `string.gsub`) starts a loop inside the loop,
  200 deep at most; there `yield` is an error, as in the reference.
- **Variables** that a closure captures live in a counted cell; the others are
  registers.
- **Memory** is counted, and NURL's cycle collector frees what refers to
  itself. `gc.nu` finds what a Lua program can reach when it has weak tables
  or finalizers, and clears and calls those as the manual says.

## Limits

- No C API: a C library cannot be loaded, and there is no userdata except
  files.
- `string.dump` gives this interpreter's own bytecode. It is no more to be
  trusted from strangers than the reference's: an edited one can stop the
  process with a panic, though not read or write outside its memory.
- `collectgarbage` has the reference's options, but there is one collector: a
  mode, a pause or a step size changes nothing but what the next call answers.
  `collectgarbage "count"` counts the objects of the program, in the sizes
  they have here.
- The time to make many tables that all stay alive grows faster than their
  number: a million small ones take about 20 seconds.
- `io.popen` for writing hands the command its input when the file is closed.
  An exit code above 128 is reported as a signal.
- `os.setlocale` knows the locale `C`, and `os.clock` gives the time since the
  state was made, not the time of the processor.

## Speed

The programs in `bench/`, against PUC Lua 5.4.7 built with `-O2`, on one core
of an x86-64 cloud machine, seconds of CPU:

| Program | lua | PUC Lua | |
| --- | --- | --- | --- |
| binarytrees | 0.66 | 0.21 | ×3.1 |
| coroutines | 0.31 | 0.16 | ×2.0 |
| fannkuch | 0.34 | 0.13 | ×2.6 |
| fib | 0.56 | 0.13 | ×4.2 |
| mandelbrot | 0.38 | 0.13 | ×2.9 |
| nbody | 0.99 | 0.37 | ×2.7 |
| objects | 1.00 | 0.26 | ×3.9 |
| queens | 0.13 | 0.05 | ×2.4 |
| sieve | 0.47 | 0.31 | ×1.5 |
| sort | 0.47 | 0.23 | ×2.0 |
| spectral | 0.47 | 0.15 | ×3.1 |
| strings | 0.17 | 0.14 | ×1.2 |
| words | 0.22 | 0.15 | ×1.5 |
| geometric mean | | | ×2.4 |

`bench/run.py LUA REFERENCE` measures them again. The interpreter is built as
one module (`NURL_SPLIT=0`); a build in parts is about a fifth slower.

## Tests

```sh
tests/lua_test.sh           # LUA_ROUNDS=… and LUA_SEED=… for other random programs
tests/lua_test.sh --san     # with AddressSanitizer, UBSan and LeakSanitizer
```

They run the programs in `tests/lua`, the official Lua 5.4.7 test suite in its
full mode, and random programs whose output must be the reference's.
`tests/official.py` lists the four places of the official suite that are left
out or changed, with the reason of each. The suite's own tests of the C API
need the reference's internal test library and do not run.
