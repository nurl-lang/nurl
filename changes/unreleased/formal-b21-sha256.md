### Added

- **formal: phase-B model of SHA-256's workspace (B21, `formal/B/Sha256.lean`)**. `stdlib/std/hash_sha256.nu` keeps a stream's state, schedule and partial blocks in one `Vec u32` and reaches them by pointer arithmetic, and HMAC adds its own regions after them. Proven:
  - The stream's 144 words, a prepared HMAC key's 244 and `hmac_sha256_pure`'s 120 are each split into regions that fit and do not overlap (`B.SHA.stream_layout`, `B.SHA.hmacKey_layout`, `B.SHA.hmacPure_layout`).
  - `__sha256_absorb` and `__sha256_absorb_byte` copy only into the first 64 bytes of the partial block. They keep `blen < 64`, with `blen` becoming `(blen + n) % 64` (`B.SHA.absorb_ok`, `B.SHA.absorbByte_ok`).
  - `__sha256_finish_to`'s padding stays inside the block's 128-byte room, and its length field never covers the `0x80` byte. The same holds on a snapshot's block (`B.SHA.finish_ok`, `B.SHA.snapshot_ok`).
  - `hmac_sha256_mac_in` stores the MAC only where its 32 bytes fit inside `out` (`B.SHA.macIn_range`).
