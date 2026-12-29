### Added

- `bytes_split(view, byte)` in `std/bytes.nu`: the pieces of a text between two
  such bytes, as views. A text of a million lines is split with one buffer
  allocated; `string_split` makes a String of each.
- `slice_count_byte(view, byte)`: how many there are.

### Performance

- `CSVRows` and `CSVTable` find the ends of cells 64 bytes at a time, those
  between quotes left out, so what a cell holds decides no branch. A `CSVTable`
  is parsed by checked code now, where it was the longest raw function of the
  library.
- `nurl_count_byte` counts sixteen bytes at a time, not one hit after another.
