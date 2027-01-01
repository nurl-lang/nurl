# Releasing the NURL toolchain

How the toolchain is distributed:

- **GitHub Releases** holds the artifacts: one relocatable archive per
  target, its `.sha256` checksum and a detached minisign signature
  (`.minisig`, made in the release workflow with the
  `MINISIGN_SECRET_KEY` secret). The installers always verify the
  checksum and refuse a mismatch; they verify the signature against a
  pinned public key when `minisign` is installed.
- **`tools/get-nurl.sh` / `tools/get-nurl.ps1`** are the installers,
  served from `nurl-lang.org` (`curl -fsSL https://nurl-lang.org/install.sh | sh`).
  They detect the OS and architecture, download the matching archive,
  verify it and unpack the toolchain into `~/.nurl`.
- **`reg.nurl-lang.org`** is the package registry (libraries and
  programs). It does not distribute the toolchain.

## Cutting a release

A release is a pull request first and a tag second. The tag is the last
step: pushing it starts the release workflow, which publishes archives,
and the web deploy, which reads the top `CHANGELOG.md` section. A tag
cannot be taken back, only superseded.

### 1. Make `CHANGELOG.md` describe everything since the last tag

Between releases, pull requests add fragments to `changes/unreleased/`
instead of editing `CHANGELOG.md` (format:
[`changes/unreleased/README.md`](changes/unreleased/README.md)). The
release folds them in:

```bash
git fetch origin --tags
git log --oneline $(git describe --tags --abbrev=0)..origin/main
ls changes/unreleased/
tools/changelog.py fold X.Y.Z            # writes `## [X.Y.Z] — <today>` and git-rms the fragments
```

Read the log against the new section and add what is missing: a merged
pull request without a fragment is documented here or not at all. The
`bench: refresh measured numbers [skip ci]` commits are automation and
need no entry.

A new capability is a minor version bump, a run of fixes only a patch.
The `[X.Y.Z]` heading is the released version for `nurl-lang.org` and
the playground's changelog tool.

### 2. Check `ROADMAP.md`, `docs/` and the generated lists

What a release finishes or changes is often described in prose that no
test covers:

- `ROADMAP.md` — remove items this release finished.
- `docs/` — `PLATFORMS.md`, `LIMITATIONS.md`, `NETWORKING.md`,
  `MEMORY.md`, `TOOLING.md`, `spec.md`. `docs/` ships inside the
  toolchain archive and the nurl-mcp `nurl_docs` tool serves it, so a
  stale sentence is installed on every user's machine.
- The open soundness holes: `python3 tools/fuzz/holes/open_list.py --write`
  regenerates the list in `docs/LIMITATIONS.md` from
  `tools/fuzz/holes/open/t<N>.md`, one note per open hole (a pull request
  adds or deletes a note, and the program beside it, instead of editing the
  list; CI runs the programs, `open_check.sh`). release.yml checks
  the list on the tag. `open_list.py --known-issues "AGORA-A, AGORA-B …"`
  prints the release's Known issues entry from the same files (the
  argument names the holes the release closed); paste it under
  `### Known issues` in the new section.
- What the last release had right and `main` has wrong: the last run of
  [`ownmatrix.yml`](.github/workflows/ownmatrix.yml) (nightly) is green, or
  every program it lists is mended or a known issue of this release. The
  same for closures: `python3 tools/fuzz/clofuzz.py --count 20000 --seed N
  --base vLAST` names no program that only `main` accepts and has wrong.
- The proof's change table: `python3 tools/formal_rules.py --write`
  regenerates the table "Changes to MEMORY.md and what they do to the
  proof" in `formal/RULES.md` from `formal/rules/t<N>.md`, one file per
  change. release.yml checks it on the tag. It prints any row the table
  has and no file holds: a row a file has since revised goes; a row
  written into the table by hand belongs in a file first.
