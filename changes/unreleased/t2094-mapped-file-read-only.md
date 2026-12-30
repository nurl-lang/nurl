### Fixed

- **A mapped file's bytes are read-only to the compiler too** (AGORA-2094): a
  `slice_put` through `mapped_bytes`' view (`stdlib/std/mmap.nu`) compiled, and
  faulted on the read-only pages. It is refused, as a write into an `Arc`'s
  payload is; copy what has to change with `slice_to_vec`.
