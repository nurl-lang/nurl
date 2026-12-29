# Tooling

Host tools alongside the compiler: a formatter (`nurlfmt`, built by
`build.sh`), a language server (`nurl-lsp`), a package manager
(`nurlpkg`), an API-doc generator (`nurldoc`) and a REPL (`tools/repl`)
— each of the latter four builds with its own `tools/<name>/build.sh`.
An editor extension wires the LSP into VS Code / Cursor / Windsurf. On
top of those, registry packages extend the toolchain itself:
`nurl-mcp` (LLM agents drive the local compiler over MCP) and the wasm pair
`wasmbuilder` / `nwasm` (compile NURL to wasm32-wasi and run it, fully
locally).

The build driver also supports [GCOV coverage](BUILDING.md#line-and-branch-coverage), including
source and branch counters, imported modules and reusable LLVM IR artifacts.

## Editor support

Syntax highlighting **plus a full Language Server** (go-to-definition,
hover, document outline, completion, workspace symbol search, folding,
`nurlfmt`-backed formatting, live compile diagnostics) for VS Code, Cursor,
and Windsurf lives in [`tooling/vscode-nurl/`](../tooling/vscode-nurl/).

**One-command install from a checkout:**
```bash
git clone https://github.com/nurl-lang/nurl.git
cd nurl
./install.sh
```

`install.sh` may be run again at any time. It bootstraps the compiler,
builds `nurl-lsp`, symlinks it into `~/.local/bin/`, packages the VS Code
extension, and installs it via the editor's CLI (`code` / `cursor` /
`windsurf`, whichever is on `PATH`). Flags: `--no-vscode`, `--no-path`,
`--force`, `--uninstall`.

**Manual install:** `./build.sh` then `./tools/nurl-lsp/build.sh`, then in
the editor `Ctrl+Shift+P` → "Extensions: Install from VSIX…" and select the
packaged `.vsix` under `tooling/vscode-nurl/`.

The browser playground ships a Monaco port of the same tokenizer — no
install required (see [`PLAYGROUND.md`](PLAYGROUND.md)).

## Canonical formatter (`nurlfmt`)

`./build.sh` produces `build/nurlfmt` — a deterministic, opinionated source
formatter analogous to `gofmt` / `rustfmt`. The full rule set is specified
in [`FORMAT.md`](FORMAT.md).

```bash
./nurlfmt.sh <file.nu>              # format → stdout
./nurlfmt.sh --write   <file.nu> …  # rewrite in place
./nurlfmt.sh --check   <file.nu> …  # CI gate; exit 1 if non-canonical
cat src.nu | ./nurlfmt.sh           # stdin → stdout
```

Round-trip acceptance — every shipped `.nu` file round-trips
byte-for-byte: `fmt(fmt(x)) == fmt(x)` AND `nurlc(fmt(x)) == nurlc(x)`,
enforced by `compiler/tests/nurlfmt_idempotent.sh`.

## Documentation examples

