### Security

- **A slice element read or written at a runtime index is bounds-checked**
  (AGORA-1189). `. s k` and `= . s k v` on a slice `[T` compiled to an
  unchecked `getelementptr` off the slice's data pointer, so safe code
  could read and write past the end of the slice's buffer, or before its
  start with a negative index. Each such access now compares the index
  with the slice's length first, and an index past it, or below 0, panics
  with the same message as `slice_at`: `index out of bounds at
  file:line:col: the index is 9 but the slice length is 3`. The panic is
  recoverable. A narrower index type is widened to i64 by its own
  signedness before the comparison. A loop bounded by the slice's own
  length (`~ < k . s length { … . s k … }`) keeps no check at -O2: LLVM
  proves the index in range and the loop vectorises as before
  (`compiler/tests/slice_index_guard_ir.sh`). The code author writes
  nothing new. A program that indexed past a slice's end now stops at the
  access instead of reading or corrupting the memory beyond it.