- `formal/*.md` ships as `docs/formal/` and `nurl_docs` serves it.
  `formal/corpus/map.tsv`, the probe table, is generated, not tracked:
  `tools/install-toolchain.sh` writes it into the prefix from the probes'
  `// map:` lines (`tools/fuzz/holes/map.sh`), as `build.sh` does in a
  checkout, and CI lints those lines (`tools/fuzz/holes/map.py --lint`).
  `map.py --counts` gives the probe totals.

### 3. Branch and pull request

```bash
git switch -c Release-vX.Y.Z
git commit -am "Release vX.Y.Z"
gh pr create --title "Release vX.Y.Z" --fill --label ci:macos
```

The release pull request runs the same CI as any other change. The
`ci:macos` label adds the macOS gate, which pull requests run only when
labelled.

### 4. Tag the merge commit once CI on `main` is green

```bash
git switch main && git pull --ff-only
git tag vX.Y.Z
git push origin vX.Y.Z
```

Tag the merge commit on `main`, never the branch: the tag names the
commit users download, and that commit passed CI in the state it was
merged.

**Every change in the tag is in its `[X.Y.Z]` section.** In the merge
queue, a pull request queued ahead of the release pull request can land
after the fold, leaving its fragment in `changes/unreleased/`. The
`verify-ci` job fails a tag whose commit still holds a fragment. Fold it
with a follow-up pull request (`tools/changelog.py fold X.Y.Z --into`
adds each entry to its section of the existing release), regenerate the
open-hole list and the proof's change table in the same pull request
(`tools/fuzz/holes/open_list.py --write`, `tools/formal_rules.py --write`),
and tag that pull request's merge commit.

**The tagged commit needs green `ci.yml` and `macos-tests.yml` runs.**
`verify-ci`, the first job of release.yml, waits for both workflows to
finish on the tagged commit and publishes nothing unless both passed.
`main` runs macOS on every push, so the release commit gets its own run
when the release pull request merges. A `main` run that has started is
not cancelled, but one still pending is replaced by the next push to
`main`, so merge nothing else between the release merge and the tag. If the macOS run
was replaced or never got a runner, `verify-ci` fails and says so: run
macos-tests on the tag by hand (Actions → macos-tests → Run workflow,
"Use workflow from" = the tag), then re-run the failed `verify-ci` job.

## What the release workflow builds

`.github/workflows/release.yml` runs on a `v*` tag:

| Target | Runner | Archive |
|---|---|---|
| `linux-x86_64-glibc` | `ubuntu-latest` | `nurl-<tag>-linux-x86_64-glibc.tar.gz` |
| `linux-arm64-glibc`  | `ubuntu-24.04-arm` | `nurl-<tag>-linux-arm64-glibc.tar.gz` |
| `freebsd-x86_64`     | `ubuntu-latest` (FreeBSD 14 VM) | `nurl-<tag>-freebsd-x86_64.tar.gz` |
| `windows-x86_64`     | `windows-latest` | `nurl-<tag>-windows-x86_64.zip` |

Each build job builds `nurlc` and `nurlpkg`, assembles the prefix with
`tools/install-toolchain.{sh,bat}` and packages it. The `release` job
signs the archives and attaches them, with their `.sha256` and
`.minisig` files, to the GitHub Release. The FreeBSD job is
**best-effort** (`continue-on-error`): a release can ship without the
FreeBSD archive.

Every other target is required. Before publishing,
`tools/check_release_artifacts.sh` checks that each required archive is
present and non-empty, that each archive has a `.sha256` that matches it,
that a signed release has a `.minisig` beside every archive, and that no
archive has a name that matches no known target. The target list lives
in four places — the table above, the workflow matrix, the installers'
name rule and that check — and the check is what notices when one of them
changes. `tools/tests/test_release_artifacts.py` tests it and runs in the
ordinary CI job.

The workflow also runs:

- on `release: published`, because a release published in the GitHub web
  UI creates its tag on the server and does not reliably raise the tag
  `push` event; the archives are attached to the release just made;
- by hand (Actions → release → Run workflow). With **tag** = an existing
  tag and **publish** ticked, it builds the tag's commit, gates on that
  commit's CI like a tag push, and attaches the archives to the existing
  release: this repairs a release that is missing archives. Without
  **publish** it is a dry run that builds the dispatching branch and
  uploads nothing.