Every ```` ```nurl ```` block in `docs/*.md`, `docs/stdlib/*.md`,
`README.md`, the package READMEs and the webdocs pages listed in
`WEBDOCS_PAGES` (`tools/check_doc_examples.py`) is compiled by
`tools/check_doc_examples.sh` (a CI gate). Readers and agents copy these
blocks verbatim, so an example that does not build — a missing import,
an API that has since changed — is a bug in the docs.

```bash
./tools/check_doc_examples.sh                  # everything (needs build/nurlc)
./tools/check_doc_examples.sh docs/MEMORY.md   # one file
./tools/check_doc_examples.sh -v docs/spec.md  # also print failing blocks as compiled
```

Each block becomes a compilation unit run through `nurlc --check` (the
full frontend, no IR written), all blocks in parallel; a failure is
reported as `file.md:line`, with the compiler's diagnostics mapped back
to the Markdown line they came from. A block that defines `@ main` is
compiled as written. A fragment keeps its declarations (and the globals
between them) at the top level, and its statements become the body of
`@ main → i`. **Nothing is imported for you**: a block names its own
`$` imports, so what a reader copies resolves.

The fence's info string says what the block is:

| Fence | Meaning |
|---|---|
| ```` ```nurl ```` | must compile |
| ```` ```nurl expect-error="TEXT" ```` | must be rejected, and every error in it must contain one of the TEXTs (repeatable) — the documented diagnostic is pinned, so a reworded message fails the doc that quotes it |
| ```` ```nurl flags="--lint" expect-warning="TEXT" ```` | must compile and warn with TEXT; only `--lint` warns |
| ```` ```nurl flags="--strict-borrowck" ```` | extra `nurlc` flags |
| ```` ```nurl params="T a U b" ```` | the statements are the body of a function taking these parameters — the snippet's free names, of any type, with nothing to construct |
| ```` ```nurl unsafe ```` | the wrapper function is `unsafe` (raw pointers, FFI) |
| ```` ```nurl continue ```` | the previous `nurl` block of the file is prepended (a walk-through split by prose) |
| ```` ```nurl ignore="REASON" ```` | not compiled; the reason is required |

Context the prose has already introduced goes in an HTML comment, which
renders as nothing: `<!-- doctest-prelude … -->` on the lines right
before a fence is prepended to that block, and `<!-- doctest-file-prelude
… -->` anywhere in a file to every fragment of the file (a package
README's import and the handle its snippets share). An MDX page has no
HTML comments: there the two are `{/* doctest-prelude … */}` and
`{/* doctest-file-prelude … */}`. `$ deps/<pkg>/…`
imports resolve to the in-tree package, as they would once installed.

In `docs/` and `README.md` an untagged fence is an error — output and
diagrams are `text`, shell sessions `sh` — so a NURL example cannot opt
out by omission. `docs/dev/` is not checked.

## Language Server (`nurl-lsp`)

`./tools/nurl-lsp/build.sh` produces `build/nurl-lsp` — a stdio JSON-RPC
server with diagnostics, go-to-definition, hover, document symbols,
completion, formatting, workspace symbol search, and folding ranges. Wired
to the editors through the `tooling/vscode-nurl` extension.

The server finds `nurlc` and `nurlfmt` from initialization options
`compilerPath` / `formatterPath`, then `NURLC` / `NURLFMT`, then beside its
own executable, then on `PATH`. Explicit configuration takes precedence even
if it is invalid: execution failures produce diagnostics or formatting errors.
An installed layout can put all three binaries in `<prefix>/bin` or
`<prefix>/build` and its sources in `<prefix>/stdlib`. The server discovers
that stdlib directory unless `NURL_STDLIB` or `stdlibRoot` selects another.
The current toolchain installer does not bundle the LSP automatically; build
and place the server alongside the compiler or configure its paths explicitly.

Initialization selects the workspace root for project imports. Each diagnostic
compile passes the current document over stdin with its original filename:
`nurlc --lint --stdin --check -- <file.nu>`. This preserves sibling imports,
source locations and unsaved edits without writing source temporary files.
`--check` performs the normal semantic checks but discards buffered LLVM IR;
it does not write stdout IR or split files. The compiler still constructs IR
during its fused frontend walk. `--stdin` also works without `--check` for
ordinary compilation, including a logical filename that does not exist yet.

The server uses UTF-16 positions for diagnostics, cursor lookup and formatting,
percent-encoded file URIs for imported definitions, and related locations for
errors in imported files. Its declaration index remains a lightweight scanner,
not compiler name resolution; duplicate names, invalidation and other editor
features require their own coverage. The synchronous subprocess API also has
no per-request timeout. These limits are not closed by the diagnostics tests.

After building the compiler and server, exercise relocated binaries and a
separate consumer project with `python3 tools/tests/test_lsp_toolchain.py`.
`python3 tools/tests/test_source_io.py` independently tests the C source readers
under ASan/UBSan, including capacity boundaries, pipes and I/O failures.

## Package manager (`nurlpkg`)

`./tools/nurlpkg/build.sh` produces `build/nurlpkg` — a Cargo-shaped package
manager covering the full dependency lifecycle: path dependencies, registry
dependencies resolved from [reg.nurl-lang.org](https://reg.nurl-lang.org),
and hybrid path+registry declarations that work both in a repo checkout and
from a published tarball. Manifests use a TOML subset compatible with the
`stdlib/ext/toml.nu` parser.

A first package, with a dependency and a test, is in the
[README](../README.md#first-package). The commands around it:

```bash
nurlpkg init demo                     # write a nurl.toml in the current directory
nurlpkg add chart --version "^0"      # a dependency from the registry
nurlpkg add mylib --path ../mylib     # one beside this project
nurlpkg install                       # fill deps/, write nurl.lock
nurlpkg build                         # compile src/main.nu
nurlpkg test                          # build and run every tests/*.nu
nurlpkg verify                        # for CI: exit 1 when deps/ and nurl.lock differ

