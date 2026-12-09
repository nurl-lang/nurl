### Added

- **formal: phase-B model of `MappedFile` (B17, `formal/B/Mmap.lean`)**. The model is `stdlib/std/mmap.nu` over B5's `Arc` on the provenance heap: the impl each count block stores, and its bytes, either a mapping the runtime made or the buffer of the `Vec` they were read into. Proven:
  - `__file_map`'s mapping, `__mf_of_vec` over a `Vec` moved in (with or without a buffer), and `MappedFile_share` keep the invariant (`B.mfMap_ok`, `B.mfOfVec_ok`, `B.mfOfEmpty_ok`, `B.mfShare_ok`).
  - A checked read of `mapped_bytes` through a held handle is a byte of a live block inside `[0, n)`, and the bounds panic outside it (`B.mfRead_ok`).
  - The drop that is not the last frees nothing. The last frees the impl's one block, unmapped or freed with its `Vec` but never both, and frees no block another handle reads (`B.mfDrop_ok`, `B.mfDrop_then`).

  `nurl_file_map` is taken to give a fresh block of `n` bytes for `n > 0`. `mapped_ptr` is `raw`, so it is outside the model.
