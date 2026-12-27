### Performance

- **The released compiler is faster** (AGORA-1930): 7 to 10 % less time on Linux,
  with 27 % fewer instructions, and 6 to 9 % less on Windows. Its C runtime is
  inlined into it, and it is linked with a profile of compiling its own source.
  `nurlpkg`, `nurlfmt` and `nurl-cert` for Linux have their runtime inlined too.
