### Performance

- **nurlc: the engine's fixed cost per compile is cut** (AGORA-869).
  - A declared summary (`eng_prims`, 129 of them) is read on the engine's first question about that function, not all of them up front. The first pass notes only which entry declares each name.
  - The sequence memo comes zeroed from the allocator (`nurl_zalloc`) instead of being cleared with a `memset`.
  - Together these save about 0.5 M instructions on every compile: a program that imports only `mem.nu` drops from 38.2 M to 37.7 M.


  The branch as a whole, compile time and peak memory against main, is in `t1150-compiler-peak-memory.md`.
