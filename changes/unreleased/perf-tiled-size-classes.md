### Performance

- **A small allocation costs a few instructions, a miss included.** On glibc
  (x86-64, aarch64) the runtime's freelists are now one per malloc size, sixteen
  bytes apart, so taking a block compares no size. A miss cuts sixteen blocks
  at once off a region the class got from `malloc` with one call, as long as the
  process has one thread; with more it asks `malloc` for the block. Every block
  is still an ordinary libc block. 11 to 28 % fewer instructions on programs that
  allocate. A raw block that LLVM can keep in registers is still left out
  altogether (`nurl_block_alloc`). `NURL_ALLOC_CACHE=0`, the sanitizers and
  Valgrind go to libc as before.
