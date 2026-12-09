### Added

- **formal: phase-B model of AES-GCM's raw ranges (B23, `formal/B/Gcm.lean`)**. `stdlib/std/aes_gcm.nu` runs its CTR pass and tag over raw memory with a 368-byte scratch past the data, in a fresh output or in the record's own buffer. Proven:
  - The software path's and the hardware path's scratch regions each fit without overlap, and neither reaches the nonce the in-place callers build there (`B.GCM.sw_layout`, `B.GCM.hw_layout`).
  - The software CTR pass touches only the `n` data bytes and indexes inside its keystream (`B.GCM.first_ok`, `B.GCM.batches_ok`).
  - `aes_gcm_seal` and `aes_gcm_seal_in` append the tag within the reserved room, so the buffer cannot move under the pointer they copy from. `aes_gcm_open` and `aes_gcm_open_in` keep their ranges inside the buffer and apart from the scratch (`B.GCM.seal_ok`, `B.GCM.open_ok`, `B.GCM.sealIn_ok`, `B.GCM.openIn_ok`).
  - Under GCM's cap the 32-bit counter never wraps to `J0`, the block that masks the tag (`B.GCM.counter_ok`, `B.GCM.counter_tight`).
