### Changed

- **Large functions compile in time linear in their size in five more places**
  (AGORA-1877). A function of 2 000 tries (`= r \ ( g 1 )`) takes 45 % fewer
  instructions to compile, one of 2 000 blocks that each move what they bind
  27 %, a `??` over 4 000 numbers whose value is an `i32` 76 %. A `? c { … }` with
  its next value on a line of its own no longer reads the file from its start.
  The compiler compiles itself with 4 % fewer instructions; the code it writes
  is the same.
