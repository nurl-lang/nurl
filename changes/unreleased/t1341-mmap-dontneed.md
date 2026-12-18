### Added

- **`mapped_dontneed`** (stdlib/std/mmap.nu, AGORA-1341): a reader done
  with a range of a mapped file lets it go (madvise `MADV_DONTNEED` on the
  read-only private mapping): out of the process's resident set, still in
  the page cache for the next read. Clamped to the mapping and narrowed to
  the whole 64 KiB granules inside the range, so nothing outside it is
  dropped; a no-op where there is no such advice or no mapping. Safe (no
  `unsafe`, AGORA-1347): a read-only private mapping's dropped page reads
  back as the file's bytes (formal/B/Mmap.lean: `mfAdvise_read`).
  `posix_const` knows `MADV_DONTNEED`. nurllama lets go of each weight
  once it is on the device: Qwen4-35B-A3B Q8_0's peak RSS 23.7 GB →
  3.1 GB at the same speed.
