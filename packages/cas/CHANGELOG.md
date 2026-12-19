# Changelog

## [0.1.8] — 2026-12-19

Requires NURL 0.73.0.

### Changed

- README.md follows the package documentation skeleton: install and import lines, the CLI with its options and exit codes, the API, configuration and limits.
- The header comment of `src/manifest.nu` says that it imports `cas.nu` and that the accessors return copies. No code changed.

## [0.1.7] — 2026-11-11

### Changed

- README: the snapshot example compiles as written. It names what it is
  given and its error arm prints the message. No code changed; the
  registry's 0.1.6 carried the older README.

## [0.1.6] — 2026-10-14

Requires NURL 0.73.0.

### Changed

- Raw bytes reach stdout through `write_bytes` (stdlib/core/io.nu) — binary-safe and in order with the ordinary prints — instead of a raw `write(2)` on a `vec_data` pointer. No function is `unsafe` any more.
- 1 fewer functions are `unsafe` than in 0.1.5 (0 left).

## [0.1.5] — 2026-10-10

Requires NURL 0.72.0 (`slice_of_str`). Loops that walked a string with
`nurl_str_get` — which measures the string from its start on every call,
so a scan is quadratic in the string's length, and nurlc 0.72 warns
about the shape — read through a view measured once (`slice_of_str` +
`slice_byte`). No change in behaviour.

## [0.1.4] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.1.3 does
not compile under 0.71.0.

## [0.1.3] — 2026-10-03

Requires NURL 0.69.0.

Nothing is released by hand any more. `Cas` and `CasManifest` are plain
values whose Strings and Vecs the compiler drops; `cas_free` and
`manifest_free` stay as optional early releases, and every redundant
`string_free` / `vec_free` in the library and the CLI is gone. Snapshot,
verify and checkout of a 90-file tree run the same instructions (−0.05 %)
and produce the same manifest.

## 0.1.2

`--version` reported 0.1.0 while the manifest said 0.1.1.

The string is a literal in the source and nothing derives it from `nurl.toml`,
so the bump to 0.1.1 moved one and not the other. A published version cannot be
replaced, only superseded — which is what this is.

## 0.1.1

`cas_free`, `manifest_free` now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.1.0 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.
