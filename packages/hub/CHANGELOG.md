# hub changelog

## [0.3.4] — 2026-12-30

### Performance

- **`hub rm` reads the other models' manifests once** (AGORA-2070), not once for each file of the model it removes: 2.6 seconds with 60 models of 500 files in the cache, 0.02 now.

## [0.3.3] — 2026-12-23

### Fixed

- **A download whose last bytes did not reach the disk is an error** (AGORA-1567). The hash is of what came over the network, so a disk that filled up at the end left a short file in the store under the right name.
- **A rerun gets past a staging file that is whole, or longer than the file.** The server answers 416 to a request to go on from there, and every rerun failed with it. hub checks what it has now, by the published sha256 or the length the server gives, and takes it or starts over.
- A staging file a write failed on is kept only where a published sha256 can tell whether it is sound.

## [0.3.2] — 2026-12-23

### Fixed

- A file that is in the cache is used when the repository does not answer
  (AGORA-1480). Without the listing its published sha256 is unknown, and
  `hub file` / `hub_get` took the cached copy for no copy: it fetched the
  whole file again, tens of gigabytes for a model. It says so on stderr.
- `hub path` answered for a file that is not cached with one whose handle
  makes the same manifest name (`org/repo/a/b.json` and `org/repo/a_b.json`).

## [0.3.1] — 2026-12-01

### Added

- `hub_progress`: the running download batch's label, bytes on disk and
  total, for a program that shows progress somewhere other than the
  terminal's bar — nurllama's web UI pulls through hub and polls it.

### Fixed

- The batch progress counts what is on disk: bytes it took as already
  had and then threw away — a partial file the server answered with the
  whole body (HTTP 200 to a range), a ranged staging file restarted as a
  stream — come back out, so `done` stops at `total`, and a restart that
  fails reports what is left. `hub_fetch_blob`'s `got` stays the count of
  bytes off the network.

## [0.3.0] — 2026-11-11

Requires NURL 0.90.0.

### Added

