### Fixed

- A function could be compiled with releases that belong to the function before
  it: what an arm's exit block releases is kept under the block's label, and
  labels start again in each function. The module was refused by LLVM, or
  released a value something else owned (AGORA-1978).
