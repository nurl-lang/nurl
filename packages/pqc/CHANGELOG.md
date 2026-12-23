# Changelog

All notable changes to `pqc` are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.10] — 2026-12-22

### Fixed

- `pqc kat` corrupts the ciphertext by the byte that is there: the
  rejection check flips the low bit of byte 0. It wrote the low byte of
  the buffer's address, flipped, which differs from run to run and in one
  run out of 256 is the byte itself, so that nothing was corrupted and the
  check failed.

## [0.2.9] — 2026-12-15

### Fixed

- `pqc probe`: a host name longer than the 34-character column no
  longer runs into the verdict (`…unikraft.appPQ`); it gets two spaces
  before the `PQ?` column like every other row.
- As a unikernel guest, `pqc probe NAME` resolves the name. The fix is
  in the toolchain's guest socket layer, whose `tcp_connect` took IPv4
  literals only (AGORA-1247).

## [0.2.8] — 2026-11-11

### Changed

- README: the TLS example imports `stdlib/std/tls.nu` and matches a
  `!TlsConn TlsErr` — `tls_connect` hands back the connection, not a
  pointer to one — so it compiles as written. No code changed; the
  registry's 0.2.7 carried the older README.

## [0.2.7] — 2026-10-14

Requires NURL 0.73.0.

### Changed

- `pqc probe` holds its connection as a `?TlsConn` until the handshake succeeds, instead of a `TlsConn` made up from a null address. No function is `unsafe` any more.
- 2 fewer functions are `unsafe` than in 0.2.6 (0 left).

## [0.2.6] — 2026-10-12

Requires NURL 0.73.0, in which a standard-library handle holds its
state in a `( Shared T )` (stdlib/core/rcbox.nu): a zero handle is the
cast `# File # s 0`, no longer the literal `@ File { # s 0 }`. The
published 0.2.5 does not compile under it.

### Changed

- The zero `TlsConn` handle this package keeps until one
  is made is built with the cast. No change in behaviour.

## [0.2.5] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.2.4 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.2.4] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.2.3 does
not compile under 0.71.0.

## [0.2.3] — 2026-10-03

Requires NURL 0.69.0.

### Changed

- Builds against the self-releasing key handles of `stdlib/std/mlkem.nu`
  and `stdlib/std/mldsa.nu`: `MlkemKeys`, `MlkemEncap` and `MldsaKeys` are
  values, not `*T` pointers, and the last owner releases them. `keygen`,
  `encaps`, `sign-keygen`, `bench` and `kat` no longer free their keys by
  hand — a binding in a `bench` loop is released at the end of each
  iteration, as the explicit free did. No change in output.
- Nothing is released by hand any more: every remaining `string_free`,
  `vec_free`, `vec_free_with` and `args_free` call (49) and the private
  `__free_strvec` helper are gone — the compiler drops key and ciphertext
  buffers, file names, report lines and the argument parser at the end of
  their scopes, on the error paths as on the success paths. Same output and
  exit codes for every command and error path, leak-free under LSan (except
  `probe` to a refused port: the standard library's `tls_connect` leaks its
  failed socket handle, reported upstream), and the same instruction count
  (`kat` −0.00 %, `bench` −0.02 %).

## [0.2.2] — 2026-09-06

### Fixed

- `probe HOST:PORT` ends the port on its own line again. The toolchain's
  print family settled on one rule (`print` = no newline, `println` =
  newline) and `nurl_print_int` stopped adding one; 0.2.1 built with a
  current toolchain ran the port into the next line.

## [0.2.1] — 2026-08-19

### Fixed

- `probe` reports the negotiated group even when the certificate does not
  anchor to this machine's trust store, marking it
  `(certificate UNTRUSTED here)` instead of the misleading
  "handshake failed" — the handshake had succeeded; verification failed.
- `probe HOST:PORT` works as documented; the `:PORT` suffix used to be
  ignored and every probe dialled `--port` (default 443).

## [0.2.0] — 2026-08-17

### Added

- **ML-DSA (FIPS 204) signatures** at all three parameter sets, built on
  `stdlib/std/mldsa.nu`: `sign-keygen`, `sign` and `verify`. Signing is
  hedged, so the same file signed twice gives two different signatures
  and both verify, and signatures are bound to a `pqc` context string so
  one cannot be replayed as a signature for another application sharing
  the key.
- The parameter set is inferred from key length on `sign` and `verify`,
  as it already was for `encaps` and `decaps`.

## [0.1.0] — 2026-08-17

### Added

- ML-KEM (FIPS 203) at all three parameter sets — 512, 768 and 1024 —
  built on `stdlib/std/mlkem.nu`, in pure NURL with no libcrypto and no
  liboqs.
- `keygen`, `encaps` and `decaps`. The parameter set is inferred from
  the key length on `encaps`/`decaps`, since the three sizes are
  distinct.
- `probe HOST...` — completes a real TLS 1.3 handshake and reports the
  key-exchange group the server selected, so you can tell a genuine
  `X25519MLKEM768` negotiation from a silent fallback to X25519.
- `bench` — keygen/encaps/decaps throughput on the current machine.
- `kat` — self-test against NIST ACVP key-generation vectors, plus a
  round trip and the implicit-rejection path at every parameter set.
