### Changed

- **`vec_with_cap n` allocates n elements** (AGORA-1097). A count the
  caller names gets a first buffer of exactly that size, at least 4:
  `vec_with_cap`, `string_with_cap`, a first `vec_reserve`,
  `vec_resize_zeroed`. Before, the size was rounded up to a power of
  two, so a table of 18 944 limbs took 32 768. Copies and appends keep
  the doubling's room, since they are likely to be appended to again. A
  buffer that grows still doubles. `vec_cap` reports the new size.
  - Code that writes through `vec_data` past the capacity it asked for
    now writes past its allocation. The rounding hid one such write in
    the stdlib, fixed below. Ask for the room you write.

### Fixed

- **`std/zstd`: the encoder's extra-bit tables are written inside
  their buffers** (AGORA-1097). `__zs_ll_extra` and `__zs_ml_extra`
  filled their 36- and 53-entry tables eight entries at a time, so the
  last group wrote zeros up to four and three entries past the end. It
  stayed inside the allocation only because `vec_with_cap` rounded both
  up to 64. Tests `compress_basic` and `zstd_decode_owned` caught it
  once the rounding stopped.

### Performance

- **P-256 `k·G` takes 37 mixed additions instead of 52** (AGORA-1097,
  part of AGORA-75). ECDH keygen and ECDSA signing multiply the
  generator by a secret scalar. The fixed-base comb now uses 7-bit
  Booth windows: 37 windows, each with a table of 64 affine multiples,
  where 5-bit windows took 52 windows of 16. The additions are a chain
  of dependent multiplies; a window's constant-time scan is independent
  loads. A scan four times as long therefore costs much less than the
  addition it saves.
  - The comb stays complete for every scalar. The argument is redone
    for 7-bit digits in `std/p256_field.nu` and `docs/CRYPTO.md`.
  - Against main, `k·G` drops from 172.9 k to 156.5 k instructions
    (−9.5 %). Local wall time is −8 % at the median and −15 % at the
    best, on a noisy VM.
  - The table holds 148 KB, built once per process from G. It is built
    one window at a time, with 6 KB of scratch, where the whole-table
    build needed 80 KB. A process that only makes one key has 92 KB
    more RSS than before.
  - A TLS server comes out smaller once its first buffers are exact
    (below). Bench `http_torture`'s server with an ECDSA certificate
    held 11.84–11.94 MB of RSS with 200 open TLS connections; it now
    holds 11.10–11.21 MB.
  - Test `p256_scalarmult_base_kat` has four new vectors at the 7-bit
    recode's extremes.
- **Less heap where a size is known up front** (AGORA-1097): exact
  first buffers. Bench `csv_table_pipeline` peaks at 34.3 MB of heap,
  down from 36.7 MB, with 0.8 % fewer instructions. The other benches
  measured are unchanged, and so is a self-compile, to the instruction.
