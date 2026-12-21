### Added

- **`slice_find_bytes`** (stdlib/core/slice.nu, AGORA-1413): the first
  occurrence of one byte view in another at or past an offset.

### Fixed

- **A class escape inside brackets means what it says** (AGORA-1413).
  `[a\d]` did not match `5` and matched `!`: the escape's ranges were
  stored in the middle of the class being read, and a negated one (`\D`,
  `\W`, `\S`) was added without its negation. `[\w.-]`, `[^\s"]` and
  `[\D]` now accept exactly the bytes they name. A pattern that spelled
  the class out to avoid this keeps working.

### Performance

- **A regex search is linear in the text** (AGORA-1413). `regex_test`,
  `regex_find` and the rest restarted the NFA at every position, O(n²·m)
  for a pattern that reads far before it fails. One simulation now finds
  the leftmost-longest match, and `regex_find_all`, `regex_replace` and
  `regex_split` remember what a search read past its match, so all their
  searches together are O(n·m) too. Matches, spans and captures are the
  same. `a*b` over 8 000 × `a`: 1 037 ms → 0.3 ms; `regex_find_all` of
  `a|a+b` over 4 000 × `a`: 236 ms → 0.3 ms. Text no match can begin in
  is skipped, by a literal search or a byte table: a plain word is found
  about 50 times as fast, `[a-z]+` over words about twice as fast.