An archive is the `~/.nurl` layout (`bin/`, `build/`, `stdlib/`, `docs/`,
`nurl.{sh,bat}`, `env`) with shims that resolve their own location, so it
works wherever it is unpacked. `docs/` (with the proof's prose as
`docs/formal/`) is what the nurl-mcp `nurl_docs` tool serves, so an
installed toolchain answers questions without the network.

macOS has no release archive: the installer refuses Darwin and macOS
installs from source. The `macos-tests` workflow tests macOS ARM64 on
every push to `main`, on every pull request labelled `ci:macos`, and as a
gate on every release tag ([`docs/PLATFORMS.md`](docs/PLATFORMS.md)). The
Windows release job builds with `--no-tests`; the `windows-tests`
workflow runs `build.bat` (the bootstrap fixed point and the Windows
golden corpus) in the merge queue, on the commit that lands on `main`, and
on pull requests labelled `ci:windows`.

## Runtime dependencies

The toolchain binaries depend on **libc only**: a `NEEDED` entry for a
library a fresh machine lacks would stop the toolchain before `main()`.

- Every link line passes **`-Wl,--as-needed`**, so a binary keeps a
  `DT_NEEDED` entry only for a library it references a symbol from.
- **`nurlpkg`** reaches the registry through the system **`curl`
  executable** (`stdlib/ext/http_cli.nu`), not libcurl, so `curl` must be
  installed for `nurlpkg` (the shell installer itself also accepts
  `wget`). Package archive compression (gzip and zstd) is
  pure NURL (`stdlib/std/deflate.nu`, `stdlib/std/zstd.nu`).
- The runtime's one optional foreign back-end is SQLite: `build.sh`
  compiles it in when `pkg-config` finds `sqlite3`, and records that in
  the `stdlib/runtime.sqlite3` sentinel. `nurl.sh` then puts
  `-lsqlite3` on a program's link line when the library links on that
  machine, and `--as-needed` drops it from a program that does not use
  it. TLS, HTTP, compression and PostgreSQL are pure NURL and link
  nothing.

`tools/get-nurl.sh` smoke-tests the unpacked `nurlc` and `nurlpkg` and,
on a missing-shared-library loader error, prints the library and a
package-manager hint.

### Building a program: the bundled zig

Running `nurlc` needs only libc, but building a program does not: `nurlc`
emits LLVM IR, which an LLVM compiler new enough to parse opaque-pointer
IR (LLVM 15 or later) lowers and links against `runtime.o`.
`nurlpkg install <tool>` compiles the package from source, so it needs
the same.

The Linux and Windows archives therefore **bundle a self-contained
`zig`** (`zig cc`): its own LLVM, its own `lld` linker and libc headers,
so building needs no system compiler. The release workflow downloads the
per-architecture zig (`Fetch bundled zig backend`, version `ZIG_VER` in
release.yml) and `install-toolchain.sh` stages it at `<prefix>/zig/`,
where `nurl.sh` looks for it.

