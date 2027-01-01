# Building NURL

The bootstrap uses **clang / LLVM 15+**, the host shell and standard system
utilities. It needs no Python, make or language-specific package manager.
The full POSIX test suite also requires `timeout` or `gtimeout`; the Windows
suite uses PowerShell 7. Clone the repo and run `./build.sh` (or `build.bat`
on Windows). The first compiler comes from a committed LLVM IR
snapshot, `compiler/nurlc_lastgood.ll` ([Bootstrap chain](#bootstrap-chain)).

Optional stdlib features (`sqlite3`, `X11`, `asound`, `opus`, `cuda`, `nvrtc`,
`sdl2`) pull in their own system libraries at link time only when a program
imports them; each degrades with a clear diagnostic when absent (TLS, QUIC,
HTTP/1–3, Postgres, deflate, and Zstandard are pure NURL with no C library
dependency). On Windows `sqlite3` is the system's own `winsqlite3.dll`: it is
always there.

## Prerequisites

| Tool | Purpose |
|---|---|
| clang / LLVM 15+ | Compile LLVM IR (`.ll`) to a native binary |
| Bash + standard POSIX utilities | Run `build.sh` and the POSIX test suite |
| `timeout` or `gtimeout` | Bound compiler and runtime execution in POSIX tests; Homebrew coreutils on macOS |
| PowerShell 7 (Windows) | Run `run_tests.ps1` |

**Windows** — install LLVM from [llvm.org/releases](https://llvm.org/releases/)
(the Windows installer adds `clang.exe` to `PATH`). Command Prompt,
PowerShell, or Git Bash all work.

**Linux (Debian/Ubuntu)** — `sudo apt install clang`

**Linux (Fedora/RHEL)** — `sudo dnf install clang`

**macOS** — `brew install llvm`, then put it ahead of Xcode's clang:
```sh
export PATH="$(brew --prefix llvm)/bin:$PATH"   # add to ~/.zshrc to persist
```
Homebrew's LLVM is **required**. Apple numbers its clang releases
independently of LLVM: `Apple clang version 15.0.0` (Xcode 15.4) is not
LLVM 15, and its IR parser rejects the mix of `i8*` and `ptr` that `nurlc`
emits. The build probes the compiler and stops with a message when it
cannot parse this IR. To keep Xcode's clang first on `PATH`, point the
build at Homebrew's:
```sh
export CLANG="$(brew --prefix llvm)/bin/clang"
```
Also `brew install coreutils`: the test runner stops a hung test with
`timeout(1)`, which macOS does not ship. Homebrew installs it as
`gtimeout`, which the runner looks for. What CI verifies per platform is in
[`PLATFORMS.md`](PLATFORMS.md).

**FreeBSD** — the base system already ships `clang`; `build.sh` needs `bash`
(`pkg install -y bash`), plus `pkgconf` + `sqlite3` for the SQLite FFI tests.

**Alpine / musl** — a source build; the shipped Linux archives need glibc.

## Step 1 — Build the C runtime

`./build.sh` (Step 2) compiles the C runtime for you, so most contributors
can skip straight to Step 2. Build it by hand only for the manual bootstrap
below:

```sh
clang -c stdlib/runtime.c -o stdlib/runtime.o      # Linux / macOS
clang -c stdlib\runtime.c -o stdlib\runtime.o      # Windows
```

> `stdlib/runtime.o` is not checked in. `./build.sh` compiles it with LTO,
> so after a build it is LLVM bitcode; the build also writes
> `stdlib/runtime.native.o`, a plain object for non-LTO linking, and on
> Linux and FreeBSD `stdlib/runtime.hot.bc`, the few functions of it that a program has
> in its own code ([One pass](#one-pass)).

## Step 2 — Bootstrap the self-hosting compiler

```sh
./build.sh        # Linux / macOS
build.bat         # Windows
```

The build script performs a complete bootstrap:

1. Links the committed `compiler/nurlc_lastgood.ll` snapshot →
   `build/nurlc_lastgood.bin` (stage 0).
2. `nurlc_lastgood.bin` compiles `compiler/nurlc.nu` → `build/nurlc_self` (stage 1).
3. `nurlc_self` compiles `compiler/nurlc.nu` again → `build/nurlc_self2` (stage 2).
   This compile must print no warning.
4. Verifies stages 1 and 2 produce **byte-identical LLVM IR** (the bootstrap fixed point).
   A `--quick` or `--san` build then keeps stage 1's executable as stage 2's:
   the same program.
5. Atomically replaces `build/nurlc` with the completed stage 2 executable
   and updates the compiler entry at the repo root.
6. Builds `build/nurlfmt` and `build/nurlpkg` (on Windows, run
   `tools\nurlfmt\build.bat` and `tools\nurlpkg\build.bat` yourself).
7. Runs the golden tests (`compiler/tests/run_tests.sh`; on Windows
   `run_tests.ps1`, which needs PowerShell 7). Each run's artifacts go under `build/tests/run.*`
   (`build/tests-san/` for sanitizer builds); a run keeps the newest
   `$NURL_TEST_KEEP_RUNS` (default 3) and removes older ones as it starts,
   never one still in progress.

It prints `BUILD SUCCESS & TESTS PASSED` on success, or the full log / diff
on failure. All artefacts land under `build/`.

| Flag | Effect |
|---|---|
| `--no-tests` | Skip step 7. The fixed point still has to hold. |
| `--no-corpus` | Of step 7, run the checks beside the corpus only. |
| `--quick` | Link stage 1 from parallel parts, `-O2`, and keep it once the fixed point holds. The build is about three times as fast and the compiler retires about 1% more instructions: for test jobs and work on the tree, not for a compiler that is shipped or measured. |
| `--san` | Build with sanitizers ([Sanitizer coverage](#sanitizer-coverage)); runs no tests. |
| `--refresh-bootstrap` | Refresh the committed snapshot first ([Bootstrap chain](#bootstrap-chain)). |

`build.bat` takes `--no-tests`.

A failed step fails the build and leaves the previous executables in place:
the compiler, the formatter and the package manager are each built aside and
renamed into place when complete. The program drivers (`nurl.sh`,
`nurl.bat`) publish an executable the same way, so a running process keeps
its old binary and a failed link keeps the previous one, with its coverage
notes, macOS debug bundle or Windows PDB.

**Clean:** `./clean.sh` / `clean.bat`.

**Manual bootstrap (if needed):**
```sh
mkdir -p build
# Stage 0: link the committed snapshot IR → a working boot compiler.
clang compiler/nurlc_lastgood.ll stdlib/runtime.o -lm -lpthread -o build/nurlc_lastgood.bin
# Stage 1: boot compiler self-compiles → fresh self-hosted nurlc.
build/nurlc_lastgood.bin compiler/nurlc.nu > build/nurlc.ll
clang build/nurlc.ll stdlib/runtime.o -lm -lpthread -o build/nurlc
```

## Compile a `.nu` file

**Recommended (automated):**
```sh
./nurl.sh myprogram.nu              # → ./myprogram          (Linux/macOS)
./nurl.sh myprogram.nu myoutput     # → ./myoutput
nurl.bat  myprogram.nu              # → myprogram.exe         (Windows)
```

**Manual (two-step):**
```sh
./nurlc myprogram.nu > myprogram.ll                          # or build/nurlc
clang myprogram.ll stdlib/runtime.native.o -lm -lpthread -o myprogram
./myprogram
```

> Link against `stdlib/runtime.native.o` (a real ELF object), not
> `stdlib/runtime.o`: after `./build.sh` the latter is LLVM bitcode, and a
> plain `clang` link rejects it with *"file format not recognized"*. The
> `-lm -lpthread` libraries are required.

### C functions of your own

A program that calls C code of its own declares the functions under `c`, calls
them from an `unsafe` function that vouches for them, and names their object or
library files in `NURL_EXTRA_OBJS` when it is built:

```nurl
& `c` @ add2 i a → i

// SAFETY: add2 takes a number and gives one; it is handed no memory.
unsafe @ plus_two i a → i { ^ ( add2 a ) }

@ main → i { ( nurl_println_int ( plus_two 40 ) ) ^ 0 }
```

```bash
cc -O2 -c mine.c && NURL_EXTRA_OBJS=mine.o ./nurl.sh main.nu
```

```bat
clang -O2 -c mine.c -o mine.obj
set NURL_EXTRA_OBJS=mine.obj
nurl.bat main.nu
```

The variable takes several names, and linker flags (`-Llibs -lfoo`), with a space
between them. On Windows one that has a space, a comma, `;`, `=` or a parenthesis in
it is quoted (`"C:\my libs\foo.lib"`); on Linux and macOS a name has no space in it.
On Windows the link runs in a directory of its own. The driver finds an object, a library
and the directory of a `-L` from yours; a path inside another flag is written whole
(`-Xlinker /DEF:C:\src\exports.def`).
`--certify` is refused together with the variable on Windows: a certificate does not
name what was linked in this way.

Another library name than `c` in the declaration (`` & `sqlite3` ``) is one that the
toolchain knows: nurlc refuses any other. The driver links the library when the
program calls one of the functions it looks for. Where the link still misses one,
name the library in the variable too (`-lopus`).

## What ends up in the `.ll`

`nurlc` emits only the functions `main` can reach. An import brings in a
whole module, and lowering all of it would spend most of the clang step on
code the link then deletes.

This happens in two steps:

- **A library function that nothing reaches is not compiled.** The signature
  prescan records which names each function body spells and which types each
  signature and type declaration names. `nurlc` follows them from the
  project's own files, `main`, every `%` block and the type of every global,
  and skips a function of `stdlib/` or `deps/` that nothing reaches. Every
  function of the project's own files is compiled, used or not, so it gets
  its diagnostics. The hooks of a type, which the compiler calls itself
  (`Vec_drop`, `Vec_clone`, `Vec_share`, `Vec_trace`), are reached with the
  type. If generated code still names a skipped function, it is compiled
  late from its kept source; `NURL_LAZY_TRACE=1` reports that. This step is
  off under `--no-dce`, `--lint`, `-g` and for files without `main`.
- **A compiled function that nothing reaches is not written.** This pass runs
  over the finished IR text: a function is live when something emitted names
  it. Roots are `main` and anything named at module scope (a `@__vt.…`
  vtable constant holds its method thunks there). A file with no `main` is a
  module for something else to link against, and is written whole.

The output is a sub-sequence of the unfiltered IR: nothing is rewritten,
reordered or renamed. Dropping a function that is still referenced would be
an undefined symbol at link time, never a wrong binary.

`nurlc --no-dce <file>` emits everything: for diffing IR between compilers,
or for linking a NURL object into a C program by hand.

## One pass

On Linux, with clang and with the bundled zig, and on FreeBSD `nurl.sh` compiles a program once, to machine code, and
links it with the runtime's machine code. No LLVM runs in the linker, so
nothing is optimised twice, and the 650 KB of the runtime's bitcode are not
read for the few functions a program needs of it. What a link-time
optimisation would add is there without one:

- **The module is the whole program.** `nurlc --whole-program` makes every
  function and global `internal` but `main` and what is exported: a C
  function that the program declares with `&` and defines, and the names in
  `--keep=`. So LLVM takes a function into its last caller, and drops one that
  nothing calls any more. A function of 200 lines of IR and more
  that has a loop and is called in none is `noinline`: its call costs nothing
  beside its body, with all of which its caller would be optimised again.
- **A trait object's method is called by name** where the program makes objects
  of that trait of four types at most. `( dyn Trait v )` is the one place that
  makes one, so `nurlc` knows them all at the end. The call compares the vtable's
  address with each instead of loading the method from it, and LLVM may put the
  method in its place. With one type nothing is left to ask.
- **The runtime's short functions are inlined.** An allocation that a
  freelist answers, a reference count, the release of a buffer and the
  questions about the CPU stand in `stdlib/runtime_hot.h`. `build.sh`
  compiles them into the runtime and once more into `stdlib/runtime.hot.bc`,
  which has their bodies and no definitions. clang gets that beside the
  program (`-mlink-builtin-bitcode`). (LLVM up to 16 passes them over when the program
  is IR; `build.sh` and `nurl.sh` try it, and build as with `NURL_LTO=thin` where
  it is so.)
- **The link drops the rest** of the runtime (`--gc-sections`).

By hand:

```sh
build/nurlc --whole-program myprogram.nu > myprogram.ll
clang -O3 -ffunction-sections -Xclang -mlink-builtin-bitcode \
      -Xclang stdlib/runtime.hot.bc -c myprogram.ll -o myprogram.o
clang -Wl,--gc-sections myprogram.o stdlib/runtime.native.o -lm -lpthread -o myprogram
```

The object is kept in the cache (`objs/`, below) under the bytes it was made
of, so building again what did not change is a link. `NURL_LTO=thin` links
bitcode instead, the runtime's too, and optimises there once more. `--debug`,
`--coverage`, `--certify`, `NURL_SAN`, macOS and Windows go their own
ways.

### The compiler that is shipped

The `nurlc` of every archive (Linux, Windows, FreeBSD) is compiled in one pass,
and by a profile of its own work: `tools/profile-nurlc.sh` compiles it with
counters, has it compile itself and two programs, and compiles it again by the
counts. It takes up to a quarter of an hour. On Linux the compiler then runs 18 %
fewer instructions on its own source and 13 to 16 % fewer on other programs; on
Windows it takes 13 % less time on its own source and 6 to 10 % less on others.
For a compiler of your own, with LLVM 17 or later and its `llvm-profdata`
(`tools/install-llvm.sh` installs both; an older clang takes no function of
the runtime into a program, and `build.sh` leaves it no `runtime.hot.bc`):

```sh
./build.sh
tools/profile-nurlc.sh --install
```

On Windows run `build.bat` first, and the script in Git's bash. The new
`build/nurlc` takes the old one's place once it has compiled `nurlc.nu` to the
bytes of the fixed point.

## Parallel lowering (`--split`)

The clang step is the longest part of a build, and over one module LLVM's
pipeline is single-threaded. So for a large program, 400 KB of IR and more,
`nurl.sh` asks `nurlc` for the module *as several independent modules*, one to
a core, and lowers them at once. The whole module still reaches stdout as
`myprogram.ll`; the parts are written beside it and removed after the link.

In [one pass](#one-pass) each part becomes machine code by itself, and a plain
link joins them:

- A function that is reached only through another one is in that one's part.
- What a part calls of another it has a copy of, where that is small or
  marked `inline`, so it is inlined there as in one module.
- What a part has to itself is `internal` in it.
- `nurlc` cuts the module near where the parts would be of one size, at the place
  that has the fewest calls across it.
- The program's own file, with the instances of generics that it asks for and the
  functions of up to 8000 bytes of IR that it alone calls, is one more part, if it is no
  larger than the others.
- A part says what its own code names and nothing else, so an edit changes the
  part it is in, and the objects of all others come out of [the
  cache](#the-caches). On four cores `examples/http_basic.nu` is built in 7 s, and
  in 2 with another text in `main`; `packages/nurl-cert` in 42 s and 9.

A program in parts runs nearly as fast as one compiled whole and is up to a tenth
larger. The rows of `bench/additional` are 1 % apart, less than their own spread; a
program of many small calls can take a few per cent more instructions (`nurlbox
sort` 3 %, a measurement in `packages/otel` 7 %). `NURL_SPLIT=0` gives those back. `examples/find.nu` builds in half of the time on four cores.

Elsewhere, and with `NURL_LTO=thin`, the parts are linked with ThinLTO, which
inlines across modules through its bitcode summaries and runs its own backend in
parallel. `build.sh` splits the throwaway stage-1 compiler so, and links the
stage-2 one it installs as `build/nurlc` as a single module (`--quick` installs
the split stage-1 one).

Controls:

| | |
|---|---|
| `NURL_SPLIT=0` | Never split: the smallest file. |
| `NURL_SPLIT=N` | At most `N` parts, and the one of the program's own file (default: one per core, capped at 16). |
| `NURL_SPLIT_MIN=BYTES` | Smallest a part may be, but for that one, for a program of any size (default: 163840 in one pass, for a program of 409600 and more; 131072 with ThinLTO). |

`nurlc` splits only as far as it can keep every such part above the floor: a small
module cut into parts runs measurably slower.

Splitting is off for `--emit-ir`, `--emit-asm`, `--certify`, `-O0`,
`NURL_SAN`, and `--debug` / `--coverage`. `nurlc` refuses `--split` together
with `--g`, because DWARF is a per-module metadata graph that a function's
`!dbg` attachments point into.

How the module is divided:

- A function goes to one part. The other parts that call it declare it.
- In one pass, the call graph's dominator tree says what goes together: a function
  that all ways lead to through another one belongs to that one. A subtree of more
  than half a part gives its largest branches away. What the program's own file calls
  does not count for this, so an edit there that calls the same functions of the
  library as before, in whatever order, moves none of them.
- In one pass, a small function (up to 2800 bytes of IR) is also in each part that
  calls it, with its own small callees, as far as the copies on the way to them have
  2800 bytes together. (The program's own part has all of them.) Where one function
  there names the copy it is `internal`, and `clang` inlines it whatever its size; where
  more do, and it has more than 1600 bytes, it is `available_externally`: `clang` may
  inline it, and makes no code of it, but of the body of one that takes a `Vec` and has
  a loop, which is a function by itself.
- With ThinLTO, a small function (up to 1600 bytes of IR) is copied as `linkonce_odr`
  into each part that calls it, with its own small callees. ThinLTO's import
  cannot stand in for the copy: it maps an imported function's struct types
  onto structurally equal ones of the importing module (every `Vec` is
  `{ ptr }`), and a call whose type differs from its callee's is never
  inlined.
- A `simd` function (spec §3.3b) stays in one part with its dispatcher, both
  clones and everything they call, because its callees must be inlined into
  the wide clone and vectorised there.
- Everything else is in a part because something there names it: the types, the
  `declare`s, the `private` globals and the `linkonce_odr` definitions, a copy in
  each part that asks for them. A module-level global is defined in the first part
  that names it and `external` in the others.
- A private name that ends in a number (`@.str.7`) is counted in its part.

A reference that lands in the wrong part is an unparseable module or an
undefined symbol, never a silently wrong binary.
`compiler/tests/split_equivalence.sh` rebuilds a varied corpus both ways in
every `./build.sh` that runs the tests, and compares the programs;
`compiler/tests/split_edits_ir.sh` edits a program and counts the parts that
differ; `compiler/tests/split_units_ir.sh` works the dominator tree out again and
looks where each function is.

Windows (`nurl.bat`) links a single module.

## The caches

On native Linux, `nurl.sh` keeps caches under `~/.cache/nurl`, so a rebuild
repeats only the work an edit touched:

1. **The compile** (`objs/`). The object is keyed by a SHA-256 of the IR and the
   flags, so a program or a part that an edit did not touch is a file copy. Entries
   unused for two weeks go, and the size is capped at `$NURL_OBJ_CACHE_MB`
   (default 2048), least recently used first, checked at most once an hour.
2. **The code generation of a thin link** (`thinlto-a64/`), for a program that
   is split. ThinLTO keys each module's optimisation and code generation by a
   hash of the module, everything it imports and the flags. Pruned to 2 GB.
3. **The toolchain probes** (`probes5.*`): whether clang parses the IR,
   which feature libraries link, and which spelling of the ThinLTO options
   the linker takes (GNU ld with LLVMgold `-plugin-opt,…`, or lld
   `--thinlto-…`; `zig cc` takes neither and links thin without them). They are
   keyed by the compiler binary, the library directories' mtimes and the
   stdlib feature sentinels, so installing a library or changing clang
   probes again.

At `-O2` and `-O3` the code of a program is made at O3, in one pass as in the
backend of a thin link (`-plugin-opt,O3`; the compile before that stays at your
`-O`). In a thin link this makes up for the second optimisation round a full-LTO
link gives. `-align-all-functions=6` puts each
function on its own cache line, so that the size of one function does not
move another's hot loop.

For the shortest edit loop on a mid-sized program, `NURL_SPLIT_MIN=16384`
cuts finer parts, so less is optimised again per edit. Parts that small cost
run speed.

Controls:

| | |
|---|---|
| `NURL_LTO=thin` | A program that is not split goes through a thin link too. |
| `NURL_LTO=full` | One full-LTO module, nothing cached. On Linux the code is slower than the default's: `runtime.o` is ThinLTO bitcode, which a full-LTO link optimises apart from the program, so no runtime function inlines into it. |
| `NURL_CACHE=0` | All caches off. |
| `NURL_CACHE_DIR=DIR` | Move the caches (default `$XDG_CACHE_HOME/nurl`). |
| `NURL_OBJ_CACHE_MB=N` | Cap the object cache at N MB (default 2048). |

The caches apply to native Linux builds. A thin link through `zig cc` goes
without its cache of code generation, for which zig has no option;
macOS builds link with plain `-flto`; Windows builds link without LTO.

## Debugging with `gdb` / `lldb` (DWARF)

NURL emits DWARF debug info, so a NURL binary drives under `gdb` / `lldb`
like any C-toolchain ELF: source-level breakpoints, single-step by `.nu`
line, `info locals`, `print x` with the NURL type name.

```sh
./nurl.sh -O0 --debug examples/fizzbuzz.nu            # DWARF, no optimisation
gdb -ex 'break fizzbuzz' -ex run ./examples/fizzbuzz  # break by name
gdb -ex 'break examples/fizzbuzz.nu:18' …             # break by source line
```

Pass `-O0` (or `-O1`): the default `-O2` inlines and reorders code, so a
source-line breakpoint may never fire. `nurl.sh` writes the binary
next to the source, so a program under `examples/` lands at
`./examples/fizzbuzz`, not `./fizzbuzz`.

- `nurlc --g <file>` emits `!DICompileUnit` / `!DISubprogram` /
  `!DILocation` / `!DILocalVariable` metadata into the IR.
- `nurl.sh --debug` forwards `--g` and links with `-g -rdynamic` against a
  non-LTO `runtime_debug.o`, which it builds when needed: an LTO link drops
  the DWARF.

Runtime panics print a stack backtrace before aborting; pipe each frame's
`binary+0xOFFSET` through `addr2line -e <binary>` to recover `.nu:LINE`
locations. Combine `NURL_SAN=1` with `--debug` for `.nu` locations in ASan
reports; `./build.sh --san` alone does not request NURL DWARF metadata.
End-to-end regression: `./tools/dwarf_test.sh` (no-op
when `gdb` isn't installed).

## Line and branch coverage

`--coverage` instruments generated NURL code with LLVM's GCOV pass. It
implies `--debug` and disables split lowering and LTO. Use `-O0` to
investigate individual source lines:

```sh
./nurl.sh --coverage --no-dce -O0 src/myprog.nu build/myprog
./build/myprog
cd build
llvm-cov gcov -b myprog.gcda
```

**A coverage report needs `--no-dce`.** Without it, a function nothing calls
is gone before it can be counted, and the report omits the gap instead of
showing it as never executed. The driver forwards `--no-dce` and
`--keep=a,b` to `nurlc`.

For a package's whole test suite rather than one program, `nurl-cov`
(`packages/nurl-cov`) does the build, the run, the merge across test
binaries and the report, and reads the coverage graphs in pure NURL.

Compilation writes `build/myprog.gcno`; a normal process exit writes
`build/myprog.gcda`. Runs accumulate counters. Both paths are absolute in
the generated module, so launching from another directory retains the
requested destination. Reports include imported NURL source files. The C
runtime is linked without coverage instrumentation.

`--emit-ir --coverage` preserves the mapping for a later `clang --coverage`
compile; `--emit-asm --coverage` emits instrumented assembly and its notes.
The compiler interface is `nurlc --coverage=PREFIX source.nu`: it emits
`!llvm.gcov` and DWARF metadata, and requires `clang --coverage` to lower
the IR and link the profiling runtime. Standard output always names the final
notes and data destinations, including the `.ll` artifact retained after a
linked build; that IR remains usable for a later coverage compile.

Drivers that stage executable publication can additionally pass the pair
`--coverage-notes=STAGED_GCNO --coverage-link-ir=STAGED_MODULE_LL`. From the same
source snapshot and compilation, the compiler writes a second module with the
staged notes destination and the final runtime data destination. The driver
links this module and publishes completed notes with the executable. Failed
compilation or linking leaves the previous executable and notes intact.
Both staging options require `--coverage=PREFIX` and each other; `--check`
creates no module artifacts.

The regression gate checks actual line and branch counts at `-O0` and
`-O2`, cumulative runs, imported files, and output paths containing spaces,
quotes and non-ASCII bytes: `python3 tools/tests/test_driver_coverage.py`.

## Sanitizer coverage

```sh
./build.sh --san --no-tests
python3 tools/sanitizer_controls.py
./compiler/tests/run_san_tests.sh
./tools/leakgate.sh
# Or instrument a single program with an ordinary built compiler:
NURL_SAN=1 ./nurl.sh -O0 --debug examples/fizzbuzz.nu
# …or for data races between threads and fibers:
NURL_SAN=thread ./nurl.sh -g prog.nu
./tools/tsan_gate.sh
```

`NURL_SAN=thread` instruments the generated code (`nurlc
--sanitize-thread`) and the C runtime with ThreadSanitizer, with no other
sanitizer beside it, and links `stdlib/runtime_tsan.o`. The allocator's
size-class cache is off in such a build, and the runtime tells TSan which
fiber runs where. `tools/tsan_gate.sh` runs corpus tests under it: the
scheduler, channels, locks and a TLS pair on every change, and every test
with threads (`--all`) in the weekly fuzz run.

A sanitized build needs a clang with compiler-rt, the library that holds
the ASan runtime. `NURL_SAN=1` never builds with the bundled zig, even on an
installed toolchain where zig is the default compiler, because `zig cc`
ships no ASan runtime: asked for `-fsanitize=address,undefined` it keeps
UBSan, drops ASan and exits 0, and a use-after-free would run clean. Without a system clang, `nurl.sh` stops and says so; set
`CLANG=/path/to/clang` for one under another name. The driver also rebuilds
a `stdlib/runtime_san.o` that lacks ASan, and fails a build whose runtime or
linked program has no `__asan_init`. `./build.sh --san` checks the compiler
it builds the same way.
`tools/tests/test_sanitizer_toolchain.py` covers these cases.

`nurlc --sanitize-address` marks every emitted function for LLVM's ASan
pass, including closures, drop glue, dyn/SIMD thunks and split definitions.
The driver, bootstrap, corpus and fuzz runners use this option. `./build.sh
--san` links stage 0 plain; stage 1 is instrumented, compiles itself under
the sanitizers, and becomes `build/nurlc` once the fixed point holds.

Detection controls require the expected ASan report and a failing exit for
heap out-of-bounds access, use-after-free and stack-use-after-return; valid
counterparts must produce the expected output without reports. They also
compile and execute split output. Optimisation can eliminate an invalid
access or inline a stack frame, so the stack-return control runs at `-O0`.
See [LLVM's ASan guide](https://clang.llvm.org/docs/AddressSanitizer.html).

What a sanitized build does not check:

- **Use after a NURL block ends.** The compiler emits no lexical
  `llvm.lifetime` boundaries, so `-fsanitize-address-use-after-scope` covers
  the C runtime only ([ADR 0005](adr/0005-no-lexical-stack-lifetimes.md)).
- **Undefined behaviour in generated code.** `-fsanitize=undefined` adds its
  checks to the C runtime. NURL's own arithmetic checks are part of the
  language and are in every build
  ([spec](spec.md#strictly-binary-2-operands)); `tools/tests/test_arithmetic_safety.py`
  covers them in normal, instrumented and split builds.

The whole runtime corpus runs with leak detection on (`detect_leaks=1`,
`use_stacks=0`; `LSAN_DETECT_LEAKS=0` opts out for a memory-safety-only
pass), so a leak fails a test like a use-after-free does. `tools/leakgate.sh`
additionally requires zero compiler leaks for the self-compile, recursive
drop generation and nested field stores, in both module emission modes.

## Bootstrap chain

Stage 0 links the committed snapshot, so anyone with `clang` can clone and
build:

- `compiler/nurlc_lastgood.nu` — the NURL source of the snapshot: `nurlc.nu`
  as it was when the snapshot was taken.
- `compiler/nurlc_lastgood.ll` — its LLVM IR. It names no target triple, so
  the same file bootstraps Linux, macOS, FreeBSD and Windows.

When a grammar or runtime-ABI change leaves the snapshot unable to compile
the current `nurlc.nu`, run `./build.sh --refresh-bootstrap`. It compiles the
current `nurlc.nu` with the existing `build/nurlc` and overwrites both
files; commit them together. Without the flag a build never changes them.

### Only stage 2 is optimised

Stages 0 and 1 each compile `nurlc.nu` once and are then thrown away, so
`build.sh` links them `-O0`: optimising them takes longer than the speed
gives back. Stage 2, the compiler that is kept, is linked `-O2`. The level
cannot change the result, because the IR a stage emits does not depend on it
and the fixed-point check compares that IR in every build. In a `--san` or
`--quick` build stage 1 is the compiler that is kept, and it is linked `-O2`.
Where lld links, the throwaway stages also ask it for code generation at
level 0 (`--lto-CGO0`): `-O0` alone leaves that at level 2, which was most of
the link.

## Continuous integration

Every pull request and every merge-queue group runs
[`.github/workflows/ci.yml`](../.github/workflows/ci.yml). Beside it run
[`windows-tests.yml`](../.github/workflows/windows-tests.yml) in the merge
queue and on pull requests labelled `ci:windows`, and
[`macos-tests.yml`](../.github/workflows/macos-tests.yml) on every push to
`main` and on pull requests labelled `ci:macos`.

**What a change runs in `ci.yml`:**

| Change | Jobs |
|---|---|
| `webdocs/**` alone | the web docs build |
| `formal/`, `changes/` or `CHANGELOG.md` alone | the generated-files and revert checks |
| other Markdown alone | the gate jobs, which hold every check that reads a `.md` file |
| `packages/` alone, when nothing outside `packages/` uses the changed packages (`tools/ci_package_only.py`) | the gate jobs, which compile the packages |
| anything else, in a pull request | the build, the corpus and the gates |
| anything else, in the merge queue | everything |

The queue classifies the whole group against `main`; only the Markdown and
`packages/` rows save it work.

**The full set.** The platform and sanitizer jobs (FreeBSD, ASan/UBSan, the
sanitizer corpus and the three unikernel jobs) take most of the runner time.
They run in the merge queue, on the commit that lands, and on a pull request
labelled `ci:full`. Adding the label re-runs the pull request's own run as
the full set, with no push (`ci-full-label.yml`). A pull request that changes
the compiler or the runtime also runs the ASan/UBSan job, which holds the
compiler's leak gate. Before queueing an ownership change, run the sanitizer
corpus locally (`./build.sh`, then `compiler/tests/run_san_tests.sh`): it is
a required check, and one that finds a fault in the queue ejects the pull
request. A skipped required check counts as passed, so a pull request can
join the queue without the full set.

**One toolchain a run.** The job *the toolchain, for this run's other jobs*
builds `./build.sh --no-tests --quick` once, and the gate and unikernel jobs
unpack it (`tools/ci_toolchain.sh`, `.github/actions/toolchain`); the sanitizer
jobs share a `--san` one, and `certify.yml`'s Linux jobs one with `nurl-cert`.
It names the tree it was built from, and a job of another tree refuses it. A new
job takes it with `needs: toolchain` and `uses: ./.github/actions/toolchain`.

**The corpus's objects.** A hundred programs of the corpus carry the network
stack, and clang takes two thirds of the corpus's time for them. Where
`NURL_TEST_OBJECTS=DIR` is set, the runners (`run_tests.sh`, `run_san_tests.sh`,
`run_nolibc_tests.sh`, `run_tests.ps1`) take the object of a program from `DIR` when its LLVM IR,
the compiler and the flags are those it was made with (`test_object`); `nurlc`
still compiles every program, and every program is linked and run. CI keeps
the objects of the commits `main` took (`.github/actions/test-objects`).
Unset, everything is compiled.

**The unikernel jobs** run in the queue, and with `ci:full`, for a change of
what they test: `unikernel/`, `compiler/`, `stdlib/`, `nurl.sh`, `build.sh`,
`tools/nurlpkg/` and the packages the guest runs (`swarm-mcp`, `nwasm`,
`wasmbuilder`). `unikernel gate` sums them up.

**The merge queue.** The queue tests `main` plus the queued pull requests as
one commit, merges exactly that commit (one squash per pull request), and
splits a failing group to find the one that broke it. A pull request that
does not conflict with `main` therefore needs no rebase when `main` moves:
queue it once its own checks are green (`gh pr merge <N> --squash --auto`).
The push to `main` that lands a queued commit runs no `ci.yml` jobs, and
`release.yml` accepts the queue's run for it. A push that did not come
through the queue runs everything. The first job of each new group's run
cancels the runs of groups the queue has dropped.

**A group that its pull request has tested.** When `main` has not moved since
a pull request's own run, the queue's group for it is the same files on the
same base. The jobs that both runs have (the build, the corpus, the gates and
`certify.yml`'s on Linux) are then not done again; the queue runs its own part: FreeBSD,
Windows, the sanitizers, the unikernel and the failure controls. A run that passed leaves
an artifact named after the two trees, and `tools/ci_tested.py` answers yes only
for that name, that pull request's present head and a run that passed as a whole.

**The proof and the certificates.** `formal.yml` and `certify.yml` start for
every pull request and every queue group. Their first job reads the diff
(`tools/ci_touches.py`), and the expensive jobs run only for a change that
touches `formal/` or the certificate chain; a diff that cannot be read, and a
change to the classifier or the workflow, count as touching it. A change of
`compiler/tests/` alone runs the interpreter gate (`tools/ncore/interp.sh`)
and no other part of the chain, unless it changes a program the chain's own
scripts name. A change of `stdlib/` runs the jobs that certify programs, the
parity job and the elab job, since those programs import the library, and none
of the other three. Each workflow ends in a job that always reports, **`formal gate`** and **`certify gate`**: it passes when its jobs passed or the change
does not touch them, and fails on anything else. A push to `main` of a commit
that the queue proved or certified runs neither again.

The jobs of `certify.yml` on Windows and AArch64 run in the queue, for every change of the
chain, and on a pull request labelled `ci:full`.

**`certify.yml`'s Lean work.** Each Linux job sets itself up with
`.github/actions/certify-setup` and takes a part: the selftest in two jobs
(`CERT_PART=A`, and `B` beside `C`, of `nurl-cert_test.sh`), the parity checks, elab in
Lean (`tools/ncore/elab_parity.sh`) and F.model (`tools/ncore/fmodel.sh`).
A change of `formal/`'s modules builds them in a job of their own, once for
all of these; any other change finds main's build in the cache.
Each runs its Lean checks `JOBS` at a time (default `nproc`). nurl-cert's own
certificate is made every night (`certify-coverage.yml`). `fmodel.sh` caps each Lean run at
`FMODEL_MEM` MB and runs one that goes past the cap again, alone and
uncapped, because the kernel check of a recursive model needs several times
the memory of the others. Each certify job restores `formal/.lake` from a
cache keyed by the toolchain, the lakefile and the hash of
`formal/**/*.lean`. Lake rebuilds a module whose sources changed, and
`tools/formal_cache_prune.sh` removes the build of a module whose source is
gone, which an `import` would otherwise still find. `formal.yml` reads no
cache.

**Squashing a branch.** Squash onto the branch's merge-base with `main`,
never onto `main`'s tip:

```bash
git fetch origin && git rebase origin/main          # only if you want main's commits under yours
git reset --soft "$(git merge-base HEAD origin/main)" && git commit
```

`git reset --soft origin/main && git commit` on a branch that is not rebased
onto that `origin/main` makes a commit whose tree is older than its parent:
it takes back every commit `main` gained since the branch started, tests
included, so every test stays green. The job *the change undoes no commit
already on main* fails such a pull request and lists the commits;
`python3 tools/check_pr_reverts.py` is the same check before you push. An
intended revert carries a line `reverts: <sha or #PR>` in the pull request
body, one entry per undone commit.

| Job / step | What it checks |
|---|---|
| build + bootstrap fixed point + test corpus | `build.sh` on Linux x86_64 — stage 1 and stage 2 give byte-identical IR, `nurlc.nu` compiles without a warning, and the golden tests pass |
| the change undoes no commit already on main | `tools/check_pr_reverts.py`, on a pull request — no commit among `main`'s last 200 is undone with nothing of it kept (a file it added gone again, a file it changed byte-identical to an older `main` version) unless the pull request body says `reverts:`; part of the required check above |
| soundness hole probes | `tools/fuzz/holes/check.sh` — every soundness probe is rejected or run clean under sanitizers |
| lends taken on | `tools/fuzz/lend_forms.py` — every way a value comes to be borrowed, given to every way one is taken on, runs clean under the sanitizers or is refused and listed in `lend_forms.refused`. That list also holds the known faults: such a form passes with those faults and no other |
| a struct with two owners | `tools/fuzz/split_owner.py` — a struct that several names own field by field, handed on in every way, runs clean under the sanitizers with the text it has where one name owns it all, or is refused and listed |
| who owns a value, against the base commit | `tools/fuzz/ownmatrix.py --base`, when the compiler or the library changes — 20,000 small safe functions over how a value is reached, handed on and left behind, another sample each run: none that the base's compiler has right may leak, use freed memory or read a wrong number with the change |
| formal soundness proof (Lean 4) | [`formal.yml`](../.github/workflows/formal.yml), for a change that touches `formal/`: `formal/check.sh` builds the proofs of A1, A2, A3, B, C, D and F (`A1.memory_safe`, `A2.memory_safe`, `A2.no_leak_end`, `A3.claim`, `A3.claim_made`, and the claim in full, `A3.claim_full`, `A3.claim_made_full`, among them), replays every declaration through the kernel, and fails unless every constant of the seven libraries rests on Lean's three standard axioms only (`#formal_gate`: a `sorry`, a `native_decide` and an axiom of the proof's own all fail it). The job `formal gate` reports for every change |
| diagnostic coverage, anchor & type-spelling gates | `tools/check_diag_coverage.sh`, `tools/check_diag_anchor.sh` and `tools/check_diag_nurl_types.sh` — every compiler diagnostic is exercised by a test, points at the right token, and names types as NURL spells them (no lowered LLVM types in a golden) |
| self-compile peak-RSS gate | `tools/memgate.sh` — compiling the compiler must stay under the memory budget |
| self-compile leak gate | `tools/leakgate.sh` — `nurlc compiler/nurlc.nu` must leak nothing under LSan; in the ASan/UBSan job |
| examples & package gates | every program under `examples/` compiles (`tools/check_examples.sh`); every ```` ```nurl ```` block in `docs/`, `README.md` and the package READMEs compiles, or is rejected with the diagnostic it is annotated with (`tools/check_doc_examples.sh`); package imports and versions are consistent (`tools/check_package_imports.sh`, `tools/check_package_version_strings.sh`); every package's `src/main.nu` and `src/<name>.nu` compiles as an installed consumer compiles it, and its IR (every function, `--no-dce`) is accepted by clang (`tools/check_package_entries.py --ir`) |
| stdlib symbol & builtins doc gates | `tools/check_stdlib_symbols.sh` and `tools/check_builtins_doc.sh` |
| plain HTTP stays plain | `tools/check_plain_http.py` — no import leads from an HTTP module of the library to a telemetry module, which a program would compile without using it |
| MCP servers from the checkout | `packages/nurl-mcp/tests/stdio_test.sh` (nurl-mcp built from the tree and driven over stdio as an agent drives it) and `nurlapi/e2e_local.sh --native-only` (the playground server against the checkout's toolchain: native builds, the diagnostics contract, the MCP surface) |
| `nurlfmt --check` | the whole tree is in canonical format (no drift) |
| HTTP leak + HTTP/2 & HTTP/3 conformance | `tools/leakcheck/run.sh`, `tools/h2spec_gate.sh` (h2spec), and `tools/h3spec_gate.sh` (49/49 h3spec over QUIC) |
| AddressSanitizer + UndefinedBehaviorSanitizer + LeakSanitizer | `build.sh --san` + the whole corpus under ASan/UBSan/LSan (CI: targeted controls in two jobs, the corpus in six parallel shards via `NURL_SAN_SHARD=i/n`) |
| ThreadSanitizer | `tools/tsan_gate.sh` — programs with threads and fibers, after a control program whose race must be reported |
| FreeBSD (VM) | full build + bootstrap + corpus on a real FreeBSD 14.2 guest (`vmactions/freebsd-vm`) |
| unikernel: the corpus with no libc (three shards) | the corpus built with no libc at all, plus the nolibc/runtime_bare unit gates — and the x86_64 PVH image under cloud-hypervisor as a second loader |
| unikernel: the guest under QEMU | the guest **booted** under QEMU on x86_64, AArch64 *and* RISC-V64 — devices, network demos, TLS, DNS, disk |
| unikernel: nurlc.wasm and the swarm appliance | `wasmc_gate.sh` (the compiler as wasm, in the guest, byte-identical IR) and `swarm_gate.sh` (the swarm-mcp appliance) |
| Windows x86_64 (`windows-latest`) | `build.bat` — bootstrap fixed point + the Windows golden corpus (`compiler/tests/outputs-windows/`), then `nurl.bat` builds and runs a program with the bundled zig *and* with clang, and builds piped source with `nurl.bat --stdin NAME` (diagnostics name NAME) |
| macOS ARM64 (`macos-15`, Apple Silicon) | `./build.sh` — stage1 ≡ stage2 fixed point + the full corpus against the **same goldens as Linux**, plus the `examples/` frontend gate |

A local `./build.sh` reproduces the first gate; `./build.sh --san` then
`./compiler/tests/run_san_tests.sh` reproduces the sanitizer gate; and
`./compiler/tests/nurlfmt_check.sh` reproduces the format gate. The
unikernel gate is `unikernel/run_nolibc_tests.sh` followed by
`unikernel/run_qemu_tests.sh` (and the `_arm64` / `_riscv64` variants —
each needs the matching `qemu-system-*`). In CI,
`NURL_QEMU_SKIP_APPLIANCE=1` leaves `wasmc_gate.sh` and `swarm_gate.sh` to a
job of their own.

The Linux jobs run inside a pre-baked container
(`ghcr.io/nurl-lang/ci:ubuntu24-<date>`, a copy of `nurllang/ci` on Docker
Hub, built from
[`containers/ci/Dockerfile`](../containers/ci/Dockerfile)) with clang/LLVM,
the FFI dev libraries, qemu + grub, gdb, zstd and the zig toolchain already
installed. CI pins the dated tag.
