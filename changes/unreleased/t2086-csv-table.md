### Performance

- A `CSVTable` takes less memory and is read faster: a cell is 4 bytes, not 8,
  and a cell with doubled quotes is made one where it stands. A CSV of 5 MB with
  six columns is read into a table and summed in 0.91 of the time, with 15 MB at
  the most where it took 17. `csv_table_view` is inlined where it is called
  (AGORA-2086).
- `CSVRows` finds the cells of a row with half of the instructions: a sum over a
  column of a file of 24 MB takes 0.87 of the time (AGORA-2086).

### Fixed

- A view that a call makes of a slice in a field of its argument is of what the
  slice views, also where another argument of the call is worked out in it:
  `^ ( part t + k 1 2 )`, with `part` a `slice_window` of a field of `t`, was refused
  since v0.107.0 as a view of a value of the frame (AGORA-2086).
