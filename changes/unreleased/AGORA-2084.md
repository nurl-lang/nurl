### Performance

- **The bundled zig builds a program in half the time** (AGORA-2084). On Linux an
  installed toolchain compiles a program once and links it with the runtime's
  machine code, as a checkout with clang does since v0.107.0. Over 30 programs a
  build takes 0.54 of the time, and one of an unchanged program is a link only.
  The programs are as fast as before and as large; those over 60 KB are up to
  30 % smaller.
- **An atomic operation, an `Arc`'s clone and its release stand in the program's own
  code again** (AGORA-2084). Since v0.107.0 each was a call. A loop of them retires
  0.41 of the instructions.
- What is called in a loop behind a long chain of tests (`is it this command?`) is
  inlined like any other. LLVM guessed that such a loop hardly ever runs.
