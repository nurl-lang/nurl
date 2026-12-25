# HTTP API, browser playground & MCP server

An HTTP server written in NURL ([`nurlapi/main.nu`](../nurlapi/main.nu))
exposes the compiler over HTTP, hosts a Monaco-based playground
that builds and runs NURL programs as **WebAssembly (wasm32-wasi)** directly
in the browser via
[`@bjorn3/browser_wasi_shim`](https://github.com/bjorn3/browser_wasi_shim),
and serves a public **MCP endpoint** at `/mcp`.

- **Project site:** <https://nurl-lang.org>
- **Playground:** <https://play.nurl-lang.org>
- **MCP endpoint:** <https://play.nurl-lang.org/mcp>

## Endpoints

- `GET /` — playground UI (editor, examples dropdown, build/run/download).
- `GET /health` — liveness probe; reports whether `nurlc` is available.
- `POST /build_wasm` — compile NURL source to `wasm32-wasi`. Body:
  `{"source":"…","filename":"main.nu","emit_ll":false,"opt":"-O2"}`.
  Response is JSON: base64-encoded wasm + compile logs. An `"ir"` field is
  accepted and **ignored**: the build always comes from `source`, because raw
  IR would skip every check nurlc makes and can make the assembler read files
  the server can see.
- `POST /build` — compile to a native Linux **x86_64 ELF** (clang +
  `stdlib/runtime.native.o`). Returns build logs plus expiring download
  URLs for the `.ll` and the binary.
- `POST /build_windows` — cross-compile to a Windows **x86_64 `.exe`** via
  mingw-w64. HTTP and TLS are pure NURL, so the `.exe` needs no DLL for them.
  A program using the canvas (`stdlib/ext/canvas.nu`, SDL2) or the microphone
  (`stdlib/ext/audio.nu`, wasm only) fails at link time.
- `POST /build_macos` — cross-compile to a macOS **x86_64 Mach-O** via `zig
  cc`. Links only libSystem; unsigned (clear the quarantine attribute before
  running). Thin wrapper over `/build_target`.
- `POST /build_target` — cross-compile to any registered **zig target**:
  `linux-{x64,arm64,riscv64}-musl` (fully-static ELF), `linux-arm64-gnu`
  (dynamic glibc), `macos-{x64,arm64}` (Mach-O incl. native Apple Silicon).
  Body adds `"target":"<id>"`. Canvas and audio are not supported on these targets.
- `GET /targets` — the registry of targets, as JSON.
- `POST /build_unikernel` — build a **bootable unikernel image**: the
  program compiled freestanding (unikernel nolibc + `runtime_bare`, no
  host OS) into an x86_64 PVH ELF or, with `"arch":"aarch64"`, an ELF + flat
  `Image` for QEMU `virt` ([`unikernel/README.md`](../unikernel/README.md)). Optional `"args"` (the guest's
  argv — returned inside the boot command, never executed server-side;
  it may not contain `"` or control characters, and the returned command
  carries it as a single-quoted shell token so the caller's shell expands
  nothing in it), `"files"` (`{relative/path: base64}` baked in as a read-only
  filesystem) and `"boot": true` (boot the image server-side and return
  the guest console + exit status). The reply carries the artifact plus
  ready-to-paste QEMU commands.
- `GET /download/{build_id}/{filename}` — stream a build artifact
  produced by a `/build*` endpoint. Served as
  `application/octet-stream` with `Content-Disposition: attachment` and
  `X-Content-Type-Options: nosniff`: the caller chooses the artifact's
  name, so the name never decides its MIME type. Artifacts expire
  automatically (TTL sweep, default 1 h).
- `GET /examples`, `/stdlib`, `/tests`, each also with `/{name}` — list or
  fetch the bundled examples, stdlib modules and compiler tests.
- `GET /grammar` — current grammar rendered as HTML (from `spec/grammar.ebnf`).
- `GET /readme`, `/roadmap`, `/docs/{file}` — the project's README, roadmap
  and `docs/`, rendered as HTML.
- `GET /formal/{file}` — the mechanized proof's prose and probe table
  (`CLAIM.md`, `RULES.md`, `BLUEPRINT.md`, `README.md`,
  `corpus/map.tsv`), where the docs' `../formal/` links land.
- `GET /openapi.json` — OpenAPI 3.1 schema of the API; `GET /docs` — Swagger
  UI.

Requests are limited per client address: by default 20 builds and 120 MCP
calls a minute.

## Build & run the container

From the **repository root** (the build context must be the repo root so the
Dockerfile can reach `build.sh`, `compiler/`, `stdlib/`, `examples/`,
`spec/`, `README.md`):

```bash
docker build -f nurlapi/Dockerfile -t nurl-api:dev .
docker run --rm -p 8000:8000 nurl-api:dev
# → http://localhost:8000/         (playground)
# → http://localhost:8000/docs     (Swagger UI)
# → http://localhost:8000/mcp      (MCP endpoint)
```

Without Docker, with the checkout's `nurlc` and stdlib
(`nurlapi/e2e_local.sh` shows every variable that points the server at a
checkout; the defaults are the container's paths):

```bash
./nurl.sh nurlapi/main.nu nurlapi/nurlapi
NURLC_PATH="$PWD/build/nurlc" NURL_STDLIB_DIR="$PWD/stdlib" \
NURL_STATIC_DIR="$PWD/nurlapi/static" NURL_OUTPUT_DIR=/tmp/nurlapi-out \
    ./nurlapi/nurlapi   # listens on 0.0.0.0:8000
```

See [`nurlapi/README.md`](../nurlapi/README.md) for image details and
environment variables.

## How `/build_wasm` works

1. `nurlc --stdin <filename>` (the source on stdin, no file written) → LLVM
   IR on stdout.
2. The server rewrites the IR for the `wasm32-wasi` ABI: it renames `@main` to
   `@__main_argc_argv`, sets the target triple, and wraps libc calls whose
   integer widths differ.
3. `clang --target=wasm32-wasi -O2 <ir>.ll /opt/nurl/stdlib/runtime.wasm.o -o
   out.wasm` using the bundled WASI SDK (24.0).

The wasm-compiled NURL runtime (`stdlib/runtime.wasm.o`) is baked into the
image at build time.

## The compiler as wasm

`compiler/nurlc.nu` is a NURL program, so it builds to wasm too. As a JSON
request its source is larger than the build endpoint's limit (8 MiB); the local builder,
[`packages/wasmbuilder`](../packages/wasmbuilder/README.md), makes it, and any
WASI runtime runs it, such as `wasmtime` or
[`packages/nwasm`](../packages/nwasm/README.md):

```bash
nurlpkg install wasmbuilder
nurlpkg install nwasm
wasmbuilder compiler/nurlc.nu -o nurlc.wasm
nwasm run --dir . nurlc.wasm examples/fizzbuzz.nu > fizzbuzz.ll
```

`nurlc.wasm` emits byte-identical IR to the native `nurlc`
(`unikernel/tests/wasmc_gate.sh` checks this).

## MCP server — let an LLM drive the toolchain

The playground container also exposes the toolchain as a **public,
unauthenticated [Model Context Protocol](https://modelcontextprotocol.io/)**
endpoint, mounted at `/mcp` over Streamable HTTP. It is built on
`stdlib/ext/mcp_server.nu`.

**Add to Claude Code / Claude Desktop:**
```bash
claude mcp add --transport http nurl https://play.nurl-lang.org/mcp
```
Cursor, Windsurf, Zed and other MCP-capable IDEs accept the same URL
(transport: `http` / `streamable-http`).

**What's on offer** — the live catalog is authoritative; broadly:
- **Tools** to act on NURL source: *build* (compile + return artifact for
  native Linux / Windows / macOS / cross targets / wasm), *browse* (list
  examples, stdlib, tests), and *read* (examples, stdlib, tests, grammar,
  readme, roadmap).
- **Search** — `nurl_api` (a module's or a registry package's API surface,
  or a term search over every stdlib declaration; `package=` opens with the
  package's module index, and `module='txn'` or `'txn,db'` beside it renders
  those surfaces whole) and `nurl_grep` (ranked
  substring search across stdlib, examples, tests and the registry).
  A `nurl_api` query no single declaration satisfies is re-run as a
  whole-word OR ranked by coverage, so a query such as `string builder append`
  finds the functions.
- **`nurl_docs`** — this documentation tree: `MEMORY.md` (who frees what, and when), `CRYPTO.md`,
  `ASYNC.md`, `PLATFORMS.md`, `spec.md`, `dev/COMPILER_INTERNALS.md`, …
  No argument lists everything with its size and title. `query=` searches
  every **section** of every document and hands back the best few with the
  keys to fetch them; `name=X outline=true` is one document's heading map;
  `name=X section='7.4'` is one section. `name=` alone returns the document,
  up to the per-call cap, and `offset=` pages it. `formal/`, the mechanized
  memory-safety proof, is included: `formal/CLAIM.md` (what is proved),
  `formal/RULES.md` (each formal rule ↔ the compiler rule), and the probe
  table `formal/corpus/map.tsv`, whose rows `name=… query=h274` returns
  (`probe=… rule=… phase=… nurlc=rejected`). `name=` with `query=`
  searches that one document.
- **`nurl_read_roadmap`** — ROADMAP.md by heading, the same way:
  `outline=true`, `section='soundness'`, `query=`; no argument returns the
  whole file, `offset=` pages it.
- **`nurl_changelog`** — CHANGELOG.md by release or search term.
- **Resources** mirroring the read-tools as `nurl://` URIs (`nurl://grammar`,
  `nurl://readme`, `nurl://stdlib/<path>`, `nurl://example/<name>`, …) for
  clients that prefer resource semantics.
- A **prompt** (`nurl_coding_assistant`) — a compact grammar and example
  primer.

**Self-host:** the `/mcp` mount comes for free with the container above, or
run the server binary directly.

**Compiler flags.** Every build tool takes `flags`,
a space-separated string of nurlc flags from a fixed allow-list:

| Flag | What it does |
|---|---|
| `--lint` | report unused symbols and imports, and release calls the compiler makes redundant (`[redundant-free]`, docs/MEMORY.md §1) |
| `--strict-borrowck` | three more borrow checks (docs/MEMORY.md §2.9) |
| `--no-strict-arity` | accept the n-ary `&` / `\|` spellings |
| `--no-cpu-dispatch` | no x86-64-v3 clone for `simd` functions, no hardware crypto tier |

`--lint`'s findings arrive in `build_log` and `nurlc_errors` of an ordinary
successful build. A flag not on the list is a 400 that names the list.

**Reading a build result.** `build_log` is the build's whole log, every
stage in order (nurlc, then the C toolchain and linker), sent once;
`build_stdout` is what the toolchain printed to its standard output, and
is mostly `null`. Neither is the program's output: that is under `run`
(`run.stdout`, `run.stderr`, `run.exit_code`) or, for a unikernel, under
`boot_result`.
`nurlc_returncode` / `clang_returncode` say which stage failed.
`nurlc_errors` is nurlc's part of it parsed — one
`{file, line, col, severity, message}` per diagnostic, for every class:
front-end, lint and the borrow checker (`col` is the caret column; a
borrow-checker error anchors at its statement's first character). `col`
is `null` only for the few checks that know just a line. A diagnostic
whose cure is one line to add — a missing `$` import — also carries
`fix`: ``{"insert_line": 1, "text": "$ `stdlib/core/vec.nu`"}``. `file`
is the `filename` you sent (default `main.nu`) — nurlc
reads the source under that name, so no server path appears anywhere in
a result. `filename` is therefore one plain file name
(`[A-Za-z0-9._-]`, 1–64 bytes, not starting with `.` or `-`); a path is
refused with a 400.

**Running what you built.** `nurl_build_native` takes `run=true` to
execute the program and return its exit code, stdout and stderr in the
same call, under `run`. It is **off** on the hosted instance: its
`nurl_build_native` has no `run`, and a request that asks for it anyway is an
error and builds nothing: `POST /build` answers 403, and over MCP the result
has `isError: true` (its HTTP status is 200, as for every tool result).
Executing a
freshly compiled binary is unsandboxed: it gets the container's
filesystem, network and environment. A self-hosted deployment enables it
with `NURL_ALLOW_RUN=1`.

The sandboxed way to see output needs no switch: `nurl_build_unikernel`
boots the program as its own kernel under QEMU, with no network and a
time cap, and hands back the guest console.

**How deep a program may nest.** nurlc compiles every request under a
fixed nesting limit: 200 levels of expressions, blocks and types inside
one another (`--max-nesting-fixed`; set `NURL_PLAYGROUND_MAX_NESTING`
on a self-hosted server). Past it the build fails with a diagnostic, and
no `flags` value raises it.

**The build sandbox.** Every build tool the server starts (nurlc,
clang, wasm-opt, zig, mingw gcc, the unikernel scripts, the QEMU smoke
boot) runs under `nurl-sandbox` (`nurlapi/sandbox/`). Landlock confines
the tool to the system and toolchain trees, read-only, and to the
request's own build directory. It cannot read the server, other builds'
directories or `/tmp`, and cannot open TCP connections. `NURL_SANDBOX`
picks the policy: `auto` (default) confines wherever the kernel has
Landlock and runs tools as before where it does not; `required` fails a
build rather than run a tool unconfined; `off` drops the wrapper. A
toolchain kept outside `/opt` and `NURL_WORK_ROOT` is named in
`NURL_SANDBOX_RO` (`:`-separated). `GET /health` reports the policy in
force as `sandbox_status` (`landlock <abi>` when confined).

**Caveats:**
- Open and unauthenticated. The hosted instance is a free public endpoint —
  don't push secrets through it; assume the source is logged. For
  trust-sensitive use, self-host.
- Build endpoints run arbitrary NURL source through `clang` inside the
  container. Each build tool is confined by the build sandbox above
  where the kernel has Landlock; beyond that, the container is the
  isolation. Binaries are returned, not executed, unless `NURL_ALLOW_RUN`
  is set.
- The hosted instance runs the latest release.
