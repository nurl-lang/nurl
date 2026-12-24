# Changelog

All notable changes to this package are documented here.

## [0.3.12] — 2026-12-23

### Fixed

- Programs with a value whose fields are released one after another build
  again. The compiler ends such a release function with a guaranteed tail
  call, which LLVM refuses for wasm32 without the tail-call feature:
  "WebAssembly 'tail-call' feature not enabled". The chain is as long as the
  type has fields, so a plain call does the same, and the module still runs
  on an engine without tail calls (AGORA-1638).

## [0.3.11] — 2026-12-22

### Fixed

- A build fails with its own diagnostic when the source spells
  `--ffi-host-imports` or `usage: nurlc`. wasmbuilder retries without
  `--ffi-host-imports` when an old toolchain refuses the flag, and it took
  any mention of either text in nurlc's stderr as that refusal, including
  source lines that diagnostics echo. Then the caller got the retry's
  diagnostic instead of the first attempt's. Only stderr's first line is
  read now: a diagnostic's header comes first and its source echo after.

## [0.3.10] — 2026-12-15

### Fixed

- Canvas and audio programs link their host objects again. Since
  toolchain 0.100.0 the canvas and audio host functions are
  `nurl_canvas_*` and `nurl_audio_*` (declared by `stdlib/ext/canvas.nu`
  and `stdlib/ext/audio.nu`). wasmbuilder looked for the old names in the
  IR, so it linked neither host object and did not asyncify a canvas
  loop. It now matches the new names, and requires toolchain 0.100.0 or
  later.

## [0.3.9] — 2026-11-11

### Changed

- **The zig wasmbuilder downloads when none is found is 0.17.1** (was
  0.16.0), the version the NURL toolchain now bundles (LLVM 22). Its
  archive is still checked against the sha256 in ziglang.org's release
  index. Every message that names the version reads it from one
  accessor, `wb_zig_version`, so the next bump is one line (Agora #528).

## [0.3.8] — 2026-11-04

### Fixed

- **A `simd v4` clone builds for wasm.** The WASI lowering replaces the
  host CPU probe `nurl_cpu_x86_v4()` (NURL 0.80's x86-64-v4 dispatch,
  Agora #227) with a constant, as it already did for `nurl_cpu_x86_v3()`:
  a wasm module has no such import. This shipped in the tree without a
  version bump, so nurl-mcp 0.14.2, which depends on wasmbuilder by path,
  could not be published.

## [0.3.7] — 2026-10-20

### Changed

- **`wb_build_source` diagnostics name the caller's file.** The source
  is handed to nurlc on stdin under the given filename (`nurlc --stdin
  kernel.nu`) instead of being written into the temp workspace first, so
  a compile error reads `kernel.nu:3:9: …` rather than
  `/tmp/wasmbuild-XXXX.d/kernel.nu:3:9: …` — the text swarm-mcp and
  nurl-mcp hand back to a model — and one file write and delete per
  build are gone. `wb_build_file` is unchanged.

### Added

- **`wb_build_text source name out_wasm opts`** — compile source text
  held in memory to a `.wasm` at a path of the caller's choosing (with
  `keep_ll`, its `.ll` beside it), the text known as `name` in
  diagnostics. What nurl-mcp's inline-source wasm build uses instead of
  writing a temp `.nu`.

## [0.3.6] — 2026-10-14

Requires NURL 0.73.0.

### Changed

- The include scan behind the runtime object's cache key reads the source by index instead of through pointers into it; the key is unchanged. No function is `unsafe` any more.
- 1 fewer functions are `unsafe` than in 0.3.5 (0 left).

## [0.3.5] — 2026-10-09

### Fixed

- **No x86-64 clones in a wasm module.** A `simd`-marked function reached
  the module twice — its baseline body and its x86-64-v3 clone, compiled
  for wasm32 with the x86 feature list ignored — behind a dispatcher
  asking the runtime for a CPU it can never be. nurlc now runs with
  `--no-cpu-dispatch`, as `nurl.sh` does for every non-x86-64 target.
- **The native-SIMD gates fold to 0.** `nurl_simd128_native` (and the
  x86 feature probe `nurl_cpu_x86_v3`) answer 0 in every module this
  builds — no simd128, no x86 — but as calls into the runtime they kept
  the vector kernels they guard alive in the module: ChaCha20's four- and
  eight-block kernels were 26 KB of a 75 KB module, compiled whole by a
  reference JIT on every cold start (`wasmtime -C cache=n` 483M cycles
  without them, 750M with). The IR rewrite replaces both calls with 0;
  the guarded branches fold away and `--gc-sections` drops the kernels.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.3.4] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.3.3 does not compile under 0.72.0. Bytes of a string are
read through a bounds-checked `Slice` of it (`slice_of_str`,
`slice_byte`), where `nurl_str_at` trusted the length its caller passed.
No change in behaviour.

## [0.3.3] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.3.2 does
not compile under 0.71.0.

## [0.3.2] — unreleased

No API change.

### Fixed

- `strnlen` is bridged to the wasm32 ABI like `strlen`. NURL calls it with
  a 64-bit length and libc takes a 32-bit `size_t`, so wasm-ld replaced
  every call with a trapping stub. A program built with a runtime that
  measures strings only as far as it reads, which is how NURL 0.70.0
  builds them, trapped on its first string slice. This included
  nurlc.wasm itself.

## [0.3.1] — 2026-10-03

No API change. Requires NURL 0.69.0.

### Changed

- Nothing is released by hand any more: every `string_free` / `vec_free` /
  `output_free` / `regex_free` / `args_free` in the builder, the CLI and the
  tests is gone. `wb_compiler_free` stays as an optional early release (it
  no longer does anything the compiler would not).

### Fixed

- `--obj FILE` and `--cflags FLAGS`: the split words were dropped at the end
  of the branch that split them while the link argv still borrowed them, so
  the link could see a garbage object path or flag. They now live as long as
  the link.
- `--asyncify` (or `--asyncify-imports`, or a canvas program) with SIMD or
  bulk-memory code: the link no longer strips debug info — which took the
  `target_features` section with it, so binaryen validated against the MVP
  and rejected the module ("SIMD operation (SIMD is disabled)"). The
  wasm-opt step strips the debug info itself (`--strip-dwarf` with
  `--debug`, `--strip-debug` without) and then `--strip-target-features`.
