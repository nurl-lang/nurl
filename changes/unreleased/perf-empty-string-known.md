### Performance

- **An empty string is known where it is made.** The compiler now tells LLVM
  that an allocation is never null and where the one shared empty string lies,
  so a copy of an empty literal and its release cost nothing. 1 to 5 % fewer
  instructions, 16 % where a program is a loop over a Vec it has just made. One
  loop of the benchmarks (hash_join) takes 5 % more, and no more time.
