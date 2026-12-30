### Performance

- **The bundled zig builds a program in half the time** (AGORA-2084). On Linux an
  installed toolchain compiles a program once and links it with the runtime's
  machine code, as a checkout with clang does since v0.107.0. Over 30 programs a
  build takes 0.54 of the time, of the largest ones 0.8 to 0.9, and one of an
  unchanged program is a link only. The programs are as fast as before and in the
  mean as large, each from 30 % smaller to 8 % larger.
- **An atomic operation, an `Arc`'s clone and its release stand in the program's own
  code again** (AGORA-2084). Since v0.107.0 each was a call. A loop of them retires
  0.41 of the instructions.
