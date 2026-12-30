### Fixed

- **Checked code wrote into a string literal** (AGORA-2111):
  `( slice_put [u] ( slice_of_str … ) 0 # u 65 )` compiled, and the program ended
  with a signal, or with -O2 the write was gone. A Slice of a text is read-only
  now, through functions, bindings and the arms of a join: change a copy
  (`slice_to_vec`), or build the text in a String.
- A number summed up from the lengths of slices is not taken for an address in
  one of them any more: a function that appends a slice to a buffer counted as
  one that changes it.
