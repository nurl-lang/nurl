# NURL Roadmap

Open work, toward 1.0 and after. An item names its open agora task
(`AGORA-N`) where one exists; open tasks are mirrored as issues on
[GitHub](https://github.com/nurl-lang/nurl/issues). What each release
changed is in [`CHANGELOG.md`](CHANGELOG.md); what current `main` cannot
do is in [`docs/LIMITATIONS.md`](docs/LIMITATIONS.md).

1.0 is a stability release: the work below is soundness, precision,
diagnostics, policy and release engineering, not new language surface.

---

## Release readiness

### Policy

- **Support manifest** — one list of what 1.0 covers (language,
  compiler, runtime, standard library, tools, packages, targets, hosted
  services), each with its platform tier and stability level; whatever is
  left out is labelled experimental wherever it is documented, packaged
  or tested.
- **Compatibility and deprecation policy** — which interfaces are
  stable through 1.x (syntax and semantics, the standard library's public
  API, CLI flags, exit codes and diagnostic format, manifests and
  lockfiles, the registry protocol, the FFI ABI), the deprecation period
  and the removal process.
- **Security policy** — a `SECURITY.md` with supported versions, a
  private contact and the advisory process, and code owners for the
  security-critical paths.
- **Governance** — at least one more reviewer and maintainer, and a short
  governance note.

### Soundness

- **Close the open soundness holes** — safe programs the compiler
  accepts that use freed memory or leak: a Vec lent to a call and, in a
  later argument, handed `inout` to a nested call that replaces it
  (AGORA-1290); a store into an option field of a struct moved into a
  mutable binding (AGORA-1219); a slice of slices, whose inner slices are
  never dropped (AGORA-1204). Each is listed, with how to stay clear of
  it, in [`docs/LIMITATIONS.md`](docs/LIMITATIONS.md).
- **Reported leak without a minimal reproduction** — a struct built
  around a borrowed handle parameter, taken for lent by its caller, whose
  fresh buffers leak (AGORA-1221): find a minimal reproduction, then fix
  it or list it as an open hole.
- **Mechanized proof and certificates** ([`formal/`](formal/README.md)) —
  phase C (nurlc's verdicts tied to the proof by certificate) for every
  program nurlc accepts, the rest of phase D (code generation), and phase
  F (what a program computes) for programs that read input. Certified
  programs (AGORA-1010): a value-carrying core IR (AGORA-1021), defined
  behaviour and panic points (AGORA-1023), every example certified
  (AGORA-1187), the review document (AGORA-1012), certificate diffs
  (AGORA-1027), argument-level absences (AGORA-1025); contracts
  (AGORA-1024) and information flow (AGORA-1026) are proposals.

### Compiler correctness and diagnostics

- **Source input** — a float literal with an empty exponent (`1.0e`,
  `1.0e+`) reaches LLVM as invalid IR (AGORA-1382); the lexer reads a
  source file up to its first NUL byte and ignores the rest without a
  diagnostic (AGORA-1383); an unterminated backtick literal is reported
  at the end of the file, not at its opening (AGORA-1384).
- **No accepted program fails in clang** — type-aware fuzzing and a CI
  gate for the invariant that nothing nurlc accepts is rejected by
  clang or LLVM (AGORA-1379); the bugs found by probing the hosted MCP
  server with a weaker model (AGORA-1378).
- **Diagnostics** — every diagnostic audited so that a weaker model can
  fix the program from the message alone (AGORA-1380); the 18
  diagnostics in `tools/diag_coverage_baseline.txt` that no test reaches
  are reached by one or removed.
- **`Z` on wasm32** — `Z s` and `Z *T` are 8 on every target, while a
  wasm32 pointer is 4 bytes: decide whether `Z` is the target's storage
  size, and make the compiler, runtime and spec agree.
- **`pub` on foreign and trait/impl declarations** is accepted and has no
  cross-file effect ([`docs/LIMITATIONS.md`](docs/LIMITATIONS.md#imports)):
  enforce it or reject it.

### Runtime and standard library

- **Async platforms** — on OpenBSD, Windows arm64 and WASI `spawn`
  returns a null handle and the closure never runs
  ([`docs/ASYNC.md`](docs/ASYNC.md)): fail at compile or link time, or
  run the work synchronously. `fiber_join` of a handle that is not
  joinable does nothing: make it an error.
- **Channels** — `Channel` is unbounded and has no `try_send`: add
  bounded channels and a failed-send ownership contract.
- **CBOR** — an 8-byte argument is read into a signed `i`, so a value
  above `I64_MAX` wraps negative as an integer or a length
  (`stdlib/ext/cbor.nu`): decode it as `u64` or report an overflow.
- **X.509** — name constraints and revocation are not checked
  ([`docs/CRYPTO.md`](docs/CRYPTO.md)); trust anchors come from the Unix
  bundle paths or `$SSL_CERT_FILE` only, with no Windows or macOS trust
  store.

### Packages, registry and releases

- **Packages current with the release** — every package under
  `packages/` builds with the release's compiler and standard library,
  with its version bumped (AGORA-1377); the registry carries the
  versions `main` depends on (AGORA-1214).
- **Secure defaults** — the `psql` package defaults to
  `sslmode=prefer`, which allows a plaintext downgrade.
- **Package installs** — no frozen-lock install, no atomic install of
  the whole dependency tree, and two registries' packages of one name
  cannot be installed side by side (the `deps/<name>` layout;
  [`docs/TOOLING.md`](docs/TOOLING.md)).
- **Registry** — the signing seed doubles as the admin credential
  (`X-Reg-Sign-Key`): separate signing from administration, and give the
  key identifiers, rotation and revocation.
- **Release signing** — the release workflow skips minisign when its
  secret is missing, and does not check that the tagged commit is on
  `main`: make signing mandatory and gate the release on a tag reachable
  from `main`.
- **macOS release archive** — macOS ARM64 is CI-tested but has no
  release archive; the installer refuses Darwin
  ([`docs/PLATFORMS.md`](docs/PLATFORMS.md)).

### Hosted services

- **Hosted API** — its OAuth endpoints are stubs that issue synthetic
  credentials, and build IDs are a timestamp and a counter: implement
  authorization or remove the endpoints, and make artifact links
  unguessable. Untrusted compile jobs need a private workspace and
  fail-closed isolation: under the default `NURL_SANDBOX=auto` a build
  tool runs unconfined where the sandbox wrapper or Landlock is missing,
  and without a time limit where `/usr/bin/timeout` is missing
  (`nurlapi/main.nu`). Each job also needs hard CPU, memory, process,
  file, disk and captured-output limits.
- **Deployment** — the playground image redeployed with the fix for the
  boot command and the artifact content type (AGORA-581); security
  headers and an HTTPS redirect on nurl-lang.org, reg.nurl-lang.org and
  play.nurl-lang.org (AGORA-1300).

### Project copy and brand

- **Separate the language claim from the MCP-integration claim** — "an
  agent can drive the toolchain over MCP" is a tooling property, not
  evidence that the language is better for LLMs.
- **Logo and images** — replace the generated imagery with a
  human-designed one.

---

## Compiler architecture

- **Ownership engine** ([ADR 0004](docs/adr/0004-ownership-engine-over-core-ir.md))
  — drops and drop flags decided by the engine (S3), code generation
  from the core IR (S4), ownership summaries on closure types and trait
  methods (AGORA-943), and summaries of raw functions that do not come
  from the borrow walk's tables (declared in source, AGORA-944, or read
  from their bodies, `--engine-rawwalk`).
- **Elaboration in the borrow walk** (AGORA-222) — the walk lowers each
  producer form (`?`, `??`, a value block, a try) at each consumer; bind
  each producer to a statement temporary at the consumer's value start,
  as the core IR does, and delete the per-consumer cases.
- **Walk rows in evaluation order** (AGORA-605) — inner calls first, each
  call's argument reads at that call, replacing the four row-placement
  mechanisms.
- **Precision** — correct programs the ownership rules refuse; each
  known case is an open task tagged `precision`.
- **Compile time and memory** — interned binding ids and statement IR
  without per-token concatenation (AGORA-365); strings that carry their
  length (AGORA-1262); engine state per loop and per returning match arm
  (AGORA-1357, AGORA-1358); wide-vector struct interning (AGORA-1361);
  the cost of checking the JSON parser as safe code (AGORA-1370).

---

## Tooling

- **Language server** — an incremental query engine with revisions and
  cancellation in `nurl-lsp` (AGORA-1292).

---

## After 1.0

- **Mobile and embedded targets** — Android (NDK), iOS, and a
  `no_std`-style embedded profile on the static Linux ARM64 and RISC-V64
  cross-compiles.

## Research

- **Compiler-embedded LLM** — self-correcting compile-error suggestions
  that use the regular grammar and local error semantics.
- **Additional backends** — JVM bytecode and .NET CIL.

---

## Non-goals

- **Garbage collection or reference counting by default.** Single owner
  and auto-drop is the model; `Rc` and `Arc` are opt-in library types.
- **`async`/`await` function colouring.** Concurrency is stackful fibers;
  ordinary code runs unchanged under the scheduler.
- **Infix operators and operator precedence.** The fixed-arity prefix
  grammar is the language's design.
- **Implicit numeric conversions and subtyping.** Casts are explicit
  (`#`).
- **Catching hardware faults** (SIGSEGV, SIGFPE, SIGBUS) with `recover`.
  Only an explicit `panic` is recoverable; a fault aborts the process.
