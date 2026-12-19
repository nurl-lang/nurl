# Contributing to NURL

Bug reports, documentation fixes, examples, standard-library modules,
compiler work and tooling are all welcome.

## Where to report and ask

- **Bugs** in the compiler, standard library, tools or playground: the
  [GitHub issue tracker](https://github.com/nurl-lang/nurl/issues).
- **Questions and design discussion**: <https://www.reddit.com/r/nurllang>.

## Filing a bug report

1. **What you did** — a minimal `.nu` file or snippet that triggers the
   problem. The fewer lines, the faster the fix.
2. **What you expected.**
3. **What happened** — the full stderr, and the LLVM IR if relevant
   (`nurlc <file>` prints it to stdout).
4. **Your environment** — OS, `nurl --version` (in a source checkout,
   `./nurl.sh --version`, or `.\nurl.bat --version` on Windows),
   clang/LLVM version, and
   whether you ran the native toolchain, the wasm build or the playground
   (with the browser, for the playground).

For a regression, name the last commit or release that worked.

## Proposing a change to the language or library

Open an issue before writing code for a language change (syntax, grammar,
type system): the grammar is small on purpose, and every addition is
discussed first. For a standard-library addition, a short rationale and
the proposed signatures are enough to start.

For compiler work, read
[`docs/dev/COMPILER_INTERNALS.md`](docs/dev/COMPILER_INTERNALS.md) first: it
maps the fused walk, the global state and the safe-change checklist. The
design decisions are in [`docs/adr/`](docs/adr/).

## Development setup

```sh
git clone https://github.com/nurl-lang/nurl
cd nurl
./build.sh        # C runtime, bootstrap fixed point, test corpus
```

The build needs clang/LLVM 15 or later and bash: the bootstrap snapshot is
committed LLVM IR (`compiler/nurlc_lastgood.ll`) that clang links into the
first compiler. Windows uses `build.bat`. macOS needs Homebrew LLVM and
coreutils (`brew install llvm coreutils`). The test corpus needs `timeout`
or `gtimeout`. Per-OS details: [`docs/BUILDING.md`](docs/BUILDING.md) and
[`docs/PLATFORMS.md`](docs/PLATFORMS.md).

Work beyond the compiler — the unikernel (QEMU, GRUB, xorriso), the
cross-compiled targets (zig), the Cloudflare Workers (Node, pnpm,
wrangler), the benchmark comparisons (Rust) — needs more tools. The
development container has all of them:

```sh
./containers/dev/run.sh          # a shell with the whole toolchain
```

See [`containers/dev/README.md`](containers/dev/README.md); VS Code and
Codespaces can "Reopen in Container" instead.

Compile and run one program:

```sh
./nurl.sh examples/fizzbuzz.nu && ./examples/fizzbuzz
```

The playground and the hosted API live in `nurlapi/`
([`nurlapi/README.md`](nurlapi/README.md), [`docs/PLAYGROUND.md`](docs/PLAYGROUND.md)).

## Pull requests

- **One topic per pull request.** Split unrelated changes.
- **Match the surrounding code.** Follow the conventions of the file you
  change rather than introducing new ones.
- **Run the tests** before pushing:
  ```sh
  ./build.sh                                # bootstrap and the full corpus
  compiler/tests/run_tests.sh NAME          # one test, by name
  ```
  The bootstrap requires byte-identical LLVM IR from its second pass; a
  change that makes the compiler non-deterministic fails it.
- **Add tests for compiler changes.** A test is a `.nu` program in
  `compiler/tests/` with a golden under `compiler/tests/outputs/`; record
  or update it with `compiler/tests/run_tests.sh --update NAME`. A program
  that must be *rejected* is named `diag_*.nu`, `borrow_*.nu` or
  `should_fail_*.nu`. `diag_*` and `borrow_*` goldens keep the
  **diagnostic text**; a `should_fail_*` golden keeps only `COMPILE FAIL`.
  When the wording of an error matters, use `diag_*`.
- **Update the documentation** when observable behaviour changes: the
  topic document under [`docs/`](docs/) that owns the subject
  (`docs/spec.md`, `docs/MEMORY.md`, `docs/LIMITATIONS.md`, …) or
  `spec/grammar.ebnf`. Every ```` ```nurl ```` block in the documentation
  is compiled, and in `docs/` every fence names its language: run
  `./tools/check_doc_examples.sh` (annotations:
  [`docs/TOOLING.md`](docs/TOOLING.md#documentation-examples)).
- **Add a changelog fragment** for a user-visible change:
  `changes/unreleased/<name>.md`, in the format of
  [`changes/unreleased/README.md`](changes/unreleased/README.md). A pull
  request does not edit `CHANGELOG.md`; the release folds the fragments in.
- **Write descriptive commit messages.** A one-line subject for a small
  fix; a body for a change that needs context.

## Style

Run **`build/nurlfmt --write <file>`** on changed `.nu` files before
pushing (`./build.sh` builds `build/nurlfmt`; on Windows, run
`tools\nurlfmt\build.bat` after `build.bat` and use
`.\build\nurlfmt.exe --write <file>`). CI rejects a tracked `.nu` file
outside `bench/` that `nurlfmt --check` does not accept.

`./build.sh` sets `core.hooksPath` to `.githooks`. Its pre-commit hook
formats a fully staged `.nu` file and re-stages it. For a file with
unstaged edits it does not rewrite anything (staging the result would
stage those edits too); it checks the working-tree file and blocks the
commit when that is not canonical. It does not check the staged version
itself, so a canonical working tree can hide a staged version CI will
reject. To commit a partially staged file, format the staged version on
its own: `git stash push --keep-index` (the working tree then holds only
what is staged), `build/nurlfmt --write <file>`, `git add <file>`,
commit, then `git stash pop` to bring the unstaged edits back. The hook
skips `bench/` and does nothing while `build/nurlfmt` is not built;
`git commit --no-verify` bypasses it once. The format:
[`docs/FORMAT.md`](docs/FORMAT.md).

Conventions the formatter does not enforce:

- **Names**: `snake_case` for functions and bindings, `PascalCase` for
  types, `SCREAMING_CASE` for top-level constants.
- **Comments**: `//`. Say *why* where the code does not show it; do not
  restate what it does.
- **Other files**: two-space indentation in TypeScript and JSON.

## Licensing

NURL is dual-licensed under [MIT](LICENSE-MIT) or
[Apache-2.0](LICENSE-APACHE), at your option. By submitting a
contribution you agree that it may be distributed under both licenses.
There is no CLA; do not submit code you do not have the right to
contribute.

## Code of conduct

Disagree about the work, not the person. Help newcomers and assume good
faith. If something goes wrong that is not handled well in public,
contact a maintainer privately.
