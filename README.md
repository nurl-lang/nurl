# NURL — Neural Unified Representation Language

**Don't read the code. Read the certificate.**

NURL is a compiled systems language for code that AI writes. Its compiler refuses programs that misuse memory, says what to write instead, and can hand you a certificate, checked by Lean's kernel, of what your program does with memory and what it never does.

[![Prove it, a 77-second film about NURL. Every frame, note and word in it was computed by NURL programs.](webdocs/public/film/prove-it-wide.jpg)](https://nurl-lang.org/#film)

Paste this to your AI:

```text
Install NURL from nurl-lang.org, read its docs, and build me Game of Life.
Then prove it with nurl --certify, and show me the certificate.
```

**Site and documentation:** <https://nurl-lang.org> · **Playground and MCP endpoint:** <https://play.nurl-lang.org> · **The film's source:** [`examples/film/`](examples/film/README.md)

**NURL is looking for contributors.** Bug reports, examples, documentation, library modules and compiler work are all welcome: start with [`CONTRIBUTING.md`](CONTRIBUTING.md).

[![Sponsored by CodeRabbit](webdocs/public/graphics/sponsors/coderabbit-badge.svg)](https://www.coderabbit.ai)

---

## One minute with the compiler

`game.nu` gives its scores away on line 10 and uses them on line 11. It does not build:

```text
game.nu:11:5: error: 'scores' is used after it was moved: at line 10 it was handed to
'save', which takes it over. After that 'scores' is dead: free or read the value through
whatever owns it now, rebind 'scores' to a fresh value (= scores …), or hand on a copy
and keep the original: ( mem_dup scores ).
```

`nurl --certify` builds a program and then proves things about it. For [`examples/gameoflife.nu`](examples/gameoflife.nu):

| Claim | Status | What it says |
|---|---|---|
| `M.safe` | proved | It never reads or writes memory it does not own, on any run. |
| `M.leak` | proved | Everything it allocates it has released when it ends. |
| `N.cap` | proved | It never opens network connections, reads or writes files, starts other programs or reads the clock, among others. |

Not every program is covered yet: the certificate marks each claim proved, assumed or open. What it rests on: [`formal/CLAIM.md`](formal/CLAIM.md).

## What NURL is

- **A fixed-arity prefix grammar.** Every operator takes a fixed number of operands and comes before them: no infix, no precedence table, no closing delimiter. The parser is recursive descent with at most four tokens of lookahead (LL(k≤4)). The grammar is [`spec/grammar.ebnf`](spec/grammar.ebnf).
- **Single-owner memory, checked.** Values are dropped automatically at scope exit; owned values move, reads borrow. Raw memory, raw pointers and foreign calls are allowed only inside `unsafe` functions. Every program the compiler accepts without an `unsafe` function of its own is memory-safe and leak-free, data races included ([`docs/MEMORY.md` §6.2](docs/MEMORY.md#62-the-guarantee)), except for the open soundness holes listed in [`docs/LIMITATIONS.md`](docs/LIMITATIONS.md). A calculus that models the ownership and concurrency rules is proven sound in Lean 4 ([`formal/CLAIM.md`](formal/CLAIM.md)).
- **A deterministic, self-hosted compiler.** The compiler, [`compiler/nurlc.nu`](compiler/nurlc.nu), is written in NURL. The same source always produces the same LLVM IR, and the bootstrap accepts a build only when the compiler, compiled by itself twice, produces byte-identical IR.
- **Diagnostics that name the fix.** An error states what was expected, what was found, and the correct form. CI fails a change that adds a diagnostic no test makes the compiler print (`tools/check_diag_coverage.sh`).
- **LLVM code generation.** One pipeline targets Linux, Windows, macOS, FreeBSD, `wasm32-wasi`, Linux ARM64 and RISC-V64, and bootable unikernel images in which the program is its own kernel (x86_64, AArch64, RISC-V64; no host OS, no libc). Support tiers: [`docs/PLATFORMS.md`](docs/PLATFORMS.md).

```mermaid
flowchart LR
  src["NURL source (.nu)"] --> nurlc["nurlc: lexer, parser, checks, code generation"]
  nurlc --> ll["LLVM IR (.ll)"]
  ll --> clang["clang or zig cc"]
  clang --> native["native executable"]
  clang --> wasm["wasm32-wasi module"]
  clang --> uk["unikernel image"]
```

---

## Install

Prebuilt toolchain (`nurl`, `nurlc`, `nurlpkg`, `nurlfmt`, `nurl-cert`) for Linux x86_64 and ARM64 (glibc 2.28 or later), FreeBSD x86_64 and Windows x86_64. The Linux and Windows archives bundle `zig cc`, so building a program there needs no system compiler; on FreeBSD it needs clang 15 or later.

```bash
curl -fsSL https://nurl-lang.org/install.sh | sh
```

```powershell
irm https://nurl-lang.org/install.ps1 | iex
```

The toolchain installs into `~/.nurl`. Then:

```bash
nurl --version             # the installed version
nurl upgrade               # move to the newest release in place
nurlpkg install <name>     # fetch, build and install a program from reg.nurl-lang.org
```

`nurl upgrade` (also `nurl update`, `nurlpkg self-update`) keeps the registry token, the model cache and every program installed with `nurlpkg install`. `nurlpkg update` is a different command: it updates a project's dependencies.

### Build from source

macOS, Alpine/musl and contributors build from source. The build needs clang/LLVM 15 or later and bash (on macOS, Homebrew LLVM and coreutils):

```bash
git clone https://github.com/nurl-lang/nurl.git
cd nurl
./build.sh                  # builds the C runtime, bootstraps the compiler, runs the tests
```

Windows uses `build.bat`. Prerequisites per OS, the bootstrap chain and debugging are in [`docs/BUILDING.md`](docs/BUILDING.md). `./install.sh` additionally builds the language server and installs the VS Code extension ([`docs/TOOLING.md`](docs/TOOLING.md)).

---

## First program

`hello.nu`:

```nurl
@ main → i {
    ( nurl_println `Hello, NURL!` )
    ^ 0
}
```

```bash
nurl hello.nu               # in a source checkout: ./nurl.sh hello.nu, or .\nurl.bat hello.nu on Windows
./hello                     # on Windows: .\hello.exe
```

`nurl` compiles the file to LLVM IR with `nurlc`, then lowers and links it into an executable named after the source file (`hello`, or `hello.exe` on Windows). The first build after an install also builds the bundled C library and takes longer than the ones after it.

A program with a mistake is not built; the message says where it is and what to write:

```nurl expect-error="'n' is bound without a '~', so it does not change"
@ main → i {
    : i n 5
    = n 6
    ^ 0
}
```

```text
bad.nu:3:9: error: 'n' is bound without a '~', so it does not change. Write ': ~ i n' for ': i n' on line 2.
    = n 6
        ^
```

The tutorial at <https://nurl-lang.org/docs/tutorial> continues from here.

---

## First package

A project with a `nurl.toml` can use packages from [reg.nurl-lang.org](https://reg.nurl-lang.org) and has its tests run by `nurlpkg test`:

```bash
mkdir trend && cd trend
nurlpkg init trend                     # writes nurl.toml
nurlpkg add chart --version "^0"       # a library that draws charts in the terminal
mkdir src tests
```

`src/trend.nu`:

```nurl
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `deps/chart/src/chart.nu`

@ trend_line ( Vec f ) values → String {
    : String line ( chart_sparkline values )
    ( string_push_str line ` ` )
    ( string_push_int line ( vec_len [f] values ) )
    ( string_push_str line ` values` )
    ^ line
}
```

`src/main.nu`:

```nurl ignore="imports the file above; the README's steps are run as a package"
$ `src/trend.nu`

@ main → i {
    : ( Vec f ) values ( vec_new [f] )
    ( vec_push [f] values 1.0 )
    ( vec_push [f] values 3.0 )
    ( vec_push [f] values 8.0 )
    ( nurl_println ( string_data ( trend_line values ) ) )
    ^ 0
}
```

`tests/trend_test.nu`, a program that ends with status 0 when it passes:

```nurl ignore="imports src/trend.nu; the README's steps are run as a package"
$ `src/trend.nu`

@ main → i {
    : ( Vec f ) none ( vec_new [f] )
    : String line ( trend_line none )
    ^ ? ( nurl_str_eq ( string_data line ) ` 0 values` ) 0 1
}
```

```bash
nurlpkg build && ./trend               # fetches chart into deps/, prints ▁▃█ 3 values
nurlpkg test                           # PASS trend_test
```

`nurlpkg` writes the versions it chose to `nurl.lock`. Commit that file; leave `deps/` and the built files out. The rest of the package manager: [`docs/TOOLING.md`](docs/TOOLING.md#package-manager-nurlpkg).

---

## Syntax at a glance

The structure is always `OP ARG1 … ARGN`. Types are short keywords: `i` (i64), `u` (u8), `f` (f64), `b` (bool), `s` (string), `v` (void), `*T` (pointer, in `unsafe` code), and the sized types `i8` `i16` `i32` `u16` `u32` `u64` `f32`. Operators are sigils: `:` bind, `=` assign, `@` define, `→` result type, `.` member, `?` conditional or option, `??` match, `~` loop or mutable, `!` not or result, `\` closure or try, `^` return, `#` cast, `%` trait, `$` import.

```nurl
: | Json { JNull  JBool b  JNum i  JStr s }

@ describe Json v → s {
  ^ ?? v {
      JNull   → `null`
      JBool x → ? x `true` `false`
      JNum n  → ( nurl_str_int n )
      JStr s  → s
    }
}
```

A call is always parenthesised, `( fn args )`; a bare identifier is a name lookup. Bindings are immutable unless declared with `: ~`. The type system is static, inferred and algebraic (sum types with `|`, structs), with no subtyping; an integer and a float never convert into each other without a cast. The normative language reference is [`docs/spec.md`](docs/spec.md).

---

## Testing and CI

Every change that touches code runs the bootstrap fixed point and the test corpus on Linux x86_64, FreeBSD 14.2 and Windows x86_64, the corpus under AddressSanitizer and UndefinedBehaviorSanitizer, and the unikernel guests under QEMU on x86_64, AArch64 and RISC-V64. macOS ARM64 runs the same corpus against the Linux goldens on every push to `main`, on pull requests labelled `ci:macos`, and before every release. The gates and how to run each locally: [`docs/BUILDING.md`](docs/BUILDING.md#continuous-integration).

The benchmark suite in [`bench/`](bench/README.md) compares NURL with C, Rust, Node and Python implementations of the same programs, timing a row only after every implementation prints the same result. Measured reports are published on the [`bench-data`](https://github.com/nurl-lang/nurl/tree/bench-data) branch; numbers are machine-specific.

---

## Tooling

- `nurlc` — the compiler; `nurl` — the build driver around it.
- `nurlpkg` — package manager, test and benchmark runner, client of the registry at [reg.nurl-lang.org](https://reg.nurl-lang.org).
- `nurlfmt` — the canonical formatter ([`docs/FORMAT.md`](docs/FORMAT.md)).
- `nurl-lsp` and the VS Code extension — from a source checkout's `./install.sh`.
- `nurlpkg install nurl-mcp` — drive the local toolchain from an agent over MCP; the hosted MCP server is <https://play.nurl-lang.org/mcp> ([`docs/PLAYGROUND.md`](docs/PLAYGROUND.md)).
- `nurlpkg install wasmbuilder` compiles to `wasm32-wasi` locally; `nurlpkg install nwasm` runs a module on a WebAssembly runtime written in NURL.

Details: [`docs/TOOLING.md`](docs/TOOLING.md).

---

## Documentation

The documentation site is <https://nurl-lang.org/docs>. In this repository:

| Topic | Document |
|---|---|
| Language reference (normative) | [`docs/spec.md`](docs/spec.md) |
| Grammar | [`spec/grammar.ebnf`](spec/grammar.ebnf) |
| Memory model, ownership rules and the guarantee | [`docs/MEMORY.md`](docs/MEMORY.md) |
| Mechanized soundness proof (Lean 4) | [`formal/README.md`](formal/README.md) |
| Known limitations | [`docs/LIMITATIONS.md`](docs/LIMITATIONS.md) |
| Standard library guides | [`docs/stdlib/`](docs/stdlib/README.md) |
| Building, bootstrap, debugging, CI | [`docs/BUILDING.md`](docs/BUILDING.md) |
| Platforms and support tiers | [`docs/PLATFORMS.md`](docs/PLATFORMS.md) |
| Editor, language server, package manager | [`docs/TOOLING.md`](docs/TOOLING.md) |
| Canonical source format | [`docs/FORMAT.md`](docs/FORMAT.md) |
| Async runtime (fibers) | [`docs/ASYNC.md`](docs/ASYNC.md) |
| Networking | [`docs/NETWORKING.md`](docs/NETWORKING.md) |
| Cryptography and TLS | [`docs/CRYPTO.md`](docs/CRYPTO.md) |
| Distributed systems | [`docs/DISTRIBUTED.md`](docs/DISTRIBUTED.md) |
| Deterministic simulation | [`docs/SIMULATION.md`](docs/SIMULATION.md) |
| HTTP API, playground and MCP server | [`docs/PLAYGROUND.md`](docs/PLAYGROUND.md) |
| Unikernel | [`unikernel/README.md`](unikernel/README.md) |
| Compiler internals | [`docs/dev/COMPILER_INTERNALS.md`](docs/dev/COMPILER_INTERNALS.md) |
| Design decisions | [`docs/adr/`](docs/adr/) |
| Examples | [`examples/README.md`](examples/README.md) |
| Roadmap · Changelog · Contributing · Releasing | [`ROADMAP.md`](ROADMAP.md) · [`CHANGELOG.md`](CHANGELOG.md) · [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`RELEASING.md`](RELEASING.md) |

---

## Repository layout

| Path | Contents |
|---|---|
| `spec/grammar.ebnf` | The grammar |
| `compiler/nurlc.nu` | The self-hosted compiler |
| `compiler/nurlc_lastgood.{nu,ll}` | The committed bootstrap snapshot (source and IR) |
| `compiler/tests/` | Test programs, the test runner and the golden outputs |
| `stdlib/` | The C runtime (`runtime*.c`) and the standard library (`core/`, `std/`, `ext/`, `net/`, `dist/`, `hal/`, `fs/`) |
| `formal/` | The Lean 4 soundness proof |
| `packages/` | First-party packages published to reg.nurl-lang.org |
| `examples/` | Example programs |
| `nurlapi/` | Compiler as a service: the playground, cross-compile endpoints and the MCP server |
| `unikernel/` | Bootable unikernel images |
| `tooling/vscode-nurl/` | VS Code extension |
| `tools/` | Language server, formatter, package-manager build scripts and CI gates |
| `docs/` | Topic documentation |
| `webdocs/` | The nurl-lang.org site |
| `bench/` | Benchmark suite |
| `build.sh`, `build.bat` | Bootstrap and test driver |
| `nurl.sh`, `nurl.bat` | Build driver for one `.nu` file |

---

## Sponsors

NURL development is sponsored by [CodeRabbit](https://www.coderabbit.ai).

---

## License

Copyright (c) 2026 The NURL Project Developers. Dual-licensed under either of
[MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE) at your option. SPDX
identifier: `MIT OR Apache-2.0`.

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in the work by you, as defined in the Apache-2.0
license, shall be dual-licensed as above, without any additional terms or
conditions.
