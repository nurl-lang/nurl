### Added

- `CSVRows` in `ext/csv.nu`: goes through a CSV text a row at a time and copies
  nothing. `csv_rows(text, dialect)`, `csv_rows_next`, `csv_rows_len` and
  `csv_rows_cell`, whose cells are views; the rows and cells are those of
  `csv_parse`. One column of 600,000 rows summed in 30 ms, where a table of
  them takes 64 (AGORA-2001).
- `hash_bytes(view)` in `std/hashmap.nu`, for keys that are views or Strings of
  known length.
- `slice_v128_padded`: the sixteen bytes from a place on, zeros past the end.

### Changed

- `hash_string` is `hash_bytes` of its text: a word at a time in place of a
  byte, 1.6 to 11 times faster for 5 to 170 bytes. Its values are others than before, and so is
  the order in which a map keyed by it is walked. A program that printed that
  order prints another one; nothing else changes.
