### Changed

- **`<`, `>`, `<=` and `>=` of two texts (`s`) are errors** (AGORA-1402):
  they compared where the texts lie in memory. The error gives the line,
  `Write '< ( nurl_str_cmp a b ) 0'`. Two typed pointers are ordered as
  before. Migration: compare with `nurl_str_cmp`; for the addresses,
  `< # i a # i b`.

### Fixed

- **The caret of two more errors stands under its name** where a character
  of several bytes, `→` say, comes before it (AGORA-1403).