- **Parallel downloads** (Agora #523). Hugging Face's CDN holds one
  connection to ~0.6 MB/s and scales about linearly with connections, and
  hub fetched one file at a time over one: a 278 GB repository took days.
  - A file of known size above one chunk (32 MiB, `$HUB_CHUNK`) is fetched
    in ranges over up to `--conns` connections at once (default 8,
    `$HUB_CONNS`): each takes the next chunk not yet on disk, asks for it
    with `Range: bytes=a-b` (the answer must be exactly that range of a
    file of the listed size) and writes it into the staging file at its
    offset — positional writes on one shared descriptor, constant memory.
  - `hub dir` / `hub pull` fetch `--jobs` files at once (default 2,
    `$HUB_JOBS`), under one progress line with the total rate.
  - From NURL: `hub_dir_opts`, `hub_file_opts`, `hub_get_opts` take a
    `HubOpts`; `hub_opts_default` reads the environment.
- **Resume at range granularity.** A finished chunk is flushed to the
  device, then recorded in `<staging>.part.ranges`; an interrupted pull
  fetches only the chunks the record lacks (a record kept in another chunk
  size still counts). Within one run a dropped connection, or one stalled
  for 60 s, is asked again from the first byte not yet written, with
  back-off.
- The staging file is locked while a transfer runs: a second hub on the same
  file is refused instead of writing over it.

### Changed

- The whole file is hashed in order once its ranges are in and must match
  Hugging Face's published sha256, as before; a mismatch now also discards
  the range record, so a corrupted range is never kept.
- A staging file is named by the sha256 the file will have
  (`sha256-<hex>.part`), or by the file's name and a digest of its URL —
  two files of one repository with the same basename used to share
  `<basename>.part`. A hub 0.2 `<basename>.part` is taken over as a prefix
  when the published sha256 will check it.
- `hub_fetch_blob` takes the staging name, the listed size, a `HubOpts` and
  the batch's byte counter and stop flag; `hub_fetch_all` fetches a batch.

## [0.2.5] — 2026-11-06

### Fixed

- A Hugging Face web URL — what a browser's address bar shows — is the ref
  it names: `https://huggingface.co/org/repo` pulls the repository,
  `…/tree/<rev>` the repository at that revision, and `…/blob/<rev>/<path>`
  (or `/resolve/`, `/raw/`) that one file. hub used to download every
  `https://` ref as-is, so the repository page's HTML landed in the cache
  in place of the model. The same holds for `hf.co`, `www.huggingface.co`,
  the `$HF_ENDPOINT` host and the URL without `https://`; a dataset, a
  Space or a tree subdirectory is an error instead of a page download.

## [0.2.4] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/hub/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.2.3] — 2026-10-14

Requires NURL 0.73.0.

### Changed

- The staging file of a download is a `?File` until it is open, instead of a `File` made up from a null address. No function is `unsafe` any more.
- 1 fewer functions are `unsafe` than in 0.2.2 (0 left).

## [0.2.2] — 2026-10-12

Requires NURL 0.73.0, in which a standard-library handle holds its
state in a `( Shared T )` (stdlib/core/rcbox.nu): a zero handle is the
cast `# File # s 0`, no longer the literal `@ File { # s 0 }`. The
published 0.2.1 does not compile under it.

### Changed

- The zero `File` handle this package keeps until one
  is made is built with the cast. No change in behaviour.
- `hub --version` prints the version from `nurl.toml`
  (`( pkg_version )`). It printed the hand-written `0.2.1`.

## [0.2.1] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.2.0 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.2.0] — 2026-10-03

Nothing is released by hand any more.

### Removed

- `hub_ref_free` and `hub_file_free`: `HubRef` and `HubFile` are plain values
  whose Strings the compiler drops with their binding — delete the calls
  (nothing outside the package called them).

### Changed

- Every `string_free` / `vec_free_with` / `json_free` / `args_free` in the
  library, the CLI and the tests is removed (234 calls). Same output from
  every CLI command; instructions:u for `verify` / `ls` / `dir` on a cached
  repository within ±0.01 %.

Requires NURL 0.69.0.

## 0.1.4

`hub --version` says 0.1.4 — the literal in main.nu had not moved with the
manifest, so the 0.1.3 binary reports 0.1.2 (the repo's version-string
gate caught it in CI, after the publish). Otherwise identical to 0.1.3.

## 0.1.3

`hub_ref_free` and `hub_file_free` take **`sink`** parameters: a free
function must consume the handle it releases, so the compiler-ownership
hardening in the toolchain (#1107) can prove the caller cannot use it
again. The change landed in the monorepo with that PR but this package was
never republished, so the registry kept serving 0.1.2 — the same source
minus this one keyword. No behaviour change; republished so dependents
built against the monorepo (whisper 1.2.0, embed 0.4.0) pass the publish
gate's byte-identity check.

## 0.1.1

- Add `hub_get` — the one call a consumer wants: an existing local file or
  directory passes straight through, otherwise the argument is a Hugging Face
  ref and is fetched (a bare `org/repo` through `hub_dir`, a URL or a ref with a
  file subpath through `hub_file`). This is the seam embed/whisper/nurllama
  resolve their model argument through, so a local path and an HF ref both work.
- Make the package consumable: source files no longer `$`-import their siblings
  via `src/…` (which resolved against a consumer's build root, not hub's). A
  consumer now imports every hub file — `$ deps/hub/src/{store,hf,pull,hub}.nu` —
  matching the convention gguf/tokenizer/safetensor use. No API change.

## 0.1.0

- Initial release. Fetch models from Hugging Face into one shared, verified,
  content-addressed cache (`$NURL_MODELS` or `~/.nurl/models`), shaped like
  Hugging Face's own hub cache. `hub_file` (one file → path), `hub_dir` (a whole
  repo → a real model directory via a snapshot symlink farm), `hub_ls` /
  `hub_path` / `hub_verify` / `hub_rm`, and a `hub` CLI. Resumable
  constant-memory downloads with sha256 provenance against HF's published
  `lfs.oid`. Zero dependencies beyond the standard library.
