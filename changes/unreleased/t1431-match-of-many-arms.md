### Performance

- **A `??` with many arms, and a function with many early returns, compile in
  linear time** (AGORA-1431). The list of what each arm hands on was built anew for
  every arm, and each `^` walked every number the function had read before it. A
  match of 4 000 numbers takes 219 M instructions to compile, not 1 316 M; one
  whose arms are calls 1 144 M, not 4 278 M; 4 000 early returns 791 M, not 1 810 M.
  The code they compile to is the same. So is a source file that is one long line:
  its end was looked for again after every string.
