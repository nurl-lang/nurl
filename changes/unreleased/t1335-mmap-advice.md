### Added

- **`mapped_willneed`** (stdlib/std/mmap.nu, AGORA-1335): a reader of a
  mapped file asks for a range of it before reading it (madvise
  `MADV_WILLNEED`): the disk reads the bytes at its queue depth while the
  program works, and the later page faults find them in memory — nurllama
  asks for a batch of streamed experts' ranges before copying them, and
  for the scattered rows a prompt's per-layer embeddings read (13 s of a
  cold 2700-token prefill before, under half a second now). A hint: the
  range is clamped to the mapping, and a buffer that is not a mapping or
  a platform without the advice changes nothing. A safe function (no
  `unsafe`, AGORA-1347): it advises only a mapping, only inside it, and
  the mapping is read-only.
