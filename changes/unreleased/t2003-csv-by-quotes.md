### Added

- `bytes_split(view, byte)` in `std/bytes.nu`: the pieces of a text between two
  such bytes, as views. A text of a million lines is split with one buffer
  allocated; `string_split` makes a String of each.
- `slice_count_byte(view, byte)`: how many there are.

### Performance

- `CSVRows` and `CSVTable` find the ends of cells 64 bytes at a time, those
  between quotes left out, so what a cell holds decides no branch.
- A `CSVTable` keeps a cell in one word, where it took two: a table of 24 MB of
  text takes 82 MB where it took 116, and is built in 28 ms where it took 40.
  Its filters, sorts and searches are as fast as they were or faster. All of it but
  the read of the handle is checked code now; it was the largest piece of raw
  code outside the core.
- A program split into parts to build (`nurl.sh` without `NURL_SPLIT=0`) keeps
  its small accessors inline when it has a `simd` function: those that one
  reached stayed calls everywhere else, and a loop over checked slices ran up to
  1.4 times slower.
- `nurl_count_byte` counts sixteen bytes at a time, not one hit after another.
- `slice_find_bytes` with a short needle: 1.5 times faster.

### Changed

- `csv_table_filter` with a predicate that changes the table it is asked about
  (sorts or filters it) is refused by the compiler. It ran, and kept rows of a
  table that was no longer the one it walked. A predicate that reads the table,
  by its parameter or as a capture, is as before.
- `csv_table_sort_by_string`: the rows that have no such cell stay in the order
  they had, behind the others.
