### Fixed

- **`locked_await` hands out an answer that owns memory** (AGORA-1446): a
  `Vec`, a `String` or a struct with one in it was freed as the wait ended,
  and the caller read freed memory. Answers that are plain numbers were
  never affected.
