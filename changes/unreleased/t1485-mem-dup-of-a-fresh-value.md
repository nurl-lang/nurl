### Fixed

- **`( mem_dup x )` of a value nobody else owns is that value** (AGORA-1485). A
  call's result, a join of calls, a field out of a call's result was copied, and
  the original released by no one. It is taken over now, on the runs it is the
  caller's; that saves the copy too. `= o ( mem_dup x )` releases the old value of
  an `inout` parameter, and a copy that nobody takes is released. Of 1 980
  generated programs, 1 113 leaked and none does.
- **`mem_dup` of an option or a result that may hold a value without a copy is
  refused** (AGORA-1604), as it is of the value itself. It copied the option bit
  by bit, and the destructor ran twice. The same goes for a generic that copies
  its `T`, such as `( vec_clone [?Fd] v )`. Match the option and move the payload.
