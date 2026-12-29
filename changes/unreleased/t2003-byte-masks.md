### Performance

- A mask of byte comparisons (`nurl_v128_eqmask8` and its like) stays a number on
  x86-64. LLVM 23 made vectors of 64 bits of several of them and took those apart
  a byte at a time where they met a branch: a search by a class of bytes goes twice
  as fast, and programs that use such masks build up to 8 % faster (AGORA-2003).
