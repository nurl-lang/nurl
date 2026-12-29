### Performance

- **CRC-32, base64 and BLAKE3 are 5 to 10 times faster, SHA-512 and BLAKE2b
  1.2 to 1.3 times** (AGORA-1995). On one core of a Sapphire Rapids Xeon, over
  50 MB: `crc32` 32 → 3.3 ms, `b64_encode_vec` 196 → 28 ms, `blake3_pure`
  72 → 14.6 ms. CRC-32 and CRC-32C fold by carry-less products where the CPU
  has them and share one implementation (`stdlib/std/crc.nu`); BLAKE3 takes
  eight chunks at once; base64 writes sixteen digits a step; SHA-512 works out
  the schedules of four blocks together. The kernels are safe code over views:
  the raw pointers these files held before are gone.
- **A library's `simd` functions are compiled only where a program reaches
  them** (AGORA-1441), as its other functions are: an import of
  `std/encode.nu`, `std/mlkem.nu` or `ext/http_server.nu` no longer compiles
  the vector kernels behind it.

### Added

- `nurl_v128_shuffle8(a, n)`: byte *k* of the result is byte `n[k] & 15` of
  `a` (docs/spec.md §4.1b). One instruction in the clones of a `simd` function
  and on AArch64.
- `slice_v256`, `slice_put_v256`, `slice_v256x4` and `slice_put_v256x4`:
  thirty-two bytes, or four rows of them, from and to a view for one bounds
  check.
