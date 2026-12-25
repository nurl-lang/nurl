### Added

- **`v128` lanes of 8 and 16 bits** (AGORA-1651): saturating and averaging bytes, 16-bit arithmetic, multiply-and-add, compares, packing with saturation, interleaving and shifts (`docs/spec.md` §4.1b) — what pictures, sound and quantised numbers are made of. Each is one instruction on SSE2.
- **Vector registers from and to a view**: `slice_v128` and its kin in `stdlib/core/slice.nu` load and store sixteen, eight or four bytes for one bounds check, and `slice_v128x4…` four rows a stride apart for one.
- `nurl_prefetch` and `slice_prefetch`: a hint to bring a cache line near. It reads nothing and is safe at any offset.

### Performance

- **A `simd` clone calls the clones of its own level** (AGORA-1651), not their dispatchers. The steps of a hot path can be marked one by one; the CPU is asked once, at its top.