nurlpkg install nq                    # fetch a program, build it, put it in $NURL_HOME/bin
nurlpkg publish --dry-run             # run every gate, upload nothing
nurlpkg publish                       # pack and upload (token: `nurlpkg login`)
```

The requirement syntax (`^0`, `~1.2`, `1.x`) is in
[`packages/README.md`](../packages/README.md#version-requirement-syntax).

A test is a program: exit status 0 passes. When
`tests/outputs/<name>.txt` exists, what the test prints must match it too.

Subcommands: `init`, `info` (manifest or registry package), `deps`,
`add`, `remove`, `update` (move dependency requirements to the newest
versions — confirms each on stdin, `--all` takes everything; registry
deps follow the newest published version, path deps the local copy's
`nurl.toml`), `install` (project deps, or a registry program/library),
`build`, `lock`, `verify`, `publish`, `login`, `logout [--revoke]`, `search`,
`yank` / `unyank`, `test`, `bench`, `self-update`, `version`, `help`.

### `nurlpkg test --sim`: the same tests under many schedules

```bash
nurlpkg test --sim                       # every tests/*.nu under seeds 1..20
nurlpkg test --sim --seeds 1000          # …1..1000
nurlpkg test --sim --seeds 500..600      # …a range
nurlpkg test --sim --seed 37 tests/x.nu  # one run, exactly as it went (a replay)
```

`--sim` builds each test once as a **deterministic simulation**
(`nurl --sim`): the program runs on NURL's cooperative runtime with a
virtual clock, entropy drawn from a seed, and the next runnable fiber or
thread picked by the seed (`unikernel/README.md`, "Deterministic
simulation"). A run is then a function of the test and its seed: the
schedule, every timeout and every random byte follow from the seed, so a
failure found under seed S happens again, byte for byte, under seed S.
Each seed's run takes virtual time — a 300 ms timeout or a TCP
retransmission costs nothing — so sweeping many seeds is cheap.

A test passes when every seed passes (exit 0 and its
`tests/outputs/<name>.txt` golden, as without `--sim`); one that fails
reports how many seeds it passed, the first seed it failed under, and the
line that replays it:

```text
  PASS atomic_counter (40/40 seeds)
  FAIL racy_counter (15/40 seeds) — first failing seed 1 (output mismatch)
    replay: nurlpkg test --sim --seed 1 tests/racy_counter.nu
