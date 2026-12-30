# Changelog

## [0.7.7] — 2026-12-30

### Changed

- `gguf_tensor_ptr` says what makes it sound (`// SAFETY:`).

## [0.7.6] — 2026-12-29

### Fixed

- **A file of n keys or n tensors opens in time proportional to n** (AGORA-2046). Each name was compared with every other: a file of 4 000 keys took 1 021 M instructions and takes 19 M, one of 4 000 tensors 1 173 M and takes 11 M; a small file made for it could have kept a reader busy for hours. `gguf_find_kv` and `gguf_find_tensor` look a name up in a table (its hash is keyed: the names are the file's).
- `gguf verify` finds tensors that share bytes by their order in the file, not by every pair: 4 000 tensors 1 902 M → 11 M.

## [0.7.5] — 2026-12-23

Requires NURL 0.106.0.

### Added

- MXFP4 (type 39, AGORA-1480), the OCP microscaling 4-bit float: a block of
  32 values is an exponent byte and 32 nibbles, a sign and one of 0, 1, 2, 3,
  4, 6, 8, 12 each. Named, sized and dequantised as every other type.

## [0.7.4] — 2026-12-22

Requires NURL 0.106.0.

### Added

- `gguf_dequant_bytes gt src` (AGORA-1467): blocks a caller has at hand —
  rows gathered out of a tensor's bytes — to f32, in one call. The decoder
  is the one `gguf_dequant_range` uses.

## [0.7.3] — 2026-12-22

Requires NURL 0.106.0 (`PFILE_READ_DIRECT`, `file_map_stat`).

### Changed

- What a model file is (its size, inode and time) is asked of the handle its
  bytes are mapped from; a pipe in its place is refused, where the open
  waited for a writer.

### Added

- `gguf_tensor_direct g t` (AGORA-1429): the file tensor `t` is in, opened
  for reads past the page cache, and `gguf_tensor_pos g t`: where in it the
  tensor starts. For weights read once into device memory, or too large for
  the cache to hold. The handle is given only while the path still names
  the file that was mapped — same device, inode, size and time of change —
  so a model replaced under a running reader cannot mix its bytes in.

## [0.7.2] — 2026-12-19

Requires NURL 0.104.0.

### Changed

- README.md follows the package documentation skeleton: status, a dependency line on `^0.7`, the whole public API (split models, page-cache hints, header accessors), the dequantised formats as the code has them (Q2_K, Q3_K, IQ4_NL and IQ4_XS were missing), limits, and the test script as it runs; the unverified sanitizer claim and the check counts removed. The header comment of `src/gguf.nu` lists `gguf_tensor_dontneed` and the header accessors. No code changed.

## [0.7.1] — 2026-12-18

Requires NURL 0.104.0 (`mapped_willneed`, `mapped_dontneed`).

### Added

- `gguf_tensor_dontneed g t off n` (AGORA-1341): done with a range of a
  tensor's bytes in this process — out of its resident set, still in the
  page cache (stdlib `mapped_dontneed`).

## [0.7.0] — 2026-12-18

Requires NURL 0.104.0 (`mapped_willneed`).

### Added

- **Split models** (AGORA-1335): the files llama.cpp's gguf-split writes
  a large model as, `NAME-00001-of-0000N.gguf` … `NAME-0000N-of-0000N.gguf`.
  `gguf_open` of the first joins the others when they lie beside it under
  those names; `gguf_open_parts paths` joins them from wherever they are (a
  content-addressed cache names its files by digest). Each file is parsed
  and checked on its own, is the part it says it is (`split.no`,
  `split.count`), and the tensors of all of them are one table: as many as
  `split.tensors.count` says, names unique across the files (a hash set,
  linear in the table), each tensor's bytes read from its own file.
  `gguf_split_count`, `gguf_parts_missing` (a first file opened where its
  parts are not beside it) and `gguf_split_path path k n` (file k's name)
  go with it. The selftest builds a two-file model and checks the join,
  each tensor's bytes, a lone first part, parts out of order, a wrong
  tensor count and a name in both files.
- `gguf_tensor_willneed g t off n`: ask for a range of a tensor's bytes
  before reading them (stdlib `mapped_willneed`: the disk reads them at
  its queue depth instead of a page fault at a time).

### Changed

- **`GgufTensor` has a field `part`** — which file of a split model holds
  its bytes (0: the first). A struct literal of it takes one more value,
  `0` for a model in one file; nurllama's two are migrated.
  `gguf_data_size` counts the tensor bytes of every file.

## [0.6.5] — 2026-12-08

### Added

- `gguf_tensor_at g idx`: one tensor's record, none past the end.

### Performance

- `gguf_dequant_range` and `gguf_dequant` read the tensor they decode
  through `gguf_tensor_at`. They read it through `gguf_tensors`, a copy
  of the whole tensor table, on every call: a caller that dequantises one
  row at a time (nurllama's Qwen4 per-layer embeddings, 16 rows a token)
  spent most of its time copying and freeing the table.

## [0.6.4] — 2026-12-05

### Added

- Dequantisation of Q2_K: 84 bytes per 256 elements, with a 4-bit scale
  and a 4-bit min per 16 elements under the block's f16 d and dmin.
  Gemma 4 26B-A4B's Q2_K quantisations carry their expert stacks in it.
  It is checked bit for bit against `tests/kquant_ref.py`, which gains a
  numpy decoder written from ggml's `dequantize_row_q2_K`, on random
  blocks in `tests/gguf_test.sh`.
- `gguf_kv_at g idx` (one metadata entry) and `gguf_kv_int_at g key at
  def` (entry `at` of an integer-array KV such as a per-layer head count,
  or the integer itself when the KV is a scalar). `gguf_kvs` returns a
  copy of the whole table, token arrays and all. Reading one entry
  through it cost a copy of the entire vocabulary, about 38 ms on a
  262144-piece model. `gguf-dump` reads entries through `gguf_kv_at`.

### Changed

- `gguf_kvs` and `gguf_tensors` are documented as returning copies, which
  they always did. The header said "borrowed".

## [0.6.3] — 2026-12-01

### Added

- Dequantisation of Q3_K, IQ4_NL and IQ4_XS, and IQ4_XS's block size
  (256 elements in 136 bytes) in the type tables. Importance-matrix mixes
  put these beside the K-quants — unsloth's UD-Q4_K_XL Qwen3.8-27B has 91
  IQ4_XS, 9 IQ4_NL and one Q3_K tensor — and without a size an IQ4_XS
  tensor was unsized: listed, but neither verifiable nor exportable.
  Checked bit for bit against `tests/kquant_ref.py`, which gains numpy
  decoders for the three written from ggml's `dequantize_row_*`: on
  random blocks in `tests/gguf_test.sh`, and on that model's own tensors.

## [0.6.2] — 2026-11-11

### Changed

- The note on `gguf_open` says where a file is mapped as
  `stdlib/std/mmap.nu` has it since NURL 0.91.0: POSIX, Windows and the
  unikernel; on wasm the whole file is read. No code changed: the
  registry's 0.6.1 carried the older note, and a package that depends on
  gguf by path is published only against sources that are the registry's
  byte for byte.

## [0.6.1] — 2026-10-15

### Added

- `gguf_empty`: a container with no metadata, tensors or bytes, for an
  engine record built before its model file is opened.

## [0.6.0] — 2026-10-14

Requires the NURL with `stdlib/std/mmap.nu`, the little-endian slice words
and the borrow rule for views of plain numbers handed to a safe function.

### Changed

- No function is `unsafe` any more (73 were). A `Gguf` holds the file as
  a `MappedFile`, the parser's cursor reads a checked view of it, and
  `gguf_tensor_bytes` lends a tensor's bytes as a `Slice u` held to the
  `Gguf`; `gguf_tensor_ptr` is `raw`.
- The dequantiser reads each block through a window of the block's own
  size and writes it through a window of its output, so every index
  inside is provably in range: one check per block. It is 2–4× faster
  than the pointer loops it replaces (1M elements: Q4_K 7.2 → 1.7 ms,
  Q6_K 11.9 → 3.3 ms, Q8_0 8.8 → 2.2 ms, F16 11.0 → 5.1 ms), with the
  same bytes out.
- `GgufW` and `GgufS` are `Rc` handles (every call changes them in place,
  which their `Arc` let two threads do at once); each call checks the
  state out and back in.

## [0.5.0] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.4.2 does not compile under it.

### Changed

- `Gguf`, `GgufS` and `GgufW` keep their state in an `Arc`
  (stdlib/std/arc.nu) instead of an `rcbox`. The share and drop hooks are
  ordinary safe functions — the Arc does the counting — and so are the
  constructors that build one from a whole value; every copy is still the
  same state, and its last owner releases it.
- 3 fewer functions are `unsafe` than in 0.4.2.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.

### Removed

- `gguf_none` and `gguf_is_open`: a slot that may hold no file is a
  `?Gguf`. NURL 0.73.0 reads a null handle literal as raw memory, and an
  option says the same thing safely.

## [0.4.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.4.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

## [0.4.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.4.0 does
not compile under 0.71.0.

## [0.4.0] — 2026-10-03

Nothing is released by hand any more.

- `Gguf`, `GgufW` and `GgufS` are handles instead of `*Gguf` / `*GgufW` /
  `*GgufS` pointers: every copy is the same file or writer, and the last
  owner releases it — a `Gguf` unmaps its file, a streaming writer closes
  its file if `gws_finish` did not, as `gguf_close` / `gws_free` did.
  `gguf_open` / `gguf_parse_bytes` → `!Gguf String`, `gw_new` →
  `!GgufW String`, `gws_create` → `!GgufS String`. `gguf_close`, `gw_free`
  and `gws_free` are optional early releases.
- `gguf_parse_bytes` takes its buffer: the `Gguf` keeps the bytes its
  tensors point into (the no-mmap fallback of `gguf_open` hands it the
  file's bytes the same way).
- New: `gguf_kvs` / `gguf_tensors` (the tables, borrowed — for code that
  read `. g kvs` / `. g tensors`), `gguf_none` / `gguf_is_open` (an empty
  slot).
- Every `string_free` / `vec_free` / `json_free` / `args_free` in the
  library and the CLI is gone, as are the hand-written teardown helpers.

## 0.3.4

`--version` reported 0.3.2 while the manifest said 0.3.3.

The string is a literal in the source and nothing derives it from `nurl.toml`,
so the bump to 0.3.3 moved one and not the other. A published version cannot be
replaced, only superseded — which is what this is.

## 0.3.3

`gw_free`, `gws_free` now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.3.2 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.
