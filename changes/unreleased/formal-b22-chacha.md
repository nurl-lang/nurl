### Added

- **formal: phase-B model of ChaCha20-Poly1305's raw ranges (B22, `formal/B/ChaCha.lean`)**. `stdlib/std/chacha20poly1305.nu` reads and writes byte ranges of the caller's `Vec`s through raw pointers, and its in-place AEAD keeps a 1728-byte workspace past the record in the same buffer. Proven:
  - `chacha20_xor_range`'s range test passes exactly the ranges inside the input, and its keystream scratch fits the output's capacity apart from the output bytes. `__chacha20_xor_ptr`'s passes access only below `n` (`B.CC.xorRange_guard`, `B.CC.xorRange_ok`, `B.CC.pairLoop_ok`, `B.CC.tailLoop_ok`).
  - The workspace's regions and Poly1305's tables and powers fit and do not overlap, and every index into them is in range (`B.CC.ws_layout`, `B.CC.st_layout`, `B.CC.putSet_ok`, `B.CC.powIdx_ok`).
  - `chacha20poly1305_seal_in` and `chacha20poly1305_open_in` keep the workspace inside the reserved room and apart from the AAD, the data and the tag. The tag's append cannot reallocate the buffer under the pointer it copies from (`B.CC.sealIn_ok`, `B.CC.openIn_guard`, `B.CC.openIn_ok`).
  - Under seal's length limit the 32-bit block counter never wraps back to the one-time key's block (`B.CC.counter_ok`, `B.CC.counter_tight`).