```

A simulated network (`netsim_new` in `stdlib/std/net_sim.nu`) created with
seed `0` takes the run's seed too, so its drops, jitter and sequence
numbers vary with the sweep and replay with the seed; a test that passes
its own seed keeps exactly that network. `--sim` builds for Linux x86_64
from a toolchain checkout (it links the no-libc runtime). The gate for
this command is `tools/nurlpkg/test-sim.sh`, over the fixture package in
`tools/nurlpkg/sim-fixture/`: a race that only some schedules expose, and
the same counter done with one atomic step.

Packages can declare the compiler, standard library and runtime release they
were written against:

```toml
[package]
name = "example"
version = "1.0.0"
nurl-version = "0.65.0"
```

`nurl-version` is an optional, nonempty SemVer version. It is **informational**:
the manifest parser validates its shape, but neither `nurlpkg install` nor
`nurlpkg publish` compares it against the toolchain, and no package is
refused because of it. A package
that needs a newer toolchain than the one compiling it fails at compile time,
with the compiler's own error.

A package's own version is written once, in `nurl.toml`: its source spells
it `( pkg_version )` (spec §6.5), which the compiler replaces with the
`version` of the nearest `nurl.toml` above the file. A `--version`, an MCP
`serverInfo` or a banner built from it follows every release with nothing
else to edit. `tools/check_package_version_strings.sh` still checks the
hand-written version literals a package keeps, in the spellings it knows,
against its manifest.

Registry dependencies carry a `(registry URL, package name)` identity through
resolution, index caching, downloads, signature checks and `nurl.lock`.
An explicit dependency `registry` selects that origin; transitive index
requirements inherit their parent's registry. Custom `resolve_registry` fetch
callbacks receive `(registry, name)` and return `!RegIndex RegistryFetchErr`.
A successful index owns its fields; `registry_index_decode` validates raw JSON
and binds it to the requested name. Only `RegistryNotFound` (HTTP 404) permits
missing-package backtracking. Other HTTP statuses, transport failures and
malformed responses abort resolution with their origin and cause; install,
info, update and the publish dependency gate report the failure. Failed
resolution preserves the existing manifest and lock.

URL normalization lowercases the
scheme and host, removes the default port and adds a trailing slash. Path bytes
are preserved. Credentials, queries and fragments are rejected.

For private registries, configure signing keys in
`$NURL_HOME/registries.toml` (or `~/.nurl/registries.toml` when `NURL_HOME` is
unset). `NURL_REGISTRY_CONFIG` selects an explicit file instead:

```toml
[registries]
"https://packages.example.org/" = "<minisign public-key base64 payload>"
"https://another.example.org/team/" = "<that registry's public-key payload>"
```

Obtain each key from the registry operator through a trusted channel. Downloaded
manifests and index responses cannot add trusted keys. The public NURL registry
has a built-in key. An absent default config is allowed; an unreadable explicit
file, malformed key or conflicting keys for one normalized URL fail the install.
The `NURL_REGISTRY_PUBKEY` variable is scoped to `NURL_REGISTRY`, or to
the public default when that variable is absent. It cannot authorize another
explicit dependency registry. A conflicting file/env pin is an error.

Index fields must have the expected JSON types and contain no embedded NUL;
malformed indexes and truncated text sources are rejected before archive downloads.
Every registry archive requires a matching SHA-256 and minisign signature.
Before extraction, its root `nurl.toml` must name the requested package and
version exactly, and all archive paths and member types are checked. Failed
resolution or authentication returns nonzero, preserves the prior lock and
prints no project installation success. `nurlpkg lock` retains existing source
and checksum fields and refuses missing/renamed registry packages or
installed-version drift. Local development versions can still be refreshed.

Resolution selects one version per `(registry, name)` and backtracks when a
candidate's dependencies conflict. It tries non-yanked versions in descending
SemVer order, choosing the package with the fewest remaining candidates first.
Package name and normalized registry URL break package ties; descending lexical
build metadata breaks equal SemVer precedence ties. Input order does not select
the result. The search ends with an error after 1,000,000 tries; within that it
finds a compatible selection when one exists in the fetched graph. It does not
promise to maximize every package's version. Cycles are checked against
existing assignments. Indexes and distinct requirements are parsed once
per resolution. Invalid versions, dependency requirements and duplicate version
identities make an index invalid, including metadata of unselected versions.

The resolver can distinguish equal package names in separate registries, but
the current `deps/<name>` installation layout cannot expose both. The CLI
reports that conflict before downloading archives. Frozen-lock installation,
typed transport failures and an atomic transaction across the whole dependency
tree remain tracked in [`ROADMAP.md`](../ROADMAP.md#release-readiness).

**`publish` runs five gates before it packs anything**, and refuses on
any of them, since a published version can be yanked but never replaced:
the manifest parses and carries a name + version; every `deps/…` import
is declared in `[dependencies]`; path-deps carry a version requirement
and match the local copies you built against; and **every packaged NURL module at the root or under `src/` typechecks against the INSTALLED toolchain**,
not the checkout you developed in. That gate, which runs before the two about path-deps, compiles with
`$NURL_STDLIB`'s (or `~/.nurl`'s) compiler and stdlib, front-end only,
because a package can import stdlib files that have shipped for years
while calling a function added to one of them last week: every path
exists, and the tarball still fails to build for everyone who installs
it. A missing target root, missing compiler, failed compiler launch or
compiler diagnostic refuses publication, including `--dry-run`. Install the
target toolchain before retrying. The compiler runs directly with `--check`;
toolchain paths are literal arguments, and no C compiler or linker is needed.
`--dry-run` runs all five and uploads nothing (and needs
no token). Library modules are checked individually, including modules not
imported by an application entry point. Runtime behavior and tests are separate:
run `nurlpkg test` against the package before publishing it.

Each local path override must identify a non-yanked published version in its
declared registry (or the package's default registry), satisfy its version
requirement, and match the authenticated archive's packaged root and `src/`
modules at their relative paths. Missing versions, index/download failures,
invalid archive identities or signatures and source read failures refuse
publication in both modes. Each comparison owns a private temporary
directory, so concurrent checks cannot replace each other's sources.

`self-update` upgrades the **toolchain**, not a package; it is the same as
`nurl upgrade`. It runs the installer bundled at
`$NURL_HOME/libexec/get-nurl.sh`, with its checksum and signature checks.
`nurlpkg update` moves a project's dependency requirements.

## MCP server (`nurl-mcp`)

`nurlpkg install nurl-mcp` — a local MCP server so an LLM agent can drive
the installed toolchain: build, run, type-check, format, compile to
wasm32-wasi (`nurl_build_wasm`), and read the installed stdlib. Stdio by
default (`claude mcp add nurl -- nurl-mcp`); `--http` adds a
token-authenticated network transport with code execution gated behind
`--allow-run`, and `--read-only` strips everything but the analysis tools.
Inline source reaches the toolchain on stdin (`nurl --stdin NAME`), so
diagnostics name the caller's file; nurl-mcp 0.14.0 therefore needs
toolchain 0.76.0 or newer.

## WebAssembly (`wasmbuilder` + `nwasm`)

The wasm toolchain is two registry packages away — no wasi-sdk, no build
service:

```bash
nurlpkg install wasmbuilder     # NURL → wasm32-wasi, fully local
nurlpkg install nwasm           # pure-NURL wasm runtime

wasmbuilder program.nu          # → program.wasm
nwasm run program.wasm
```

`wasmbuilder` drives nurlc, retargets the emitted IR for wasm32-wasi, and
links with the toolchain's bundled `zig cc` (wasi-libc + wasm-ld built in);
`wasmbuilder --doctor` shows how everything resolves on your machine.
`nwasm` runs wasm32-wasi modules (preopened dirs, `--allow-net` for
sockets, `--allow-gpu` for the CUDA host bridge) on a register-record
interpreter with two JIT tiers on top: a **register-allocating JIT**
(the default on x86-64 with guard-page memory) and a template JIT for the
functions it declines. `NURL_NWASM_RJIT=0` keeps the template tier and
`NURL_NWASM_JIT=0` the pure interpreter; metered (`--fuel`),
shared-memory and non-x86-64 runs fall back to the interpreter on their
own. Its CLI
is a drop-in for the reference `wasmtime`'s `run` subset. Both packages'
READMEs carry the full option surface.
