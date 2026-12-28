### Performance

- **`nurlc` asks its symbol tables by a literal's address.** Most keys are
  literals of the compiler itself. Their hash, length and interned copy are
  worked out once and kept by address, and a key whose entry is the first of its
  bucket is answered without a loop. 6 % fewer instructions a compile.