`runtime.o` is bitcode from the clang that built the release
(`tools/install-llvm.sh` pins its version), and an older LLVM cannot read
newer bitcode. So `build.sh` records which compiler built `runtime.o`
(`stdlib/runtime.cc`) and with which feature defines
(`stdlib/runtime.cflags`), and, when a zig is present in `vendor/zig`
(the release fetches it before the build), also builds the runtime that
zig links, `stdlib/runtime.<checksum of its --version line>.o`, with its machine
code (`.native.o`) and the functions of it that are inlined (`.hot.bc`) for a
program that is compiled [in one pass](docs/BUILDING.md#one-pass). `nurl.sh` links `runtime.o` when the
linking compiler is the one that built it; otherwise it links that
compiler's own runtime — the shipped one, or one it builds once into
`~/.cache/nurl/runtime/`.

`nurl.sh` chooses its compiler in this order:

- the bundled zig (`<prefix>/zig/zig`, or `$NURL_ZIG`);
- a system clang: `$CLANG`, then `clang`, `clang-<N>` or a clang-flavoured
  `cc`. A clang that cannot parse nurlc's opaque-pointer IR is refused
  with a message; with no compiler at all `nurl.sh` exits with install
  guidance.

`nurl.bat` also prefers the bundled zig (`<prefix>\zig\zig.exe`, or
`%NURL_ZIG%`); its fallback is `clang` on `PATH`, or
`C:\Program Files\LLVM\bin\clang.exe` when that exists (it does not read
`%CLANG%`). On Windows **the two compilers do not share an ABI.** A system clang targets MSVC; the bundled
`zig cc` targets `x86_64-windows-gnu`, and an object built for one cannot
be linked by the other. `build.bat` therefore builds two runtime objects,
`runtime.o` (clang, MSVC) and `runtime.mingw.o` (zig, MinGW), and the
driver links the one that matches its compiler. Both ship in the archive.

- The zig fetch must come **before** `build.bat` in any workflow that
  builds a shippable prefix; otherwise the MinGW object is missing, and
  nothing fails on a runner that has LLVM installed.
- **GPU compute** is MSVC-only, because the libraries it needs are MSVC
  import libraries (`cuda.lib` / `nvrtc.lib` from a CUDA Toolkit): under
  zig `gpu` falls back to the driverless stubs and runs on the CPU
  backend. The **canvas** needs nothing but Windows; under zig the driver
  compiles `stdlib\canvas.c` into the program.

### glibc floor

glibc is backward- but not forward-compatible, so a binary linked on the
release runner's glibc does not start on an older distribution. The
release relinks the shipped `nurlc` and `nurlpkg` with the bundled zig
against a **glibc 2.28 floor** (`tools/relink-toolchain-portable.sh`,
`zig cc -target <arch>-linux-gnu.2.28`); zig supplies the versioned glibc
stubs. The object of `nurlc` that is linked there is clang's, optimised by
a profile of the compiler's own work (`tools/profile-nurlc.sh`), and the relinked
`nurlc` must compile `nurlc.nu` to the bytes of the fixed point, or the script
fails. The relink fails if any code needs a newer symbol, so a relinked
binary runs on glibc 2.28 or later. Windows and FreeBSD need no relink: the
same script, with `--install`, links their profiled `nurlc` and holds it to
the same fixed point.

Programs that the bundled zig builds target the machine's own glibc, and
link the shipped `stdlib/runtime.<checksum>.o` with it. `build.sh`
compiles that runtime against the same floor (`GLIBC_FLOOR`): compiled
against the runner's own headers it would name symbols only the runner's
glibc has (`__isoc23_strtoll`, 2.38), and no program would link on an
older machine. The runtime reads one variable the floor lacks,
`__libc_single_threaded` (2.32), and reads it directly, so it costs
nothing where glibc has it; on 2.28 to 2.31 `nurl.sh` links
`stdlib/runtime.<checksum>.compat.o`, which supplies it. The build links
the whole runtime with the floor and with the runner's glibc and stops
when either fails (`runtime-zig-glibc-2.28`, `runtime-zig-glibc-host`).

## The website and the installers

`nurl-lang.org` and `nurl-lang.org/docs` are one Fumadocs static export
(`webdocs/`). Its build copies `tools/get-nurl.sh` to
`webdocs/public/install.sh` and `tools/get-nurl.ps1` to
`webdocs/public/install.ps1`, so the installers are served at the site
root; `tools/get-nurl.{sh,ps1}` are the sources. `get-nurl.sh` takes the
download base from `$NURL_INSTALL_BASE` when it is set, for mirrors and
air-gapped installs.

`.github/workflows/webdocs-deploy.yml` runs on relevant pushes to `main`
and on every `v*` tag. Its build regenerates the homepage release facts,
benchmark rows, contributor data and installer copies before
`wrangler deploy`. Without `CLOUDFLARE_API_TOKEN` (a fork) the job
succeeds without deploying; it can also be run by hand from Actions.
