### Fixed

- **A closure read a pointer from a dead stack slot** where it hands `. p 0` or
  `. p f`, what a raw pointer `p` points at, to an `inout` parameter and outlives
  the scope that made it (AGORA-2114). It took `p` by reference; the call changes
  the memory, not `p`. Only `unsafe` code can hold such a pointer. In v0.108.0
  this ended every module nwasm compiled to machine code that called back.
